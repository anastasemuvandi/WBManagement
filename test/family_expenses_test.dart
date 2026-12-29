import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/family/family_models.dart';
import 'package:timberb_management/core/family/family_provider.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/core/utils/formatters.dart';
import 'package:timberb_management/ui/screens/finance/expenses_screen.dart';
import 'package:timberb_management/ui/theme/app_theme.dart';

/// Family expenses are paid from the business's accounts, but are not
/// business expenses.
void main() {
  late Directory dir;
  final db = DatabaseHelper();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_family_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  /// MoMo with 1000, cash with 500 and no family expenses.
  Future<(FamilyProvider, CashAccountProvider)> fresh() async {
    await db.clearAllData();
    final cash = CashAccountProvider();
    for (final (name, type, balance) in [
      ('MOMO', 'momo', 1000.0),
      ('CASH', 'cash', 500.0),
    ]) {
      await cash.addAccount(CashAccount(
          name: name, type: type, balance: balance, createdAt: DateTime(2025)));
    }
    final family = FamilyProvider();
    await family.loadAll();
    expect(family.error, isNull);
    return (family, cash);
  }

  int category(FamilyProvider f, String name) =>
      f.categories.firstWhere((c) => c.name == name).id!;
  int account(CashAccountProvider c, String name) =>
      c.accounts.firstWhere((a) => a.name == name).id!;
  Future<Map<String, double>> balances() async =>
      {for (final a in await db.getCashAccounts()) a.name: a.balance};

  test('is taken out of its account, and put back when deleted', () async {
    final (family, cash) = await fresh();
    final momo = account(cash, 'MOMO');
    expect(
        await family.saveExpense(FamilyExpense(
            amount: 300,
            date: DateTime(2026, 12, 27),
            categoryId: category(family, 'Transport'),
            note: 'Home to church',
            payments: {momo: 300})),
        isTrue);
    expect(await balances(), {'MOMO': 700, 'CASH': 500});
    final tx = (await db.getCashTransactions(momo)).single;
    expect(tx.isDeposit, isFalse);
    expect(tx.date, DateTime(2026, 12, 27));
    expect(tx.note, 'Family: Transport · Home to church');

    final id = family.expenses.single.id!;
    await family.addRefund(Refund(
        expenseId: id,
        amount: 50,
        date: DateTime(2026, 12, 28),
        accountId: momo));
    expect(await balances(), {'MOMO': 750, 'CASH': 500});

    // Paid partly in cash instead; the refund stays where it went.
    final e = family.expenses.single;
    await family.saveExpense(e.copyWith(
        amount: 400, payments: {momo: 100, account(cash, 'CASH'): 300}));
    expect(await balances(), {'MOMO': 950, 'CASH': 200});
    expect(family.expenses, hasLength(1));
    final reloaded = FamilyProvider();
    await reloaded.loadAll();
    expect(reloaded.expenses.single.payments,
        {momo: 100, account(cash, 'CASH'): 300});

    // Parts that do not add up are refused.
    expect(await family.saveExpense(e.copyWith(amount: 400)), isFalse);

    await family.deleteRefund(family.refunds.single);
    expect(await balances(), {'MOMO': 900, 'CASH': 200});

    await family.deleteExpense(id);
    expect(await balances(), {'MOMO': 1000, 'CASH': 500});
    expect(await db.getCashTransactions(momo), isEmpty);
  });

  test('is refused when the account does not hold enough', () async {
    final (family, cash) = await fresh();
    FamilyExpense of(double amount) => FamilyExpense(
        amount: amount,
        date: DateTime.now(),
        categoryId: category(family, 'Foods'),
        payments: {account(cash, 'CASH'): amount});
    expect(await family.saveExpense(of(600)), isFalse);
    expect(failureText(family.error, ''), contains('CASH'));
    expect(family.expenses, isEmpty);
    await family.loadAll();
    expect(family.expenses, isEmpty);
    expect((await balances())['CASH'], 500);

    // The whole balance may be spent, and that expense still edited.
    expect(await family.saveExpense(of(500)), isTrue);
    expect(await family.saveExpense(family.expenses.single.copyWith(note: 'x')),
        isTrue);
    expect((await balances())['CASH'], 0);
  });

  test('lowers the standing but not the profit', () async {
    final (family, cash) = await fresh();
    await family.saveExpense(FamilyExpense(
        amount: 300,
        date: DateTime(2026, 6, 15),
        categoryId: category(family, 'Foods'),
        payments: {account(cash, 'MOMO'): 300.0}));
    expect((await db.getStandingBefore(DateTime(2026, 6, 1))).cash, 1500);
    expect((await db.getStandingBefore(DateTime(2026, 7, 1))).cash, 1200);
    expect(
        await db.getExpensesTotalForPeriod(DateTime(2026), DateTime(2027)), 0);
    final business = ExpenseProvider();
    await business.load();
    expect(business.expenses, isEmpty);
  });

  test('outlives its account', () async {
    final (family, cash) = await fresh();
    await family.saveExpense(FamilyExpense(
        amount: 300,
        date: DateTime(2026, 6, 15),
        categoryId: category(family, 'Foods'),
        payments: {account(cash, 'MOMO'): 300.0}));
    await cash.deleteAccount(account(cash, 'MOMO'));
    await family.loadAll();
    expect(family.expenses.single.payments, isEmpty);
    expect(await family.deleteExpense(family.expenses.single.id!), isTrue);
    expect(await balances(), {'CASH': 500});
  });

  test('keeps expenses newest first when one is dated back', () async {
    final (family, cash) = await fresh();
    for (final day in [20, 10, 15]) {
      await family.saveExpense(FamilyExpense(
          amount: 1,
          date: DateTime(2026, 12, day),
          categoryId: category(family, 'Foods'),
          payments: {account(cash, 'CASH'): 1.0}));
    }
    expect(family.expenses.map((e) => e.date.day), [20, 15, 10]);
  });

  test('keeps a category in use, and one of each name', () async {
    final (family, cash) = await fresh();
    expect(await family.addCategory('Gifts'), isTrue);
    expect(await family.addCategory('gifts'), isFalse);
    final gifts = category(family, 'Gifts');
    await family.saveExpense(FamilyExpense(
        amount: 10,
        date: DateTime(2026, 12, 1),
        categoryId: gifts,
        payments: {account(cash, 'CASH'): 10.0}));
    expect(await family.deleteCategory(gifts), isFalse);
    await family.deleteExpense(family.expenses.single.id!);
    expect(await family.deleteCategory(gifts), isTrue);
  });

  test('upgrading from version 18 keeps who paid', () async {
    final (family, cash) = await fresh();
    final momo = account(cash, 'MOMO');
    await family.saveExpense(FamilyExpense(
        amount: 300,
        date: DateTime(2026, 6, 15),
        categoryId: category(family, 'Foods'),
        payments: {momo: 300}));
    await family.addRefund(Refund(
        expenseId: family.expenses.single.id!,
        amount: 50,
        date: DateTime(2026, 6, 16),
        accountId: momo));
    // Back to the tables as version 18 had them.
    final raw = await db.database;
    await raw
        .execute('ALTER TABLE family_expenses ADD COLUMN account_id INTEGER');
    await raw.update('family_expenses', {'account_id': momo});
    await raw.execute('DROP TABLE family_expense_payments');
    await raw.execute('DROP TABLE family_refunds');
    await raw.execute('CREATE TABLE family_refunds (id INTEGER PRIMARY KEY '
        'AUTOINCREMENT, expense_id INTEGER NOT NULL, amount REAL NOT NULL, '
        'date TEXT NOT NULL, note TEXT)');
    await raw.insert('family_refunds', {
      'expense_id': family.expenses.single.id,
      'amount': 50,
      'date': DateTime(2026, 6, 16).toIso8601String(),
    });
    for (final table in ['cash_transactions', 'expenses']) {
      await raw.execute('ALTER TABLE $table DROP COLUMN transfer_id');
    }
    for (final table in ['receivables', 'payables']) {
      await raw.execute('ALTER TABLE $table DROP COLUMN due_date');
    }
    await raw.execute('PRAGMA user_version = 18');
    await db.close();

    await family.loadAll();
    expect(family.error, isNull);
    expect(family.expenses.single.payments, {momo: 300});
    expect(family.refunds.single.accountId, momo);
    expect(await balances(), {'MOMO': 750, 'CASH': 500});
    await family.deleteExpense(family.expenses.single.id!);
    expect(await balances(), {'MOMO': 1000, 'CASH': 500});
  });

  testWidgets('switches between business and family, and adds an expense',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    late FamilyProvider family;
    late CashAccountProvider cash;
    await tester.runAsync(() async => (family, cash) = await fresh());
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
        ChangeNotifierProvider.value(value: cash),
        ChangeNotifierProvider.value(value: family),
        ChangeNotifierProvider(create: (_) => ReserveProvider()),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: ExpensesScreen())),
    ));
    expect(find.text('No expenses recorded'), findsOneWidget);

    await tester.tap(find.text('Family Exp'));
    await settle();
    expect(find.text('MOMO'), findsOneWidget);
    expect(find.text('CASH'), findsOneWidget);
    expect(find.text(formatCurrency(1000)), findsOneWidget);

    await tester.tap(find.text('Add Expense'));
    await settle();
    await tester.enterText(find.byType(TextFormField).first, '120');
    await tester.tap(find.text('School related'));
    // 50 by MoMo; cash pays the rest.
    await tester.enterText(find.widgetWithText(TextFormField, 'MoMo'), '50');
    await tester.pump();
    expect(find.text(formatCurrency(70)), findsOneWidget);
    await tester.ensureVisible(find.text('Save Expense'));
    await tester.tap(find.text('Save Expense'));
    await settle();
    expect(find.text(formatCurrency(950)), findsOneWidget);
    expect(find.text(formatCurrency(430)), findsOneWidget);
    expect(find.text(formatCurrency(120)), findsWidgets);

    // Each of the family's screens opens.
    for (final (chip, title) in [
      ('All expenses', 'Family Expenses'),
      ('Budget', 'Family Budget'),
      ('Reports', 'Family Reports'),
      ('Insights', 'Family Insights'),
      ('Settings', 'Family Settings'),
    ]) {
      await tester.tap(find.widgetWithText(ActionChip, chip));
      await settle();
      expect(find.text(title), findsOneWidget);
      await tester.pageBack();
      await settle();
    }

    // Swiping one away puts its money back.
    await tester.tap(find.widgetWithText(ActionChip, 'All expenses'));
    await settle();
    await tester.drag(find.text('School related'), const Offset(-700, 0));
    await settle();
    await tester.tap(find.text('Delete'));
    await settle();
    expect(family.expenses, isEmpty);
    await tester.pageBack();
    await settle();
    expect(find.text(formatCurrency(1000)), findsOneWidget);

    await tester.tap(find.text('Business Exp'));
    await settle();
    expect(find.text('No expenses recorded'), findsOneWidget);
  });
}

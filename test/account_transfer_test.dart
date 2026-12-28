import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/ui/screens/finance/cash_accounts_screen.dart';

/// Moves money between accounts, with and without a fee.
void main() {
  late Directory dir;
  late CashAccountProvider accounts;
  final db = DatabaseHelper();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_transfer_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  /// Bank 1000, MoMo 0 and Cash 300.
  Future<void> prepare() async {
    await db.clearAllData();
    accounts = CashAccountProvider();
    for (final (i, (name, type, balance)) in [
      ('Bank', 'bank', 1000.0),
      ('MoMo', 'momo', 0.0),
      ('Cash', 'cash', 300.0),
    ].indexed) {
      await accounts.addAccount(CashAccount(
          name: name,
          type: type,
          balance: balance,
          createdAt: DateTime(2025, 1, 1 + i)));
    }
    await accounts.load();
  }

  int id(String type) => accounts.accounts.firstWhere((a) => a.type == type).id!;
  List<double> balances() => [for (final a in accounts.accounts) a.balance];

  test('a fee is taken on top and recorded as an expense', () async {
    await prepare();
    expect(
        await accounts.transfer(
            fromId: id('bank'),
            toId: id('momo'),
            amount: 500,
            fee: 24,
            date: DateTime(2025, 3, 10)),
        isTrue);
    expect(balances(), [476, 500, 300]);

    final fee = (await db.getExpenses()).single;
    expect((fee.category, fee.amount, fee.bankAmount),
        (kTransferFeeCategory, 24, 24));
    expect(kExpenseCategories, contains(fee.category));

    // Only the fee lowers what the business has, then and afterwards.
    final before = await db.getStandingBefore(DateTime(2025, 3, 10));
    final after = await db.getStandingBefore(DateTime(2025, 3, 11));
    expect([for (final a in before.accounts) a.balance], [1000, 0, 300]);
    expect([for (final a in after.accounts) a.balance], [476, 500, 300]);
  });

  test('without a fee no expense is recorded', () async {
    await prepare();
    expect(
        await accounts.transfer(
            fromId: id('cash'),
            toId: id('momo'),
            amount: 300,
            date: DateTime.now()),
        isTrue);
    expect(balances(), [1000, 300, 0]);
    expect(await db.getExpenses(), isEmpty);
  });

  test('refuses more than the account holds, fee included', () async {
    await prepare();
    expect(
        await accounts.transfer(
            fromId: id('bank'),
            toId: id('momo'),
            amount: 990,
            fee: 24,
            date: DateTime.now()),
        isFalse);
    await accounts.load();
    expect(balances(), [1000, 0, 300]);
    expect(await accounts.getTransactions(id('momo')), isEmpty);
    expect(await db.getExpenses(), isEmpty);
  });

  test('deleting a transfer undoes all of it, even an edited fee', () async {
    await prepare();
    await accounts.transfer(
        fromId: id('bank'),
        toId: id('momo'),
        amount: 500,
        fee: 24,
        date: DateTime.now());
    final fee = (await db.getExpenses()).single;
    await ExpenseProvider()
        .updateExpense(fee.copyWith(amount: 30, bankAmount: 30));
    await accounts.load();
    expect(balances(), [470, 500, 300]);

    final received = (await accounts.getTransactions(id('momo'))).single;
    expect(await accounts.deleteTransfer(received.transferId!), isTrue);
    expect(balances(), [1000, 0, 300]);
    expect(await db.getExpenses(), isEmpty);
    expect(await accounts.getTransactions(id('bank')), isEmpty);
  });

  test('a transfer whose money was spent cannot be deleted', () async {
    await prepare();
    await accounts.transfer(
        fromId: id('bank'),
        toId: id('momo'),
        amount: 500,
        fee: 24,
        date: DateTime.now());
    await accounts.recordTransaction(
        accountId: id('momo'),
        type: 'withdrawal',
        amount: 100,
        date: DateTime.now());
    final sent = (await accounts.getTransactions(id('bank'))).first;
    expect(await accounts.deleteTransfer(sent.transferId!), isFalse);
    await accounts.load();
    expect(balances(), [476, 400, 300]);
    expect(await db.getExpenses(), hasLength(1));
  });

  testWidgets('is recorded from the Accounts tab', (tester) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(prepare);
    final expenses = ExpenseProvider();
    final dashboard = DashboardProvider();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: accounts),
        ChangeNotifierProvider.value(value: expenses),
        ChangeNotifierProvider.value(value: dashboard),
      ],
      child: const MaterialApp(home: Scaffold(body: CashAccountsScreen())),
    ));
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer').last);
    await tester.pumpAndSettle();

    Finder field(String label) => find.widgetWithText(TextFormField, label);
    final confirm = find.widgetWithText(ElevatedButton, 'Transfer');
    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('MoMo (0)').last);
    await tester.pumpAndSettle();
    await tester.enterText(field('Amount to transfer *'), '990');
    await tester.enterText(field('Transfer fee (if any)'), '24');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Only 1,000 RWF in Bank, 1,014 RWF needed with the fee'),
        findsOneWidget);

    await tester.enterText(field('Amount to transfer *'), '500');
    await tester.pump();
    expect(find.text('Bank after: 476 RWF'), findsOneWidget);
    expect(find.text('MoMo after: 500 RWF'), findsOneWidget);
    await tester.tap(confirm);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Transfer Money'), findsNothing);
    expect(find.text('476 RWF'), findsOneWidget);
    expect(expenses.expenses.single.amount, 24);
  });
}

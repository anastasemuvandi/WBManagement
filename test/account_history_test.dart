import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/cash_transaction.dart';
import 'package:timberb_management/core/models/expense.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/models/receivable.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/ui/screens/finance/cash_account_detail_screen.dart';

/// Deleting an account's lines never leaves them and the record they belong
/// to saying different things.
void main() {
  late Directory dir;
  late CashAccountProvider accounts;
  final db = DatabaseHelper();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_history_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  /// One Cash account holding 1000.
  Future<void> prepare() async {
    await db.clearAllData();
    accounts = CashAccountProvider();
    await accounts.addAccount(CashAccount(
        name: 'Cash',
        type: 'cash',
        balance: 1000,
        createdAt: DateTime(2025)));
    await accounts.load();
  }

  int id() => accounts.accounts.single.id!;
  double balance() => accounts.accounts.single.balance;
  Future<List<CashTransaction>> lines() => accounts.getTransactions(id());
  Future<bool> delete(CashTransaction tx) => accounts.deleteTransaction(
      transactionId: tx.id!,
      accountId: tx.accountId,
      type: tx.type,
      amount: tx.amount);

  Future<void> spend() => ExpenseProvider().addExpense(Expense(
      date: DateTime.now(),
      category: 'Rent',
      type: 'operating',
      amount: 300,
      cashAmount: 300));

  test("refuses an expense's line until the expense is gone", () async {
    await prepare();
    await spend();
    await accounts.load();
    final line = (await lines()).single;
    expect((await accounts.sourceOf(line))?.$1, LineSource.expense);
    expect(await delete(line), isFalse);
    await accounts.load();
    expect(balance(), 700);

    // Left behind by a record that no longer exists, it can go.
    final raw = await db.database;
    await raw.delete('expenses');
    expect(await delete(line), isTrue);
    expect(balance(), 1000);
  });

  test('a line made by hand can be deleted', () async {
    await prepare();
    await accounts.recordTransaction(
        accountId: id(), type: 'deposit', amount: 50, date: DateTime.now());
    expect(await delete((await lines()).single), isTrue);
    expect(balance(), 1000);
  });

  test("deleting a debtor's repayment makes them owe it again", () async {
    await prepare();
    final receivables = ReceivableProvider();
    await receivables.addReceivable(Receivable(
        debtorName: 'Ann',
        originalAmount: 500,
        amountPaid: 0,
        balance: 500,
        status: 'open',
        date: DateTime(2025, 2)));
    final debt = receivables.receivables.single.id!;
    await receivables.recordPayment(receivableId: debt, amount: 200);
    await receivables.recordPayment(receivableId: debt, amount: 300);
    await accounts.load();
    expect(balance(), 1500);

    for (final (amount, owed, status, left) in [
      (300.0, 300.0, 'partial', 1200.0),
      (200.0, 500.0, 'open', 1000.0),
    ]) {
      final line = (await lines()).firstWhere((l) => l.amount == amount);
      final source = (await accounts.sourceOf(line))!;
      expect(source.$1, LineSource.debtRepayment);
      expect(await accounts.deleteRepayment(source.$2, received: true), isTrue);
      await receivables.load();
      final now = receivables.receivables.single;
      expect((now.balance, now.status, balance()), (owed, status, left));
    }
    expect(await db.getReceivablePayments(debt), isEmpty);
  });

  test('deleting a repayment to a creditor makes it owed again', () async {
    await prepare();
    final payables = PayableProvider();
    await payables.addPayable(Payable(
        creditorName: 'Mill',
        originalAmount: 400,
        amountPaid: 0,
        balance: 400,
        status: 'open',
        dateIncurred: DateTime(2025, 2)));
    final debt = payables.payables.single.id!;
    await payables.recordPayment(
        payableId: debt, amount: 400, fromAccounts: true);
    await accounts.load();
    expect(balance(), 600);
    final source = (await accounts.sourceOf((await lines()).single))!;
    expect(await accounts.deleteRepayment(source.$2, received: false), isTrue);
    await payables.load();
    final now = payables.payables.single;
    expect((now.balance, now.status, balance()), (400, 'open', 1000));
  });

  testWidgets('says where to delete the expense instead', (tester) async {
    await tester.runAsync(() async {
      await prepare();
      await spend();
      await accounts.load();
    });
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: accounts),
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: MaterialApp(home: CashAccountDetailScreen(accountId: id())),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await settle();
    await tester.tap(find.byIcon(Icons.delete_outline));
    await settle();
    expect(find.text('Cannot Delete Here'), findsOneWidget);
    expect(find.textContaining('belongs to an expense'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle();
    expect(balance(), 700);
  });
}

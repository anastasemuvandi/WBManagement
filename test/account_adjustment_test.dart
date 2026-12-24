import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/ui/screens/finance/cash_accounts_screen.dart';

/// Drives Top Up and Top Down from an account's menu on the Accounts tab.
void main() {
  late Directory dir;
  late CashAccountProvider accounts;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_adjustment_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  /// Opens [action] from the menu of a Cash in Hand account holding 500 RWF.
  Future<void> open(WidgetTester tester, String action) async {
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      await DatabaseHelper().insertCashAccount(CashAccount(
          name: 'Cash in Hand',
          type: 'cash',
          balance: 500,
          createdAt: DateTime.now()));
      accounts = CashAccountProvider();
      await accounts.load();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: accounts),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: const MaterialApp(home: Scaffold(body: CashAccountsScreen())),
    ));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  /// Taps the dialog's confirm button and lets the database work finish.
  Future<void> confirm(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ElevatedButton, label));
    // Each database call completes in real time, and the next only starts
    // once the test clock is pumped, so alternate a few times.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('top up adds to the balance with its reason', (tester) async {
    await open(tester, 'Top Up');

    await tester.enterText(field('Amount to add *'), '2000');
    await tester.pump();
    expect(find.text('2,500 RWF'), findsOneWidget); // balance after
    await confirm(tester, 'Top Up');

    expect(find.text('Top Up Cash in Hand'), findsNothing);
    expect(accounts.accounts.single.balance, 2500);
    final tx = (await tester.runAsync(() =>
            DatabaseHelper().getCashTransactions(accounts.accounts.single.id!)))!
        .single;
    expect((tx.type, tx.reason, tx.reasonLabel),
        ('deposit', 'owner_capital', 'Owner put in money'));
  });

  testWidgets('top down for "Other" needs the details', (tester) async {
    await open(tester, 'Top Down');

    await tester.enterText(field('Amount to take out *'), '200');
    await tester.tap(find.text('Owner took money out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other').last);
    await tester.pumpAndSettle();
    await confirm(tester, 'Top Down');

    expect(find.text('Say what the money was for'), findsOneWidget);
    expect(accounts.accounts.single.balance, 500);

    await tester.enterText(field('Details *'), 'Lunch for workers');
    await confirm(tester, 'Top Down');

    expect(accounts.accounts.single.balance, 300);
    final tx = (await tester.runAsync(() =>
            DatabaseHelper().getCashTransactions(accounts.accounts.single.id!)))!
        .single;
    expect((tx.type, tx.reasonLabel, tx.note),
        ('withdrawal', 'Other', 'Lunch for workers'));
  });

  testWidgets('top down above the balance is refused before saving',
      (tester) async {
    await open(tester, 'Top Down');

    await tester.enterText(field('Amount to take out *'), '600');
    await confirm(tester, 'Top Down');

    expect(find.text('Only 500 RWF in this account'), findsOneWidget);
    expect(accounts.accounts.single.balance, 500);
  });
}

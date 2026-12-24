import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/ui/screens/finance/payables_screen.dart';

/// Drives the Add Payable dialog the way a user does, so a dialog that
/// refuses input without saying why shows up here.
void main() {
  late Directory dir;
  late PayableProvider payables;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_payable_dialog_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  Future<void> openDialog(WidgetTester tester) async {
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      payables = PayableProvider();
      await payables.load();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: payables),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: const MaterialApp(home: Scaffold(body: PayablesScreen())),
    ));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
  }

  /// Taps Add and lets the database work finish outside the fake clock.
  Future<void> tapAdd(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add'));
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('says what is missing instead of doing nothing', (tester) async {
    await openDialog(tester);

    await tester.enterText(field('Creditor Name *'), '10000');
    await tapAdd(tester);

    expect(find.text('Enter an amount greater than 0'), findsOneWidget);
    expect(find.text('Add Payable'), findsOneWidget);
    expect(payables.payables, isEmpty);
  });

  testWidgets('adds a loan received into MoMo', (tester) async {
    await openDialog(tester);

    await tester.enterText(field('Creditor Name *'), 'BK Loan');
    await tester.tap(find.text('Goods bought on credit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Loan received').last);
    await tester.pumpAndSettle();
    await tester.enterText(field('Amount *'), '50000');
    await tester.enterText(field('MoMo'), '50000');
    await tester.pump();
    await tapAdd(tester);

    expect(find.text('Add Payable'), findsNothing);
    expect(payables.payables.single.reason, 'loan');
    final accounts =
        await tester.runAsync(() => DatabaseHelper().getCashAccounts());
    expect(accounts!.map((a) => (a.type, a.balance)), [('momo', 50000.0)]);
    // Let the confirmation snackbar time out.
    await tester.pump(const Duration(seconds: 5));
  });
}

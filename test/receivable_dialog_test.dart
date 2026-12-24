import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/ui/screens/finance/receivables_screen.dart';

/// Drives the Add Receivable dialog the way a user does.
void main() {
  late Directory dir;
  late ReceivableProvider receivables;
  late CashAccountProvider accounts;

  setUpAll(() async {
    accounts = CashAccountProvider();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_receivable_dialog_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  Future<void> openDialog(WidgetTester tester) async {
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      for (final type in ['cash', 'bank']) {
        await DatabaseHelper().insertCashAccount(CashAccount(
            name: '$type account',
            type: type,
            balance: 100000,
            createdAt: DateTime(2026)));
      }
      receivables = ReceivableProvider();
      await receivables.load();
      await accounts.load();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: receivables),
        ChangeNotifierProvider.value(value: accounts),
      ],
      child: const MaterialApp(home: Scaffold(body: ReceivablesScreen())),
    ));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
  }

  /// Taps Add and lets the database work finish outside the fake clock.
  Future<void> tapAdd(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('says what is missing instead of doing nothing', (tester) async {
    await openDialog(tester);

    await tapAdd(tester);

    expect(find.text('Enter who owes the money'), findsOneWidget);
    expect(find.text('Enter an amount greater than 0'), findsOneWidget);
    expect(receivables.receivables, isEmpty);
  });

  testWidgets('pays an advance out of bank and cash', (tester) async {
    await openDialog(tester);

    await tester.enterText(field('Person / Company Name *'), 'Kigali Timber');
    await tester.enterText(field('Amount *'), '50000');
    await tester.enterText(field('Bank'), '40000');
    await tester.pump();
    expect(find.text('10,000 RWF'), findsOneWidget); // cash, the rest
    await tapAdd(tester);

    expect(find.text('Add Receivable'), findsNothing);
    expect(receivables.receivables.single.category, 'advance_supplier');
    final accounts =
        await tester.runAsync(() => DatabaseHelper().getCashAccounts());
    expect({for (final a in accounts!) a.type: a.balance},
        {'bank': 60000.0, 'cash': 90000.0});
    await tester.pump(const Duration(seconds: 5));
  });
}

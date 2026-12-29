import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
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

  Future<void> openDialog(WidgetTester tester,
      {Future<void> Function()? seed}) async {
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      await seed?.call();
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
        ChangeNotifierProvider(create: (_) => ReserveProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => PayableProvider()),
      ],
      child: const MaterialApp(home: Scaffold(body: ReceivablesScreen())),
    ));
    await tester.tap(find.byIcon(Icons.add));
    // The dialog opens once the known names are read from the database.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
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

  testWidgets('picks an existing name and keeps its phone', (tester) async {
    await openDialog(tester, seed: () async {
      final db = await DatabaseHelper().database;
      await db.insert('customers', {
        'name': 'Mugisha Wood',
        'phone': '0788123456',
        'created_at': DateTime(2026).toIso8601String(),
      });
    });

    await tester.enterText(field('Person / Company Name *'), 'mugi');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mugisha Wood'));
    await tester.pumpAndSettle();

    expect(find.text('Existing name'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '0788123456'), findsOneWidget);
    await tester.enterText(field('Amount *'), '20000');
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('MoMo'), findsNothing); // not paid from an account
    await tapAdd(tester);

    final saved = receivables.receivables.single;
    expect(saved.debtorName, 'Mugisha Wood');
    expect(saved.debtorPhone, '0788123456');
    final balances =
        await tester.runAsync(() => DatabaseHelper().getCashAccounts());
    expect(balances!.map((a) => a.balance), everyElement(100000.0));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('saves a new name with the phone typed', (tester) async {
    await openDialog(tester);

    await tester.enterText(field('Person / Company Name *'), 'Uwase Ltd');
    await tester.pump();
    expect(find.text('New name'), findsOneWidget);
    await tester.enterText(field('Phone (optional)'), '0722000111');
    await tester.enterText(field('Amount *'), '15000');
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('MoMo'), findsNothing); // not paid from an account
    await tapAdd(tester);

    expect(receivables.receivables.single.debtorPhone, '0722000111');
    final parties =
        await tester.runAsync(() => DatabaseHelper().getKnownParties());
    expect(parties!.single, (name: 'UWASE LTD', phone: '0722000111'));
    await tester.pump(const Duration(seconds: 5));
  });
}

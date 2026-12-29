import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/security/app_lock.dart';
import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/debt_limit.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/ui/screens/dashboard/dashboard_screen.dart';
import 'package:timberb_management/ui/screens/finance/receivables_screen.dart';
import 'package:timberb_management/ui/screens/settings/settings_screen.dart';

/// The debts owed to the business against the limit set for them.
void main() {
  DebtLimit limit(double debts, {double value = 1000, double percent = 20}) =>
      DebtLimit(debts: debts, value: value, percent: percent);

  test('safe up to half of the limit, high up to it, then over', () {
    expect(limit(0).level, DebtLevel.safe);
    expect(limit(100).level, DebtLevel.safe);
    expect(limit(101).level, DebtLevel.high);
    expect(limit(200).level, DebtLevel.high);
    expect(limit(201).level, DebtLevel.over);
    expect(limit(150).used, 15);
    expect(limit(150).left, 50);
    expect(limit(260).left, -60);
  });

  test('without a business value any debt is over', () {
    for (final value in [0.0, -500.0]) {
      expect(limit(10, value: value).level, DebtLevel.over);
      expect(limit(10, value: value).used, isNull);
      expect(limit(0, value: value).level, DebtLevel.safe);
      expect(limit(0, value: value).used, 0);
    }
  });

  group('saved', () {
    late Directory dir;
    final db = DatabaseHelper();

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = await Directory.systemTemp.createTemp('wb_debt_limit_test');
      await databaseFactory.setDatabasesPath(dir.path);
    });
    tearDownAll(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    setUp(db.clearAllData);

    test('is kept, changed, removed and cleared', () async {
      final provider = ReceivableProvider();
      expect(await provider.setDebtLimit(20), isTrue);
      expect(await provider.setDebtLimit(12.5), isTrue);
      final again = ReceivableProvider();
      await again.load();
      expect(again.debtLimitPercent, 12.5);
      await again.setDebtLimit(null);
      expect(await db.getDebtLimitPercent(), isNull);
      await again.setDebtLimit(30);
      await db.clearAllData();
      await again.load();
      expect(again.debtLimitPercent, isNull);
    });

    test('records from before it upgrade', () async {
      final raw = await db.database;
      await raw.insert('customers',
          {'name': 'ANN', 'created_at': DateTime(2026).toIso8601String()});
      await raw.execute('DROP TABLE settings');
      await raw.execute('PRAGMA user_version = 24');
      await db.close();
      expect(await db.getDebtLimitPercent(), isNull);
      await db.setDebtLimitPercent(20);
      expect(await db.getDebtLimitPercent(), 20);
      expect(await (await db.database).getVersion(), kDbVersion);
      expect(await db.getCustomers(), hasLength(1));
    });

    testWidgets('set in the settings, it shows above the debts',
        (tester) async {
      // A small phone.
      tester.view.physicalSize = const Size(640, 1800);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final receivables = ReceivableProvider();
      final accounts = CashAccountProvider();
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> owe(double amount, [String category = 'sale']) =>
          receivables.createManual(
          debtorName: 'ANN',
          amount: amount,
          category: category,
          date: DateTime.now());

      await tester.runAsync(() async {
        await accounts.addAccount(CashAccount(
            name: 'Till',
            type: 'cash',
            balance: 550000,
            createdAt: DateTime(2026)));
        // 150,000 of a business value of 1,000,000.
        await owe(150000);
        // Part of the value, but no debts.
        await owe(100000, 'advance_supplier');
        await owe(100000, 'loan');
        await owe(60000, 'investment');
        await owe(40000, kBusinessSavingCategory);
        await receivables.load();
      });
      Future<void> show(Widget screen) => tester.pumpWidget(MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: receivables),
              ChangeNotifierProvider.value(value: accounts),
              ChangeNotifierProvider(create: (_) => ProductProvider()),
              ChangeNotifierProvider(create: (_) => PayableProvider()),
              ChangeNotifierProvider(create: (_) => AssetProvider()),
              ChangeNotifierProvider(create: (_) => DashboardProvider()),
              ChangeNotifierProvider(create: (_) => ReserveProvider()),
              ChangeNotifierProvider(create: (_) => AppLock()),
            ],
            child: MaterialApp(home: Scaffold(body: screen)),
          ));

      await show(const ReceivablesScreen());
      await settle();
      expect(find.text('Debt limit'), findsNothing);

      await show(const SettingsScreen());
      await settle();
      await tester.tap(find.text('Debt Limit'));
      await settle();
      final field = find.byType(TextFormField);
      await tester.enterText(field, '120');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle();
      expect(find.text('Enter more than 0, up to 100'), findsOneWidget);
      await tester.enterText(field, '20');
      await tester.pump();
      expect(find.text('Green up to 10%, yellow up to 20%, red above.'),
          findsOneWidget);
      await tester.tap(find.text('Save'));
      await settle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('up to 20%'), findsOneWidget);

      await show(const ReceivablesScreen());
      await settle();
      expect(find.text('Getting high'), findsOneWidget);
      expect(
          find.text('150,000 RWF of debts from sales, 15.0% of the business value'),
          findsOneWidget);
      expect(find.text('50,000 RWF left before the limit'), findsOneWidget);

      // Another 250,000 owed makes it 400,000 of 1,250,000.
      await tester.runAsync(() => owe(250000));
      await settle();
      expect(find.text('Over the limit'), findsOneWidget);
      expect(find.text('150,000 RWF over the limit'), findsOneWidget);
      await tester.runAsync(() => receivables.setDebtLimit(80));
      await settle();
      expect(find.text('Safe'), findsOneWidget);

      // The dashboard offers to set one while there is none.
      await tester.runAsync(() => receivables.setDebtLimit(null));
      await show(const DashboardScreen());
      await settle();
      final offer = find.text('Set a debt limit');
      await tester.scrollUntilVisible(offer, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(offer);
      await settle();
      await tester.tap(offer);
      await settle();
      await tester.enterText(find.byType(TextFormField), '20');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle();
      expect(offer, findsNothing);
      expect(find.text('Over the limit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

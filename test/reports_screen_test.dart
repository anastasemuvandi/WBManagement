import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/expense.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/utils/formatters.dart';
import 'package:timberb_management/core/utils/report_period.dart';
import 'package:timberb_management/ui/screens/reports/product_profit_card.dart';
import 'package:timberb_management/ui/screens/reports/reports_screen.dart';

/// The Reports tab is built when the app starts; what is recorded after that
/// must still show up in it.
void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_reports_screen_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
  }

  testWidgets('shows what is recorded after it was first built',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    addTearDown(tester.view.reset);
    final dashboard = DashboardProvider();
    await tester.runAsync(() => DatabaseHelper().clearAllData());

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: dashboard,
      child: const MaterialApp(home: ReportsScreen()),
    ));
    await settle(tester);
    expect(find.text(formatCurrencyCompact(19500)), findsNothing);

    // An expense is recorded elsewhere, which reloads the dashboard.
    await tester.runAsync(() async {
      final db = await DatabaseHelper().database;
      await db.insert(
          'expenses',
          Expense(
            date: DateTime.now(),
            category: 'Rent',
            type: 'operating',
            amount: 19500,
          ).toMap());
      await dashboard.load();
    });
    await settle(tester);

    expect(find.text(formatCurrencyCompact(19500)), findsWidgets);
  });

  testWidgets('compares the profit on the products of the period',
      (tester) async {
    // A small phone.
    tester.view.physicalSize = const Size(640, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = DatabaseHelper();
    final now = DateTime.now();
    await tester.runAsync(() async {
      await db.clearAllData();
      final raw = await db.database;
      Future<int> product(String name) => raw.insert(
          'products',
          Product(
                  name: name,
                  defaultPurchasePrice: 700,
                  defaultSellingPrice: 1000,
                  quantityInPieces: 0)
              .toMap());
      Future<void> sell(
          DateTime date, int product, int qty, double price, double? cost) async {
        final sale = await raw.insert('sales', {
          'date': date.toIso8601String(),
          'payment_type': 'cash',
          'total_amount': qty * price,
        });
        await raw.insert('sale_items', {
          'sale_id': sale,
          'product_id': product,
          'product_name': '',
          'quantity': qty,
          'unit_price': price,
          'line_total': qty * price,
          'unit_cost': cost,
        });
      }

      final pinus = await product('PINUS');
      final greveria = await product('GREVERIA');
      final cypre = await product('CYPRE');
      await sell(now, pinus, 5, 8000, 7500);
      await sell(now, greveria, 2, 1000, 800);
      // Without a cost of its own, at the product's: 700.
      await sell(now, greveria, 10, 1200, null);
      await sell(now, cypre, 1, 500, 800);
      // Not in this month.
      await sell(DateTime(now.year, now.month - 1, 15), pinus, 9, 9000, 7500);
      final range = PeriodSelection.current(PeriodKind.monthly).range;
      final found = await db.getProductProfits(range.start, range.end);
      expect(found.map((p) => (p.name, p.quantity, p.sold, p.profit)), [
        ('GREVERIA', 12, 14000.0, 5400.0),
        ('PINUS', 5, 40000.0, 2500.0),
        ('CYPRE', 1, 500.0, -300.0),
      ]);
      // As much as the report's own sales less cost.
      final sales = await db.getSalesTotalsForPeriod(range.start, range.end);
      expect(
          sales['total']! -
              await db.getCostOfGoodsSoldForPeriod(range.start, range.end),
          7600);
    });
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => DashboardProvider(),
      child: const MaterialApp(home: ReportsScreen()),
    ));
    await settle(tester);
    final list = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    await tester.scrollUntilVisible(find.byType(ProductProfitCard), 200,
        scrollable: list.first);
    await tester.pump();
    expect(find.text('7,600 RWF'), findsOneWidget);
    expect(find.text('5,400 RWF'), findsOneWidget);
    expect(find.text('12 pcs  ·  Sold for 14,000 RWF'), findsOneWidget);
    expect(find.text('-300 RWF'), findsOneWidget);
    final bars = tester
        .widgetList<LinearProgressIndicator>(find.descendant(
            of: find.byType(ProductProfitCard),
            matching: find.byType(LinearProgressIndicator)))
        .map((b) => b.value);
    expect(bars, [1, 2500 / 5400, 300 / 5400]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('steps back and forward through months', (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    addTearDown(tester.view.reset);
    final dashboard = DashboardProvider();
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      final now = DateTime.now();
      final db = await DatabaseHelper().database;
      // Mid last month, so it is in last month's report only.
      await db.insert(
          'expenses',
          Expense(
            date: DateTime(now.year, now.month - 1, 15),
            category: 'Rent',
            type: 'operating',
            amount: 23000,
          ).toMap());
    });

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: dashboard,
      child: const MaterialApp(home: ReportsScreen()),
    ));
    await settle(tester);
    expect(find.text(formatCurrencyCompact(23000)), findsNothing);
    // Nothing after the current month.
    final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
    expect(tester.widget<IconButton>(next).onPressed, isNull);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_left));
    await settle(tester);
    expect(find.text(formatCurrencyCompact(23000)), findsWidgets);

    await tester.tap(next);
    await settle(tester);
    expect(find.text(formatCurrencyCompact(23000)), findsNothing);
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/expense.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/utils/formatters.dart';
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

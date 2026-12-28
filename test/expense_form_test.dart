import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/ui/screens/expenses/expense_form_screen.dart';

/// An expense saved from the form shows on the dashboard, whichever screen
/// opened the form (the dashboard's quick action did not refresh it).
void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_expense_form_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  testWidgets('saving an expense refreshes the dashboard', (tester) async {
    final dashboard = DashboardProvider();
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      await dashboard.load();
    });
    expect(dashboard.metrics.monthExpenses, 0);

    // Opened the way the dashboard's quick action does: a plain push, with
    // nothing reloading afterwards.
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider.value(value: dashboard),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount *'), '19500');
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch)); // not paid from an account
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add Expense').last);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add Expense'));
    // Up to 5 seconds, as a busy computer takes longer to save.
    for (var i = 0; i < 50 && dashboard.metrics.monthExpenses == 0; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.text('open'), findsOneWidget); // back from the form
    expect(dashboard.metrics.monthExpenses, 19500);
  });
}

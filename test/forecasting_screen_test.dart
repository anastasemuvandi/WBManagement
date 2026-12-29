import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/utils/formatters.dart';
import 'package:timberb_management/ui/screens/reports/forecasting_screen.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_forecasting_screen_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  testWidgets('business value counts the accounts, debts, investments and saving',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 4000);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      for (final (type, balance) in [('cash', 100000.0), ('bank', 50000.0)]) {
        await DatabaseHelper().insertCashAccount(CashAccount(
            name: '$type account',
            type: type,
            balance: balance,
            createdAt: DateTime(2026)));
      }
      final db = await DatabaseHelper().database;
      for (final (category, amount) in [
        ('investment', 7000),
        ('business_saving', 300),
        ('loan', 20),
      ]) {
        await db.insert('receivables', {
          'debtor_name': 'ECAM',
          'original_amount': amount,
          'balance': amount,
          'amount_paid': 0,
          'status': 'open',
          'category': category,
          'date': DateTime(2026).toIso8601String(),
        });
      }
    });

    await tester.pumpWidget(const MaterialApp(home: ForecastingScreen()));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }

    // Nothing else is owned, owed or projected, so the value is the accounts
    // and what is owed to the business or placed by it.
    expect(find.text('ESTIMATED BUSINESS VALUE'), findsOneWidget);
    expect(find.text(formatCurrency(157320)), findsOneWidget);
  });
}

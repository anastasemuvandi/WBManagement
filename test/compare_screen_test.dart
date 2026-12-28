import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/expense.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/utils/report_period.dart';
import 'package:timberb_management/ui/screens/compare/compare_screen.dart';

void main() {
  late Directory dir;
  final db = DatabaseHelper();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_compare_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> spend(DateTime date, double amount) async {
    final raw = await db.database;
    await raw.insert(
        'expenses',
        Expense(date: date, category: 'Rent', type: 'operating', amount: amount)
            .toMap());
  }

  Future<void> open(WidgetTester tester, CompareSubject subject,
      PeriodSelection initial) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: CompareScreen(subject: subject, initial: initial)));
    await settle(tester);
  }

  Color? colorOf(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text).first).style?.color;

  test('what is dated at midnight counts in the later period only', () async {
    await db.clearAllData();
    await spend(DateTime(2025, 3, 1), 700);
    final feb = periodRange(PeriodKind.monthly, DateTime(2025, 2, 1));
    final mar = periodRange(PeriodKind.monthly, DateTime(2025, 3, 1));
    expect(await db.getExpensesTotalForPeriod(feb.start, feb.end), 0);
    expect(await db.getExpensesByCategory(feb.start, feb.end), isEmpty);
    expect(await db.getExpensesTotalForPeriod(mar.start, mar.end), 700);
  });

  testWidgets('compares reports of any two months', (tester) async {
    await tester.runAsync(() async {
      await db.clearAllData();
      await spend(DateTime(2025, 1, 10), 4000);
      await spend(DateTime(2025, 2, 10), 2000);
      await spend(DateTime(2025, 3, 10), 3000);
    });
    await open(tester, CompareSubject.reports,
        PeriodSelection(PeriodKind.monthly, DateTime(2025, 3, 1)));

    // March against February: more spent, which is worse.
    expect(find.text('+1,000'), findsOneWidget);
    expect(find.text('+50.0%'), findsOneWidget);
    final worse = colorOf(tester, '+1,000');
    // The profit fell by as much, worse too.
    expect(colorOf(tester, '-1,000'), worse);

    // The second period a month back: March against January.
    await tester.tap(find.byIcon(Icons.chevron_left).last);
    await settle(tester);
    expect(find.text('January 2025'), findsWidgets);
    expect(find.text('-25.0%'), findsOneWidget);
    expect(colorOf(tester, '-1,000'), isNot(worse));

    // And straight to a month from the chooser.
    await tester.tap(find.text('March 2025').first);
    await settle(tester);
    await tester.tap(find.text('Feb'));
    await settle(tester);
    expect(find.text('February 2025'), findsWidgets);
    expect(find.text('-50.0%'), findsOneWidget);
  });

  testWidgets('compares the standing at the end of two years', (tester) async {
    await tester.runAsync(() async {
      await db.clearAllData();
      final cash = CashAccountProvider();
      await cash.addAccount(CashAccount(
          name: 'Till',
          type: 'cash',
          balance: 1000,
          createdAt: DateTime(2022, 1, 1)));
      await cash.recordTransaction(
          accountId: cash.accounts.single.id!,
          type: 'deposit',
          amount: 250,
          date: DateTime(2024, 6, 1));
    });
    await open(tester, CompareSubject.standing,
        PeriodSelection(PeriodKind.yearly, DateTime(2024)));

    // Liquid cash and net position.
    expect(find.text('1,250'), findsNWidgets(2));
    expect(find.text('1,000'), findsNWidgets(2));
    expect(find.text('+250'), findsNWidgets(2));
    expect(find.text('+25.0%'), findsNWidgets(2));
    expect(find.textContaining('not over yet'), findsNothing);

    // Changing the length starts again from the period going on now.
    await tester.tap(find.text('Daily'));
    await settle(tester);
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Yesterday'), findsWidgets);
    expect(find.textContaining('Today is not over yet'), findsOneWidget);
  });
}

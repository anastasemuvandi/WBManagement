import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/family/family_models.dart';
import 'package:timberb_management/core/family/family_provider.dart';
import 'package:timberb_management/core/models/business_year.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/reserve_ledger.dart';
import 'package:timberb_management/core/models/year_closing.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/core/utils/closing_report.dart';
import 'package:timberb_management/core/utils/formatters.dart';
import 'package:timberb_management/core/utils/pdf_generator.dart';
import 'package:timberb_management/ui/screens/main_screen.dart';
import 'package:timberb_management/ui/screens/reserve/reserve_card.dart';
import 'package:timberb_management/ui/screens/reserve/reserve_screen.dart';
import 'package:timberb_management/ui/screens/reserve/targets_screen.dart';
import 'package:timberb_management/ui/screens/reserve/year_closing_screen.dart';
import 'package:timberb_management/ui/widgets/closed_year.dart';

void main() {
  // 365 days; 10 a day to school fees and 20 to saving.
  BusinessYear year(DateTime start, {int? id}) => BusinessYear(
      id: id,
      start: start,
      businessValue: 36500,
      schoolPercent: 10,
      savingPercent: 20,
      setAt: start);
  final day1 = DateTime(2027, 1, 1);

  ReserveLedger compute(DateTime now, Map<DateTime, DayRecords> records,
          {double cash = 1e9, List<BusinessYear>? years}) =>
      ReserveLedger.compute(
          years: years ?? [year(day1)], records: records, now: now, cash: cash);

  group('the calculation', () {
    test('daily targets are the yearly ones over the days of the year', () {
      final y = BusinessYear(
          start: day1,
          businessValue: 10000000,
          schoolPercent: 12.5,
          savingPercent: 25,
          setAt: day1);
      expect(y.schoolTarget, 1250000);
      expect(y.savingTarget, 2500000);
      expect(y.dailySchool, closeTo(3424.66, 0.01));
      expect(y.dailySaving, closeTo(6849.32, 0.01));
      // 29 February 2028 falls in it.
      expect(year(DateTime(2028)).days, 366);
    });

    test('a day moves at midnight, not before', () {
      final records = {day1: const DayRecords(profit: 100, family: 15)};
      var l = compute(DateTime(2027, 1, 1, 23, 59, 59), records);
      expect(l.reserve, -15);
      expect(l.school, 0);
      expect(l.profitToday, 100);
      l = compute(DateTime(2027, 1, 2), records);
      expect(l.reserve, 100 - 10 - 20 - 15);
      expect(l.school, 10);
      expect(l.saving, 20);
      expect(l.profitToday, 0);
      expect(l.days.first.date, day1);
      expect(l.days.first.toSchool, 10);
    });

    test('contributions are made in full below zero, and profit fills the gap',
        () {
      final records = {
        DateTime(2027, 1, 2): const DayRecords(profit: -40),
        DateTime(2027, 1, 3): const DayRecords(profit: 500),
      };
      var l = compute(DateTime(2027, 1, 3), records);
      expect(l.reserve, -30 - 40 - 30);
      expect(l.school, 20);
      expect(l.saving, 40);
      expect(l.status, ReserveStatus.belowZero);
      expect(l.safeToSpend, 0);
      l = compute(DateTime(2027, 1, 4), records);
      expect(l.reserve, -100 + 500 - 30);
      expect(l.status, ReserveStatus.healthy);
    });

    test('days the app stayed closed are all counted, up to the target', () {
      final l = compute(DateTime(2027, 12, 31), {});
      expect(l.school, closeTo(3640, 0.001));
      final over = compute(DateTime(2028, 1, 10), {});
      expect(over.school, closeTo(3650, 0.001));
      expect(over.saving, closeTo(7300, 0.001));
      expect(over.yearEnded, isTrue);
    });

    test('balances carry over into the next year', () {
      final l = compute(DateTime(2028, 1, 3), {},
          years: [year(day1, id: 1), year(DateTime(2028), id: 2)]);
      expect(l.currentYear!.id, 2);
      expect(l.schoolThisYear, closeTo(2 * 3650 / 366, 0.001));
      expect(l.school, closeTo(3650 + 2 * 3650 / 366, 0.001));
    });

    test('closing moves what is left to the reserve, apart from what is kept',
        () {
      final y = year(day1, id: 1);
      final records = {
        DateTime(2027, 6): const DayRecords(
            profit: 5000, family: 100, schoolFees: 650, savingPlaced: 1300),
        // After the year, before it was closed.
        DateTime(2028, 1, 2): const DayRecords(schoolFees: 200),
      };
      final now = DateTime(2028, 1, 5);
      final open = compute(now, records, years: [y]);
      expect(open.yearToClose, y);
      expect(open.closedYearOf(day1), isNull);
      final c = YearClosing.of(y, open,
          closedAt: now, valueAtEnd: 40000, schoolKept: 1000);
      // 3650 and 7300 were set aside.
      expect(c.schoolLeft, closeTo(3000, 0.001));
      expect(c.savingLeft, closeTo(6000, 0.001));
      expect(c.reserveLeft, closeTo(5000 - 100 - 10950, 0.001));
      expect(c.reserveStart, closeTo(0, 0.001));
      expect(c.reserveAfter, closeTo(-6050 + 2000 + 6000, 0.001));

      ReserveLedger closedWith(Map<DateTime, DayRecords> records) =>
          ReserveLedger.compute(
              years: [y], closings: [c], records: records, now: now);
      final l = closedWith(records);
      expect(l.reserve, closeTo(c.reserveAfter, 0.001));
      expect(l.school, closeTo(1000 - 200, 0.001));
      expect(l.saving, 0);
      expect(l.yearToClose, isNull);
      expect(l.yearEnded, isTrue);
      expect(l.closedYearOf(DateTime(2027, 12, 31, 23)), y);
      expect(l.closedYearOf(DateTime(2028)), isNull);

      // A late change to the closed year ends up in the reserve.
      final late = closedWith({
        ...records,
        DateTime(2027, 7): const DayRecords(profit: 70, schoolFees: 20),
      });
      expect(late.reserve, closeTo(c.reserveAfter + 70 - 20, 0.001));
      expect(late.school, closeTo(800, 0.001));
    });

    test('closing covers an overspent fund from the reserve', () {
      final y = year(day1, id: 1);
      final now = DateTime(2028);
      final records = {day1: const DayRecords(profit: 20000, schoolFees: 4000)};
      final open = compute(now, records, years: [y]);
      final c = YearClosing.of(y, open, closedAt: now, valueAtEnd: 1);
      final l = ReserveLedger.compute(
          years: [y], closings: [c], records: records, now: now);
      expect(l.school, 0);
      expect(l.reserve, closeTo(20000 - 10950 - 350 + 7300, 0.001));
    });

    test('says when the year is about to end', () {
      expect(compute(DateTime(2027, 12, 1), {}).endsInDays, isNull);
      expect(compute(DateTime(2027, 12, 2), {}).endsInDays, 30);
      expect(compute(DateTime(2027, 12, 31), {}).endsInDays, 1);
      expect(compute(DateTime(2028), {}).endsInDays, isNull);
    });

    test('nothing happens before day 1', () {
      final l = compute(DateTime(2026, 12, 29), {});
      expect(l.isSet, isTrue);
      expect(l.hasStarted, isFalse);
      expect(l.reserve, 0);
    });

    test('safe to spend stops at the real money beside the funds', () {
      final l = compute(DateTime(2027, 1, 2),
          {day1: const DayRecords(profit: 1000)}, cash: 130);
      expect(l.reserve, 970);
      expect(l.safeToSpend, 100);
    });

    test('low when it covers under a week of family spending', () {
      final l = compute(DateTime(2027, 1, 2),
          {day1: const DayRecords(profit: 200, family: 100)});
      // 50 a day over two days.
      expect(l.reserve, 70);
      expect(l.daysCovered, 1);
      expect(l.status, ReserveStatus.low);
    });
  });

  group('from the records', () {
    late Directory dir;
    final db = DatabaseHelper();

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = await Directory.systemTemp.createTemp('wb_reserve_test');
      await databaseFactory.setDatabasesPath(dir.path);
    });

    tearDownAll(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    Future<int> fresh() async {
      await db.clearAllData();
      return db.insertCashAccount(CashAccount(
          name: 'CASH',
          type: 'cash',
          balance: 100000,
          createdAt: DateTime(2026)));
    }

    test('the profit is the one the reports show', () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      final raw = await db.database;
      final product = await raw.insert('products', {
        'name': 'PLANK',
        'default_purchase_price': 50,
        'default_selling_price': 80,
        'quantity_in_pieces': 10,
      });
      Future<void> record(DateTime at) async {
        final date = at.toIso8601String();
        final sale = await raw.insert('sales',
            {'date': date, 'payment_type': 'cash', 'total_amount': 800});
        for (final cost in [45, null]) {
          await raw.insert('sale_items', {
            'sale_id': sale,
            'product_id': product,
            'product_name': 'PLANK',
            'quantity': 5,
            'unit_price': 80,
            'line_total': 400,
            'unit_cost': cost,
          });
        }
        await raw.insert('expenses', {
          'date': date,
          'category': 'Rent',
          'type': 'operating',
          'amount': 60,
        });
        await raw.insert('stock_adjustments', {
          'product_id': product,
          'date': date,
          'quantity': -2,
          'unit_cost': 50,
          'reason': 'damaged',
        });
      }

      // The last moment before day 1 stays out.
      await record(DateTime(2026, 12, 31, 23, 59, 59, 999));
      await record(day1);
      await record(DateTime(2027, 1, 1, 23, 59, 59, 999));

      final from = day1, to = DateTime(2027, 1, 2);
      final expected = (await db.getSalesTotalsForPeriod(from, to))['total']! -
          await db.getExpensesTotalForPeriod(from, to) -
          await db.getCostOfGoodsSoldForPeriod(from, to) -
          await db.getStockLossesForPeriod(from, to);
      expect(expected, 2 * (800 - 60 - 475 - 100));
      final l = await db.getReserveLedger(to);
      expect(l.days.first.records.profit, expected);
      expect(l.reserve, closeTo(expected - 30, 0.001));
    });

    test('school fees leave their fund, other family expenses the reserve',
        () async {
      final cash = await fresh();
      await db.saveBusinessYear(year(day1));
      final family = FamilyProvider();
      await family.loadAll();
      int category(String name) =>
          family.categories.firstWhere((c) => c.name == name).id!;
      for (final (name, amount, date) in [
        (kSchoolCategory, 4.0, day1),
        ('Foods', 7.0, day1),
        ('Foods', 1000.0, DateTime(2026, 12, 31)),
      ]) {
        expect(
            await family.saveExpense(FamilyExpense(
                amount: amount,
                date: date,
                categoryId: category(name),
                payments: {cash: amount})),
            isTrue);
      }
      final food = family.expenses.firstWhere((e) => e.amount == 7);
      await family.addRefund(Refund(
          expenseId: food.id!, amount: 2, date: day1, accountId: cash));
      final l = await db.getReserveLedger(DateTime(2027, 1, 2));
      expect(l.school, closeTo(10 - 4, 0.001));
      expect(l.reserve, closeTo(-30 - 5, 0.001));
    });

    test('a business saving receivable leaves the fund, for good when repaid',
        () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      final receivables = ReceivableProvider();
      for (final (category, amount) in [
        (kBusinessSavingCategory, 15.0),
        ('loan', 500.0),
      ]) {
        expect(
            await receivables.createManual(
                debtorName: 'SACCO',
                amount: amount,
                category: category,
                date: day1,
                cashAmount: amount),
            isTrue);
      }
      expect(await db.getTotalCashBalance(), 100000 - 515);
      final now = DateTime(2027, 1, 2);
      expect((await db.getReserveLedger(now)).saving, closeTo(5, 0.001));
      final saving = receivables.receivables
          .firstWhere((r) => r.category == kBusinessSavingCategory);
      expect(saving.categoryLabel, 'Business Saving');
      await receivables.recordPayment(
          receivableId: saving.id!, amount: 6, date: now);
      // Repaid to the real accounts only.
      expect(await db.getTotalCashBalance(), 100000 - 515 + 6);
      final l = await db.getReserveLedger(now);
      expect(l.saving, closeTo(5, 0.001));
      expect(l.reserve, closeTo(-30, 0.001));

      // What the saving earned is topped up to a real account, and moves no
      // virtual one.
      final accounts = CashAccountProvider();
      await accounts.load();
      final account = accounts.accounts.single.id!;
      expect(
          await accounts.recordTransaction(
              accountId: account,
              type: 'deposit',
              amount: 3,
              date: now,
              reason: 'saving_profit'),
          isTrue);
      expect(await db.getTotalCashBalance(), 100000 - 515 + 6 + 3);
      expect((await db.getCashTransactions(account)).map((t) => t.reasonLabel),
          contains('Profit from business saving'));
      final after = await db.getReserveLedger(now);
      expect(after.saving, l.saving);
      expect(after.reserve, l.reserve);
    });

    test('years cannot overlap, and are changed in place', () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      await expectLater(db.saveBusinessYear(year(DateTime(2027, 12, 31))),
          throwsArgumentError);
      await db.saveBusinessYear(year(DateTime(2028)));
      final first = (await db.getBusinessYears()).first;
      await db.saveBusinessYear(year(DateTime(2026, 12, 1), id: first.id),
          now: DateTime(2026, 11));
      expect((await db.getBusinessYears()).map((y) => y.start),
          [DateTime(2026, 12, 1), DateTime(2028)]);
    });

    test('older records upgrade, and are kept', () async {
      await fresh();
      final raw = await db.database;
      await raw.execute('DROP TABLE business_years');
      await raw.execute('PRAGMA user_version = 21');
      await db.close();
      expect(await db.getBusinessYears(), isEmpty);
      expect(await db.getTotalCashBalance(), 100000);
      await db.saveBusinessYear(year(day1));
      expect(await db.getBusinessYears(), hasLength(1));
    });

    test('a year is closed once over, reported, and can be opened again',
        () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      var now = DateTime(2027, 12, 31, 23, 59);
      final reserve = ReserveProvider(now: () => now);
      await reserve.load();
      final y = reserve.ledger.years.single;
      expect(await reserve.closeYear(y), isFalse);
      now = DateTime(2028, 1, 3);
      expect(await reserve.closeYear(y, schoolKept: 50), isTrue);
      expect(await reserve.closeYear(y), isFalse);
      final c = reserve.ledger.closings.single;
      expect(c.valueAtEnd, 100000);
      expect(c.schoolLeft, closeTo(3650, 0.001));
      expect(reserve.ledger.reserve, closeTo(-50, 0.001));
      expect(reserve.ledger.school, 50);

      // The report stays, whatever is recorded into the year later.
      final raw = await db.database;
      await raw.insert('expenses', {
        'date': DateTime(2027, 5).toIso8601String(),
        'category': 'Rent',
        'type': 'operating',
        'amount': 60,
      });
      await reserve.load();
      expect(reserve.ledger.closings.single.toMap(), c.toMap());
      expect(reserve.ledger.reserve, closeTo(-110, 0.001));

      final report = closingReport(y, c, const []);
      expect(report.first.rows[1].$2, formatCurrency(100000));
      final pdf = await PdfGenerator.generateYearClosing(y, c, const []);
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');

      // A closed year's targets are fixed until it is opened again.
      expect(await reserve.saveYear(y), isFalse);
      expect(await reserve.undoClosing(c), isTrue);
      expect(reserve.ledger.closings, isEmpty);
      expect(reserve.ledger.saving, closeTo(7300, 0.001));
      expect(await reserve.saveYear(y), isTrue);
    });

    test('once the year has started, changing it takes a reason', () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      var now = DateTime(2026, 12, 31, 23, 59);
      final reserve = ReserveProvider(now: () => now);
      await reserve.load();
      BusinessYear withSchool(double percent) {
        final y = reserve.ledger.years.single;
        return BusinessYear(
            id: y.id,
            start: y.start,
            businessValue: y.businessValue,
            schoolPercent: percent,
            savingPercent: y.savingPercent,
            setAt: y.setAt);
      }

      // Not started: free to change, and nothing to explain.
      expect(await reserve.saveYear(withSchool(11)), isTrue);
      expect(reserve.ledger.changes, isEmpty);

      now = day1;
      expect(await reserve.saveYear(withSchool(12)), isFalse);
      expect(await reserve.saveYear(withSchool(12), reason: '  '), isFalse);
      expect(reserve.ledger.years.single.schoolPercent, 11);
      // Saved as it was: not a change.
      expect(await reserve.saveYear(withSchool(11)), isTrue);
      expect(reserve.ledger.changes, isEmpty);

      expect(await reserve.saveYear(withSchool(12), reason: ' New school '),
          isTrue);
      final y = reserve.ledger.years.single;
      expect(y.schoolPercent, 12);
      final change = reserve.ledger.changesOf(y).single;
      expect(change.reason, 'New school');
      expect(change.changedAt, day1);
      expect(change.lines, ['School fees: from 11% to 12%']);

      final c = YearClosing.of(y, reserve.ledger, closedAt: now, valueAtEnd: 1);
      expect(closingReport(y, c, [change]).last.rows.first.$1,
          'Reason: New school');
      expect(await PdfGenerator.generateYearClosing(y, c, [change]),
          isNotEmpty);
    });

    test('records of version 1.2.8 upgrade, and are kept', () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      final raw = await db.database;
      await raw.execute('DROP TABLE target_changes');
      await raw.execute('PRAGMA user_version = 23');
      await db.close();
      expect(await db.getTargetChanges(), isEmpty);
      expect(await db.getBusinessYears(), hasLength(1));
    });

    test('records from before closings upgrade', () async {
      await fresh();
      await db.saveBusinessYear(year(day1));
      final raw = await db.database;
      await raw.execute('DROP TABLE year_closings');
      await raw.execute('PRAGMA user_version = 22');
      await db.close();
      expect(await db.getYearClosings(), isEmpty);
      expect(await db.getBusinessYears(), hasLength(1));
    });

    test('a change made while loading is not missed', () async {
      await fresh();
      final reserve = ReserveProvider(now: () => DateTime(2027, 1, 2));
      final loading = reserve.load();
      await db.saveBusinessYear(year(day1));
      await reserve.load();
      await loading;
      expect(reserve.ledger.isSet, isTrue);
    });

    Future<void> settle(WidgetTester tester) async {
      // Each database call needs a round of its own.
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('targets are set from the business value', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.runAsync(fresh);
      final reserve = ReserveProvider();
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: reserve,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const TargetsScreen())),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.text(formatCurrency(100000)), findsOneWidget);
      expect(find.text(formatCurrency(12500)), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '101');
      await tester.tap(find.text('Save Targets'));
      await settle(tester);
      expect(find.text('Enter 0 to 100'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '10');
      await tester.tap(find.text('Save Targets'));
      await settle(tester);
      expect(find.byType(TargetsScreen), findsNothing);
      final saved = reserve.ledger.years.single;
      expect(saved.businessValue, 100000);
      expect(saved.schoolPercent, 10);
      expect(saved.savingPercent, 25);

      // It started today, so it is locked from here on.
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.text('Save Targets'), findsNothing);
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .enabled,
          isFalse);
      await tester.tap(find.text('Change with a Reason'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '15');
      await tester.tap(find.text('Save Targets'));
      await settle(tester);
      expect(find.text('Say why the targets change during the year'),
          findsOneWidget);
      expect(reserve.ledger.years.single.schoolPercent, 10);
      await tester.enterText(find.byType(TextFormField).last, 'Fees went up');
      await tester.tap(find.text('Save Targets'));
      await settle(tester);
      expect(find.byType(TargetsScreen), findsNothing);
      expect(reserve.ledger.years.single.schoolPercent, 15);
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.text('Fees went up'), findsOneWidget);
      expect(find.textContaining('School fees: from 10% to 15%'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('closing goes through the checklist to the new targets',
        (tester) async {
      tester.view.physicalSize = const Size(800, 4400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      final start = DateTime(now.year - 1, now.month, now.day - 2);
      late ReserveProvider reserve;
      await tester.runAsync(() async {
        await fresh();
        await db.saveBusinessYear(year(start));
        reserve = ReserveProvider();
        await reserve.load();
      });
      bool? went;
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: reserve),
          ChangeNotifierProvider(create: (_) => DashboardProvider()),
          ChangeNotifierProvider(create: (_) => ReceivableProvider()),
          ChangeNotifierProvider(create: (_) => PayableProvider()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Column(children: [
              TextButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => YearClosingScreen(
                            year: reserve.ledger.years.first))),
                child: const Text('open'),
              ),
              TextButton(
                onPressed: () async =>
                    went = await confirmClosedYear(context, [now, start]),
                child: const Text('change'),
              ),
            ]),
          ),
        ),
      ));
      // Not closed yet, so nothing is asked.
      await tester.tap(find.text('change'));
      await tester.pumpAndSettle();
      expect(went, isTrue);

      await tester.tap(find.text('open'));
      await settle(tester);
      final button = find.widgetWithText(ElevatedButton, 'Close Year');
      expect(tester.widget<ElevatedButton>(button).enabled, isFalse);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byType(CheckboxListTile).at(i));
      }
      await tester.pump();
      final kept = find.byType(TextFormField);
      await tester.enterText(kept, '9000');
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('is left'), findsOneWidget);
      await tester.enterText(kept, '650');
      await tester.pump();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Close Year'));
      await settle(tester);
      expect(find.byType(TargetsScreen), findsOneWidget);
      expect(find.text('Set Business Year Targets'), findsOneWidget);
      expect(reserve.ledger.closings.single.schoolKept, 650);
      await tester.tap(find.text('Save Targets'));
      await settle(tester);
      expect(reserve.ledger.years, hasLength(2));
      expect(reserve.ledger.years.last.start, reserve.ledger.years.first.end);

      // Changing a record of the closed year now asks first.
      await tester.tap(find.text('change'));
      await tester.pumpAndSettle();
      expect(find.text('This year is closed'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(went, isFalse);

      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.text('Closing Report'), findsOneWidget);
      expect(find.text('Undo Closing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the dashboard follows what is recorded', (tester) async {
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      late int cash;
      final family = FamilyProvider();
      await tester.runAsync(() async {
        cash = await fresh();
        await db.saveBusinessYear(
            year(DateTime(now.year, now.month, now.day - 1)));
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ProductProvider()),
          ChangeNotifierProvider(create: (_) => SaleProvider()),
          ChangeNotifierProvider(create: (_) => ExpenseProvider()),
          ChangeNotifierProvider(create: (_) => ReceivableProvider()),
          ChangeNotifierProvider(create: (_) => PayableProvider()),
          ChangeNotifierProvider(create: (_) => AssetProvider()),
          ChangeNotifierProvider(create: (_) => DashboardProvider()),
          ChangeNotifierProvider(create: (_) => CashAccountProvider()),
          ChangeNotifierProvider.value(value: family),
          ChangeNotifierProvider(create: (_) => ReserveProvider()),
        ],
        child: const MaterialApp(home: MainScreen()),
      ));
      await settle(tester);
      expect(find.text('-30 RWF'), findsOneWidget);
      // Yesterday's share of each fund is on the card too.
      Finder onCard(String text) => find.descendant(
          of: find.byType(ReserveCard), matching: find.text(text));
      expect(onCard('School fees'), findsOneWidget);
      expect(onCard(formatCurrency(10)), findsOneWidget);
      expect(onCard('Business saving'), findsOneWidget);
      expect(onCard(formatCurrency(20)), findsOneWidget);
      await tester.runAsync(() => family.saveExpense(FamilyExpense(
          amount: 12,
          date: now,
          categoryId:
              family.categories.firstWhere((c) => c.name == 'Foods').id!,
          payments: {cash: 12})));
      await settle(tester);
      expect(find.text('-42 RWF'), findsOneWidget);

      await tester.tap(find.text('-42 RWF'));
      await settle(tester);
      expect(find.byType(ReserveScreen), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('To school fees'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

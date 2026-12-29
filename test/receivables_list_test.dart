import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/ui/screens/finance/payable_detail_screen.dart';
import 'package:timberb_management/ui/screens/finance/payables_screen.dart';
import 'package:timberb_management/ui/screens/finance/receivables_screen.dart';

/// The Receivables tab by kind and person, and correcting a name.
void main() {
  late Directory dir;
  late ReceivableProvider receivables;
  final db = DatabaseHelper();
  final now = DateTime.now();
  DateTime day(int n) => DateTime(now.year, now.month, now.day + n);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_receivables_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<void> fresh() async {
    await db.clearAllData();
    receivables = ReceivableProvider();
  }

  Future<int> owe(String name, double amount, String category,
      {DateTime? due, int since = -5}) async {
    await receivables.createManual(
        debtorName: name,
        amount: amount,
        category: category,
        date: day(since),
        dueDate: due);
    return receivables.receivables.first.id!;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  test('business saving has its own total, and still counts in the value',
      () async {
    await fresh();
    await owe('ALICE', 100, 'loan');
    await owe('ECAM', 1000, 'investment');
    await owe('SACCO', 300, kBusinessSavingCategory);
    expect(receivables.totalDebts, 0);
    expect(receivables.totalGiven, 100);
    expect(receivables.totalInvestments, 1000);
    expect(receivables.totalSavings, 300);
    expect(await db.getTotalReceivablesBalance(), 100);
    expect(await db.getTotalCapitalPlaced(), 1300);
    final standing = await db.getStandingBefore(day(1));
    expect(standing.receivables, 100);
    expect(standing.savingPlaced, 300);
    expect(standing.net, 1400);
  });

  test('a corrected name joins the records of the two spellings', () async {
    await fresh();
    final wrong = await owe('THIERY', 100, 'loan');
    await owe('THIERRY', 200, 'loan');
    await owe('OTHER', 5, 'loan');
    final raw = await db.database;
    final at = now.toIso8601String();
    Future<int> customer(String name, String? phone) => raw.insert(
        'customers', {'name': name, 'phone': phone, 'created_at': at});
    final keep = await customer('THIERRY', null);
    final old = await customer('THIERY', '0788');
    final sale = await raw.insert('sales', {
      'date': at,
      'customer_id': old,
      'customer_name': 'THIERY',
      'payment_type': 'cash',
      'total_amount': 10,
    });
    await receivables.load();

    expect(
        await receivables.renameDebtor(
            receivables.receivableById(wrong)!, ' thierry '),
        isTrue);
    expect(receivables.receivables.map((r) => r.debtorName).toList()..sort(),
        ['OTHER', 'THIERRY', 'THIERRY']);
    final customers = await raw.query('customers');
    expect(customers.single['id'], keep);
    expect(customers.single['phone'], '0788');
    final saved = await db.getSale(sale);
    expect(saved!.customerName, 'THIERRY');
    expect(saved.customerId, keep);
    expect(
        await receivables.renameDebtor(
            receivables.receivableById(wrong)!, '  '),
        isFalse);
  });

  test('customers with different phones stay two', () async {
    await fresh();
    final id = await owe('JEAN', 100, 'loan');
    final raw = await db.database;
    for (final (name, phone) in [('JEAN', '1'), ('JOHN', '2')]) {
      await raw.insert('customers', {
        'name': name,
        'phone': phone,
        'created_at': now.toIso8601String(),
      });
    }
    await receivables.renameDebtor(receivables.receivableById(id)!, 'JOHN');
    expect((await raw.query('customers', orderBy: 'id')).map((c) => c['name']),
        ['JOHN', 'JOHN']);
  });

  test('naming a debtor without a name leaves the others', () async {
    await fresh();
    final id = await owe('Unknown', 100, 'loan');
    await owe('Unknown', 200, 'loan');
    await receivables.load();
    await receivables.renameDebtor(receivables.receivableById(id)!, 'JEAN');
    expect(receivables.receivables.map((r) => r.debtorName).toSet(),
        {'JEAN', 'UNKNOWN'});
  });

  testWidgets('open and paid apart, by kind, person and urgency',
      (tester) async {
    tester.view.physicalSize = const Size(780, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await fresh();
      await owe('NEVER', 60000, 'loan');
      await owe('THIERRY', 120000, 'loan', due: day(11));
      await owe('LATE', 7000, 'loan', due: day(-1));
      await owe('ECAM', 1449000, 'investment', since: -6);
      await owe('ECAM', 50000, 'investment', since: -15);
      final paid = await owe('THIERY', 100000, 'loan');
      await receivables.recordPayment(
          receivableId: paid, amount: 100000, intoAccounts: false);
      await receivables.load();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: receivables),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ChangeNotifierProvider(create: (_) => PayableProvider()),
        ChangeNotifierProvider(create: (_) => SaleProvider()),
        ChangeNotifierProvider(create: (_) => ReserveProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
      ],
      child: const MaterialApp(home: Scaffold(body: ReceivablesScreen())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('ADVANCES & MONEY LENT  ·  187,000 RWF'), findsOneWidget);
    expect(find.text('INVESTMENTS  ·  1,499,000 RWF'), findsOneWidget);
    expect(find.textContaining('DEBTS FROM SALES'), findsNothing);
    expect(find.textContaining('BUSINESS SAVING'), findsNothing);
    expect(find.text('THIERY'), findsNothing);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('LATE'), lessThan(y('THIERRY')));
    expect(y('THIERRY'), lessThan(y('NEVER')));
    expect(y('NEVER'), lessThan(y('ECAM')));

    // ECAM once, with both entries inside.
    expect(find.text('2 entries'), findsOneWidget);
    expect(find.text('50,000 RWF'), findsNothing);
    await tester.tap(find.text('ECAM'));
    await tester.pumpAndSettle();
    expect(find.text('50,000 RWF'), findsOneWidget);
    expect(find.text('1,449,000 RWF'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'thie');
    await tester.pumpAndSettle();
    expect(find.text('THIERRY'), findsOneWidget);
    expect(find.text('LATE'), findsNothing);
    await tester.tap(find.text('Paid (1)'));
    await tester.pumpAndSettle();
    expect(find.text('THIERY'), findsOneWidget);
    expect(find.text('THIERRY'), findsNothing);

    // Corrected from its own screen.
    await tester.tap(find.text('THIERY'));
    await settle(tester);
    await tester.tap(find.byTooltip('Correct Name'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField), 'thierry');
    await tester.pump();
    expect(find.textContaining('become one person'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await settle(tester);
    expect(find.text('Name corrected'), findsOneWidget);
    expect(receivables.receivables.where((r) => r.debtorName == 'THIERRY'),
        hasLength(2));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('payables by reason and person, renamed and deleted inside',
      (tester) async {
    tester.view.physicalSize = const Size(780, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final payables = PayableProvider();
    await tester.runAsync(() async {
      await fresh();
      Future<void> add(String name, String reason, double amount,
              {DateTime? due}) =>
          payables.addPayable(Payable(
              creditorName: name,
              reason: reason,
              originalAmount: amount,
              amountPaid: 0,
              balance: amount,
              status: 'open',
              dateIncurred: day(-9),
              dueDate: due));
      await add('SAWMILL', 'goods_credit', 300, due: day(5));
      await add('SAWMILL', 'goods_credit', 200);
      await add('LATE', 'goods_credit', 70, due: day(-2));
      await add('BANQUE', 'loan', 5000, due: day(8));
      await add('DONE', 'service', 40);
      final done = payables.payables.firstWhere((p) => p.reason == 'service');
      await payables.recordPayment(payableId: done.id!, amount: 40);
      await owe('BANQUE', 10, 'loan');
      await payables.load();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: payables),
        ChangeNotifierProvider.value(value: receivables),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ChangeNotifierProvider(create: (_) => SaleProvider()),
      ],
      child: const MaterialApp(home: Scaffold(body: PayablesScreen())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('5,570 RWF'), findsOneWidget); // you owe
    expect(find.text('70 RWF'), findsNWidgets(2)); // overdue, and LATE's
    expect(find.text('300 RWF'), findsOneWidget); // due in 7 days
    expect(find.text('GOODS BOUGHT ON CREDIT  ·  570 RWF'), findsOneWidget);
    expect(find.text('LOAN RECEIVED  ·  5,000 RWF'), findsOneWidget);
    expect(find.text('2 entries'), findsOneWidget);
    expect(find.text('DONE'), findsNothing);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('LATE'), lessThan(y('SAWMILL')));

    await tester.tap(find.text('BANQUE'));
    await settle(tester);
    await tester.tap(find.byTooltip('Correct Name'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField), 'bk');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'BK'), findsOneWidget);
    expect(receivables.receivables.single.debtorName, 'BK');

    await tester.tap(find.byTooltip('Delete Payable'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle(tester);
    expect(find.byType(PayableDetailScreen), findsNothing);
    expect(find.text('LOAN RECEIVED  ·  5,000 RWF'), findsNothing);
    expect(payables.payables, hasLength(4));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/receivable.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/core/utils/formatters.dart';
import 'package:timberb_management/ui/screens/dashboard/dashboard_screen.dart';
import 'package:timberb_management/ui/screens/finance/receivable_detail_screen.dart';
import 'package:timberb_management/ui/screens/finance/receivables_screen.dart';
import 'package:timberb_management/ui/screens/sales/create_sale_screen.dart';

/// Debts can have a day they should be paid by.
void main() {
  late Directory dir;
  final db = DatabaseHelper();
  late ReceivableProvider receivables;
  late PayableProvider payables;
  late ProductProvider products;
  late SaleProvider sales;
  late CashAccountProvider accounts;
  late DashboardProvider dashboard;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_due_dates_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  final now = DateTime.now();
  DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);

  Future<void> fresh() async {
    await db.clearAllData();
    await db.insertCashAccount(CashAccount(
        name: 'Cash', type: 'cash', balance: 1000, createdAt: DateTime(2026)));
    receivables = ReceivableProvider();
    payables = PayableProvider();
    products = ProductProvider();
    sales = SaleProvider();
    accounts = CashAccountProvider();
    dashboard = DashboardProvider();
    await products.addProduct(const Product(
      name: 'Cypre',
      defaultPurchasePrice: 2000,
      defaultSellingPrice: 2500,
      quantityInPieces: 50,
    ));
    await accounts.load();
  }

  Future<void> owe(String name, DateTime? due, {double amount = 500}) =>
      db.insertReceivable(Receivable(
        debtorName: name,
        originalAmount: amount,
        amountPaid: 0,
        balance: amount,
        status: 'open',
        date: day(-30),
        dueDate: due,
      ));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: products),
        ChangeNotifierProvider.value(value: sales),
        ChangeNotifierProvider.value(value: accounts),
        ChangeNotifierProvider.value(value: receivables),
        ChangeNotifierProvider.value(value: payables),
        ChangeNotifierProvider.value(value: dashboard),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => ReserveProvider()),
      ],
      child: MaterialApp(home: screen),
    ));
    await settle(tester);
  }

  test('counts whole days, and says how a debt stands', () {
    expect(dueLabel(day(0)), 'Due today');
    expect(dueLabel(day(1)), 'Due in 1 day');
    expect(dueLabel(day(5)), 'Due in 5 days');
    expect(dueLabel(day(-1)), 'Overdue by 1 day');
    expect(dueLabel(day(-40)), 'Overdue by 40 days');

    Receivable r(DateTime? due, {String status = 'open'}) => Receivable(
        debtorName: 'A',
        originalAmount: 1,
        amountPaid: 0,
        balance: 1,
        status: status,
        date: day(-50),
        dueDate: due);
    expect(r(day(-1)).isOverdue, isTrue);
    expect(r(day(0)).isOverdue, isFalse);
    expect(r(null).isOverdue, isFalse);
    expect(r(day(-1), status: 'paid').isOverdue, isFalse);
  });

  test('is set, kept by a payment, changed and removed', () async {
    await fresh();
    await owe('ALICE', null);
    await receivables.load();
    final id = receivables.receivables.single.id!;
    expect(await receivables.setDueDate(id, day(4)), isTrue);
    expect(receivables.receivables.single.dueDate, day(4));
    expect(
        await receivables.recordPayment(receivableId: id, amount: 200), isTrue);
    await receivables.load();
    expect(receivables.receivables.single.balance, 300);
    expect(receivables.receivables.single.dueDate, day(4));
    await receivables.setDueDate(id, null);
    await receivables.load();
    expect(receivables.receivables.single.dueDate, isNull);

    await payables.addPayable(Payable(
        creditorName: 'BOB',
        description: 'Planks',
        originalAmount: 100,
        amountPaid: 0,
        balance: 100,
        status: 'open',
        dateIncurred: day(-9),
        dueDate: day(-2)));
    await payables.load();
    expect(payables.payables.single.isOverdue, isTrue);
    await payables.setDueDate(payables.payables.single.id!, null);
    await payables.load();
    expect(payables.payables.single.dueDate, isNull);
  });

  test('older records upgrade without a due date', () async {
    await fresh();
    await owe('ALICE', day(3));
    final raw = await db.database;
    for (final table in ['receivables', 'payables']) {
      await raw.execute('ALTER TABLE $table DROP COLUMN due_date');
    }
    await raw.execute('PRAGMA user_version = 20');
    await db.close();
    await receivables.load();
    expect(receivables.error, isNull);
    expect(receivables.receivables.single.debtorName, 'ALICE');
    expect(receivables.receivables.single.dueDate, isNull);
    await receivables.setDueDate(receivables.receivables.single.id!, day(1));
    expect(receivables.receivables.single.dueDate, day(1));
  });

  testWidgets('a sale on credit takes one, and keeps it when edited',
      (tester) async {
    await tester.runAsync(fresh);
    await show(tester, const CreateSaleScreen());
    await tester.tap(find.textContaining('Add Product').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CYPRE'));
    await tester.pumpAndSettle();
    final debt = find.widgetWithText(TextFormField, 'Debt (left owed)');
    await tester.scrollUntilVisible(debt, 200,
        scrollable: find.byType(Scrollable).first);
    final field = find.text('Due date (optional)');
    expect(field, findsNothing);
    await tester.enterText(debt, '2500');
    await tester.pumpAndSettle();
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('No due date'), findsOneWidget);
    expect(tester.takeException(), isNull);

    Future<DateTime?> savedDue() async => (await tester
            .runAsync(() => db.getReceivableBySaleId(sales.sales.single.id!)))
        ?.dueDate;

    final customer = find.byWidgetPredicate((w) =>
        w is TextField &&
        (w.decoration?.labelText ?? '').startsWith('Customer'));
    await tester.scrollUntilVisible(customer, -200,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(customer, 'Alice');
    await tester.pump();
    await tester.tap(find.text('Save Sale'));
    await settle(tester);
    expect(await savedDue(), day(0));
    expect(find.textContaining('Due today'), findsOneWidget);

    // Edited, changing nothing: the due date is still there.
    await tester.pumpWidget(const SizedBox());
    await show(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () => openSaleEditor(context, sales.sales.single),
                child: const Text('edit'))));
    await tester.tap(find.text('edit'));
    await settle(tester);
    await tester.tap(find.text('Save Changes'));
    await settle(tester);
    expect(await savedDue(), day(0));
  });

  testWidgets('the detail screen sets and removes it', (tester) async {
    await tester.runAsync(() async {
      await fresh();
      await owe('ALICE', day(-2));
      await receivables.load();
    });
    final id = receivables.receivables.single.id!;
    await show(tester, ReceivableDetailScreen(receivableId: id));
    expect(find.text(formatDate(day(-2))), findsOneWidget);
    await tester.tap(find.byTooltip('No due date'));
    await settle(tester);
    expect(receivables.receivables.single.dueDate, isNull);
    await tester.tap(find.text('Due date (optional)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(receivables.receivables.single.dueDate, day(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('overdue debts come first, and show on the dashboard',
      (tester) async {
    await tester.runAsync(() async {
      await fresh();
      await owe('LATE', day(-3), amount: 700);
      await owe('SOON', day(2), amount: 200);
      await owe('FAR', day(20), amount: 5000);
      await owe('NEVER', null, amount: 9000);
      await payables.addPayable(Payable(
          creditorName: 'BOB',
          description: 'Planks',
          originalAmount: 100,
          amountPaid: 0,
          balance: 100,
          status: 'open',
          dateIncurred: day(-9),
          dueDate: day(0)));
      await receivables.load();
      await payables.load();
      await dashboard.load();
    });
    await show(tester, const DashboardScreen());
    final card = find.text('Owed to you: 900 RWF');
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('1 overdue  ·  1 due within 3 days'), findsOneWidget);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    expect(find.text('You owe: 100 RWF'), findsOneWidget);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(ReceivablesScreen), findsOneWidget);
    expect(find.textContaining('Overdue by 3 days'), findsOneWidget);
    double y(String name) => tester.getTopLeft(find.text(name)).dy;
    for (final other in ['SOON', 'FAR', 'NEVER']) {
      expect(y('LATE'), lessThan(y(other)));
    }
    expect(tester.takeException(), isNull);
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/receivable.dart';
import 'package:timberb_management/core/models/sale.dart';
import 'package:timberb_management/core/models/sale_entry.dart';
import 'package:timberb_management/core/models/sale_item.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/core/utils/pdf_generator.dart';
import 'package:timberb_management/ui/screens/sales/sales_screen.dart';

void main() {
  SaleEntry entry(DateTime date, double total,
          {String? name,
          String? phone,
          String product = 'PINE PLANK',
          String? notes,
          double debt = 0,
          double? cost,
          double? left,
          DateTime? due}) =>
      SaleEntry(
        Sale(
            date: date,
            customerName: name,
            customerPhone: phone,
            paymentType: debt > 0 ? 'debt' : 'cash',
            totalAmount: total,
            debtAmount: debt,
            cashAmount: total - debt,
            notes: notes),
        items: [
          SaleItem(
              saleId: 1,
              productId: 1,
              productName: product,
              quantity: 3,
              unitPrice: total / 3,
              lineTotal: total,
              unitCost: cost),
        ],
        debt: left == null
            ? null
            : Receivable(
                debtorName: name ?? 'UNKNOWN',
                originalAmount: debt,
                amountPaid: debt - left,
                balance: left,
                status: left == 0 ? 'paid' : 'partial',
                date: date,
                dueDate: due),
      );
  final day = DateTime(2026, 12, 24);

  test('what is owed follows the repayments', () {
    final cleared = entry(day, 42000, debt: 10000, left: 0);
    expect(cleared.isSettled, isTrue);
    expect(cleared.isDebtPaid, isTrue);
    // Paid at once, so there was no debt to pay.
    expect(entry(day, 42000).isDebtPaid, isFalse);
    expect(cleared.received, 42000);
    final part = entry(day, 42000,
        debt: 10000, left: 4000, due: DateTime(2020));
    expect(part.owed, 4000);
    expect(part.received, 38000);
    expect(part.isOverdue, isTrue);
    expect(part.isDebtPaid, isFalse);
    // Without its receivable at hand, all of the debt counts.
    expect(entry(day, 42000, debt: 10000).owed, 10000);
  });

  test('the invoice shows what is owed now', () {
    final due = DateTime(2027, 1, 31);
    List<(String, String)> rows(double debt, double left) =>
        PdfGenerator.invoicePayment(
            entry(day, 42000, debt: debt, left: left, due: due));

    expect(rows(10000, 0), [('Payment:', 'Debt fully paid')]);
    expect(rows(10000, 4000), [
      ('Payment:', 'Cash + Debt'),
      ('Paid:', '38,000 RWF'),
      ('Balance due:', '4,000 RWF'),
      ('Pay by:', '31 Jan 2027'),
    ]);
    expect(rows(42000, 42000),
        [('Payment:', 'Debt'), ('Pay by:', '31 Jan 2027')]);
    expect(PdfGenerator.invoicePayment(entry(day, 42000)),
        [('Payment:', 'Cash')]);
  });

  test('search looks at the customer, phone, product, notes and total', () {
    final e = entry(day, 42000,
        name: 'EUGENIE', phone: '0788123456', notes: 'Deliver to Huye');
    for (final q in [
      'eugen',
      '8812',
      'pine',
      'huye',
      '42000',
      '42,000',
      'eugenie plank'
    ]) {
      expect(e.matches(q), isTrue, reason: q);
    }
    for (final q in ['oak', '2000', 'eugenie oak']) {
      expect(e.matches(q), isFalse, reason: q);
    }
    expect(entry(day, 100).matches('walk-in'), isTrue);
  });

  test('sales are grouped by day, month and customer', () {
    final list = [
      entry(day, 100, name: 'BOB'),
      entry(day, 50),
      entry(DateTime(2026, 12, 14), 500, name: 'ANN', debt: 500),
      entry(DateTime(2026, 11, 3), 30, name: 'Bob'),
      entry(DateTime(2026, 11, 2), 900, name: 'UNKNOWN'),
    ];
    final days = salesByDate(list, DateTime(2026, 12, 25), monthly: false);
    expect(days.map((g) => (g.title, g.total)).take(2),
        [('Yesterday', 150.0), ('Mon, 14 Dec 2026', 500.0)]);
    final months = salesByDate(list, DateTime(2026, 12, 25), monthly: true);
    expect(months.map((g) => (g.title, g.total)),
        [('December 2026', 650.0), ('November 2026', 930.0)]);
    expect(salesByCustomer(list).map((g) => (g.title, g.total, g.owed)), [
      ('ANN', 500.0, 500.0),
      ('BOB', 130.0, 0.0),
      ('Walk-in', 950.0, 0.0),
    ]);
  });

  test('profit is what sales made above their purchase cost', () {
    final gain = entry(day, 900, cost: 200);
    final loss = entry(day, 300, cost: 150);
    final unknown = entry(day, 500);
    expect(gain.profit, 300);
    expect(loss.profit, -150);
    expect(unknown.profit, isNull);
    expect(SaleGroup('', [gain, loss, unknown]).profit, 150);
    expect(SaleGroup('', [unknown]).profit, isNull);
    // One item of unknown cost leaves the whole sale unknown.
    expect(
        SaleEntry(gain.sale, items: [...gain.items, ...unknown.items]).profit,
        isNull);
  });

  group('the screen', () {
    late Directory dir;
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = await Directory.systemTemp.createTemp('wb_sales_list_test');
      await databaseFactory.setDatabasesPath(dir.path);
    });
    tearDownAll(() async {
      await DatabaseHelper().close();
      await dir.delete(recursive: true);
    });

    /// Lets a choice reach the database.
    Future<void> saved(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    test('showing profits is remembered, hidden at first', () async {
      await DatabaseHelper().clearAllData();
      final sales = SaleProvider();
      await sales.load();
      expect(sales.showProfits, isFalse);
      final saving = sales.toggleProfits();
      // Records loaded again meanwhile do not undo it.
      await sales.load();
      expect(sales.showProfits, isTrue);
      await saving;
      final again = SaleProvider();
      await again.load();
      expect(again.showProfits, isTrue);
      await again.toggleProfits();
      await sales.load();
      expect(sales.showProfits, isFalse);
    });

    testWidgets('filters, searches all dates and follows repayments',
        (tester) async {
      // A small phone.
      tester.view.physicalSize = const Size(640, 1800);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final products = ProductProvider();
      final sales = SaleProvider();
      final debts = ReceivableProvider();
      final now = DateTime.now();
      await tester.runAsync(() async {
        await DatabaseHelper().clearAllData();
        for (final name in ['Pine Plank', 'Oak Beam']) {
          await products.addProduct(Product(
              name: name,
              defaultPurchasePrice: 5000,
              defaultSellingPrice: 10000,
              quantityInPieces: 50));
        }
        Future<void> sell(DateTime date, String? name, String product, int qty,
            {double debt = 0}) async {
          final p = products.products
              .firstWhere((p) => p.name.toUpperCase() == product);
          final total = qty * 10000.0;
          final id = await sales.createSale(
            sale: Sale(
                date: date,
                customerName: name,
                paymentType: debt > 0 ? 'debt' : 'cash',
                totalAmount: total,
                debtAmount: debt,
                cashAmount: total - debt),
            items: [
              SaleItem(
                  saleId: 0,
                  productId: p.id!,
                  productName: p.name,
                  quantity: qty,
                  unitPrice: 10000,
                  lineTotal: total,
                  batchId: products.allBatchesFor(p.id!).single.id,
                  unitCost: 5000),
            ],
          );
          expect(id, isNotNull);
        }

        await sell(now, 'Eugenie', 'PINE PLANK', 4, debt: 10000);
        await sell(now, null, 'PINE PLANK', 1);
        await sell(DateTime(now.year - 1, now.month, 3), 'Bob', 'OAK BEAM', 7);
        await debts.load();
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: products),
          ChangeNotifierProvider.value(value: sales),
          ChangeNotifierProvider.value(value: debts),
          ChangeNotifierProvider(create: (_) => CashAccountProvider()),
          ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ],
        child: const MaterialApp(home: SalesScreen()),
      ));
      await tester.pumpAndSettle();

      // This month, with what was sold.
      expect(find.text('Today  ·  50,000 RWF'), findsOneWidget);
      expect(find.text('PINE PLANK × 4'), findsOneWidget);
      expect(find.text('Owes 10,000 RWF'), findsOneWidget);
      expect(find.text('BOB'), findsNothing);

      // Profits show only once asked for, on the sale's own screen too.
      expect(find.textContaining('Profit'), findsNothing);
      await tester.tap(find.text('Show profit'));
      await saved(tester);
      expect(find.text('Gross profit 25,000 RWF'), findsOneWidget);
      expect(find.text('Profit 25,000 RWF'), findsOneWidget);
      expect(find.text('Profit 20,000 RWF'), findsOneWidget);
      expect(find.text('Profit 5,000 RWF'), findsOneWidget);
      await tester.tap(find.text('PINE PLANK × 4'));
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      // The item and the whole sale.
      expect(find.text('Profit 20,000 RWF'), findsNWidgets(2));
      await tester.tap(find.text('Hide profit'));
      await saved(tester);
      expect(find.textContaining('Profit'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Profit'), findsNothing);

      await tester.tap(find.text('Still owed (1)'));
      await tester.pumpAndSettle();
      expect(find.text('EUGENIE'), findsOneWidget);
      expect(find.text('Walk-in'), findsNothing);

      // Repaid, it leaves the ones still owed.
      await tester.runAsync(() => debts.recordPayment(
          receivableId: debts.receivables.single.id!, amount: 10000));
      await tester.pumpAndSettle();
      expect(find.text('Nothing is owed here'), findsOneWidget);
      await tester.tap(find.text('Paid (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Debt fully paid'), findsOneWidget);

      // A product sold last year is found without choosing its period.
      await tester.enterText(find.byType(TextField), 'oak');
      await tester.pumpAndSettle();
      expect(find.text('BOB'), findsOneWidget);
      expect(find.text('EUGENIE'), findsNothing);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('BOB'), findsNothing);

      await tester.ensureVisible(find.text('All'));
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('All dates'), findsOneWidget);
      expect(find.text('BOB'), findsOneWidget);

      await tester.tap(find.text('By customer'));
      await tester.pumpAndSettle();
      expect(find.text('1 sale'), findsNWidgets(3));
      expect(tester.getTopLeft(find.text('BOB')).dy,
          lessThan(tester.getTopLeft(find.text('EUGENIE')).dy));
      await tester.tap(find.text('BOB'));
      await tester.pumpAndSettle();
      expect(find.text('OAK BEAM × 7'), findsOneWidget);
      await tester.tap(find.text('Show profit'));
      await saved(tester);
      // The customer and their one sale.
      expect(find.text('Profit 35,000 RWF'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
}

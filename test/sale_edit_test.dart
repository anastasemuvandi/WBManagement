import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/sale.dart';
import 'package:timberb_management/core/models/sale_item.dart';
import 'package:timberb_management/core/models/stock_batch.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/ui/screens/sales/sales_screen.dart';

/// Covers editing a sale: the old sale is undone and the new one recorded
/// under the same number, and a sale whose debt has repayments is refused.
void main() {
  late Directory dir;
  late ProductProvider products;
  late SaleProvider sales;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_sale_edit_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  /// 20 planks bought at 5,000 and sold at 10,000.
  Future<void> reset() async {
    await DatabaseHelper().clearAllData();
    products = ProductProvider();
    sales = SaleProvider();
    await products.addProduct(const Product(
      name: 'Pine Plank',
      defaultPurchasePrice: 5000,
      defaultSellingPrice: 10000,
      quantityInPieces: 20,
    ));
  }

  StockBatch batch() =>
      products.allBatchesFor(products.products.single.id!).single;

  SaleItem item(int qty, {double price = 10000}) => SaleItem(
        saleId: 0,
        productId: products.products.single.id!,
        productName: 'Pine Plank',
        quantity: qty,
        unitPrice: price,
        lineTotal: qty * price,
        batchId: batch().id,
        unitCost: 5000,
      );

  Sale sale(double total, {double debt = 0, String? name}) => Sale(
        date: DateTime(2026, 12, 20),
        customerName: name,
        paymentType: debt > 0 ? 'debt' : 'cash',
        totalAmount: total,
        debtAmount: debt,
        cashAmount: total - debt,
      );

  Future<double> cashBalance() async =>
      (await DatabaseHelper().getCashAccounts())
          .where((a) => a.type == 'cash')
          .fold<double>(0, (s, a) => s + a.balance);

  group('SaleProvider.updateSale', () {
    setUp(reset);

    test('changes quantity, stock and payment under the same number',
        () async {
      final id = await sales.createSale(sale: sale(30000), items: [item(3)]);
      await products.load();
      expect(batch().quantity, 17);
      expect(await cashBalance(), 30000);

      expect(
          await sales.updateSale(
              saleId: id!, sale: sale(50000), items: [item(5)]),
          isTrue);

      await products.load();
      expect(batch().quantity, 15);
      expect(products.products.single.quantityInPieces, 15);
      expect(await cashBalance(), 50000);
      expect(sales.sales.single.id, id);
      expect(sales.sales.single.totalAmount, 50000);
      final items = await sales.getSaleItems(id);
      expect(items.single.quantity, 5);
    });

    test('keeps the sale when it took the last pieces', () async {
      final id = await sales.createSale(sale: sale(200000), items: [item(20)]);
      await products.load();
      expect(products.batchesFor(products.products.single.id!), isEmpty);

      expect(
          await sales.updateSale(
              saleId: id!,
              sale: sale(190000),
              items: [item(20, price: 9500)]),
          isTrue);
      await products.load();
      expect(batch().quantity, 0);
      expect(await cashBalance(), 190000);
    });

    test('turning cash into debt opens a receivable', () async {
      final id = await sales.createSale(sale: sale(30000), items: [item(3)]);

      expect(
          await sales.updateSale(
              saleId: id!,
              sale: sale(30000, debt: 10000, name: 'Alice'),
              items: [item(3)]),
          isTrue);

      final receivables = ReceivableProvider();
      await receivables.load();
      expect(receivables.receivables.single.saleId, id);
      expect(receivables.receivables.single.balance, 10000);
      expect(await cashBalance(), 20000);
    });

    test('an unchanged payment whose money was spent still saves', () async {
      final id = await sales.createSale(sale: sale(30000), items: [item(3)]);
      final accounts = CashAccountProvider();
      await accounts.load();
      await accounts.recordTransaction(
        accountId: accounts.accounts.single.id!,
        type: 'withdrawal',
        amount: 25000,
        date: DateTime.now(),
        reason: 'owner_drawing',
      );

      expect(
          await sales.updateSale(
              saleId: id!,
              sale: sale(30000).copyWith(notes: 'Delivered'),
              items: [item(3)]),
          isTrue);
      expect(await cashBalance(), 5000);

      // Lowering the cash part by more than is left is refused.
      expect(
          await sales.updateSale(
              saleId: id, sale: sale(10000), items: [item(1)]),
          isFalse);
      expect(sales.error, startsWith(InsufficientFundsException.prefix));
      expect(await cashBalance(), 5000);
      await products.load();
      expect(batch().quantity, 17);
    });

    test('is refused, changing nothing, once the debt has repayments',
        () async {
      final id = await sales.createSale(
          sale: sale(30000, debt: 30000, name: 'Bob'), items: [item(3)]);
      final receivables = ReceivableProvider();
      await receivables.load();
      await receivables.recordPayment(
          receivableId: receivables.receivables.single.id!, amount: 5000);

      expect(await sales.editBlockReason(id!), contains('repaid'));
      expect(
          await sales.updateSale(
              saleId: id, sale: sale(10000, debt: 10000), items: [item(1)]),
          isFalse);

      await products.load();
      expect(batch().quantity, 17);
      expect(sales.sales.single.totalAmount, 30000);
      await receivables.load();
      expect(receivables.receivables.single.balance, 25000);
    });
  });

  group('Edit from the sales list', () {
    Future<void> pumpSales(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: products),
          ChangeNotifierProvider.value(value: sales),
          ChangeNotifierProvider(create: (_) => CashAccountProvider()),
          ChangeNotifierProvider(create: (_) => ReceivableProvider()),
          ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ],
        child: const MaterialApp(home: SalesScreen()),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('opens the sale filled in and saves a new quantity',
        (tester) async {
      await tester.runAsync(() async {
        await reset();
        await sales.createSale(sale: sale(30000), items: [item(3)]);
        await products.load();
      });
      await pumpSales(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await settle(tester);

      expect(find.text('Edit Sale'), findsOneWidget);
      // The 3 pieces this sale took count as available again.
      expect(find.textContaining('20 pcs available'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Qty (pcs)'), '4');
      await tester.pump();
      await tester.tap(find.text('Save Changes'));
      await settle(tester);

      expect(find.text('Edit Sale'), findsNothing);
      expect(sales.sales.single.totalAmount, 40000);
      await tester.runAsync(() => products.load());
      expect(batch().quantity, 16);
    });

    testWidgets('explains why a repaid sale cannot be edited', (tester) async {
      await tester.runAsync(() async {
        await reset();
        await sales.createSale(
            sale: sale(30000, debt: 30000, name: 'Bob'), items: [item(3)]);
        final receivables = ReceivableProvider();
        await receivables.load();
        await receivables.recordPayment(
            receivableId: receivables.receivables.single.id!, amount: 5000);
      });
      await pumpSales(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await settle(tester);

      expect(find.text('Cannot Edit Sale'), findsOneWidget);
      expect(find.text('Edit Sale'), findsNothing);
    });
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/ui/screens/inventory/inventory_screen.dart';

/// Covers stock taken out or added by hand with a reason, such as pieces
/// found stolen after they were recorded.
void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_stock_adjust_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  Future<(ProductProvider, Product)> addPlank({int stock = 10}) async {
    await DatabaseHelper().clearAllData();
    final products = ProductProvider();
    await products.addProduct(const Product(
      name: 'Pine Plank',
      defaultPurchasePrice: 5000,
      defaultSellingPrice: 7000,
    ).copyWith(quantityInPieces: stock));
    return (products, products.products.single);
  }

  group('ProductProvider.adjustStock', () {
    test('stolen pieces leave the stock with their reason', () async {
      final (products, plank) = await addPlank();

      expect(
          await products.adjustStock(
              productId: plank.id!,
              quantity: -2,
              reason: 'lost',
              note: 'Missing after the weekend'),
          isTrue);

      expect(products.products.single.quantityInPieces, 8);
      expect(products.batchesFor(plank.id!).single.quantity, 8);
      expect(products.totalStockValue, 40000);
      final log = await products.getStockAdjustments(plank.id!);
      expect(log.single.quantity, -2);
      expect(log.single.reasonLabel, 'Lost or stolen');
      expect(log.single.note, 'Missing after the weekend');
      expect(log.single.value, -10000);
    });

    test('pieces found are added at the product purchase price', () async {
      final (products, plank) = await addPlank();

      expect(
          await products.adjustStock(
              productId: plank.id!, quantity: 3, reason: 'found'),
          isTrue);

      expect(products.products.single.quantityInPieces, 13);
      expect(products.totalStockValue, 65000);
    });

    test('removing more than is in stock saves nothing', () async {
      final (products, plank) = await addPlank(stock: 1);

      expect(
          await products.adjustStock(
              productId: plank.id!, quantity: -2, reason: 'lost'),
          isFalse);

      expect(products.products.single.quantityInPieces, 1);
      expect(products.batchesFor(plank.id!).single.quantity, 1);
      expect(await products.getStockAdjustments(plank.id!), isEmpty);
    });

    test('without a batch, stock comes out of the oldest first', () async {
      final (products, plank) = await addPlank(stock: 1);
      // A second batch at another price, as older data can have.
      final db = await DatabaseHelper().database;
      await DatabaseHelper.addToBatch(db,
          productId: plank.id!, purchasePrice: 6000, quantity: 5);
      await db.rawUpdate(
          'UPDATE products SET quantity_in_pieces = 6 WHERE id = ?',
          [plank.id]);
      await products.load();

      expect(
          await products.adjustStock(
              productId: plank.id!, quantity: -3, reason: 'damaged'),
          isTrue);

      expect(products.products.single.quantityInPieces, 3);
      expect(products.batchesFor(plank.id!).single.purchasePrice, 6000);
      expect(products.totalStockValue, 18000);
      final log = await products.getStockAdjustments(plank.id!);
      expect(log.map((a) => a.value).fold<double>(0, (s, v) => s + v),
          -(5000 + 2 * 6000));
    });
  });

  group('stock losses in profit', () {
    test('stolen pieces lower the month profit, found ones raise it',
        () async {
      final (products, plank) = await addPlank();
      await products.adjustStock(
          productId: plank.id!, quantity: -2, reason: 'lost');

      final now = DateTime.now();
      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(now.year, now.month + 1, 1);
      expect(await DatabaseHelper().getStockLossesForPeriod(start, end), 10000);

      final dashboard = DashboardProvider();
      await dashboard.load();
      expect(dashboard.metrics.monthStockLosses, 10000);
      expect(dashboard.metrics.monthProfit, -10000);

      final month = (await DatabaseHelper().getMonthlyMetrics(1)).single;
      expect(month['stock_losses'], 10000);
      expect(month['profit'], -10000);

      // One of the two turns up again: only the other is lost.
      await products.adjustStock(
          productId: plank.id!, quantity: 1, reason: 'found');
      await dashboard.load();
      expect(dashboard.metrics.monthStockLosses, 5000);
      expect(dashboard.metrics.monthProfit, -5000);
    });
  });

  testWidgets('Adjust on the inventory removes stolen pieces', (tester) async {
    late ProductProvider products;
    await tester.runAsync(() async {
      (products, _) = await addPlank();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: products),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: const MaterialApp(home: InventoryScreen()),
    ));
    // At 10 pcs the plank is also in the low stock list.
    await tester.tap(find.text('Adjust').first);
    await tester.pumpAndSettle();

    // Too many is refused.
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Pieces to remove *'), '11');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Remove Stock'));
    await tester.pump();
    expect(find.text('Only 10 pcs in stock'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Pieces to remove *'), '2');
    await tester.pump();
    expect(find.textContaining('8 pcs'), findsWidgets); // stock after
    await tester.tap(find.text('Damaged or rotten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lost or stolen').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Remove Stock'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.text('Adjust Pine Plank'), findsNothing);
    expect(products.products.single.quantityInPieces, 8);
    final log = await tester.runAsync(
        () => products.getStockAdjustments(products.products.single.id!));
    expect(log!.single.reason, 'lost');
  });
}

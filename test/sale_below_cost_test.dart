import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/ui/screens/sales/create_sale_screen.dart';

/// Selling below the purchase price warns, but can still be done.
void main() {
  late Directory dir;
  late ProductProvider products;
  late SaleProvider sales;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_below_cost_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// Opens a new sale of 40 pieces bought at 2,250, on a phone.
  Future<void> open(WidgetTester tester) async {
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      products = ProductProvider();
      sales = SaleProvider();
      await products.addProduct(const Product(
        name: 'Cypre',
        defaultPurchasePrice: 2250,
        defaultSellingPrice: 2500,
        quantityInPieces: 50,
      ));
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: products),
        ChangeNotifierProvider.value(value: sales),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => ReceivableProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: const MaterialApp(home: CreateSaleScreen()),
    ));
    await settle(tester);
    await tester.tap(find.textContaining('Add Product').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CYPRE'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Qty (pcs)'), '40');
    await tester.pump();
  }

  Future<void> price(WidgetTester tester, String value) async {
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit Price (RWF)'), value);
    await tester.pump();
  }

  testWidgets('asks first, and saves only when told to', (tester) async {
    await open(tester);
    await price(tester, '2000');
    expect(find.text('Below the purchase price: you lose 10,000 RWF'),
        findsOneWidget);

    await tester.tap(find.text('Save Sale'));
    await tester.pumpAndSettle();
    expect(find.text('Selling Below Cost'), findsOneWidget);
    expect(find.textContaining('You lose 10,000 RWF on this item.'),
        findsOneWidget);
    await tester.tap(find.text('Go Back'));
    await settle(tester);
    expect(sales.sales, isEmpty);

    await tester.tap(find.text('Save Sale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell Anyway'));
    await settle(tester);
    expect(sales.sales.single.totalAmount, 80000);
  });

  testWidgets('says nothing at the purchase price', (tester) async {
    await open(tester);
    await price(tester, '2250');
    expect(find.textContaining('you lose'), findsNothing);
    await tester.tap(find.text('Save Sale'));
    await settle(tester);
    expect(find.text('Selling Below Cost'), findsNothing);
    expect(sales.sales.single.totalAmount, 90000);
  });
}

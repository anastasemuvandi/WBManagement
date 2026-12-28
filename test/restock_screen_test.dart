import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/ui/screens/inventory/product_form_screen.dart';
import 'package:timberb_management/ui/screens/inventory/restock_screen.dart';

/// Drives the Restock screen: the same purchase price adds to the product,
/// another makes a new one under a name the user can change.
void main() {
  late Directory dir;
  late ProductProvider products;
  late CashAccountProvider accounts;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_restock_screen_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  /// Opens Restock for a plank (5,000 RWF / 7,000 RWF, 10 pcs), with a cash
  /// account holding enough to pay for it.
  Future<void> open(WidgetTester tester) async {
    await tester.runAsync(() async {
      await DatabaseHelper().clearAllData();
      await DatabaseHelper().insertCashAccount(CashAccount(
          name: 'Cash in Hand',
          type: 'cash',
          balance: 100000,
          createdAt: DateTime(2026)));
      accounts = CashAccountProvider();
      await accounts.load();
      products = ProductProvider();
      await products.addProduct(const Product(
        name: 'Pine Plank',
        defaultPurchasePrice: 5000,
        defaultSellingPrice: 7000,
        quantityInPieces: 10,
      ));
    });
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: products),
        ChangeNotifierProvider(create: (_) => ReceivableProvider()),
        ChangeNotifierProvider.value(value: accounts),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    RestockScreen(preselectedProduct: products.products.single),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Taps Record Restock and lets the database work finish.
  Future<void> record(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('Record Restock'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Record Restock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record Restock'));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('the same purchase price adds to the product', (tester) async {
    await open(tester);

    await tester.enterText(field('Quantity (pcs) *'), '5');
    await tester.pump();
    expect(
        find.text('Same purchase price: adds to PINE PLANK.'), findsOneWidget);
    expect(field('New Product Name *'), findsNothing);
    await record(tester);

    expect(find.text('Record Restock'), findsNothing);
    expect(products.products.single.quantityInPieces, 15);
  });

  testWidgets(
      'another purchase price makes a new product with an editable name',
      (tester) async {
    await open(tester);

    await tester.enterText(field('Quantity (pcs) *'), '4');
    await tester.enterText(field('Purchase Price *'), '6000');
    await tester.pump();
    expect(field('New Product Name *'), findsOneWidget);
    expect(find.text('PINE PLANK (BUY 6,000 RWF)'), findsOneWidget);

    await tester.enterText(field('New Product Name *'), 'Pine Plank (new)');
    await record(tester);

    expect(products.products.map((p) => (p.name, p.quantityInPieces)),
        unorderedEquals([('PINE PLANK', 10), ('PINE PLANK (NEW)', 4)]));
  });

  testWidgets('a new selling price alone updates the product', (tester) async {
    await open(tester);

    await tester.enterText(field('Quantity (pcs) *'), '4');
    await tester.enterText(field('Selling Price *'), '9000');
    await tester.pump();
    expect(
        find.text('Same purchase price: adds to PINE PLANK. '
            'Its selling price becomes 9,000 RWF.'),
        findsOneWidget);
    expect(field('New Product Name *'), findsNothing);
    await record(tester);

    final plank = products.products.single;
    expect((plank.quantityInPieces, plank.defaultSellingPrice), (14, 9000.0));
  });

  testWidgets('a new product cannot reuse an existing name', (tester) async {
    await open(tester);

    await tester.enterText(field('Quantity (pcs) *'), '4');
    await tester.enterText(field('Purchase Price *'), '6000');
    await tester.pump();
    await tester.enterText(field('New Product Name *'), 'pine plank');
    await record(tester);

    expect(find.text('A product already has this name'), findsOneWidget);
    expect(products.products, hasLength(1));
  });

  testWidgets('cannot sell for less than the purchase price', (tester) async {
    await open(tester);

    await tester.enterText(field('Quantity (pcs) *'), '4');
    await tester.enterText(field('Selling Price *'), '4999');
    await record(tester);
    expect(find.text('Less than the purchase price'), findsOneWidget);
    expect(products.products.single.quantityInPieces, 10);

    // For the same price is fine.
    await tester.enterText(field('Selling Price *'), '5000');
    await record(tester);
    expect(find.text('Record Restock'), findsNothing);
    expect(products.products.single.quantityInPieces, 14);
  });

  testWidgets('nor when the prices are scrolled out of view', (tester) async {
    await open(tester);
    await tester.enterText(field('Quantity (pcs) *'), '4');
    await tester.enterText(field('Selling Price *'), '4999');
    tester.testTextInput.hide();
    FocusManager.instance.primaryFocus?.unfocus();
    tester.view.physicalSize = const Size(1200, 600);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Selling Price *', skipOffstage: false), findsNothing);
    await tester.tap(find.text('Record Restock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
        find.text('The selling price cannot be less than the purchase price'),
        findsOneWidget);
    expect(products.products.single.quantityInPieces, 10);
  });

  testWidgets('nor when adding or editing a product', (tester) async {
    await open(tester);
    for (final product in [null, products.products.single]) {
      await tester.pumpWidget(MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider.value(value: products),
          ChangeNotifierProvider(create: (_) => ReceivableProvider()),
          ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ],
        child: MaterialApp(home: ProductFormScreen(product: product)),
      ));
      await tester.enterText(field('Product Name *'), 'Oak');
      await tester.enterText(field('Purchase Price *'), '6000');
      await tester.enterText(field('Selling Price *'), '5500');
      await tester.tap(find.byType(ElevatedButton));
      await tester.pumpAndSettle();
      expect(find.text('Less than the purchase price'), findsOneWidget);
    }
    expect(products.products.single.name, 'PINE PLANK');
  });
}

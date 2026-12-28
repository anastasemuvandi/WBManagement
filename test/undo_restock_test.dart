import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/receivable.dart';
import 'package:timberb_management/core/models/sale.dart';
import 'package:timberb_management/core/models/sale_item.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/ui/screens/inventory/restock_history_screen.dart';

void main() {
  late Directory dir;
  late ProductProvider products;
  final db = DatabaseHelper();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_undo_restock_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  /// 10 planks bought at 50, with 1000 in cash and 1000 in MoMo.
  Future<void> prepare() async {
    await db.clearAllData();
    for (final type in ['cash', 'momo']) {
      await db.insertCashAccount(CashAccount(
          name: type,
          type: type,
          balance: 1000,
          createdAt: DateTime(2025)));
    }
    products = ProductProvider();
    await products.addProduct(const Product(
        name: 'Plank',
        defaultPurchasePrice: 50,
        defaultSellingPrice: 80,
        quantityInPieces: 10));
  }

  int plank() => products.products.firstWhere((p) => p.name == 'PLANK').id!;
  Future<List<double>> balances() async =>
      [for (final a in await db.getCashAccounts()) a.balance];
  Future<int> lastRestock() async => (await products.getRestocks())
      .map((e) => e.id!)
      .reduce((a, b) => a > b ? a : b);

  Future<void> expectAsBefore() async {
    expect(await balances(), [1000, 1000]);
    expect(products.products.single.quantityInPieces, 10);
    expect(products.batchesFor(plank()).single.quantity, 10);
    expect(await products.getRestocks(), hasLength(1));
    final raw = await db.database;
    expect(await raw.query('cash_transactions'), isEmpty);
  }

  test('puts back the stock, the money and the supplier advance', () async {
    await prepare();
    final receivables = ReceivableProvider();
    await receivables.addReceivable(Receivable(
        debtorName: 'Mill',
        originalAmount: 100,
        amountPaid: 0,
        balance: 100,
        status: 'open',
        category: 'advance_supplier',
        date: DateTime(2025)));
    final advance = receivables.receivables.single.id!;
    final before = await db.getStandingBefore(DateTime(2100));
    expect(
        await products.restock(
            productId: plank(),
            quantity: 8,
            purchasePrice: 50,
            sellingPrice: 80,
            advanceReceivableId: advance,
            momoAmount: 120),
        isTrue);
    expect(await balances(), [820, 880]);

    expect(await products.undoRestock(await lastRestock()), isNull);
    await expectAsBefore();
    final owed = (await db.getReceivable(advance))!;
    expect((owed.balance, owed.amountPaid, owed.status), (100, 0, 'open'));
    expect(await db.getReceivablePayments(advance), isEmpty);
    final after = await db.getStandingBefore(DateTime(2100));
    expect((after.net, after.stockValue), (before.net, before.stockValue));
  });

  test('removes the product a new price made', () async {
    await prepare();
    await products.restock(
        productId: plank(), quantity: 4, purchasePrice: 60, sellingPrice: 90);
    expect(products.products, hasLength(2));
    expect(await products.undoRestock(await lastRestock()), isNull);
    await expectAsBefore();
  });

  test('is refused once the pieces are sold, until that sale is gone',
      () async {
    await prepare();
    await products.restock(
        productId: plank(), quantity: 4, purchasePrice: 60, sellingPrice: 90);
    final made = products.products.firstWhere((p) => p.name != 'PLANK');
    final restock = await lastRestock();
    final sales = SaleProvider();
    final sale = await sales.createSale(
      sale: Sale(
          date: DateTime.now(),
          paymentType: 'cash',
          totalAmount: 90,
          cashAmount: 90),
      items: [
        SaleItem(
            saleId: 0,
            productId: made.id!,
            productName: made.name,
            quantity: 1,
            unitPrice: 90,
            lineTotal: 90,
            batchId: products.batchesFor(made.id!).single.id,
            unitCost: 60),
      ],
    );
    final held = await balances();
    expect(await products.undoRestock(restock),
        startsWith('Only 3 of the 4 pieces are left.'));
    expect(await balances(), held);
    expect(await products.getRestocks(), hasLength(2));

    await sales.deleteSale(sale!);
    expect(await products.undoRestock(restock), isNull);
    await expectAsBefore();
    expect(await products.undoRestock(restock), contains('already undone'));
  });

  testWidgets('from the restock history', (tester) async {
    await tester.runAsync(() async {
      await prepare();
      await products.restock(
          productId: plank(), quantity: 4, purchasePrice: 50, sellingPrice: 80);
    });
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: products),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => ReceivableProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: const MaterialApp(home: RestockHistoryScreen()),
    ));
    await settle();
    expect(find.text('Undo'), findsNWidgets(2));
    expect(find.text('Cash 200 RWF'), findsOneWidget);
    await tester.tap(find.text('Undo').first);
    await settle();
    await tester.tap(find.widgetWithText(TextButton, 'Undo Restock'));
    await settle();
    expect(find.text('Restock undone'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await tester.runAsync(expectAsBefore);
  });
}

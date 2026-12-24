import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/sale.dart';
import 'package:timberb_management/core/models/sale_item.dart';
import 'package:timberb_management/core/models/stock_batch.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';

/// Covers stock bought at different purchase prices: each price is its own
/// batch with its own selling price, sales draw from one batch, and costs and
/// stock value follow the batch rather than the product's current price.
void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // A folder of our own, so this file never shares a database with tests
    // running alongside it.
    dir = await Directory.systemTemp.createTemp('wb_batches_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  setUp(() => DatabaseHelper().clearAllData());

  Future<(ProductProvider, Product)> addPlank({int stock = 10}) async {
    final products = ProductProvider();
    await products.addProduct(const Product(
      name: 'Pine Plank',
      defaultPurchasePrice: 5000,
      defaultSellingPrice: 7000,
    ).copyWith(quantityInPieces: stock));
    return (products, products.products.single);
  }

  Future<int?> sell(StockBatch batch, int qty, double price) =>
      SaleProvider().createSale(
        sale: Sale(
          date: DateTime.now(),
          paymentType: 'cash',
          totalAmount: qty * price,
          cashAmount: qty * price,
        ),
        items: [
          SaleItem(
            saleId: 0,
            productId: batch.productId,
            productName: 'Pine Plank',
            quantity: qty,
            unitPrice: price,
            lineTotal: qty * price,
            batchId: batch.id,
            unitCost: batch.purchasePrice,
          ),
        ],
      );

  test('initial stock becomes a batch at the default prices', () async {
    final (products, plank) = await addPlank();

    final batch = products.batchesFor(plank.id!).single;
    expect(batch.quantity, 10);
    expect(batch.purchasePrice, 5000);
    expect(batch.sellingPrice, 7000);
    expect(products.totalStockValue, 50000);
  });

  /// Restocks 4 planks at another purchase price than the plank's, which makes them a
  /// new product, and returns it. No account is used: these tests are about
  /// the products.
  Future<Product> restockVariant(ProductProvider products, Product plank,
      {double buy = 6000, double sell = 8500, String? name}) async {
    expect(
        await products.restock(
            productId: plank.id!,
            quantity: 4,
            purchasePrice: buy,
            sellingPrice: sell,
            newProductName: name,
            fromAccounts: false),
        isTrue);
    return products.products.firstWhere((p) => p.id != plank.id);
  }

  test('a restock at another purchase price creates a new product', () async {
    final (products, plank) = await addPlank();

    final variant = await restockVariant(products, plank);

    expect(products.products, hasLength(2));
    expect(variant.name, 'Pine Plank (buy 6,000 RWF)');
    expect((variant.variantOf, variant.quantityInPieces), (plank.id, 4));
    expect((variant.defaultPurchasePrice, variant.defaultSellingPrice),
        (6000.0, 8500.0));
    // The original keeps its own stock and prices.
    final original = products.products.firstWhere((p) => p.id == plank.id);
    expect((
      original.quantityInPieces,
      original.defaultPurchasePrice,
      original.defaultSellingPrice
    ), (
      10,
      5000.0,
      7000.0
    ));
    expect(products.totalStockValue, 10 * 5000 + 4 * 6000);
    expect(await DatabaseHelper().getTotalStockValue(), 74000);
  });

  test('a different selling price alone updates the product', () async {
    final (products, plank) = await addPlank();

    expect(
        await products.restock(
            productId: plank.id!,
            quantity: 4,
            purchasePrice: 5000,
            sellingPrice: 8500,
            fromAccounts: false),
        isTrue);

    final product = products.products.single;
    expect((product.id, product.quantityInPieces, product.defaultSellingPrice),
        (plank.id, 14, 8500.0));
    final batch = products.batchesFor(plank.id!).single;
    expect((batch.quantity, batch.sellingPrice), (14, 8500.0));
  });

  test('a restock at the same prices adds to the product', () async {
    final (products, plank) = await addPlank();

    await products.restock(
        productId: plank.id!,
        quantity: 5,
        purchasePrice: 5000,
        sellingPrice: 7000,
        fromAccounts: false);

    expect(products.products, hasLength(1));
    final batch = products.batchesFor(plank.id!).single;
    expect(batch.quantity, 15);
    // The initial stock and the restock, both in the same batch.
    final history = await products.getStockHistory(plank.id!);
    expect(history.map((e) => (e.quantity, e.batchId)),
        unorderedEquals([(10, batch.id), (5, batch.id)]));
  });

  test('a purchase price matching a variant adds to that variant', () async {
    final (products, plank) = await addPlank();
    final variant = await restockVariant(products, plank);

    // Restocked again from the original, then from the variant itself.
    await restockVariant(products, plank);
    await products.restock(
        productId: variant.id!,
        quantity: 2,
        purchasePrice: 6000,
        sellingPrice: 9000,
        fromAccounts: false);

    expect(products.products, hasLength(2));
    final updated = products.products.firstWhere((p) => p.id == variant.id);
    expect(
        (updated.quantityInPieces, updated.defaultSellingPrice), (10, 9000.0));
    // From the variant, the original's purchase price leads back to it.
    expect(products.productForPrice(variant, 5000)?.id, plank.id);
  });

  test('a sale draws from its batch and is costed at that batch', () async {
    final (products, plank) = await addPlank();
    final variant = await restockVariant(products, plank);

    expect(await sell(products.batchesFor(variant.id!).single, 3, 8500),
        isNotNull);
    await products.load();

    expect(products.batchesFor(variant.id!).single.quantity, 1);
    expect(products.batchesFor(plank.id!).single.quantity, 10);

    final now = DateTime.now();
    final cogs = await DatabaseHelper().getCostOfGoodsSoldForPeriod(
        now.subtract(const Duration(days: 1)),
        now.add(const Duration(days: 1)));
    expect(cogs, 3 * 6000);
  });

  test('a sale larger than its batch is refused and saves nothing', () async {
    final (products, plank) = await addPlank(stock: 2);
    final batch = products.batchesFor(plank.id!).single;
    final sales = SaleProvider();

    final id = await sales.createSale(
      sale: Sale(date: DateTime.now(), paymentType: 'cash', totalAmount: 0),
      items: [
        SaleItem(
          saleId: 0,
          productId: plank.id!,
          productName: 'Pine Plank',
          quantity: 3,
          unitPrice: 7000,
          lineTotal: 21000,
          batchId: batch.id,
          unitCost: 5000,
        ),
      ],
    );

    expect(id, isNull);
    await products.load();
    expect(products.batchesFor(plank.id!).single.quantity, 2);
    expect(products.products.single.quantityInPieces, 2);
    expect(await DatabaseHelper().getSales(), isEmpty);
  });

  test('deleting a sale returns its pieces to their batch', () async {
    final (products, plank) = await addPlank();
    final variant = await restockVariant(products, plank);
    final saleId = await sell(products.batchesFor(variant.id!).single, 4, 8500);

    await products.load();
    expect(products.batchesFor(variant.id!), isEmpty);

    expect(await SaleProvider().deleteSale(saleId!), isTrue);
    await products.load();
    expect(products.batchesFor(variant.id!).single.quantity, 4);
    expect(
        products.products
            .firstWhere((p) => p.id == variant.id)
            .quantityInPieces,
        4);
  });

  test('editing a product leaves its stock alone', () async {
    final (products, plank) = await addPlank();

    await products.restock(
        productId: plank.id!,
        quantity: 4,
        purchasePrice: 5000,
        sellingPrice: 7000,
        fromAccounts: false);
    // `plank` is now stale, as an edit screen opened before the restock is.
    await products.updateProduct(plank.copyWith(name: 'Pine Plank 4x8'));
    await products.load();

    expect(products.products.single.name, 'Pine Plank 4x8');
    expect(products.products.single.quantityInPieces, 14);
  });

  group('upgrading a version 2 database', () {
    late Directory oldDir;

    setUp(() async {
      await DatabaseHelper().close();
      oldDir = await Directory.systemTemp.createTemp('wb_batches_v2');
      await databaseFactory.setDatabasesPath(oldDir.path);

      // The tables the upgrade touches, as version 2 created them.
      final db = await databaseFactory.openDatabase(
        join(oldDir.path, kDbName),
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE products (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                description TEXT,
                default_purchase_price REAL NOT NULL DEFAULT 0,
                default_selling_price REAL NOT NULL DEFAULT 0,
                quantity_in_pieces INTEGER NOT NULL DEFAULT 0,
                low_stock_threshold INTEGER NOT NULL DEFAULT 10,
                status TEXT NOT NULL DEFAULT 'active'
              )
            ''');
            await db.execute('''
              CREATE TABLE sales (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                date TEXT NOT NULL,
                customer_name TEXT,
                payment_type TEXT NOT NULL DEFAULT 'cash',
                total_amount REAL NOT NULL DEFAULT 0,
                notes TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE sale_items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                sale_id INTEGER NOT NULL,
                product_id INTEGER NOT NULL,
                product_name TEXT NOT NULL DEFAULT '',
                quantity INTEGER NOT NULL,
                unit_price REAL NOT NULL,
                line_total REAL NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE stock_entries (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                product_id INTEGER NOT NULL,
                product_name TEXT NOT NULL DEFAULT '',
                date TEXT NOT NULL,
                quantity INTEGER NOT NULL,
                purchase_price REAL NOT NULL,
                total_cost REAL NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE cash_accounts (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                type TEXT NOT NULL DEFAULT 'cash',
                description TEXT,
                balance REAL NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE cash_transactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER NOT NULL,
                date TEXT NOT NULL,
                type TEXT NOT NULL,
                amount REAL NOT NULL,
                note TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE payables (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                creditor_name TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE payable_payments (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                payable_id INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE expenses (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                amount REAL NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE assets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL
              )
            ''');
            // Deleting a sale also clears its debt records.
            await db.execute('''
              CREATE TABLE receivables (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                sale_id INTEGER
              )
            ''');
            await db.execute('''
              CREATE TABLE receivable_payments (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                receivable_id INTEGER NOT NULL
              )
            ''');
            await db.insert('products', {
              'name': 'Pine Plank',
              'default_purchase_price': 5000,
              'default_selling_price': 7000,
              'quantity_in_pieces': 12,
            });
            await db.insert('products', {
              'name': 'Sold Out Beam',
              'default_purchase_price': 9000,
              'default_selling_price': 12000,
              'quantity_in_pieces': 0,
            });
            await db.insert('sales', {
              'date': DateTime.now().toIso8601String(),
              'customer_name': 'Jean Uwimana',
              'payment_type': 'cash',
              'total_amount': 14000,
            });
            await db.insert('sales', {
              'date': DateTime.now().toIso8601String(),
              'customer_name': ' jean uwimana ',
              'payment_type': 'debt',
              'total_amount': 9000,
            });
            await db.insert('sale_items', {
              'sale_id': 1,
              'product_id': 1,
              'product_name': 'Pine Plank',
              'quantity': 2,
              'unit_price': 7000,
              'line_total': 14000,
            });
          },
        ),
      );
      await db.close();
    });

    tearDown(() async {
      await DatabaseHelper().close();
      await oldDir.delete(recursive: true);
      await databaseFactory.setDatabasesPath(dir.path);
    });

    test('turns existing stock into batches and fixes past sale costs',
        () async {
      final batches = await DatabaseHelper().getStockBatches();
      expect(batches.map((b) => (b.productId, b.quantity, b.purchasePrice)),
          [(1, 12, 5000.0)]);

      final items = await DatabaseHelper().getSaleItems(1);
      expect(items.single.unitCost, 5000);
      expect(items.single.batchId, isNull);

      // A later price change no longer rewrites the cost of that sale.
      final plank = (await DatabaseHelper().getProduct(1))!;
      await DatabaseHelper()
          .updateProduct(plank.copyWith(defaultPurchasePrice: 8000));
      final now = DateTime.now();
      expect(
          await DatabaseHelper().getCostOfGoodsSoldForPeriod(
              now.subtract(const Duration(days: 1)),
              now.add(const Duration(days: 1))),
          10000);
    });

    test('gives past sales their payment parts and customers', () async {
      final sales = await DatabaseHelper().getSales();
      final paid = sales.firstWhere((s) => s.id == 1);
      final owed = sales.firstWhere((s) => s.id == 2);
      expect((paid.cashAmount, paid.debtAmount), (14000.0, 0.0));
      expect((owed.cashAmount, owed.debtAmount), (0.0, 9000.0));

      // Both spellings of the name are the same customer.
      final customers = await DatabaseHelper().getCustomers();
      expect(customers.map((c) => c.name), ['Jean Uwimana']);
      expect(paid.customerId, customers.single.id);
      expect(owed.customerId, customers.single.id);
    });

    test('a pre-batch sale deleted after upgrade goes back to its cost batch',
        () async {
      expect(await SaleProvider().deleteSale(1), isTrue);

      final batches = await DatabaseHelper().getStockBatches();
      expect(batches.single.quantity, 14);
      expect((await DatabaseHelper().getProduct(1))!.quantityInPieces, 14);
    });
  });
}

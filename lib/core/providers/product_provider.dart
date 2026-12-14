import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show Transaction;
import '../database/database_helper.dart';
import '../models/product.dart';
import '../utils/formatters.dart';
import '../models/receivable.dart';
import '../models/receivable_payment.dart';
import '../models/stock_batch.dart';
import '../models/stock_entry.dart';

class ProductProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Product> _products = [];
  Map<int, List<StockBatch>> _batches = {};
  bool _loading = false;
  String? _error;

  List<Product> get products => _products;
  bool get loading => _loading;
  String? get error => _error;

  List<Product> get activeProducts =>
      _products.where((p) => p.isActive).toList();

  List<Product> get lowStockProducts =>
      _products.where((p) => p.isActive && p.isLowStock).toList();

  /// The product's batches that still hold stock, oldest first.
  List<StockBatch> batchesFor(int productId) =>
      (_batches[productId] ?? const []).where((b) => b.quantity > 0).toList();

  double stockValueOf(Product product) =>
      batchesFor(product.id!).fold(0, (sum, b) => sum + b.stockValue);

  double get totalStockValue =>
      _products.fold(0, (sum, p) => sum + stockValueOf(p));

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _fetch();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<void> _fetch() async {
    _products = await _db.getProducts();
    _batches = groupBy(
      await _db.getStockBatches(),
      (StockBatch b) => b.productId,
    );
  }

  /// Adds the product. Its initial stock, if any, is stocked in like a
  /// restock and paid the same way (see [restock]), except that by default it
  /// touches no account: it is often stock already on hand.
  Future<bool> addProduct(
    Product product, {
    int? advanceReceivableId,
    double? advanceAmount,
    bool fromAccounts = false,
    double momoAmount = 0,
    double bankAmount = 0,
    Map<String, int> accountIds = const {},
  }) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        final id = await txn.insert(
            'products', product.copyWith(quantityInPieces: 0).toMap());
        if (product.quantityInPieces > 0) {
          await _stockIn(
            txn,
            productId: id,
            note: 'Initial stock: ${product.quantityInPieces} pcs of '
                '${product.name}',
            productName: product.name,
            quantity: product.quantityInPieces,
            purchasePrice: product.defaultPurchasePrice,
            sellingPrice: product.defaultSellingPrice,
            advanceReceivableId: advanceReceivableId,
            advanceAmount: advanceAmount,
            fromAccounts: fromAccounts,
            momoAmount: momoAmount,
            bankAmount: bankAmount,
            accountIds: accountIds,
            when: DateTime.now(),
          );
        }
      });
      await _fetch();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateProduct(Product product) async {
    try {
      await _db.updateProduct(product);
      final idx = _products.indexWhere((p) => p.id == product.id);
      if (idx != -1) {
        // The database keeps its own quantity, so the cached one stays too.
        _products[idx] = product.copyWith(
          quantityInPieces: _products[idx].quantityInPieces,
        );
      }
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> toggleStatus(Product product) async {
    final updated = product.copyWith(
      status: product.isActive ? 'inactive' : 'active',
    );
    return updateProduct(updated);
  }

  /// The product restocking [product] at these prices adds to: itself when
  /// its prices are the same, else one of its price variants with exactly
  /// these prices. Null when a new variant is needed.
  Product? productForPrices(
      Product product, double purchasePrice, double sellingPrice) {
    bool same(double a, double b) => (a - b).abs() < 0.005;
    bool matches(Product p) =>
        same(p.defaultPurchasePrice, purchasePrice) &&
        same(p.defaultSellingPrice, sellingPrice);
    if (matches(product)) return product;
    return _products.firstWhereOrNull(
        (p) => p.rootId == product.rootId && p.isActive && matches(p));
  }

  /// The name offered for a new variant of [product] at these prices.
  String variantName(
      Product product, double purchasePrice, double sellingPrice) {
    final root =
        _products.firstWhereOrNull((p) => p.id == product.rootId) ?? product;
    return '${root.name} (buy ${formatCurrency(purchasePrice)}, '
        'sell ${formatCurrency(sellingPrice)})';
  }

  /// Restocks [productId]. Stock at other prices than the product's goes to
  /// the variant with those prices (see [productForPrices]), or to a new
  /// variant named [newProductName] (else [variantName]) taking the
  /// product's description and threshold, so each product keeps one
  /// purchase and selling price.
  ///
  /// The cost is paid first from the supplier advance [advanceReceivableId]:
  /// [advanceAmount] of it, or when null the most it can cover, recorded as
  /// goods received against it. With [fromAccounts], the rest comes out of the accounts:
  /// [momoAmount] and [bankAmount] by those methods and the remainder in
  /// cash, each from the account in [accountIds], else the first of its
  /// method. Without it, no account is touched. Fails, saving nothing, when
  /// MoMo and bank are more than that rest. Callers reload the receivable and
  /// cash account providers afterwards.
  Future<bool> restock({
    required int productId,
    required int quantity,
    required double purchasePrice,
    required double sellingPrice,
    int? advanceReceivableId,
    double? advanceAmount,
    bool fromAccounts = true,
    double momoAmount = 0,
    double bankAmount = 0,
    Map<String, int> accountIds = const {},
    String? newProductName,
    DateTime? date,
  }) async {
    try {
      final selected = _products.firstWhere((p) => p.id == productId);
      final existing = productForPrices(selected, purchasePrice, sellingPrice);
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        var product = existing;
        if (product == null) {
          final name = newProductName?.trim().isNotEmpty == true
              ? newProductName!.trim()
              : variantName(selected, purchasePrice, sellingPrice);
          final variant = Product(
            name: name,
            description: selected.description,
            defaultPurchasePrice: purchasePrice,
            defaultSellingPrice: sellingPrice,
            lowStockThreshold: selected.lowStockThreshold,
            variantOf: selected.rootId,
          );
          product = variant.copyWith(
              id: await txn.insert('products', variant.toMap()));
        }
        await _stockIn(
          txn,
          productId: product.id!,
          productName: product.name,
          note: 'Restock: $quantity pcs of ${product.name}',
          quantity: quantity,
          purchasePrice: purchasePrice,
          sellingPrice: sellingPrice,
          advanceReceivableId: advanceReceivableId,
          advanceAmount: advanceAmount,
          fromAccounts: fromAccounts,
          momoAmount: momoAmount,
          bankAmount: bankAmount,
          accountIds: accountIds,
          when: date ?? DateTime.now(),
        );
      });
      await _fetch();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Within [txn], adds the stock to its batch, records the stock entry and
  /// pays for it as [restock] describes; [note] labels its withdrawals.
  static Future<void> _stockIn(
    Transaction txn, {
    required int productId,
    required String productName,
    required String note,
    required int quantity,
    required double purchasePrice,
    required double sellingPrice,
    required int? advanceReceivableId,
    required double? advanceAmount,
    required bool fromAccounts,
    required double momoAmount,
    required double bankAmount,
    required Map<String, int> accountIds,
    required DateTime when,
  }) async {
    final totalCost = quantity * purchasePrice;
    if (!fromAccounts) momoAmount = bankAmount = 0;
    Receivable? advance;
    if (advanceReceivableId != null) {
      final rows = await txn.query('receivables',
          where: "id = ? AND category = 'advance_supplier'",
          whereArgs: [advanceReceivableId]);
      if (rows.isEmpty) throw StateError('Supplier advance not found');
      advance = Receivable.fromMap(rows.first);
    }
    final maxFromAdvance = advance == null
        ? 0.0
        : advance.balance < totalCost
            ? advance.balance
            : totalCost;
    final fromAdvance = advance == null ? 0.0 : advanceAmount ?? maxFromAdvance;
    if (fromAdvance < 0 || fromAdvance > maxFromAdvance + 0.005) {
      throw ArgumentError('More taken from the advance than it can cover');
    }
    final cashAmount =
        fromAccounts ? totalCost - fromAdvance - momoAmount - bankAmount : 0.0;
    if (momoAmount < 0 || bankAmount < 0 || cashAmount < -0.005) {
      throw ArgumentError('MoMo and bank are more than is left to pay');
    }

    final batchId = await DatabaseHelper.addToBatch(
      txn,
      productId: productId,
      purchasePrice: purchasePrice,
      sellingPrice: sellingPrice,
      quantity: quantity,
    );
    final entryId = await txn.insert(
      'stock_entries',
      StockEntry(
        productId: productId,
        productName: productName,
        date: when,
        quantity: quantity,
        purchasePrice: purchasePrice,
        totalCost: totalCost,
        batchId: batchId,
        sellingPrice: sellingPrice,
        advanceReceivableId: fromAdvance > 0 ? advance!.id : null,
        advanceAmount: fromAdvance,
        cashAmount: cashAmount < 0 ? 0 : cashAmount,
        momoAmount: momoAmount,
        bankAmount: bankAmount,
      ).toMap(),
    );

    if (fromAdvance > 0) {
      await txn.insert(
        'receivable_payments',
        ReceivablePayment(
          receivableId: advance!.id!,
          date: when,
          amount: fromAdvance,
          stockEntryId: entryId,
        ).toMap(),
      );
      final balance = advance.balance - fromAdvance;
      await txn.update(
        'receivables',
        advance
            .copyWith(
              amountPaid: advance.amountPaid + fromAdvance,
              balance: balance < 0.005 ? 0 : balance,
              status: balance < 0.005 ? 'paid' : 'partial',
            )
            .toMap(),
        where: 'id = ?',
        whereArgs: [advance.id],
      );
    }

    for (final (type, part) in [
      ('cash', cashAmount),
      ('momo', momoAmount),
      ('bank', bankAmount),
    ]) {
      if (part <= 0.005) continue;
      await DatabaseHelper.depositPayment(
        txn,
        type: type,
        accountId: accountIds[type],
        amount: part,
        date: when,
        note: note,
        withdraw: true,
        stockEntryId: entryId,
      );
    }
    await txn.rawUpdate(
      'UPDATE products SET quantity_in_pieces = quantity_in_pieces + ?, '
      'default_purchase_price = ?, default_selling_price = ? WHERE id = ?',
      [quantity, purchasePrice, sellingPrice, productId],
    );
  }

  Future<bool> deleteProduct(int id) async {
    try {
      await _db.deleteProduct(id);
      _products.removeWhere((p) => p.id == id);
      _batches.remove(id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<List<StockEntry>> getStockHistory(int productId) async {
    return _db.getStockEntries(productId: productId);
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

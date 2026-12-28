import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show Transaction;
import '../constants.dart';
import '../database/database_helper.dart';
import '../models/product.dart';
import '../utils/formatters.dart';
import '../models/receivable.dart';
import '../models/receivable_payment.dart';
import '../models/stock_adjustment.dart';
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

  /// All of the product's batches, emptied ones included, oldest first.
  List<StockBatch> allBatchesFor(int productId) =>
      _batches[productId] ?? const [];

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

  /// The product restocking [product] at [purchasePrice] adds to: itself
  /// when it is bought at that price, else one of its variants bought at it.
  /// The selling price plays no part: a restock at a new selling price alone
  /// updates the product's selling price. Null when a new variant is needed.
  Product? productForPrice(Product product, double purchasePrice) {
    bool matches(Product p) =>
        (p.defaultPurchasePrice - purchasePrice).abs() < 0.005;
    if (matches(product)) return product;
    return _products.firstWhereOrNull(
        (p) => p.rootId == product.rootId && p.isActive && matches(p));
  }

  /// The name offered for a new variant of [product] bought at
  /// [purchasePrice].
  String variantName(Product product, double purchasePrice) {
    final root =
        _products.firstWhereOrNull((p) => p.id == product.rootId) ?? product;
    return '${root.name} (buy ${formatCurrency(purchasePrice)})'.toUpperCase();
  }

  /// Restocks [productId]. Stock at another purchase price than the
  /// product's goes to the variant bought at it (see [productForPrice]), or
  /// to a new variant named [newProductName] (else [variantName]) taking the
  /// product's description and threshold, so each product keeps one
  /// purchase price. The product the stock goes to takes [sellingPrice].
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
      final existing = productForPrice(selected, purchasePrice);
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        var product = existing;
        if (product == null) {
          final name = newProductName?.trim().isNotEmpty == true
              ? newProductName!.trim()
              : variantName(selected, purchasePrice);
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

  /// Undoes a restock (see DatabaseHelper.reverseRestock). Returns why it
  /// could not be, changing nothing, or null when it was. Callers reload the
  /// receivable and cash account providers afterwards.
  Future<String?> undoRestock(int entryId) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw
          .transaction((txn) => DatabaseHelper.reverseRestock(txn, entryId));
      await _fetch();
      notifyListeners();
      return null;
    } on RestockUndoException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('Could not undo the restock: $e');
      return 'The restock could not be undone.';
    }
  }

  /// Every restock and initial stock, latest first.
  Future<List<StockEntry>> getRestocks() => _db.getStockEntries();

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

  /// Adds [quantity] pieces to the product's stock by hand, or takes them out
  /// when negative, for [reason] (a key of [kStockIncreaseReasons] or
  /// [kStockDecreaseReasons]), and records the adjustment. Stock goes to or
  /// comes from [batchId]; when null, stock taken out comes from the oldest
  /// batch first and stock added goes to the batch at the product's purchase
  /// price. No account is touched. Fails, saving nothing, when more is taken
  /// out than there is.
  Future<bool> adjustStock({
    required int productId,
    required int quantity,
    required String reason,
    int? batchId,
    String? note,
    DateTime? date,
  }) async {
    try {
      if (quantity == 0) throw ArgumentError('Enter a quantity');
      final product = _products.firstWhere((p) => p.id == productId);
      final when = date ?? DateTime.now();
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        Future<void> record(int? batch, int qty, double unitCost) =>
            txn.insert(
              'stock_adjustments',
              StockAdjustment(
                productId: productId,
                productName: product.name,
                batchId: batch,
                date: when,
                quantity: qty,
                unitCost: unitCost,
                reason: reason,
                note: note,
              ).toMap(),
            );

        if (quantity > 0) {
          var price = product.defaultPurchasePrice;
          if (batchId != null) {
            final rows = await txn.query('stock_batches',
                where: 'id = ? AND product_id = ?',
                whereArgs: [batchId, productId]);
            if (rows.isEmpty) throw StateError('Batch not found');
            price = StockBatch.fromMap(rows.first).purchasePrice;
          }
          final id = await DatabaseHelper.addToBatch(
            txn,
            productId: productId,
            purchasePrice: price,
            quantity: quantity,
          );
          await record(id, quantity, price);
        } else {
          final rows = await txn.query(
            'stock_batches',
            where: batchId != null
                ? 'id = ? AND product_id = ? AND quantity > 0'
                : 'product_id = ? AND quantity > 0',
            whereArgs: batchId != null ? [batchId, productId] : [productId],
            orderBy: 'created_at ASC, id ASC',
          );
          var left = -quantity;
          for (final batch in rows.map(StockBatch.fromMap)) {
            if (left == 0) break;
            final take = batch.quantity < left ? batch.quantity : left;
            await txn.rawUpdate(
              'UPDATE stock_batches SET quantity = quantity - ? WHERE id = ?',
              [take, batch.id],
            );
            await record(batch.id, -take, batch.purchasePrice);
            left -= take;
          }
          if (left > 0) {
            throw StateError('Not enough stock of ${product.name} to remove');
          }
        }
        await txn.rawUpdate(
          'UPDATE products SET quantity_in_pieces = quantity_in_pieces + ? '
          'WHERE id = ?',
          [quantity, productId],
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

  Future<List<StockAdjustment>> getStockAdjustments(int productId) =>
      _db.getStockAdjustments(productId: productId);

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

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show Transaction;
import '../database/database_helper.dart';
import '../models/customer.dart';
import '../models/sale.dart';
import '../models/sale_entry.dart';
import '../models/sale_item.dart';
import '../models/receivable.dart';
import '../utils/pdf_generator.dart';

class SaleProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Sale> _sales = [];
  Map<int, List<SaleItem>> _items = {};
  bool _loading = false;
  String? _error;
  bool _showProfits = false;

  // The choice being saved, if any, for a load meanwhile not to undo it.
  Future<void>? _savingChoice;

  /// Whether the sales screens show profits. Stays as chosen when the app
  /// starts again; hidden at first.
  bool get showProfits => _showProfits;

  Future<void> toggleProfits() async {
    _showProfits = !_showProfits;
    notifyListeners();
    // One already being saved goes on to save this one.
    await (_savingChoice ??= _saveChoice());
  }

  Future<void> _saveChoice() async {
    try {
      bool saved;
      do {
        saved = _showProfits;
        await _db.setShowProfits(saved);
      } while (saved != _showProfits);
    } catch (e) {
      debugPrint('The choice could not be saved: $e');
    } finally {
      _savingChoice = null;
    }
  }

  List<Sale> get sales => _sales;

  /// What was sold in sale [saleId].
  List<SaleItem> itemsOf(int? saleId) => _items[saleId] ?? const [];
  bool get loading => _loading;
  String? get error => _error;

  double get totalRevenue =>
      _sales.fold(0, (sum, s) => sum + s.totalAmount);

  /// The part of revenue paid at the time of sale, by any method.
  double get cashRevenue => _sales.fold(0, (sum, s) => sum + s.paidAmount);

  double get debtRevenue => _sales.fold(0, (sum, s) => sum + s.debtAmount);

  Future<void> load({DateTime? from, DateTime? to}) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final sales = await _db.getSales(from: from, to: to);
      _items = await _db.getItemsBySale();
      final showProfits = await _db.getShowProfits();
      // One made meanwhile is newer than what was read.
      if (_savingChoice == null) _showProfits = showProfits;
      _sales = sales;
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<List<Customer>> getCustomers() => _db.getCustomers();

  /// Records the sale, takes each item's pieces out of its batch, opens a
  /// receivable, due on [debtDueDate], for any debt and deposits each paid
  /// part into an account of its method — the one in [accountIds] for that
  /// method, else the first.
  /// A named customer is linked, and added when new. Fails, saving nothing,
  /// when a batch no longer holds enough stock or the parts do not add up to
  /// the total. Callers reload the product, cash account and receivable
  /// providers afterwards.
  Future<int?> createSale({
    required Sale sale,
    required List<SaleItem> items,
    Map<String, int> accountIds = const {},
    DateTime? debtDueDate,
  }) async {
    try {
      _checkParts(sale);
      final dbRaw = await _db.database;
      late int saleId;
      await dbRaw.transaction((txn) async {
        saleId = await _writeSale(
            txn, sale, items, accountIds, debtDueDate);
      });
      await load();
      return saleId;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Why the sale cannot be edited, or null when it can. A sale whose debt
  /// has repayments cannot, nor one with items from before price batches or
  /// from a product or batch since deleted: the edit could not put their
  /// stock back where it came from.
  Future<String?> editBlockReason(int saleId) async {
    final db = await _db.database;
    final repaid = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM receivable_payments rp '
      'JOIN receivables r ON r.id = rp.receivable_id WHERE r.sale_id = ?',
      [saleId],
    );
    if (((repaid.first['n'] as num?) ?? 0) > 0) {
      return 'The customer has already repaid part of this sale\'s debt. '
          'Remove those repayments from the debt first, then edit the sale.';
    }
    final orphans = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM sale_items si '
      'LEFT JOIN stock_batches b ON b.id = si.batch_id '
      'WHERE si.sale_id = ? AND b.id IS NULL',
      [saleId],
    );
    if (((orphans.first['n'] as num?) ?? 0) > 0) {
      return 'This sale has items recorded before stock was tracked by '
          'purchase price, or from a deleted product. Delete it and record '
          'it again instead.';
    }
    return null;
  }

  /// The account each method of the sale's payment went into, so an edit
  /// can offer the same ones.
  Future<Map<String, int>> getSaleAccountIds(int saleId) async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      'SELECT a.type AS type, t.account_id AS account_id '
      'FROM cash_transactions t JOIN cash_accounts a ON a.id = t.account_id '
      'WHERE t.sale_id = ?',
      [saleId],
    );
    return {
      for (final r in rows) r['type'] as String: r['account_id'] as int,
    };
  }

  /// Replaces sale [saleId] with [sale] and [items], keeping its number: the
  /// old sale is undone as [deleteSale] does, then the new one recorded as
  /// [createSale] does, all at once. Fails, changing nothing, when
  /// [editBlockReason] gives a reason or the new sale could not be created.
  /// Callers reload the product, cash account and receivable providers
  /// afterwards.
  Future<bool> updateSale({
    required int saleId,
    required Sale sale,
    required List<SaleItem> items,
    Map<String, int> accountIds = const {},
    DateTime? debtDueDate,
  }) async {
    try {
      _checkParts(sale);
      final blocked = await editBlockReason(saleId);
      if (blocked != null) throw StateError(blocked);
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        final old = (await txn.query('sale_items',
                where: 'sale_id = ?', whereArgs: [saleId]))
            .map(SaleItem.fromMap)
            .toList();
        final before = {
          for (final r in await txn.query('cash_accounts',
              columns: ['id', 'name', 'balance']))
            r['id'] as int: r,
        };
        // The old payments come out before the new ones go in, so an
        // account may dip below zero in between: an unchanged payment must
        // not fail because its money has since been spent. Only the end
        // result is checked.
        await _undoSale(txn, saleId, old, checkFunds: false);
        await _writeSale(
            txn, sale.copyWith(id: saleId), items, accountIds, debtDueDate);
        for (final r in await txn.query('cash_accounts',
            columns: ['id', 'balance'])) {
          final balance = (r['balance'] as num).toDouble();
          final was = before[r['id']];
          if (balance >= -0.005 || was == null) continue;
          final had = (was['balance'] as num).toDouble();
          throw InsufficientFundsException(
              was['name'] as String, had, had - balance);
        }
      });
      await load();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Deletes the sale, returns its pieces to the batches they came from and
  /// takes its payments back out of their accounts. Callers reload the
  /// product and cash account providers afterwards.
  Future<bool> deleteSale(int saleId) async {
    try {
      final items = await _db.getSaleItems(saleId);
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) => _undoSale(txn, saleId, items));
      _sales.removeWhere((s) => s.id == saleId);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  static void _checkParts(Sale sale) {
    final settled =
        sale.debtAmount + sale.cashAmount + sale.momoAmount + sale.bankAmount;
    if (sale.debtAmount < 0 ||
        sale.cashAmount < 0 ||
        sale.momoAmount < 0 ||
        sale.bankAmount < 0 ||
        (settled - sale.totalAmount).abs() > 0.005) {
      throw ArgumentError('Payment parts do not add up to the total');
    }
  }

  /// Within [txn], records the sale (under its own id when it has one) as
  /// [createSale] describes, and returns its id.
  static Future<int> _writeSale(
    Transaction txn,
    Sale sale,
    List<SaleItem> items,
    Map<String, int> accountIds,
    DateTime? debtDueDate,
  ) async {
    var toSave = sale;
    final name = sale.customerName?.trim() ?? '';
    if (name.isNotEmpty) {
      toSave = sale.copyWith(
        customerId: await DatabaseHelper.resolveCustomer(
          txn,
          selectedId: sale.customerId,
          name: name,
          phone: sale.customerPhone,
        ),
      );
    }
    final saleId = await txn.insert('sales', toSave.toMap());

    for (final item in items) {
      if (item.batchId != null) {
        final taken = await txn.rawUpdate(
          'UPDATE stock_batches SET quantity = quantity - ? '
          'WHERE id = ? AND quantity >= ?',
          [item.quantity, item.batchId, item.quantity],
        );
        if (taken == 0) {
          throw StateError('Not enough stock left for ${item.productName}');
        }
      }
      // A fresh row even when the item came from the sale being edited.
      await txn.insert(
          'sale_items', item.copyWith(saleId: saleId).toMap()..remove('id'));
      await txn.rawUpdate(
        'UPDATE products SET quantity_in_pieces = quantity_in_pieces - ? WHERE id = ?',
        [item.quantity, item.productId],
      );
    }

    if (sale.debtAmount > 0) {
      final receivable = Receivable(
        saleId: saleId,
        debtorName: name.isNotEmpty ? name : 'Unknown',
        debtorPhone: sale.customerPhone,
        originalAmount: sale.debtAmount,
        amountPaid: 0,
        balance: sale.debtAmount,
        status: 'open',
        date: sale.date,
        dueDate: debtDueDate,
      );
      await txn.insert('receivables', receivable.toMap());
    }

    for (final (type, amount) in [
      ('cash', sale.cashAmount),
      ('momo', sale.momoAmount),
      ('bank', sale.bankAmount),
    ]) {
      if (amount <= 0) continue;
      await DatabaseHelper.depositPayment(
        txn,
        type: type,
        accountId: accountIds[type],
        amount: amount,
        date: sale.date,
        note: 'Sale #${saleId.toString().padLeft(5, '0')}',
        saleId: saleId,
      );
    }
    return saleId;
  }

  /// Within [txn], deletes the sale and undoes it as [deleteSale] describes.
  static Future<void> _undoSale(
      Transaction txn, int saleId, List<SaleItem> items,
      {bool checkFunds = true}) async {
    for (final item in items) {
      await txn.rawUpdate(
        'UPDATE products SET quantity_in_pieces = quantity_in_pieces + ? WHERE id = ?',
        [item.quantity, item.productId],
      );
      final restored = item.batchId == null
          ? 0
          : await txn.rawUpdate(
              'UPDATE stock_batches SET quantity = quantity + ? WHERE id = ?',
              [item.quantity, item.batchId],
            );
      // Older sales have no batch, so their pieces go back to the batch
      // at the cost they were sold at.
      if (restored == 0) {
        final cost = item.unitCost ??
            (await txn.query(
              'products',
              columns: ['default_purchase_price'],
              where: 'id = ?',
              whereArgs: [item.productId],
            ))
                .map((r) => (r['default_purchase_price'] as num).toDouble())
                .firstOrNull ??
            0;
        await DatabaseHelper.addToBatch(
          txn,
          productId: item.productId,
          purchasePrice: cost,
          quantity: item.quantity,
        );
      }
    }
    await DatabaseHelper.reverseSalePayments(txn, saleId,
        checkFunds: checkFunds);
    // Clean up receivable payments before deleting the receivable
    final receivableRows = await txn.query(
      'receivables',
      columns: ['id'],
      where: 'sale_id = ?',
      whereArgs: [saleId],
    );
    for (final row in receivableRows) {
      await txn.delete(
        'receivable_payments',
        where: 'receivable_id = ?',
        whereArgs: [row['id']],
      );
    }
    await txn.delete('receivables', where: 'sale_id = ?', whereArgs: [saleId]);
    await txn.delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
    await txn.delete('sales', where: 'id = ?', whereArgs: [saleId]);
  }

  Future<List<SaleItem>> getSaleItems(int saleId) async {
    return _db.getSaleItems(saleId);
  }

  Future<Uint8List?> generateInvoicePdf(int saleId) async {
    try {
      final sale = await _db.getSale(saleId);
      if (sale == null) return null;
      final items = await _db.getSaleItems(saleId);
      final debt =
          sale.isDebt ? await _db.getReceivableBySaleId(saleId) : null;
      return await PdfGenerator.generateInvoice(
          SaleEntry(sale, items: items, debt: debt));
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  List<Sale> getTodaySales() {
    final today = DateTime.now();
    return _sales.where((s) {
      return s.date.year == today.year &&
          s.date.month == today.month &&
          s.date.day == today.day;
    }).toList();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

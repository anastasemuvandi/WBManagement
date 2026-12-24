import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/customer.dart';
import '../models/sale.dart';
import '../models/sale_item.dart';
import '../models/receivable.dart';
import '../utils/pdf_generator.dart';

class SaleProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Sale> _sales = [];
  bool _loading = false;
  String? _error;

  List<Sale> get sales => _sales;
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
      _sales = await _db.getSales(from: from, to: to);
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<List<Customer>> getCustomers() => _db.getCustomers();

  /// Records the sale, takes each item's pieces out of its batch, opens a
  /// receivable for any debt and deposits each paid part into an account of
  /// its method — the one in [accountIds] for that method, else the first.
  /// A named customer is linked, and added when new. Fails, saving nothing,
  /// when a batch no longer holds enough stock or the parts do not add up to
  /// the total. Callers reload the product, cash account and receivable
  /// providers afterwards.
  Future<int?> createSale({
    required Sale sale,
    required List<SaleItem> items,
    Map<String, int> accountIds = const {},
  }) async {
    try {
      final settled = sale.debtAmount +
          sale.cashAmount +
          sale.momoAmount +
          sale.bankAmount;
      if (sale.debtAmount < 0 ||
          sale.cashAmount < 0 ||
          sale.momoAmount < 0 ||
          sale.bankAmount < 0 ||
          (settled - sale.totalAmount).abs() > 0.005) {
        throw ArgumentError('Payment parts do not add up to the total');
      }

      final db = DatabaseHelper();
      final dbRaw = await db.database;

      int saleId = -1;

      await dbRaw.transaction((txn) async {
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
        saleId = await txn.insert('sales', toSave.toMap());

        for (final item in items) {
          if (item.batchId != null) {
            final taken = await txn.rawUpdate(
              'UPDATE stock_batches SET quantity = quantity - ? '
              'WHERE id = ? AND quantity >= ?',
              [item.quantity, item.batchId, item.quantity],
            );
            if (taken == 0) {
              throw StateError(
                  'Not enough stock left for ${item.productName}');
            }
          }
          await txn.insert(
              'sale_items', item.copyWith(saleId: saleId).toMap());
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
      });

      await load();
      return saleId;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Deletes the sale, returns its pieces to the batches they came from and
  /// takes its payments back out of their accounts. Callers reload the
  /// product and cash account providers afterwards.
  Future<bool> deleteSale(int saleId) async {
    try {
      final items = await _db.getSaleItems(saleId);
      final dbRaw = await _db.database;

      await dbRaw.transaction((txn) async {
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
        await DatabaseHelper.reverseSalePayments(txn, saleId);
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
        await txn
            .delete('receivables', where: 'sale_id = ?', whereArgs: [saleId]);
        await txn
            .delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
        await txn.delete('sales', where: 'id = ?', whereArgs: [saleId]);
      });

      _sales.removeWhere((s) => s.id == saleId);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<List<SaleItem>> getSaleItems(int saleId) async {
    return _db.getSaleItems(saleId);
  }

  Future<Uint8List?> generateInvoicePdf(int saleId) async {
    try {
      final sale = await _db.getSale(saleId);
      if (sale == null) return null;
      final items = await _db.getSaleItems(saleId);
      return PdfGenerator.generateInvoice(sale, items);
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

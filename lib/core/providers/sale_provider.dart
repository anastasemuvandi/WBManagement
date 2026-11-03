import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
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

  double get cashRevenue => _sales
      .where((s) => s.isCash)
      .fold(0, (sum, s) => sum + s.totalAmount);

  double get debtRevenue => _sales
      .where((s) => s.isDebt)
      .fold(0, (sum, s) => sum + s.totalAmount);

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

  /// Records the sale and takes each item's pieces out of its batch. Fails,
  /// saving nothing, when a batch no longer holds enough stock. Callers reload
  /// the product provider afterwards to pick up the new quantities.
  Future<int?> createSale({
    required Sale sale,
    required List<SaleItem> items,
  }) async {
    try {
      final db = DatabaseHelper();
      final dbRaw = await db.database;

      int saleId = -1;

      await dbRaw.transaction((txn) async {
        saleId = await txn.insert('sales', sale.toMap());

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

        if (sale.isDebt) {
          final receivable = Receivable(
            saleId: saleId,
            debtorName: sale.customerName ?? 'Unknown',
            originalAmount: sale.totalAmount,
            amountPaid: 0,
            balance: sale.totalAmount,
            status: 'open',
            date: sale.date,
          );
          await txn.insert('receivables', receivable.toMap());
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

  /// Deletes the sale and returns its pieces to the batches they came from.
  /// Callers reload the product provider afterwards.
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

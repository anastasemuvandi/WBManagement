import 'dart:io';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/product.dart';
import '../models/sale.dart';
import '../models/sale_item.dart';
import '../models/expense.dart';
import '../models/receivable.dart';
import '../models/payable.dart';
import '../models/asset.dart';
import 'formatters.dart';

class CsvExporter {
  static Future<void> _shareFile(
      String filename, List<List<dynamic>> rows) async {
    final csv = const ListToCsvConverter().convert(rows);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsString(csv);
    await Share.shareXFiles([XFile(file.path)], subject: filename);
  }

  static Future<void> exportProducts(List<Product> products) async {
    final rows = <List<dynamic>>[
      [
        'ID', 'Name', 'Description', 'Purchase Price (RWF)',
        'Selling Price (RWF)', 'Stock (pcs)', 'Low Stock Threshold', 'Status'
      ],
      ...products.map((p) => [
            p.id, p.name, p.description ?? '',
            p.defaultPurchasePrice, p.defaultSellingPrice,
            p.quantityInPieces, p.lowStockThreshold, p.status,
          ]),
    ];
    await _shareFile('products_${_stamp()}.csv', rows);
  }

  static Future<void> exportSales(
      List<Sale> sales, Map<int, List<SaleItem>> itemsMap) async {
    final rows = <List<dynamic>>[
      [
        'Sale ID', 'Date', 'Customer', 'Phone', 'Payment Type',
        'Total (RWF)', 'Cash (RWF)', 'MoMo (RWF)', 'Bank (RWF)', 'Debt (RWF)',
        'Product', 'Qty', 'Unit Price (RWF)', 'Line Total (RWF)'
      ],
    ];
    for (final sale in sales) {
      final items = itemsMap[sale.id] ?? [];
      if (items.isEmpty) {
        rows.add([
          sale.id, formatDate(sale.date), sale.customerName ?? '',
          sale.customerPhone ?? '', sale.paymentType, sale.totalAmount,
          sale.cashAmount, sale.momoAmount, sale.bankAmount, sale.debtAmount,
          '', '', '', '',
        ]);
      } else {
        for (final item in items) {
          rows.add([
            sale.id, formatDate(sale.date), sale.customerName ?? '',
            sale.customerPhone ?? '', sale.paymentType, sale.totalAmount,
            sale.cashAmount, sale.momoAmount, sale.bankAmount, sale.debtAmount,
            item.productName, item.quantity, item.unitPrice, item.lineTotal,
          ]);
        }
      }
    }
    await _shareFile('sales_${_stamp()}.csv', rows);
  }

  static Future<void> exportExpenses(List<Expense> expenses) async {
    final rows = <List<dynamic>>[
      ['ID', 'Date', 'Category', 'Type', 'Amount (RWF)', 'Note'],
      ...expenses.map((e) => [
            e.id, formatDate(e.date), e.category, e.type, e.amount,
            e.note ?? '',
          ]),
    ];
    await _shareFile('expenses_${_stamp()}.csv', rows);
  }

  static Future<void> exportReceivables(List<Receivable> receivables) async {
    final rows = <List<dynamic>>[
      [
        'ID', 'Date', 'Debtor', 'Original Amount (RWF)',
        'Paid (RWF)', 'Balance (RWF)', 'Status', 'Due Date'
      ],
      ...receivables.map((r) => [
            r.id, formatDate(r.date), r.debtorName, r.originalAmount,
            r.amountPaid, r.balance, r.status,
            r.dueDate == null ? '' : formatDate(r.dueDate!),
          ]),
    ];
    await _shareFile('receivables_${_stamp()}.csv', rows);
  }

  static Future<void> exportPayables(List<Payable> payables) async {
    final rows = <List<dynamic>>[
      [
        'ID', 'Date', 'Creditor', 'Reason', 'Description', 'Original Amount (RWF)',
        'Paid (RWF)', 'Balance (RWF)', 'Status', 'Due Date'
      ],
      ...payables.map((p) => [
            p.id, formatDate(p.dateIncurred), p.creditorName, p.reasonLabel,
            p.description ?? '', p.originalAmount, p.amountPaid,
            p.balance, p.status,
            p.dueDate == null ? '' : formatDate(p.dueDate!),
          ]),
    ];
    await _shareFile('payables_${_stamp()}.csv', rows);
  }

  static Future<void> exportAssets(List<Asset> assets) async {
    final rows = <List<dynamic>>[
      [
        'ID', 'Name', 'Category', 'Purchase Date', 'Purchase Cost (RWF)',
        'Current Value (RWF)', 'Depreciation Rate (%)', 'Status', 'Note'
      ],
      ...assets.map((a) => [
            a.id, a.name, a.category, formatDate(a.purchaseDate),
            a.purchaseCost, a.currentValue,
            a.depreciationRate ?? '', a.status, a.note ?? '',
          ]),
    ];
    await _shareFile('assets_${_stamp()}.csv', rows);
  }

  static String _stamp() {
    final now = DateTime.now();
    return '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  }
}

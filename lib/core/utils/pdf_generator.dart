import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/sale_entry.dart';
import '../constants.dart';
import '../models/business_year.dart';
import '../models/target_change.dart';
import '../models/year_closing.dart';
import 'closing_report.dart';
import 'formatters.dart';

class PdfGenerator {
  /// How the sale is paid as of now, repayments of its debt included.
  static List<(String, String)> invoicePayment(SaleEntry entry) {
    final sale = entry.sale;
    final due = entry.debt?.dueDate;
    return [
      ('Payment:',
          entry.isDebtPaid ? 'Debt fully paid' : sale.paymentMethodsLabel),
      if (!entry.isSettled) ...[
        if (entry.received > 0) ...[
          ('Paid:', formatCurrency(entry.received)),
          ('Balance due:', formatCurrency(entry.owed)),
        ],
        if (due != null) ('Pay by:', formatDate(due)),
      ],
    ];
  }

  static Future<Uint8List> generateInvoice(SaleEntry entry) async {
    final sale = entry.sale;
    final items = entry.items;
    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        kAppName,
                        style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        'Wood & Lumber Yard',
                        style: const pw.TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'INVOICE',
                        style: pw.TextStyle(
                          fontSize: 24,
                          fontWeight: pw.FontWeight.bold,
                          color: const PdfColor.fromInt(0xFF6D4C41),
                        ),
                      ),
                      pw.Text(
                        '#${sale.id?.toString().padLeft(5, '0') ?? '00001'}',
                        style: const pw.TextStyle(fontSize: 14),
                      ),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 20),
              pw.Divider(),
              pw.SizedBox(height: 12),

              // Invoice details
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Bill To:',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      pw.Text(sale.customerName?.isNotEmpty == true
                          ? sale.customerName!
                          : 'Walk-in Customer'),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      _infoRow('Date:', formatDate(sale.date)),
                      for (final (label, value) in invoicePayment(entry))
                        _infoRow(label, value),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 20),

              // Items table
              pw.Table(
                border: pw.TableBorder.all(
                  color: const PdfColor.fromInt(0xFFCCCCCC),
                  width: 0.5,
                ),
                columnWidths: {
                  0: const pw.FlexColumnWidth(4),
                  1: const pw.FlexColumnWidth(1.5),
                  2: const pw.FlexColumnWidth(2),
                  3: const pw.FlexColumnWidth(2),
                },
                children: [
                  // Table header
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColor.fromInt(0xFF6D4C41),
                    ),
                    children: [
                      _tableHeader('Description'),
                      _tableHeader('Qty', align: pw.TextAlign.center),
                      _tableHeader('Unit Price', align: pw.TextAlign.right),
                      _tableHeader('Total', align: pw.TextAlign.right),
                    ],
                  ),
                  // Items
                  ...items.map(
                    (item) => pw.TableRow(
                      children: [
                        _tableCell(item.productName),
                        _tableCell(
                          item.quantity.toString(),
                          align: pw.TextAlign.center,
                        ),
                        _tableCell(
                          formatCurrency(item.unitPrice),
                          align: pw.TextAlign.right,
                        ),
                        _tableCell(
                          formatCurrency(item.lineTotal),
                          align: pw.TextAlign.right,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 12),

              // Totals
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Container(
                  width: 220,
                  child: pw.Column(
                    children: [
                      pw.Divider(),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('TOTAL',
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold,
                                  fontSize: 14)),
                          pw.Text(
                            formatCurrency(sale.totalAmount),
                            style: pw.TextStyle(
                                fontWeight: pw.FontWeight.bold, fontSize: 14),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(height: 30),

              // Notes
              if (sale.notes != null && sale.notes!.isNotEmpty) ...[
                pw.Text('Notes:',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text(sale.notes!),
                pw.SizedBox(height: 20),
              ],

              // Footer
              pw.Spacer(),
              pw.Divider(),
              pw.Center(
                child: pw.Text(
                  'Thank you for your business! — $kAppName',
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  /// The report of a closed business year.
  static Future<Uint8List> generateYearClosing(
      BusinessYear year, YearClosing closing, List<TargetChange> changes) {
    final pdf = pw.Document();
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => [
        pw.Text(kAppName,
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('Business year ${yearLabel(year)}',
            style: const pw.TextStyle(fontSize: 14)),
        pw.Text('Closed on ${formatDate(closing.closedAt)}',
            style: const pw.TextStyle(fontSize: 10)),
        for (final section in closingReport(year, closing, changes)) ...[
          pw.SizedBox(height: 16),
          pw.Text(section.title,
              style:
                  pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.Divider(),
          for (final (label, value) in section.rows)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                      child: pw.Text(label,
                          style: const pw.TextStyle(fontSize: 11))),
                  pw.Text(value, style: const pw.TextStyle(fontSize: 11)),
                ],
              ),
            ),
        ],
      ],
    ));
    return pdf.save();
  }

  static pw.Widget _infoRow(String label, String value) {
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Text('$label ',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
        pw.Text(value, style: const pw.TextStyle(fontSize: 10)),
      ],
    );
  }

  static pw.Widget _tableHeader(String text,
      {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          color: PdfColors.white,
          fontWeight: pw.FontWeight.bold,
          fontSize: 10,
        ),
      ),
    );
  }

  static pw.Widget _tableCell(String text,
      {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: pw.Text(text, textAlign: align, style: const pw.TextStyle(fontSize: 10)),
    );
  }
}

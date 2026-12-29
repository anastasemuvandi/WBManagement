import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../../../core/models/sale.dart';
import '../../../core/models/sale_entry.dart';
import '../../../core/models/sale_item.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/due_date.dart';
import '../../widgets/profit.dart';
import '../../widgets/sale_status.dart';
import 'create_sale_screen.dart';

class SaleDetailScreen extends StatefulWidget {
  final int saleId;

  const SaleDetailScreen({super.key, required this.saleId});

  @override
  State<SaleDetailScreen> createState() => _SaleDetailScreenState();
}

class _SaleDetailScreenState extends State<SaleDetailScreen> {
  Sale? _sale;
  List<SaleItem> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final provider = context.read<SaleProvider>();
    final items = await provider.getSaleItems(widget.saleId);
    final sale = provider.sales.firstWhere(
      (s) => s.id == widget.saleId,
      orElse: () => Sale(
        id: widget.saleId,
        date: DateTime.now(),
        paymentType: 'cash',
        totalAmount: 0,
      ),
    );
    if (mounted) {
      setState(() {
        _sale = sale;
        _items = items;
        _loading = false;
      });
    }
  }

  Future<void> _printInvoice() async {
    final pdf = await context.read<SaleProvider>().generateInvoicePdf(widget.saleId);
    if (pdf == null || !mounted) return;
    await Printing.layoutPdf(
      onLayout: (_) => Future.value(pdf),
      name: 'Invoice_${widget.saleId}',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final sale = _sale!;
    final showProfit =
        context.select<SaleProvider, bool>((p) => p.showProfits);
    final entry = SaleEntry(sale,
        items: _items,
        debt: context
            .watch<ReceivableProvider>()
            .receivables
            .firstWhereOrNull((r) => r.saleId == sale.id));

    return Scaffold(
      appBar: AppBar(
        title: Text('Invoice #${sale.id?.toString().padLeft(5, '0')}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit Sale',
            onPressed: () async {
              if (await openSaleEditor(context, sale)) _load();
            },
          ),
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Print / Share Invoice',
            onPressed: _printInvoice,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Sale summary card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _detail('Date', formatDate(sale.date)),
                      _detail(
                        'Payment',
                        saleStatusLabel(entry),
                        valueColor: saleStatusColor(entry),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _detail(
                        'Customer',
                        sale.customerName?.isNotEmpty == true
                            ? [
                                sale.customerName!,
                                if (sale.customerPhone != null)
                                  sale.customerPhone!,
                              ].join('\n')
                            : 'Walk-in',
                      ),
                      _detail(
                        'Total',
                        formatCurrency(sale.totalAmount),
                        valueColor: AppTheme.primaryColor,
                        bold: true,
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  for (final (label, amount, color) in [
                    ('Cash', sale.cashAmount, AppTheme.cashColor),
                    ('MoMo', sale.momoAmount, AppTheme.cashColor),
                    ('Bank', sale.bankAmount, AppTheme.cashColor),
                    entry.isDebtPaid
                        ? (
                            'Debt (fully paid)',
                            sale.debtAmount,
                            AppTheme.cashColor
                          )
                        : ('Debt', sale.debtAmount, AppTheme.debtColor),
                  ])
                    if (amount > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(label,
                                style: TextStyle(color: Colors.grey.shade600)),
                            Text(formatCurrency(amount),
                                style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                  if (sale.notes != null) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        const Icon(Icons.note_outlined,
                            size: 16, color: Colors.grey),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            sale.notes!,
                            style: const TextStyle(color: Colors.grey),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // If debt: show receivable status
          if (sale.isDebt) _ReceivableStatus(saleId: sale.id!),

          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'ITEMS',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.grey.shade600,
                        letterSpacing: 0.5,
                      ),
                ),
              ),
              const ProfitButton(),
            ],
          ),
          const SizedBox(height: 8),

          Card(
            child: Column(
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: 0.08),
                    borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(12)),
                  ),
                  child: const Row(
                    children: [
                      Expanded(
                          flex: 4,
                          child: Text('Product',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12))),
                      Expanded(
                          flex: 1,
                          child: Text('Qty',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12))),
                      Expanded(
                          flex: 2,
                          child: Text('Price',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12))),
                      Expanded(
                          flex: 2,
                          child: Text('Total',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12))),
                    ],
                  ),
                ),
                ..._items.asMap().entries.map((row) {
                  final i = row.key;
                  final item = row.value;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(item.productName,
                                        style:
                                            const TextStyle(fontSize: 13)),
                                    if (showProfit) ProfitText(item.profit),
                                  ],
                                )),
                            Expanded(
                              flex: 1,
                              child: Text(
                                item.quantity.toString(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                formatCurrency(item.unitPrice),
                                textAlign: TextAlign.right,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                formatCurrency(item.lineTotal),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i < _items.length - 1)
                        const Divider(height: 1),
                    ],
                  );
                }),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F5F5),
                    borderRadius:
                        BorderRadius.vertical(bottom: Radius.circular(12)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Text('TOTAL',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(width: 24),
                          Flexible(
                            child: Text(
                              formatCurrency(sale.totalAmount),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: AppTheme.primaryColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (showProfit) ...[
                        const SizedBox(height: 6),
                        ProfitText(entry.profit, fontSize: 14),
                        Text('Gross, before expenses',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _printInvoice,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Print / Share Invoice'),
          ),
        ],
      ),
    );
  }

  Widget _detail(String label, String value,
      {Color? valueColor, bool bold = false}) {
    // Goes over two lines where it does not fit beside the other one.
    return Flexible(
        child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                color: Colors.grey.shade500,
                fontSize: 11,
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            fontSize: bold ? 16 : 14,
          ),
        ),
      ],
    ));
  }
}

class _ReceivableStatus extends StatelessWidget {
  final int saleId;

  const _ReceivableStatus({required this.saleId});

  @override
  Widget build(BuildContext context) {
    return Consumer<ReceivableProvider>(
      builder: (context, provider, _) {
        try {
          final r =
              provider.receivables.firstWhere((r) => r.saleId == saleId);
          return Card(
            color: r.isPaid
                ? AppTheme.cashColor.withValues(alpha: 0.08)
                : AppTheme.debtColor.withValues(alpha: 0.08),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    r.isPaid
                        ? Icons.check_circle_outline
                        : Icons.pending_outlined,
                    color: r.isPaid
                        ? AppTheme.cashColor
                        : AppTheme.debtColor,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.isPaid
                              ? 'Debt fully paid'
                              : 'Outstanding: ${formatCurrency(r.balance)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: r.isPaid
                                ? AppTheme.cashColor
                                : AppTheme.debtColor,
                          ),
                        ),
                        if (!r.isPaid)
                          Text(
                            'Paid: ${formatCurrency(r.amountPaid)} / ${formatCurrency(r.originalAmount)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        DueDateText(dueDate: r.dueDate, daysLeft: r.daysLeft),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        } catch (_) {
          return const SizedBox.shrink();
        }
      },
    );
  }
}

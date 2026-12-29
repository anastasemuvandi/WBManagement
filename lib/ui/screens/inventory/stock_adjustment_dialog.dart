import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/constants.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/product.dart';
import '../../../core/models/stock_adjustment.dart';
import '../../../core/models/stock_batch.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/closed_year.dart';

/// Adds pieces to [product]'s stock or takes them out by hand, for a reason
/// that is neither a restock nor a sale (stock stolen, damaged, found in a
/// count...), and records why. Returns whether stock was adjusted.
Future<bool> showStockAdjustmentDialog(
  BuildContext context, {
  required Product product,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _StockAdjustmentDialog(product: product),
  );
  if (ok == true && context.mounted) {
    context.read<DashboardProvider>().load();
  }
  return ok == true;
}

// A widget of its own so its controllers outlive the closing animation,
// which still draws the fields after the dialog is popped.
class _StockAdjustmentDialog extends StatefulWidget {
  final Product product;

  const _StockAdjustmentDialog({required this.product});

  @override
  State<_StockAdjustmentDialog> createState() => _StockAdjustmentDialogState();
}

class _StockAdjustmentDialogState extends State<_StockAdjustmentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  // Taking stock out (theft, damage) is the usual case.
  bool _increase = false;
  late String _reason = _reasons.keys.first;
  int? _batchId;
  DateTime _date = DateTime.now();
  bool _saving = false;
  late final Future<List<StockAdjustment>> _history =
      context.read<ProductProvider>().getStockAdjustments(widget.product.id!);

  Map<String, String> get _reasons =>
      _increase ? kStockIncreaseReasons : kStockDecreaseReasons;

  List<StockBatch> get _batches =>
      context.read<ProductProvider>().batchesFor(widget.product.id!);

  StockBatch? get _batch {
    final batches = _batches;
    if (batches.isEmpty) return null;
    return batches.firstWhere((b) => b.id == _batchId,
        orElse: () => batches.first);
  }

  /// The most that can be taken out: the chosen batch's stock.
  int get _available => _batch?.quantity ?? 0;

  int get _qty => int.tryParse(_qtyCtrl.text.trim()) ?? 0;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!await confirmClosedYear(context, [_date]) || !mounted) return;
    setState(() => _saving = true);
    final note = _noteCtrl.text.trim();
    final provider = context.read<ProductProvider>();
    final ok = await provider.adjustStock(
      productId: widget.product.id!,
      quantity: _increase ? _qty : -_qty,
      batchId: _batch?.id,
      reason: _reason,
      note: note.isEmpty ? null : note,
      date: _date,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not adjust the stock')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final batches = _batches;
    final batch = _batch;
    final unitCost = batch?.purchasePrice ?? product.defaultPurchasePrice;
    final after = product.quantityInPieces + (_increase ? _qty : -_qty);
    final color = _increase ? AppTheme.cashColor : AppTheme.debtColor;

    return AlertDialog(
      title: Text('Adjust ${product.name}'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('In stock: ${product.quantityInPieces} pcs'),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Remove'),
                    icon: Icon(Icons.remove),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Add'),
                    icon: Icon(Icons.add),
                  ),
                ],
                selected: {_increase},
                onSelectionChanged: (s) => setState(() {
                  _increase = s.first;
                  _reason = _reasons.keys.first;
                }),
              ),
              if (batches.length > 1) ...[
                const SizedBox(height: 12),
                // Stock bought at different prices is valued apart, so say
                // which of it changed.
                DropdownButtonFormField<int>(
                  initialValue: batch!.id,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Stock bought at'),
                  items: [
                    for (final b in batches)
                      DropdownMenuItem(
                        value: b.id,
                        child: Text(
                            '${formatCurrency(b.purchasePrice)}  ·  ${b.quantity} pcs'),
                      ),
                  ],
                  onChanged: (id) => setState(() {
                    _batchId = id;
                    _formKey.currentState!.validate();
                  }),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _qtyCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText:
                      _increase ? 'Pieces to add *' : 'Pieces to remove *',
                  suffixText: 'pcs',
                ),
                validator: (v) {
                  final qty = int.tryParse((v ?? '').trim()) ?? 0;
                  if (qty <= 0) return 'Enter a quantity greater than 0';
                  if (!_increase && qty > _available) {
                    return 'Only $_available pcs in stock';
                  }
                  return null;
                },
                onChanged: (_) => setState(() {}),
              ),
              if (_qty > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text.rich(
                    TextSpan(
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      children: [
                        const TextSpan(text: 'Stock after: '),
                        TextSpan(
                          text: '$after pcs',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: after < 0 ? AppTheme.debtColor : color,
                          ),
                        ),
                        TextSpan(
                            text: '  ·  Value ${_increase ? '+' : '-'}'
                                '${formatCurrency(_qty * unitCost)}'),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                // Keyed by direction so switching resets the shown reason.
                key: ValueKey(_increase),
                initialValue: _reason,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Reason *'),
                items: [
                  for (final e in _reasons.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (r) => setState(() => _reason = r!),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _noteCtrl,
                decoration: InputDecoration(
                  labelText:
                      _reason == 'other' ? 'Details *' : 'Details (optional)',
                ),
                // "Other" says nothing by itself, so it needs the details.
                validator: (v) => _reason == 'other' && (v ?? '').trim().isEmpty
                    ? 'Say why the stock changed'
                    : null,
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
                borderRadius: BorderRadius.circular(8),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    prefixIcon: Icon(Icons.calendar_today_outlined),
                    isDense: true,
                  ),
                  child: Text(formatDate(_date)),
                ),
              ),
              FutureBuilder<List<StockAdjustment>>(
                future: _history,
                builder: (context, snap) {
                  final past = snap.data ?? const [];
                  if (past.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 16),
                      Text('RECENT ADJUSTMENTS',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade600)),
                      const SizedBox(height: 4),
                      for (final a in past.take(5)) _HistoryLine(a),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text(_increase ? 'Add Stock' : 'Remove Stock'),
        ),
      ],
    );
  }
}

class _HistoryLine extends StatelessWidget {
  final StockAdjustment adjustment;

  const _HistoryLine(this.adjustment);

  @override
  Widget build(BuildContext context) {
    final a = adjustment;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        '${formatDate(a.date)}  ${a.isIncrease ? '+' : ''}${a.quantity} pcs  '
        '·  ${a.reasonLabel}${a.note != null ? ' (${a.note})' : ''}',
        style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
      ),
    );
  }
}

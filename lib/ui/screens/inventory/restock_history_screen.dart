import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/stock_entry.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/empty_state.dart';

/// All restocks, or only [entryId], each of which can be undone.
class RestockHistoryScreen extends StatefulWidget {
  final int? entryId;

  const RestockHistoryScreen({super.key, this.entryId});

  @override
  State<RestockHistoryScreen> createState() => _RestockHistoryScreenState();
}

class _RestockHistoryScreenState extends State<RestockHistoryScreen> {
  List<StockEntry>? _entries;
  bool _undoing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await context.read<ProductProvider>().getRestocks();
    if (!mounted) return;
    setState(() => _entries = widget.entryId == null
        ? all
        : all.where((e) => e.id == widget.entryId).toList());
  }

  static String _payment(StockEntry e) {
    final parts = [
      if (e.advanceAmount > 0) 'Advance ${formatCurrency(e.advanceAmount)}',
      if (e.cashAmount > 0) 'Cash ${formatCurrency(e.cashAmount)}',
      if (e.momoAmount > 0) 'MoMo ${formatCurrency(e.momoAmount)}',
      if (e.bankAmount > 0) 'Bank ${formatCurrency(e.bankAmount)}',
    ];
    return parts.isEmpty ? 'No payment recorded' : parts.join(' + ');
  }

  Future<void> _undo(StockEntry e) async {
    final paid =
        e.advanceAmount + e.cashAmount + e.momoAmount + e.bankAmount > 0;
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Undo Restock',
      message: '${e.quantity} pcs of ${e.productName} leave the stock'
          '${paid ? ', and what was paid goes back: ${_payment(e)}' : ''}.\n\n'
          'The selling price stays as it is now.',
      confirmLabel: 'Undo Restock',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _undoing = true);
    final problem = await context.read<ProductProvider>().undoRestock(e.id!);
    if (!mounted) return;
    setState(() => _undoing = false);
    if (problem != null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cannot Undo Restock'),
          content: Text(problem),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      return;
    }
    context.read<CashAccountProvider>().load();
    context.read<ReceivableProvider>().load();
    context.read<DashboardProvider>().load();
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Restock undone')));
    if (widget.entryId != null) {
      Navigator.pop(context);
    } else {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.entryId == null ? 'Restock History' : 'Restock')),
      body: entries == null
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
              ? const EmptyState(
                  icon: Icons.history,
                  title: 'No restocks yet',
                  subtitle: 'Stock you add shows up here',
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: entries.length,
                  itemBuilder: (_, i) => _tile(entries[i]),
                ),
    );
  }

  Widget _tile(StockEntry e) {
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e.productName,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
                '${e.quantity} pcs at ${formatCurrency(e.purchasePrice)}'
                '  ·  ${formatDate(e.date)}',
                style: grey),
            Text(_payment(e), style: grey),
            Row(
              children: [
                Expanded(
                  child: Text(
                    formatCurrency(e.totalCost),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _undoing ? null : () => _undo(e),
                  icon: const Icon(Icons.undo, size: 16),
                  label: const Text('Undo'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

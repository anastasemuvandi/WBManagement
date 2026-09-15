import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/payable.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/confirmation_dialog.dart';
import 'payable_detail_screen.dart';

class PayablesScreen extends StatelessWidget {
  const PayablesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<PayableProvider>(
      builder: (context, provider, _) {
        if (provider.loading) {
          return const Center(child: CircularProgressIndicator());
        }

        return Scaffold(
          body: Column(
            children: [
              if (provider.openPayables.isNotEmpty)
                Container(
                  color: AppTheme.debtColor.withValues(alpha: 0.08),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_outlined,
                          size: 16, color: AppTheme.debtColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'You owe: ${formatCurrency(provider.totalOutstanding)} to ${provider.openPayables.length} creditor(s)',
                          style: const TextStyle(
                              color: AppTheme.debtColor,
                              fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: provider.payables.isEmpty
                    ? const EmptyState(
                        icon: Icons.call_made_outlined,
                        title: 'No payables',
                        subtitle: 'Record money owed to suppliers',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: provider.payables.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 4),
                        itemBuilder: (ctx, i) {
                          // Capture the payable now: the provider list is
                          // live, so re-indexing it inside the callbacks can
                          // open — or delete — a different row after a
                          // refresh.
                          final payable = provider.payables[i];
                          return _PayableTile(
                            payable: payable,
                            onTap: payable.id == null
                                ? () {}
                                : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => PayableDetailScreen(
                                          payableId: payable.id!,
                                        ),
                                      ),
                                    ),
                            onDelete: () => _delete(context, payable, provider),
                          );
                        },
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'payable_fab',
            onPressed: () => _showAddDialog(context),
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final creditorCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Payable'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: creditorCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Creditor Name *'),
                  autofocus: true,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Description (optional)'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: amtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'^\d+\.?\d{0,2}'))
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Amount *',
                    suffixText: 'RWF',
                  ),
                ),
                const SizedBox(height: 4),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: selectedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) setDialogState(() => selectedDate = picked);
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Date',
                      prefixIcon: Icon(Icons.calendar_today_outlined),
                      isDense: true,
                    ),
                    child: Text(formatDate(selectedDate)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (creditorCtrl.text.trim().isEmpty) return;
                final amount = double.tryParse(amtCtrl.text) ?? 0;
                if (amount <= 0) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final amount = double.tryParse(amtCtrl.text) ?? 0;
    if (amount <= 0 || creditorCtrl.text.trim().isEmpty) return;

    final payable = Payable(
      creditorName: creditorCtrl.text.trim(),
      description: descCtrl.text.trim().isEmpty
          ? null
          : descCtrl.text.trim(),
      originalAmount: amount,
      amountPaid: 0,
      balance: amount,
      status: 'open',
      dateIncurred: selectedDate,
    );

    await context.read<PayableProvider>().addPayable(payable);
    if (context.mounted) context.read<DashboardProvider>().load();
  }

  Future<void> _delete(
      BuildContext context, Payable payable, PayableProvider provider) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Payable',
      message:
          'Delete this payable of ${formatCurrency(payable.originalAmount)} to ${payable.creditorName}?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed && context.mounted) {
      final dashboard = context.read<DashboardProvider>();
      await provider.deletePayable(payable.id!);
      dashboard.load();
    }
  }
}

class _PayableTile extends StatelessWidget {
  final Payable payable;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _PayableTile({
    required this.payable,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = payable;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppTheme.debtColor.withValues(alpha: 0.1),
                child: Text(
                  p.creditorName.isNotEmpty
                      ? p.creditorName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: AppTheme.debtColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.creditorName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        StatusChip(status: p.status),
                      ],
                    ),
                    if (p.description != null)
                      Text(
                        p.description!,
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade500),
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      formatDate(p.dateIncurred),
                      style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade400),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCurrency(p.balance),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color:
                          p.isPaid ? AppTheme.cashColor : AppTheme.debtColor,
                    ),
                  ),
                  Text(
                    'of ${formatCurrency(p.originalAmount)}',
                    style: TextStyle(
                        fontSize: 10,
                        color: Colors.grey.shade500),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline,
                        size: 16, color: Colors.grey),
                    onPressed: onDelete,
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.only(top: 4),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

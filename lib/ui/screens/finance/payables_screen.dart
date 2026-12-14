import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/constants.dart';
import '../../../core/models/payable.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/payment_split.dart';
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
    final formKey = GlobalKey<FormState>();
    final creditorCtrl = TextEditingController();
    final creditorFocus = FocusNode();
    final creditors = context.read<PayableProvider>().creditors;
    final accounts = context.read<CashAccountProvider>().accounts;
    final descCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final momoCtrl = TextEditingController();
    final bankCtrl = TextEditingController();
    final accountIds = <String, int>{};
    DateTime selectedDate = DateTime.now();
    String reason = kPayableReasons.keys.first;
    bool received = kPayableReasons[reason]!.bringsMoney;

    double value(TextEditingController c) => PaymentSplit.amount(c);
    // Of what was received, whatever did not come by MoMo or bank was cash.
    double cashPart() => PaymentSplit.cashOf(value(amtCtrl), momoCtrl, bankCtrl);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Add Payable'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Type a new name, or pick someone already owed money.
                    Autocomplete<({String name, double owed})>(
                      textEditingController: creditorCtrl,
                      focusNode: creditorFocus,
                      displayStringForOption: (c) => c.name,
                      optionsBuilder: (value) {
                        final q = value.text.trim().toLowerCase();
                        return q.isEmpty
                            ? creditors
                            : creditors.where(
                                (c) => c.name.toLowerCase().contains(q));
                      },
                      optionsViewBuilder: (ctx, onSelected, options) => Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          elevation: 4,
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: ListView(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              children: [
                                for (final c in options)
                                  ListTile(
                                    dense: true,
                                    leading: const Icon(Icons.store_outlined),
                                    title: Text(c.name),
                                    subtitle: Text(c.owed > 0
                                        ? 'Owed ${formatCurrency(c.owed)}'
                                        : 'Nothing owed'),
                                    onTap: () => onSelected(c),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      fieldViewBuilder: (ctx, ctrl, focus, onSubmit) =>
                          TextFormField(
                        controller: ctrl,
                        focusNode: focus,
                        decoration: const InputDecoration(
                            labelText: 'Creditor Name *'),
                        textCapitalization: TextCapitalization.words,
                        autofocus: true,
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Enter who is owed'
                            : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: reason,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Reason *'),
                      items: [
                        for (final e in kPayableReasons.entries)
                          DropdownMenuItem(
                              value: e.key, child: Text(e.value.label)),
                      ],
                      onChanged: (r) => setDialogState(() {
                        reason = r!;
                        received = kPayableReasons[r]!.bringsMoney;
                      }),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Description (optional)'),
                    ),
                    const SizedBox(height: 8),
                    AmountField(
                      controller: amtCtrl,
                      label: 'Amount *',
                      validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                          ? 'Enter an amount greater than 0'
                          : null,
                      onChanged: (_) => setDialogState(() {}),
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
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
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
                    const SizedBox(height: 4),
                    PaymentSplit(
                      title: 'Money received into an account',
                      total: value(amtCtrl),
                      useAccounts: received,
                      onUseAccountsChanged: (v) =>
                          setDialogState(() => received = v),
                      momoCtrl: momoCtrl,
                      bankCtrl: bankCtrl,
                      accounts: accounts,
                      accountIds: accountIds,
                      onChanged: () => setDialogState(() {}),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  if (received && cashPart() < 0) return;
                  Navigator.pop(ctx, true);
                },
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final amount = value(amtCtrl);
    final payable = Payable(
      creditorName: creditorCtrl.text.trim(),
      description: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
      reason: reason,
      originalAmount: amount,
      amountPaid: 0,
      balance: amount,
      status: 'open',
      dateIncurred: selectedDate,
    );

    final messenger = ScaffoldMessenger.of(context);
    final dashboard = context.read<DashboardProvider>();
    final cashAccounts = context.read<CashAccountProvider>();
    final ok = await context.read<PayableProvider>().addPayable(
          payable,
          cashAmount: received ? cashPart() : 0,
          momoAmount: received ? value(momoCtrl) : 0,
          bankAmount: received ? value(bankCtrl) : 0,
          accountIds: accountIds,
        );
    if (ok) {
      dashboard.load();
      cashAccounts.load();
    }
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? 'Payable to ${payable.creditorName} added'
          : 'Could not add the payable'),
    ));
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
      final cashAccounts = context.read<CashAccountProvider>();
      final messenger = ScaffoldMessenger.of(context);
      if (await provider.deletePayable(payable.id!)) {
        dashboard.load();
        cashAccounts.load();
      } else {
        messenger.showSnackBar(SnackBar(
          content: Text(
              failureText(provider.error, 'Could not delete the payable')),
        ));
      }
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
                    Text(
                      p.description != null
                          ? '${p.reasonLabel}  ·  ${p.description}'
                          : p.reasonLabel,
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

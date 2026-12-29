import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants.dart';
import '../../../core/models/payable.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/debt_list.dart';
import '../../widgets/due_date.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/party_name_field.dart';
import '../../widgets/payment_split.dart';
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
        double sum(bool Function(Payable p) test) => provider.openPayables
            .where(test)
            .fold(0, (sum, p) => sum + p.balance);
        List<DebtEntry> entries(String reason) => [
              for (final p in provider.payables)
                // A reason no longer known is shown as Other.
                if ((kPayableReasons.containsKey(p.reason)
                        ? p.reason
                        : 'other') ==
                    reason)
                  DebtEntry(
                    id: p.id,
                    name: p.creditorName,
                    phone: p.creditorPhone,
                    detail: p.description ?? p.reasonLabel,
                    date: p.dateIncurred,
                    dueDate: p.dueDate,
                    daysLeft: p.daysLeft,
                    original: p.originalAmount,
                    paid: p.amountPaid,
                    balance: p.balance,
                    isPaid: p.isPaid,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              PayableDetailScreen(payableId: p.id!)),
                    ),
                  ),
            ];

        return Scaffold(
          body: provider.payables.isEmpty
              ? const EmptyState(
                  icon: Icons.call_made_outlined,
                  title: 'No payables',
                  subtitle: 'Record money owed to suppliers',
                )
              : DebtList(
                  totals: [
                    (label: 'You owe', amount: provider.totalOutstanding),
                    (label: 'Overdue', amount: sum((p) => p.isOverdue)),
                    (
                      label: 'Due in 7 days',
                      amount: sum((p) =>
                          !p.isOverdue && (p.daysLeft ?? 8) <= 7)
                    ),
                  ],
                  sections: [
                    for (final e in kPayableReasons.entries)
                      (
                        title: e.value.label.toUpperCase(),
                        entries: entries(e.key)
                      ),
                  ],
                  nothingOpen: 'You owe nothing',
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
    final provider = context.read<PayableProvider>();
    final parties = await provider.knownParties();
    if (!context.mounted) return;
    // What is still owed to each creditor, shown beside their name.
    final owed = {
      for (final c in provider.creditors) c.name.toLowerCase(): c.owed
    };
    final formKey = GlobalKey<FormState>();
    final creditorCtrl = TextEditingController();
    final creditorFocus = FocusNode();
    final phoneCtrl = TextEditingController();
    final accounts = context.read<CashAccountProvider>().accounts;
    final descCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final momoCtrl = TextEditingController();
    final bankCtrl = TextEditingController();
    final accountIds = <String, int>{};
    DateTime selectedDate = DateTime.now();
    DateTime? dueDate;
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
                    // Type a new name, or pick someone already known.
                    PartyNameField(
                      parties: parties,
                      controller: creditorCtrl,
                      focusNode: creditorFocus,
                      label: 'Creditor Name *',
                      missingText: 'Enter who is owed',
                      icon: Icons.store_outlined,
                      subtitle: (p) {
                        final o = owed[p.name.toLowerCase()] ?? 0;
                        final parts = [
                          if (p.phone != null) p.phone!,
                          if (o > 0) 'Owed ${formatCurrency(o)}',
                        ];
                        return parts.isEmpty ? null : parts.join(' · ');
                      },
                      onSelected: (p) => setDialogState(() {
                        if (p.phone != null) phoneCtrl.text = p.phone!;
                      }),
                      onChanged: () => setDialogState(() {}),
                    ),
                    const SizedBox(height: 8),
                    PhoneField(controller: phoneCtrl),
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
                      validator: (v) => (parseAmount(v ?? '') ?? 0) <= 0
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
                    const SizedBox(height: 8),
                    DueDateField(
                      value: dueDate,
                      from: selectedDate,
                      onChanged: (d) => setDialogState(() => dueDate = d),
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
      creditorPhone:
          phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
      description: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
      reason: reason,
      originalAmount: amount,
      amountPaid: 0,
      balance: amount,
      status: 'open',
      dateIncurred: selectedDate,
      dueDate: dueDate,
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
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/receivable.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/reserve_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/due_date.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/party_name_field.dart';
import '../../widgets/payment_split.dart';
import '../../widgets/status_chip.dart';
import 'receivable_detail_screen.dart';
import '../../widgets/closed_year.dart';

class ReceivablesScreen extends StatelessWidget {
  const ReceivablesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ReceivableProvider>(
      builder: (context, provider, _) {
        if (provider.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        // Overdue first, each part latest first.
        final receivables = [
          ...provider.receivables.where((r) => r.isOverdue),
          ...provider.receivables.where((r) => !r.isOverdue),
        ];

        return Scaffold(
          body: Column(
            children: [
              // Summary bar
              if (provider.openDebtReceivables.isNotEmpty ||
                  provider.openInvestments.isNotEmpty)
                Container(
                  color: AppTheme.infoColor.withValues(alpha: 0.08),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline,
                          size: 16, color: AppTheme.infoColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Outstanding: ${formatCurrency(provider.totalOutstanding)} from ${provider.openDebtReceivables.length} debtor(s)',
                              style: const TextStyle(
                                  color: AppTheme.infoColor,
                                  fontWeight: FontWeight.w500),
                            ),
                            if (provider.openInvestments.isNotEmpty)
                              Text(
                                'Investments: ${formatCurrency(provider.totalInvestments)} (not counted as debt)',
                                style: const TextStyle(
                                    color: AppTheme.infoColor, fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              Expanded(
                child: receivables.isEmpty
                    ? EmptyState(
                        icon: Icons.call_received_outlined,
                        title: 'No receivables',
                        subtitle:
                            'Debt sales appear here automatically, or add manually',
                        actionLabel: 'Add Receivable',
                        onAction: () => _showAddDialog(context),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: receivables.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 4),
                        itemBuilder: (ctx, i) {
                          // Capture the receivable now: the provider list is
                          // live, so re-indexing it inside onTap can resolve
                          // to a different row after a refresh.
                          final receivable = receivables[i];
                          return _ReceivableTile(
                            receivable: receivable,
                            onTap: receivable.id == null
                                ? () {}
                                : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => ReceivableDetailScreen(
                                          receivableId: receivable.id!,
                                        ),
                                      ),
                                    ),
                          );
                        },
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'receivable_fab',
            onPressed: () => _showAddDialog(context),
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final parties = await context.read<ReceivableProvider>().knownParties();
    if (!context.mounted) return;
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final nameFocus = FocusNode();
    final phoneCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final momoCtrl = TextEditingController();
    final bankCtrl = TextEditingController();
    final accountIds = <String, int>{};
    final accounts = context.read<CashAccountProvider>().accounts;
    String category = 'advance_supplier';
    DateTime selectedDate = DateTime.now();
    DateTime? dueDate;
    // Money given to a supplier, lent or invested usually leaves an account.
    bool paidOut = true;

    double amount() => PaymentSplit.amount(amtCtrl);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Receivable'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: const [
                      DropdownMenuItem(
                          value: 'advance_supplier',
                          child: Text('Advance to Supplier')),
                      DropdownMenuItem(
                          value: 'loan', child: Text('Money Lent')),
                      DropdownMenuItem(
                          value: 'investment', child: Text('Investment')),
                      DropdownMenuItem(
                          value: kBusinessSavingCategory,
                          child: Text('Business Saving')),
                    ],
                    onChanged: (v) => setDialogState(() => category = v!),
                  ),
                  const SizedBox(height: 8),
                  PartyNameField(
                    parties: parties,
                    label: 'Person / Company Name *',
                    missingText: 'Enter who owes the money',
                    controller: nameCtrl,
                    focusNode: nameFocus,
                    onSelected: (p) => setDialogState(() {
                      if (p.phone != null) phoneCtrl.text = p.phone!;
                    }),
                    onChanged: () => setDialogState(() {}),
                  ),
                  const SizedBox(height: 8),
                  PhoneField(controller: phoneCtrl),
                  const SizedBox(height: 8),
                  AmountField(
                    controller: amtCtrl,
                    label: 'Amount *',
                    validator: (v) => (parseAmount(v ?? '') ?? 0) <= 0
                        ? 'Enter an amount greater than 0'
                        : null,
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  if (category == kBusinessSavingCategory)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _SavingNote(amount: amount(), date: selectedDate),
                    ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: selectedDate,
                        firstDate: DateTime(2000),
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
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: noteCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Note (optional)'),
                  ),
                  const SizedBox(height: 4),
                  PaymentSplit(
                    title: 'Paid from an account',
                    withdrawal: true,
                    total: amount(),
                    useAccounts: paidOut,
                    onUseAccountsChanged: (v) =>
                        setDialogState(() => paidOut = v),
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
                if (paidOut &&
                    PaymentSplit.cashOf(amount(), momoCtrl, bankCtrl) < 0) {
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;
    if (category == kBusinessSavingCategory &&
        !await confirmClosedYear(context, [selectedDate])) {
      return;
    }
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final cashAccounts = context.read<CashAccountProvider>();
    final receivables = context.read<ReceivableProvider>();
    final ok = await receivables.createManual(
          debtorName: nameCtrl.text.trim(),
          debtorPhone:
              phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
          amount: amount(),
          category: category,
          date: selectedDate,
          dueDate: dueDate,
          note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
          cashAmount:
              paidOut ? PaymentSplit.cashOf(amount(), momoCtrl, bankCtrl) : 0,
          momoAmount: paidOut ? PaymentSplit.amount(momoCtrl) : 0,
          bankAmount: paidOut ? PaymentSplit.amount(bankCtrl) : 0,
          accountIds: accountIds,
        );
    if (ok) cashAccounts.load();
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? 'Receivable from ${nameCtrl.text.trim()} added'
          : failureText(receivables.error, 'Could not add the receivable')),
    ));
  }
}

/// What business saving holds for a receivable of [amount] taken out of it.
class _SavingNote extends StatelessWidget {
  final double amount;
  final DateTime date;

  const _SavingNote({required this.amount, required this.date});

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<ReserveProvider>().ledger;
    final counts =
        ledger.hasStarted && !date.isBefore(ledger.days.first.date);
    final short = counts && amount > ledger.saving;
    final holds = formatCurrency(ledger.saving);
    return Text(
      !counts
          ? 'Business saving has not started on this date, so nothing comes '
              'out of it.'
          : short
              ? 'More than business saving holds ($holds). It would go below '
                  'zero.'
              : 'Comes out of business saving, which holds $holds. '
                  'Repayments go to the business, not back into it.',
      style: TextStyle(
          fontSize: 12, color: short ? AppTheme.errorColor : Colors.grey),
    );
  }
}

class _ReceivableTile extends StatelessWidget {
  final Receivable receivable;
  final VoidCallback onTap;

  const _ReceivableTile({required this.receivable, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = receivable;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppTheme.infoColor.withValues(alpha: 0.1),
                child: Text(
                  r.debtorName.isNotEmpty
                      ? r.debtorName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: AppTheme.infoColor,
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
                            r.debtorName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        StatusChip(status: r.status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatDate(r.date),
                      style: TextStyle(
                          fontSize: 11, color: Colors.grey.shade500),
                    ),
                    DueDateText(dueDate: r.dueDate, daysLeft: r.daysLeft),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            value: r.originalAmount > 0
                                ? r.amountPaid / r.originalAmount
                                : 0,
                            backgroundColor:
                                Colors.grey.shade200,
                            valueColor:
                                const AlwaysStoppedAnimation<Color>(
                                    AppTheme.cashColor),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${r.paymentPercentage.toStringAsFixed(0)}%',
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCurrency(r.balance),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: r.isPaid
                          ? AppTheme.cashColor
                          : AppTheme.debtColor,
                    ),
                  ),
                  Text(
                    'of ${formatCurrency(r.originalAmount)}',
                    style: TextStyle(
                        fontSize: 10, color: Colors.grey.shade500),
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

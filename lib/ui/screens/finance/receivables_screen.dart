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
import '../../widgets/debt_limit_card.dart';
import '../../widgets/debt_list.dart';
import '../../widgets/due_date.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/party_name_field.dart';
import '../../widgets/payment_split.dart';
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
        List<DebtEntry> entries(bool Function(Receivable r) test) => [
              for (final r in provider.receivables.where(test))
                DebtEntry(
                  id: r.id,
                  name: r.debtorName,
                  unnamed: r.isUnnamed,
                  phone: r.debtorPhone,
                  detail: r.categoryLabel,
                  date: r.date,
                  dueDate: r.dueDate,
                  daysLeft: r.daysLeft,
                  original: r.originalAmount,
                  paid: r.amountPaid,
                  balance: r.balance,
                  isPaid: r.isPaid,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            ReceivableDetailScreen(receivableId: r.id!)),
                  ),
                ),
            ];

        return Scaffold(
          body: provider.receivables.isEmpty
              ? EmptyState(
                  icon: Icons.call_received_outlined,
                  title: 'No receivables',
                  subtitle:
                      'Debt sales appear here automatically, or add manually',
                  actionLabel: 'Add Receivable',
                  onAction: () => _showAddDialog(context),
                )
              : DebtList(
                  totals: [
                    (label: 'Debts', amount: provider.totalDebts),
                    (label: 'Given out', amount: provider.totalGiven),
                    (label: 'Investments', amount: provider.totalInvestments),
                    (label: 'Saving', amount: provider.totalSavings),
                  ],
                  header: const DebtLimitCard(),
                  sections: [
                    (title: 'DEBTS FROM SALES', entries: entries((r) => r.isDebt)),
                    (title: 'ADVANCES & MONEY LENT', entries: entries((r) => r.isGiven)),
                    (title: 'INVESTMENTS', entries: entries((r) => r.isInvestment)),
                    (title: 'BUSINESS SAVING', entries: entries((r) => r.isSaving)),
                  ],
                  nothingOpen: 'Nothing left to collect',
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

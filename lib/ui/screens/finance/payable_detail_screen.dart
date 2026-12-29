import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/payable.dart';
import '../../../core/models/payable_payment.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/correct_name_dialog.dart';
import '../../widgets/due_date.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/repayment_dialog.dart';

class PayableDetailScreen extends StatefulWidget {
  final int payableId;

  const PayableDetailScreen({super.key, required this.payableId});

  @override
  State<PayableDetailScreen> createState() =>
      _PayableDetailScreenState();
}

class _PayableDetailScreenState extends State<PayableDetailScreen> {
  List<PayablePayment> _payments = [];
  bool _loadingPayments = true;
  bool _resolving = true;
  bool _resolvedInProvider = false;
  Payable? _fetched;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final provider = context.read<PayableProvider>();
    final payable = await provider.getById(widget.payableId);
    final payments = await provider.getPayments(widget.payableId);
    if (!mounted) return;
    setState(() {
      _fetched = payable;
      _resolvedInProvider = payable != null;
      _payments = payments;
      _loadingPayments = false;
      _resolving = false;
    });
  }

  Future<void> _loadPayments() async {
    final payments = await context
        .read<PayableProvider>()
        .getPayments(widget.payableId);
    if (mounted) {
      setState(() {
        _payments = payments;
        _loadingPayments = false;
      });
    }
  }

  /// Prefers the provider's copy so the screen live-updates after a payment.
  /// Once the provider has held this payable, a miss means it was deleted, so
  /// the database fallback must not resurrect it.
  Payable? _getPayable(PayableProvider provider) {
    final cached = provider.payableById(widget.payableId);
    if (cached != null) return cached;
    return _resolvedInProvider ? null : _fetched;
  }

  Future<void> _recordPayment(BuildContext context, Payable payable) async {
    final repayment = await showRepaymentDialog(
      context,
      balanceLabel: 'Balance',
      balance: payable.balance,
      accountsTitle: 'Paid from an account',
      withdrawal: true,
    );
    if (repayment == null || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final dashboard = context.read<DashboardProvider>();
    final cashAccounts = context.read<CashAccountProvider>();
    final payables = context.read<PayableProvider>();
    final ok = await payables.recordPayment(
          payableId: widget.payableId,
          amount: repayment.amount,
          fromAccounts: repayment.useAccounts,
          momoAmount: repayment.momoAmount,
          bankAmount: repayment.bankAmount,
          accountIds: repayment.accountIds,
          date: repayment.date,
        );
    if (!mounted) return;
    if (ok) {
      dashboard.load();
      cashAccounts.load();
      await _loadPayments();
      messenger.showSnackBar(
        const SnackBar(content: Text('Payment recorded')),
      );
    } else {
      messenger.showSnackBar(SnackBar(
        content:
            Text(failureText(payables.error, 'Could not record payment')),
      ));
    }
  }

  Future<void> _correctName(Payable payable) async {
    final provider = context.read<PayableProvider>();
    final parties = await provider.knownParties();
    if (!mounted) return;
    final name = await showCorrectNameDialog(context,
        current: payable.creditorName, parties: parties);
    if (name == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final sales = context.read<SaleProvider>();
    final receivables = context.read<ReceivableProvider>();
    final ok = await provider.renameCreditor(payable, name);
    if (ok) {
      sales.load();
      receivables.load();
    }
    messenger.showSnackBar(SnackBar(
        content:
            Text(ok ? 'Name corrected' : 'Could not correct the name')));
  }

  Future<void> _delete(Payable payable) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Payable',
      message: 'Delete this payable of '
          '${formatCurrency(payable.originalAmount)} to '
          '${payable.creditorName}?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<PayableProvider>();
    final dashboard = context.read<DashboardProvider>();
    final cashAccounts = context.read<CashAccountProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (await provider.deletePayable(payable.id!)) {
      dashboard.load();
      cashAccounts.load();
      if (mounted) navigator.pop();
    } else {
      messenger.showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not delete the payable')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<PayableProvider>(
      builder: (context, provider, _) {
        final payable = _getPayable(provider);
        if (payable == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: _resolving
                  ? const CircularProgressIndicator()
                  : const Text('Payable not found'),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(payable.creditorName),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Correct Name',
                onPressed: () => _correctName(payable),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete Payable',
                onPressed: () => _delete(payable),
              ),
              if (!payable.isPaid)
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Record Payment',
                  onPressed: () => _recordPayment(context, payable),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          payable.reasonLabel,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (payable.description != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            payable.description!,
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        ),
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: _stat('Original',
                                formatCurrency(payable.originalAmount)),
                          ),
                          Expanded(
                            child: _stat(
                                'Paid', formatCurrency(payable.amountPaid),
                                color: AppTheme.cashColor),
                          ),
                          Expanded(
                            child: _stat(
                                'Balance', formatCurrency(payable.balance),
                                color: payable.isPaid
                                    ? AppTheme.cashColor
                                    : AppTheme.debtColor),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: LinearProgressIndicator(
                              value: payable.originalAmount > 0
                                  ? payable.amountPaid /
                                      payable.originalAmount
                                  : 0,
                              backgroundColor: Colors.grey.shade200,
                              valueColor:
                                  const AlwaysStoppedAnimation<Color>(
                                      AppTheme.cashColor),
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusChip(status: payable.status),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            'Since ${formatDate(payable.dateIncurred)}',
                            style: TextStyle(
                                color: Colors.grey.shade500, fontSize: 12),
                          ),
                          if (payable.creditorPhone?.isNotEmpty == true) ...[
                            const Spacer(),
                            Icon(Icons.phone_outlined,
                                size: 14, color: Colors.grey.shade500),
                            const SizedBox(width: 4),
                            Text(
                              payable.creditorPhone!,
                              style: TextStyle(
                                  color: Colors.grey.shade600, fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                      if (!payable.isPaid) ...[
                        const SizedBox(height: 12),
                        DueDateField(
                          value: payable.dueDate,
                          from: payable.dateIncurred,
                          onChanged: (d) => context
                              .read<PayableProvider>()
                              .setDueDate(widget.payableId, d),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (!payable.isPaid) ...[
                ElevatedButton.icon(
                  onPressed: () => _recordPayment(context, payable),
                  icon: const Icon(Icons.add),
                  label: const Text('Record Payment'),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                'PAYMENT HISTORY',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade600,
                      letterSpacing: 0.5,
                    ),
              ),
              const SizedBox(height: 8),
              if (_loadingPayments)
                const Center(child: CircularProgressIndicator())
              else if (_payments.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'No payments made yet',
                      style:
                          TextStyle(color: Colors.grey.shade400),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                Card(
                  child: Column(
                    children: _payments.asMap().entries.map((entry) {
                      final i = entry.key;
                      final p = entry.value;
                      return Column(
                        children: [
                          ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFFF3E0),
                              child: Icon(Icons.payments_outlined,
                                  color: AppTheme.warningColor,
                                  size: 16),
                            ),
                            title: Text(formatCurrency(p.amount),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(p.methodsLabel.isEmpty
                                ? formatDate(p.date)
                                : '${formatDate(p.date)}  ·  ${p.methodsLabel}'),
                          ),
                          if (i < _payments.length - 1)
                            const Divider(height: 1),
                        ],
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _stat(String label, String value, {Color? color}) {
    return Column(
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 11,
                color: Colors.grey.shade500,
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 15, color: color),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/receivable.dart';
import '../../../core/models/receivable_payment.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/due_date.dart';
import '../../widgets/correct_name_dialog.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/repayment_dialog.dart';

class ReceivableDetailScreen extends StatefulWidget {
  final int receivableId;

  const ReceivableDetailScreen({super.key, required this.receivableId});

  @override
  State<ReceivableDetailScreen> createState() =>
      _ReceivableDetailScreenState();
}

class _ReceivableDetailScreenState
    extends State<ReceivableDetailScreen> {
  List<ReceivablePayment> _payments = [];
  bool _loadingPayments = true;
  bool _resolving = true;
  bool _resolvedInProvider = false;
  Receivable? _fetched;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final provider = context.read<ReceivableProvider>();
    final receivable = await provider.getById(widget.receivableId);
    final payments = await provider.getPayments(widget.receivableId);
    if (!mounted) return;
    setState(() {
      _fetched = receivable;
      _resolvedInProvider = receivable != null;
      _payments = payments;
      _loadingPayments = false;
      _resolving = false;
    });
  }

  Future<void> _loadPayments() async {
    final payments = await context
        .read<ReceivableProvider>()
        .getPayments(widget.receivableId);
    if (mounted) {
      setState(() {
        _payments = payments;
        _loadingPayments = false;
      });
    }
  }

  /// Prefers the provider's copy so the screen live-updates after a payment.
  /// Once the provider has held this receivable, a miss means it is gone (its
  /// sale was deleted), so the database fallback must not resurrect it.
  Receivable? _getReceivable(ReceivableProvider provider) {
    final cached = provider.receivableById(widget.receivableId);
    if (cached != null) return cached;
    return _resolvedInProvider ? null : _fetched;
  }

  Future<void> _recordPayment(
      BuildContext context, Receivable receivable) async {
    final repayment = await showRepaymentDialog(
      context,
      balanceLabel: 'Outstanding',
      balance: receivable.balance,
      accountsTitle: 'Received into an account',
    );
    if (repayment == null || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final dashboard = context.read<DashboardProvider>();
    final cashAccounts = context.read<CashAccountProvider>();
    final ok = await context.read<ReceivableProvider>().recordPayment(
          receivableId: widget.receivableId,
          amount: repayment.amount,
          intoAccounts: repayment.useAccounts,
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
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not record payment')),
      );
    }
  }

  Future<void> _correctName(Receivable receivable) async {
    final provider = context.read<ReceivableProvider>();
    final parties = await provider.knownParties();
    if (!mounted) return;
    final name = await showCorrectNameDialog(context,
        current: receivable.debtorName,
        unnamed: receivable.isUnnamed,
        parties: parties);
    if (name == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final sales = context.read<SaleProvider>();
    final payables = context.read<PayableProvider>();
    final ok = await provider.renameDebtor(receivable, name);
    if (ok) {
      sales.load();
      payables.load();
    }
    messenger.showSnackBar(SnackBar(
        content:
            Text(ok ? 'Name corrected' : 'Could not correct the name')));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ReceivableProvider>(
      builder: (context, provider, _) {
        final receivable = _getReceivable(provider);
        if (receivable == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: _resolving
                  ? const CircularProgressIndicator()
                  : const Text('Receivable not found'),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(receivable.debtorName),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Correct Name',
                onPressed: () => _correctName(receivable),
              ),
              if (!receivable.isPaid)
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Record Payment',
                  onPressed: () => _recordPayment(context, receivable),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Summary
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: _stat('Original',
                                formatCurrency(receivable.originalAmount)),
                          ),
                          Expanded(
                            child: _stat(
                                'Paid', formatCurrency(receivable.amountPaid),
                                color: AppTheme.cashColor),
                          ),
                          Expanded(
                            child: _stat(
                                'Balance', formatCurrency(receivable.balance),
                                color: receivable.isPaid
                                    ? AppTheme.cashColor
                                    : AppTheme.debtColor),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: LinearProgressIndicator(
                              value: receivable.originalAmount > 0
                                  ? receivable.amountPaid /
                                      receivable.originalAmount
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
                          StatusChip(status: receivable.status),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${receivable.categoryLabel}  ·  '
                              '${formatDate(receivable.date)}',
                              style: TextStyle(
                                  color: Colors.grey.shade500,
                                  fontSize: 12),
                            ),
                          ),
                          if (receivable.debtorPhone?.isNotEmpty == true) ...[
                            const SizedBox(width: 8),
                            Icon(Icons.phone_outlined,
                                size: 14, color: Colors.grey.shade500),
                            const SizedBox(width: 4),
                            Text(
                              receivable.debtorPhone!,
                              style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                      if (!receivable.isPaid) ...[
                        const SizedBox(height: 12),
                        DueDateField(
                          value: receivable.dueDate,
                          from: receivable.date,
                          onChanged: (d) => context
                              .read<ReceivableProvider>()
                              .setDueDate(widget.receivableId, d),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              if (!receivable.isPaid) ...[
                ElevatedButton.icon(
                  onPressed: () =>
                      _recordPayment(context, receivable),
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
                      'No payments recorded yet',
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
                              backgroundColor:
                                  Color(0xFFE8F5E9),
                              child: Icon(Icons.check,
                                  color: AppTheme.cashColor,
                                  size: 16),
                            ),
                            title: Text(formatCurrency(p.amount),
                                style: const TextStyle(
                                    fontWeight:
                                        FontWeight.bold)),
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
        Text(
          label,
          style: TextStyle(
              fontSize: 11,
              color: Colors.grey.shade500,
              fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

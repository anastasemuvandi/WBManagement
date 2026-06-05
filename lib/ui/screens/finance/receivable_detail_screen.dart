import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/receivable.dart';
import '../../../core/models/receivable_payment.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/status_chip.dart';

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

  @override
  void initState() {
    super.initState();
    _loadPayments();
  }

  Future<void> _loadPayments() async {
    final payments = await context
        .read<ReceivableProvider>()
        .getPayments(widget.receivableId);
    if (mounted) setState(() {
      _payments = payments;
      _loadingPayments = false;
    });
  }

  Receivable? _getReceivable(ReceivableProvider provider) {
    try {
      return provider.receivables
          .firstWhere((r) => r.id == widget.receivableId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _recordPayment(
      BuildContext context, Receivable receivable) async {
    final amtCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Record Payment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  'Outstanding: ${formatCurrency(receivable.balance)}'),
              const SizedBox(height: 12),
              TextFormField(
                controller: amtCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                      RegExp(r'^\d+\.?\d{0,2}'))
                ],
                decoration: const InputDecoration(
                  labelText: 'Payment Amount *',
                  suffixText: 'RWF',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 8),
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
                    labelText: 'Payment Date',
                    prefixIcon: Icon(Icons.calendar_today_outlined),
                    isDense: true,
                  ),
                  child: Text(formatDate(selectedDate)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final amount = double.tryParse(amtCtrl.text) ?? 0;
                if (amount <= 0) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final amount = double.tryParse(amtCtrl.text) ?? 0;
    if (amount <= 0) return;

    final ok = await context.read<ReceivableProvider>().recordPayment(
          receivableId: widget.receivableId,
          amount: amount,
          date: selectedDate,
        );
    if (ok && mounted) {
      context.read<DashboardProvider>().load();
      _loadPayments();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Payment recorded')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ReceivableProvider>(
      builder: (context, provider, _) {
        final receivable = _getReceivable(provider);
        if (receivable == null) {
          return const Scaffold(
            body: Center(child: Text('Receivable not found')),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(receivable.debtorName),
            actions: [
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
                          _stat('Original',
                              formatCurrency(receivable.originalAmount)),
                          _stat('Paid',
                              formatCurrency(receivable.amountPaid),
                              color: AppTheme.cashColor),
                          _stat(
                              'Balance',
                              formatCurrency(receivable.balance),
                              color: receivable.isPaid
                                  ? AppTheme.cashColor
                                  : AppTheme.debtColor),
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
                          Text(
                            'Since ${formatDate(receivable.date)}',
                            style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 12),
                          ),
                        ],
                      ),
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
                            subtitle: Text(formatDate(p.date)),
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
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: color,
          ),
        ),
      ],
    );
  }
}

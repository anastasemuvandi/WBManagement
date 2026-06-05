import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/cash_account.dart';
import '../../../core/models/cash_transaction.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';

class CashAccountDetailScreen extends StatefulWidget {
  final int accountId;

  const CashAccountDetailScreen({super.key, required this.accountId});

  @override
  State<CashAccountDetailScreen> createState() =>
      _CashAccountDetailScreenState();
}

class _CashAccountDetailScreenState extends State<CashAccountDetailScreen> {
  List<CashTransaction> _transactions = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadTransactions();
  }

  Future<void> _loadTransactions() async {
    final txs = await context
        .read<CashAccountProvider>()
        .getTransactions(widget.accountId);
    if (mounted) {
      setState(() {
        _transactions = txs;
        _loading = false;
      });
    }
  }

  CashAccount? _getAccount(CashAccountProvider provider) {
    try {
      return provider.accounts.firstWhere((a) => a.id == widget.accountId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _recordTransaction(
      BuildContext context, CashAccount account) async {
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String type = 'deposit';
    DateTime selectedDate = DateTime.now();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Record Transaction'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _TypeToggle(
                        label: 'Deposit',
                        icon: Icons.arrow_downward,
                        color: AppTheme.cashColor,
                        selected: type == 'deposit',
                        onTap: () =>
                            setDialogState(() => type = 'deposit'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _TypeToggle(
                        label: 'Withdrawal',
                        icon: Icons.arrow_upward,
                        color: AppTheme.debtColor,
                        selected: type == 'withdrawal',
                        onTap: () =>
                            setDialogState(() => type = 'withdrawal'),
                      ),
                    ),
                  ],
                ),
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
                    labelText: 'Amount *',
                    suffixText: 'RWF',
                  ),
                  autofocus: true,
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
                TextFormField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Note (optional)'),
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

    final ok = await context.read<CashAccountProvider>().recordTransaction(
          accountId: widget.accountId,
          type: type,
          amount: amount,
          date: selectedDate,
          note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
        );
    if (ok && mounted) _loadTransactions();
  }

  Future<void> _deleteTransaction(CashTransaction tx) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Transaction',
      message: 'Remove this ${tx.type} of ${formatCurrency(tx.amount)}?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final ok = await context.read<CashAccountProvider>().deleteTransaction(
          transactionId: tx.id!,
          accountId: tx.accountId,
          type: tx.type,
          amount: tx.amount,
        );
    if (ok && mounted) _loadTransactions();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<CashAccountProvider>(
      builder: (context, provider, _) {
        final account = _getAccount(provider);
        if (account == null) {
          return const Scaffold(
              body: Center(child: Text('Account not found')));
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(account.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                tooltip: 'Record Transaction',
                onPressed: () => _recordTransaction(context, account),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Balance card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(account.typeLabel,
                          style: TextStyle(
                              color: Colors.grey.shade500, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(
                        formatCurrency(account.balance),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: account.balance >= 0
                              ? AppTheme.cashColor
                              : AppTheme.debtColor,
                        ),
                      ),
                      if (account.description != null) ...[
                        const SizedBox(height: 4),
                        Text(account.description!,
                            style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 12)),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _recordTransaction(context, account),
                icon: const Icon(Icons.add),
                label: const Text('Record Transaction'),
              ),
              const SizedBox(height: 16),
              Text(
                'TRANSACTION HISTORY',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade600,
                      letterSpacing: 0.5,
                    ),
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_transactions.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'No transactions recorded yet',
                      style: TextStyle(color: Colors.grey.shade400),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                Card(
                  child: Column(
                    children: _transactions.asMap().entries.map((entry) {
                      final i = entry.key;
                      final tx = entry.value;
                      final isDeposit = tx.isDeposit;
                      return Column(
                        children: [
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor: isDeposit
                                  ? const Color(0xFFE8F5E9)
                                  : const Color(0xFFFFEBEE),
                              child: Icon(
                                isDeposit
                                    ? Icons.arrow_downward
                                    : Icons.arrow_upward,
                                color: isDeposit
                                    ? AppTheme.cashColor
                                    : AppTheme.debtColor,
                                size: 16,
                              ),
                            ),
                            title: Text(
                              '${isDeposit ? '+' : '-'} ${formatCurrency(tx.amount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isDeposit
                                    ? AppTheme.cashColor
                                    : AppTheme.debtColor,
                              ),
                            ),
                            subtitle: Text(
                              tx.note != null
                                  ? '${formatDate(tx.date)} · ${tx.note}'
                                  : formatDate(tx.date),
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  size: 16, color: Colors.grey),
                              onPressed: () => _deleteTransaction(tx),
                            ),
                          ),
                          if (i < _transactions.length - 1)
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
}

class _TypeToggle extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _TypeToggle({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withAlpha(30) : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                color: selected ? color : Colors.grey.shade500,
                size: 16),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: selected ? color : Colors.grey.shade600,
                fontWeight:
                    selected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

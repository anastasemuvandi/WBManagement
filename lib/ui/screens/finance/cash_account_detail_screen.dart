import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/cash_account.dart';
import '../../../core/models/cash_transaction.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/expense_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import 'account_adjustment_dialog.dart';
import '../inventory/restock_history_screen.dart';
import '../sales/sale_detail_screen.dart';
import '../settings/asset_detail_screen.dart';
import 'account_transfer_dialog.dart';
import 'payable_detail_screen.dart';
import 'receivable_detail_screen.dart';
import '../../widgets/closed_year.dart';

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

  Future<void> _adjust(CashAccount account, {required bool topUp}) async {
    final ok = await showAccountAdjustmentDialog(context,
        account: account, topUp: topUp);
    if (ok && mounted) _loadTransactions();
  }

  Future<void> _transfer(CashAccount account) async {
    final ok = await showAccountTransferDialog(context, from: account);
    if (ok && mounted) _loadTransactions();
  }

  Future<void> _deleteTransaction(CashTransaction tx) async {
    if (tx.transferId != null) {
      if (!await confirmClosedYear(context, [tx.date]) || !mounted) return;
      return _deleteTransfer(tx.transferId!);
    }
    final source = await context.read<CashAccountProvider>().sourceOf(tx);
    if (!mounted) return;
    if (source != null) return _deleteFromSource(source);
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Transaction',
      message: 'Remove this ${tx.type} of ${formatCurrency(tx.amount)}?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final provider = context.read<CashAccountProvider>();
    final ok = await provider.deleteTransaction(
          transactionId: tx.id!,
          accountId: tx.accountId,
          type: tx.type,
          amount: tx.amount,
        );
    if (!mounted) return;
    if (ok) {
      _loadTransactions();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(provider.error, 'Could not delete the transaction')),
      ));
    }
  }

  /// For a line that belongs to another record: a repayment is undone whole,
  /// anything else is changed where it was recorded, so the two always agree.
  Future<void> _deleteFromSource((LineSource, int) source) async {
    final (kind, id) = source;
    final (what, how, screen) = switch (kind) {
      LineSource.debtRepayment ||
      LineSource.payableRepayment =>
        ('', '', null),
      LineSource.sale => (
          'a sale',
          'Edit the sale, or delete it from the Sales tab, and this line '
              'changes with it.',
          SaleDetailScreen(saleId: id) as Widget?,
        ),
      LineSource.expense => (
          'an expense',
          'Edit or delete it in Finance, under Expenses, and the money comes '
              'back here.',
          null,
        ),
      LineSource.familyExpense => (
          'a family expense',
          'Edit or delete it in Finance, under Expenses, Family Exp.',
          null,
        ),
      LineSource.asset => (
          'an asset',
          'Edit or delete the asset instead.',
          AssetDetailScreen(assetId: id),
        ),
      LineSource.payable => (
          'money you owe',
          'Delete it in Finance, under Payables, instead.',
          PayableDetailScreen(payableId: id),
        ),
      LineSource.receivable => (
          'money given out',
          'When it comes back, record a repayment on it.',
          ReceivableDetailScreen(receivableId: id),
        ),
      LineSource.restock => (
          'a restock',
          'Undo the restock instead, and its stock and money are put right '
              'together.',
          RestockHistoryScreen(entryId: id),
        ),
    };
    if (what.isEmpty) {
      return _deleteRepayment(id, received: kind == LineSource.debtRepayment);
    }
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cannot Delete Here'),
        content: Text('This line belongs to $what. $how'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('OK')),
          if (screen != null)
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Open It')),
        ],
      ),
    );
    if (open != true || !mounted) return;
    await Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => screen!));
    if (mounted) _loadTransactions();
  }

  Future<void> _deleteRepayment(int paymentId, {required bool received}) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Repayment',
      message: received
          ? 'Remove the whole repayment? The money leaves the account and the '
              'debtor owes it again.'
          : 'Remove the whole repayment? The money comes back to the account '
              'and you owe it again.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<CashAccountProvider>();
    final ok = await provider.deleteRepayment(paymentId, received: received);
    if (!mounted) return;
    if (ok) {
      if (received) {
        context.read<ReceivableProvider>().load();
      } else {
        context.read<PayableProvider>().load();
      }
      context.read<DashboardProvider>().load();
      _loadTransactions();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not delete the repayment')),
      ));
    }
  }

  Future<void> _deleteTransfer(int transferId) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Transfer',
      message: 'Remove the whole transfer? The money goes back to the account '
          'it came from, and any fee is removed from the expenses.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<CashAccountProvider>();
    final ok = await provider.deleteTransfer(transferId);
    if (!mounted) return;
    if (ok) {
      context.read<ExpenseProvider>().load();
      context.read<DashboardProvider>().load();
      _loadTransactions();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not delete the transfer')),
      ));
    }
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
                tooltip: 'Top Up',
                onPressed: () => _adjust(account, topUp: true),
              ),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: 'Top Down',
                onPressed: () => _adjust(account, topUp: false),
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
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _adjust(account, topUp: true),
                      icon: const Icon(Icons.add),
                      label: const Text('Top Up'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _adjust(account, topUp: false),
                      icon: const Icon(Icons.remove),
                      label: const Text('Top Down'),
                    ),
                  ),
                ],
              ),
              if (provider.accounts.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _transfer(account),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Transfer to Another Account'),
                  ),
                ),
              ],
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
                                tx.transferId != null && tx.expenseId == null
                                    ? Icons.swap_horiz
                                    : isDeposit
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
                              [
                                formatDate(tx.date),
                                if (tx.reasonLabel != null) tx.reasonLabel!,
                                if (tx.note != null) tx.note!,
                              ].join(' · '),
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

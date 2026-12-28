import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/cash_account.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/confirmation_dialog.dart';
import 'account_adjustment_dialog.dart';
import 'account_transfer_dialog.dart';
import 'cash_account_detail_screen.dart';

class CashAccountsScreen extends StatelessWidget {
  const CashAccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<CashAccountProvider>(
      builder: (context, provider, _) {
        if (provider.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        final accounts = provider.accounts;

        return Scaffold(
          body: Column(
            children: [
              if (accounts.isNotEmpty)
                Container(
                  color: AppTheme.primaryColor.withValues(alpha: 0.07),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.account_balance_wallet_outlined,
                          size: 16, color: AppTheme.primaryColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Total liquid cash: ${formatCurrency(provider.totalBalance)}',
                          style: const TextStyle(
                              color: AppTheme.primaryColor,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (accounts.length > 1)
                        TextButton.icon(
                          onPressed: () => showAccountTransferDialog(context),
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Transfer'),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: accounts.isEmpty
                    ? EmptyState(
                        icon: Icons.account_balance_wallet_outlined,
                        title: 'No accounts yet',
                        subtitle:
                            'Add your MoMo, bank, and cash accounts',
                        actionLabel: 'Add Account',
                        onAction: () => _showAddDialog(context),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: accounts.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 4),
                        itemBuilder: (ctx, i) => _AccountTile(
                          account: accounts[i],
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CashAccountDetailScreen(
                                accountId: accounts[i].id!,
                              ),
                            ),
                          ),
                          onTopUp: () => showAccountAdjustmentDialog(context,
                              account: accounts[i], topUp: true),
                          onTopDown: () => showAccountAdjustmentDialog(context,
                              account: accounts[i], topUp: false),
                          onTransfer: accounts.length > 1
                              ? () => showAccountTransferDialog(context,
                                  from: accounts[i])
                              : null,
                          onDelete: () =>
                              _delete(context, accounts[i], provider),
                        ),
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'cash_fab',
            onPressed: () => _showAddDialog(context),
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final balanceCtrl = TextEditingController(text: '0');
    String selectedType = 'cash';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Account'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Account Name *',
                      hintText: 'e.g. MTN MoMo, BK Account'),
                  autofocus: true,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: selectedType,
                  decoration:
                      const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(
                        value: 'momo',
                        child: Text('Mobile Money (MoMo)')),
                    DropdownMenuItem(
                        value: 'bank', child: Text('Bank Account')),
                    DropdownMenuItem(
                        value: 'cash', child: Text('Cash in Hand')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => selectedType = v!),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Description (optional)'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: balanceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  inputFormatters: [
                    ThousandsSeparatorInputFormatter()
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Current Balance',
                    suffixText: 'RWF',
                    helperText: 'Enter current balance to start tracking',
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
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final account = CashAccount(
      name: nameCtrl.text.trim(),
      type: selectedType,
      description: descCtrl.text.trim().isEmpty
          ? null
          : descCtrl.text.trim(),
      balance: parseAmount(balanceCtrl.text) ?? 0,
      createdAt: DateTime.now(),
    );
    await context.read<CashAccountProvider>().addAccount(account);
  }

  Future<void> _delete(BuildContext context, CashAccount account,
      CashAccountProvider provider) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Account',
      message:
          'Delete "${account.name}"? All transaction history will be lost.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed && context.mounted) {
      await provider.deleteAccount(account.id!);
    }
  }
}

class _AccountTile extends StatelessWidget {
  final CashAccount account;
  final VoidCallback onTap;
  final VoidCallback onTopUp;
  final VoidCallback onTopDown;
  // Null when there is no other account to transfer to.
  final VoidCallback? onTransfer;
  final VoidCallback onDelete;

  const _AccountTile({
    required this.account,
    required this.onTap,
    required this.onTopUp,
    required this.onTopDown,
    required this.onTransfer,
    required this.onDelete,
  });

  IconData get _icon {
    switch (account.type) {
      case 'momo':
        return Icons.phone_android_outlined;
      case 'bank':
        return Icons.account_balance_outlined;
      default:
        return Icons.wallet_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.1),
          child: Icon(_icon, color: AppTheme.primaryColor, size: 20),
        ),
        title: Text(account.name,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(account.typeLabel,
            style:
                TextStyle(fontSize: 11, color: Colors.grey.shade500)),
        trailing: SizedBox(
          width: 130,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  formatCurrency(account.balance),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: account.balance >= 0
                        ? AppTheme.cashColor
                        : AppTheme.debtColor,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 18),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'topup', child: Text('Top Up')),
                  const PopupMenuItem(
                      value: 'topdown', child: Text('Top Down')),
                  if (onTransfer != null)
                    const PopupMenuItem(
                        value: 'transfer', child: Text('Transfer')),
                  const PopupMenuItem(
                      value: 'view', child: Text('View Transactions')),
                  const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete',
                          style: TextStyle(color: Colors.red))),
                ],
                onSelected: (v) {
                  if (v == 'topup') onTopUp();
                  if (v == 'topdown') onTopDown();
                  if (v == 'transfer') onTransfer?.call();
                  if (v == 'view') onTap();
                  if (v == 'delete') onDelete();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/asset.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/payment_split.dart';
import 'asset_form_screen.dart';

class AssetDetailScreen extends StatelessWidget {
  final int assetId;

  const AssetDetailScreen({super.key, required this.assetId});

  Asset? _find(AssetProvider p) {
    try {
      return p.assets.firstWhere((a) => a.id == assetId);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AssetProvider>(
      builder: (context, provider, _) {
        final asset = _find(provider);
        if (asset == null) {
          return const Scaffold(
              body: Center(child: Text('Asset not found')));
        }

        final depreciated =
            asset.computeDepreciatedValue(DateTime.now());

        return Scaffold(
          appBar: AppBar(
            title: Text(asset.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => AssetFormScreen(asset: asset)),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Main info card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            asset.category,
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                          StatusChip(status: asset.status),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _row('Purchase Date', formatDate(asset.purchaseDate)),
                      const Divider(height: 20),
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceAround,
                        children: [
                          _stat('Purchase Cost',
                              formatCurrency(asset.purchaseCost)),
                          if (!asset.isActive)
                            _stat(asset.status == 'sold' ? 'Sold For' : 'Value',
                                formatCurrency(asset.currentValue),
                                color: AppTheme.secondaryColor)
                          else if (asset.hasDepreciation)
                            _stat('Value Today',
                                formatCurrency(depreciated),
                                color: AppTheme.warningColor)
                          else
                            _stat('Current Value',
                                formatCurrency(asset.currentValue),
                                color: AppTheme.secondaryColor),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _row('Paid From',
                          asset.paidFromAccounts ? asset.methodsLabel : 'No account'),
                      if (asset.depreciationRate != null) ...[
                        const SizedBox(height: 12),
                        _row('Depreciation Rate',
                            '${asset.depreciationRate}% of the cost per year (straight-line)'),
                      ],
                      if (asset.note != null) ...[
                        const Divider(height: 20),
                        Row(
                          children: [
                            const Icon(Icons.note_outlined,
                                size: 16, color: Colors.grey),
                            const SizedBox(width: 8),
                            Expanded(child: Text(asset.note!)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Actions
              if (asset.isActive) ...[
                OutlinedButton.icon(
                  onPressed: () => _markSold(context, asset, provider),
                  icon: const Icon(Icons.sell_outlined),
                  label: const Text('Mark as Sold'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.infoColor,
                    side: const BorderSide(color: AppTheme.infoColor),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _markDisposed(context, asset, provider),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Mark as Disposed'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.grey.shade600,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _delete(context, asset, provider),
                icon: const Icon(Icons.delete_forever_outlined),
                label: const Text('Delete Asset'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red,
                  side: const BorderSide(color: Colors.red),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _markSold(
      BuildContext context, Asset asset, AssetProvider provider) async {
    final amtCtrl = TextEditingController(
        text: asset.value.toStringAsFixed(0));
    final momoCtrl = TextEditingController();
    final bankCtrl = TextEditingController();
    final accountIds = <String, int>{};
    var intoAccounts = true;
    double amount() => double.tryParse(amtCtrl.text) ?? 0;
    double cash() =>
        intoAccounts ? PaymentSplit.cashOf(amount(), momoCtrl, bankCtrl) : 0;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Mark as Sold'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'^\d+\.?\d{0,2}'))
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Sale Amount',
                    suffixText: 'RWF',
                  ),
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 4),
                PaymentSplit(
                  title: 'Received into an account',
                  total: amount(),
                  useAccounts: intoAccounts,
                  onUseAccountsChanged: (v) =>
                      setState(() => intoAccounts = v),
                  momoCtrl: momoCtrl,
                  bankCtrl: bankCtrl,
                  accounts: ctx.watch<CashAccountProvider>().accounts,
                  accountIds: accountIds,
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: cash() < -0.005
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    final sale = amount();
    final cashPart = cash();
    final momo = intoAccounts ? PaymentSplit.amount(momoCtrl) : 0.0;
    final bank = intoAccounts ? PaymentSplit.amount(bankCtrl) : 0.0;
    amtCtrl.dispose();
    momoCtrl.dispose();
    bankCtrl.dispose();
    if (confirmed != true || !context.mounted) return;
    final cashAccounts = context.read<CashAccountProvider>();
    final dashboard = context.read<DashboardProvider>();
    final ok = await provider.markSold(asset.id!, sale,
        cash: cashPart, momo: momo, bank: bank, accountIds: accountIds);
    if (!context.mounted) return;
    if (ok) {
      cashAccounts.load();
      dashboard.load();
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(provider.error, 'Could not record the sale')),
      ));
    }
  }

  Future<void> _markDisposed(
      BuildContext context, Asset asset, AssetProvider provider) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Dispose Asset',
      message:
          'Mark "${asset.name}" as disposed? Value will be set to 0.',
      confirmLabel: 'Dispose',
      isDestructive: true,
    );
    if (confirmed) {
      await provider.markDisposed(asset.id!);
      if (context.mounted) Navigator.pop(context);
    }
  }

  Future<void> _delete(
      BuildContext context, Asset asset, AssetProvider provider) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Asset',
      message: 'Permanently delete "${asset.name}" from the register? '
          'Money paid for it goes back into its accounts, and money from '
          'selling it comes back out.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final cashAccounts = context.read<CashAccountProvider>();
    final dashboard = context.read<DashboardProvider>();
    if (await provider.deleteAsset(asset.id!)) {
      cashAccounts.load();
      dashboard.load();
      if (context.mounted) Navigator.pop(context);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not delete the asset')),
      ));
    }
  }

  Widget _row(String label, String value) {
    return Row(
      children: [
        Text('$label: ',
            style: const TextStyle(
                fontWeight: FontWeight.w500, color: Colors.grey)),
        Expanded(child: Text(value)),
      ],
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
            color: color,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
}

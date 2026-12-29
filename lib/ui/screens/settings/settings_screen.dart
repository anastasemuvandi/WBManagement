import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/expense_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/utils/csv_exporter.dart';
import '../../../core/security/app_lock.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../../core/constants.dart';
import '../../reload_all.dart';
import 'assets_screen.dart';
import 'backup_section.dart';
import 'debt_limit_dialog.dart';
import '../../../core/providers/reserve_provider.dart';
import '../reserve/reserve_card.dart';
import '../security/app_lock_screen.dart';
import '../security/pin_check.dart';
import '../inventory/products_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const _SectionHeader('MANAGE'),
          _Tile(
            icon: Icons.category_outlined,
            title: 'Products',
            subtitle: 'Add, edit, deactivate products',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProductsScreen()),
            ),
          ),
          _Tile(
            icon: Icons.business_outlined,
            title: 'Asset Register',
            subtitle: 'Vehicles, machinery, equipment, and more',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AssetsScreen()),
            ),
          ),
          _Tile(
            icon: Icons.flag_outlined,
            title: 'Targets & Reserve',
            subtitle: 'Business year, school fees and business saving',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) =>
                      targetsScreen(context.read<ReserveProvider>().ledger)),
            ),
          ),
          Consumer<ReceivableProvider>(
            builder: (context, provider, _) {
              final percent = provider.debtLimitPercent;
              return _Tile(
                icon: Icons.speed_outlined,
                title: 'Debt Limit',
                subtitle: percent == null
                    ? 'Not set: how much may be owed to you'
                    : 'Up to ${formatAmountInput(percent)}% of the business '
                        'value may be owed to you',
                onTap: () => showDebtLimitDialog(context),
              );
            },
          ),
          const Divider(),
          const _SectionHeader('SECURITY'),
          Consumer<AppLock>(
            builder: (context, lock, _) => _Tile(
              icon: Icons.lock_outline,
              title: 'App Lock',
              subtitle:
                  lock.isOn ? 'On' : 'Off: anyone with this phone can open it',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AppLockScreen()),
              ),
            ),
          ),
          const Divider(),
          const _SectionHeader('BACKUP'),
          const BackupSection(),
          const Divider(),
          const _SectionHeader('EXPORT DATA'),
          _Tile(
            icon: Icons.file_download_outlined,
            title: 'Export Inventory (CSV)',
            onTap: () => _export(context, _exportInventory),
          ),
          _Tile(
            icon: Icons.file_download_outlined,
            title: 'Export Sales (CSV)',
            onTap: () => _export(context, _exportSales),
          ),
          _Tile(
            icon: Icons.file_download_outlined,
            title: 'Export Expenses (CSV)',
            onTap: () => _export(context, _exportExpenses),
          ),
          _Tile(
            icon: Icons.file_download_outlined,
            title: 'Export Receivables (CSV)',
            onTap: () => _export(context, _exportReceivables),
          ),
          _Tile(
            icon: Icons.file_download_outlined,
            title: 'Export Payables (CSV)',
            onTap: () => _export(context, _exportPayables),
          ),
          _Tile(
            icon: Icons.file_download_outlined,
            title: 'Export Assets (CSV)',
            onTap: () => _export(context, _exportAssets),
          ),
          const Divider(),
          const _SectionHeader('DANGER ZONE'),
          _Tile(
            icon: Icons.delete_forever_outlined,
            title: 'Clear All Data',
            subtitle: 'Permanently delete all records',
            color: Colors.red,
            onTap: () => _clearAll(context),
          ),
          const Divider(),
          const _SectionHeader('ABOUT'),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text(kAppName),
            subtitle: Text(
                'Wood & Lumber Yard Business Management\nVersion 1.0.0\nAll data stored locally — no internet required'),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  /// Exports hold records anyone can read, so the PIN is asked first.
  Future<void> _export(BuildContext context,
      Future<void> Function(BuildContext) export) async {
    if (!await confirmPin(context, 'To export records') || !context.mounted) {
      return;
    }
    await export(context);
  }

  Future<void> _exportInventory(BuildContext context) async {
    try {
      final products = context.read<ProductProvider>().products;
      await CsvExporter.exportProducts(products);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _exportSales(BuildContext context) async {
    try {
      final sales = context.read<SaleProvider>().sales;
      final db = DatabaseHelper();
      final itemsMap = <int, dynamic>{};
      for (final sale in sales) {
        itemsMap[sale.id!] = await db.getSaleItems(sale.id!);
      }
      if (context.mounted) {
        await CsvExporter.exportSales(sales, Map.from(itemsMap));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _exportExpenses(BuildContext context) async {
    try {
      final expenses = context.read<ExpenseProvider>().expenses;
      await CsvExporter.exportExpenses(expenses);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _exportReceivables(BuildContext context) async {
    try {
      final receivables = context.read<ReceivableProvider>().receivables;
      await CsvExporter.exportReceivables(receivables);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _exportPayables(BuildContext context) async {
    try {
      final payables = context.read<PayableProvider>().payables;
      await CsvExporter.exportPayables(payables);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _exportAssets(BuildContext context) async {
    try {
      final assets = context.read<AssetProvider>().assets;
      await CsvExporter.exportAssets(assets);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _clearAll(BuildContext context) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Clear All Data',
      message:
          'This will permanently delete ALL products, sales, expenses, receivables, payables, assets, accounts, family expenses, targets and the debt limit. This cannot be undone.\n\nType "DELETE" to confirm.',
      confirmLabel: 'Clear Everything',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;

    // Second confirmation
    final confirmed2 = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('Final Confirmation'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                  'Type "DELETE" in capital letters to confirm:'),
              const SizedBox(height: 8),
              TextField(controller: ctrl, autofocus: true),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, ctrl.text == 'DELETE'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red),
              child: const Text('Clear All Data'),
            ),
          ],
        );
      },
    );

    if (confirmed2 != true || !context.mounted) return;
    if (!await confirmPin(context, 'To delete all records') ||
        !context.mounted) {
      return;
    }

    await DatabaseHelper().clearAllData();
    if (context.mounted) {
      await reloadAllProviders(context);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('All data cleared'),
            backgroundColor: Colors.red),
      );
    }
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Colors.grey.shade500,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final VoidCallback? onTap;

  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: color ?? Colors.grey.shade700),
      title: Text(title,
          style: TextStyle(
              color: color,
              fontWeight:
                  color != null ? FontWeight.w600 : FontWeight.normal)),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      trailing:
          const Icon(Icons.chevron_right, color: Colors.grey, size: 20),
      onTap: onTap,
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/asset.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/section_header.dart';
import 'asset_form_screen.dart';
import 'asset_detail_screen.dart';

class AssetsScreen extends StatelessWidget {
  const AssetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Asset Register')),
      body: Consumer<AssetProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final assets = provider.assets;
          final byCategory = provider.valueByCategory;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Summary
              StatCard(
                title: 'Total Asset Value',
                value: formatCurrencyCompact(provider.totalCurrentValue),
                fullValue: formatCurrency(provider.totalCurrentValue),
                subtitle:
                    'Purchase cost: ${formatCurrencyCompact(provider.totalPurchaseCost)}',
                icon: Icons.business_outlined,
                color: AppTheme.secondaryColor,
              ),
              const SizedBox(height: 8),

              if (byCategory.isNotEmpty) ...[
                const SectionHeader(title: 'BY CATEGORY'),
                Card(
                  child: Column(
                    children: byCategory.entries
                        .toList()
                        .asMap()
                        .entries
                        .map((entry) {
                      final i = entry.key;
                      final cat = entry.value;
                      return Column(
                        children: [
                          ListTile(
                            title: Text(cat.key,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w500)),
                            trailing: Text(
                              formatCurrency(cat.value),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (i < byCategory.length - 1)
                            const Divider(height: 1),
                        ],
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              const SectionHeader(title: 'ALL ASSETS'),

              if (assets.isEmpty)
                EmptyState(
                  icon: Icons.business_outlined,
                  title: 'No assets registered',
                  subtitle:
                      'Register vehicles, tools, equipment, and more',
                  actionLabel: 'Add Asset',
                  onAction: () => _openForm(context, null),
                )
              else
                ...assets.map((a) => _AssetTile(
                      asset: a,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              AssetDetailScreen(assetId: a.id!),
                        ),
                      ),
                      onEdit: () => _openForm(context, a),
                    )),
              const SizedBox(height: 80),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'assets_fab',
        onPressed: () => _openForm(context, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  void _openForm(BuildContext context, Asset? asset) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AssetFormScreen(asset: asset)),
    );
  }
}

class _AssetTile extends StatelessWidget {
  final Asset asset;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  const _AssetTile({
    required this.asset,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final depreciated = asset.computeDepreciatedValue(DateTime.now());
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        onTap: onTap,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppTheme.secondaryColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            _categoryIcon(asset.category),
            color: AppTheme.secondaryColor,
            size: 20,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                asset.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            StatusChip(status: asset.status),
          ],
        ),
        subtitle: Text(
          '${asset.category}  ·  ${formatDate(asset.purchaseDate)}'
          '${asset.depreciationRate != null ? '  ·  ${asset.depreciationRate}%/yr' : ''}',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: SizedBox(
          width: 110,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Sold and disposed assets show what they went for.
              Text(
                formatCurrency(asset.isActive ? depreciated : asset.currentValue),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppTheme.secondaryColor,
                ),
              ),
              if (asset.hasDepreciation && asset.isActive)
                Text(
                  'Cost: ${formatCurrency(asset.purchaseCost)}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 10, color: Colors.grey.shade500),
                ),
            ],
          ),
        ),
        onLongPress: onEdit,
      ),
    );
  }

  static IconData _categoryIcon(String cat) {
    switch (cat.toLowerCase()) {
      case 'vehicle':
        return Icons.local_shipping_outlined;
      case 'machinery':
        return Icons.precision_manufacturing_outlined;
      case 'tools':
        return Icons.hardware_outlined;
      case 'equipment':
        return Icons.build_outlined;
      case 'furniture':
        return Icons.chair_outlined;
      case 'premises':
        return Icons.home_work_outlined;
      default:
        return Icons.business_outlined;
    }
  }
}

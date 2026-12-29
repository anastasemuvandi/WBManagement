import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/product.dart';
import '../../../core/models/stock_batch.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/section_header.dart';
import '../../../ui/widgets/stat_card.dart';
import 'products_screen.dart';
import 'purchase_calculator_screen.dart';
import 'restock_history_screen.dart';
import 'restock_screen.dart';
import 'stock_adjustment_dialog.dart';

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stock Inventory'),
        actions: [
          IconButton(
            icon: const Icon(Icons.calculate_outlined),
            tooltip: 'Purchase Unit Price',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const PurchaseCalculatorScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Restock History',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RestockHistoryScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.category_outlined),
            tooltip: 'Manage Products',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProductsScreen()),
            ),
          ),
        ],
      ),
      body: Consumer<ProductProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final active = provider.activeProducts;

          return RefreshIndicator(
            onRefresh: () => provider.load(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Summary
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: 'Total Stock Value',
                        value: formatCurrencyCompact(provider.totalStockValue),
                        fullValue: formatCurrency(provider.totalStockValue),
                        icon: Icons.inventory_2_outlined,
                        color: AppTheme.primaryColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: 'Products',
                        value: active.length.toString(),
                        subtitle: 'Active',
                        icon: Icons.category_outlined,
                        color: AppTheme.secondaryColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        title: 'Low Stock',
                        value: provider.lowStockProducts.length.toString(),
                        subtitle: 'Need restock',
                        icon: Icons.warning_amber_outlined,
                        color: AppTheme.lowStockColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (provider.lowStockProducts.isNotEmpty) ...[
                  const SectionHeader(title: 'LOW STOCK ALERT'),
                  ...provider.lowStockProducts.map((p) => _ProductTile(
                        product: p,
                        batches: provider.batchesFor(p.id!),
                        stockValue: provider.stockValueOf(p),
                        highlight: true,
                        onRestock: () => _openRestock(context, p),
                        onAdjust: () =>
                            showStockAdjustmentDialog(context, product: p),
                      )),
                  const SizedBox(height: 12),
                ],

                SectionHeader(
                  title: 'ALL STOCK',
                  actionLabel: 'Manage',
                  onAction: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ProductsScreen()),
                  ),
                ),

                if (active.isEmpty)
                  EmptyState(
                    icon: Icons.inventory_2_outlined,
                    title: 'No products yet',
                    subtitle: 'Add products to start tracking inventory',
                    actionLabel: 'Add Product',
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ProductsScreen()),
                    ),
                  )
                else
                  ...active.map((p) => _ProductTile(
                        product: p,
                        batches: provider.batchesFor(p.id!),
                        stockValue: provider.stockValueOf(p),
                        highlight: false,
                        onRestock: () => _openRestock(context, p),
                        onAdjust: () =>
                            showStockAdjustmentDialog(context, product: p),
                      )),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'inventory_fab',
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const RestockScreen()),
        ),
        icon: const Icon(Icons.add_box_outlined),
        label: const Text('Restock'),
      ),
    );
  }

  void _openRestock(BuildContext context, Product product) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RestockScreen(preselectedProduct: product),
      ),
    ).then((_) => context.read<DashboardProvider>().load());
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final List<StockBatch> batches;
  final double stockValue;
  final bool highlight;
  final VoidCallback onRestock;
  final VoidCallback onAdjust;

  const _ProductTile({
    required this.product,
    required this.batches,
    required this.stockValue,
    required this.highlight,
    required this.onRestock,
    required this.onAdjust,
  });

  @override
  Widget build(BuildContext context) {
    final isLow = product.isLowStock;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      color: highlight ? AppTheme.lowStockColor.withValues(alpha: 0.05) : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Wrap so a long name pushes the badge to the next line
                  // instead of overflowing into the value column.
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (isLow) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.lowStockColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Low Stock',
                            style: TextStyle(
                              fontSize: 10,
                              color: AppTheme.lowStockColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (product.description?.isNotEmpty == true)
                    Text(
                      product.description!,
                      style: TextStyle(
                          fontSize: 12, color: Colors.grey.shade500),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '${product.quantityInPieces} pcs',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: isLow
                              ? AppTheme.lowStockColor
                              : AppTheme.secondaryColor,
                          fontSize: 15,
                        ),
                      ),
                      Flexible(
                        child: Text(
                          ' / threshold: ${product.lowStockThreshold}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey.shade400),
                        ),
                      ),
                    ],
                  ),
                  if (batches.length > 1)
                    // Stock bought at different prices, one line per price.
                    ...batches.map((b) => Text(
                          '${b.quantity} pcs  ·  Buy: ${formatCurrency(b.purchasePrice)}  ·  Sell: ${formatCurrency(b.sellingPrice)}',
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey.shade500),
                        ))
                  else
                    Text(
                      'Sell: ${formatCurrency(batches.firstOrNull?.sellingPrice ?? product.defaultSellingPrice)}  ·  Buy: ${formatCurrency(batches.firstOrNull?.purchasePrice ?? product.defaultPurchasePrice)}',
                      style: TextStyle(
                          fontSize: 11, color: Colors.grey.shade500),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatCurrency(stockValue),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryColor,
                  ),
                ),
                const Text('stock value',
                    style:
                        TextStyle(fontSize: 10, color: Colors.grey)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 32,
                  child: OutlinedButton.icon(
                    onPressed: onRestock,
                    icon: const Icon(Icons.add, size: 14),
                    label: const Text('Restock', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 0),
                    ),
                  ),
                ),
                // Stock lost, stolen, damaged or found outside a sale or
                // restock.
                SizedBox(
                  height: 32,
                  child: TextButton.icon(
                    onPressed: onAdjust,
                    icon: const Icon(Icons.tune, size: 14),
                    label: const Text('Adjust', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 0),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/models/product.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/confirmation_dialog.dart';
import 'product_form_screen.dart';

class ProductsScreen extends StatelessWidget {
  const ProductsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Products')),
      body: Consumer<ProductProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final products = provider.products;
          if (products.isEmpty) {
            return EmptyState(
              icon: Icons.category_outlined,
              title: 'No products yet',
              subtitle: 'Add products to track inventory and make sales',
              actionLabel: 'Add Product',
              onAction: () => _openForm(context, null),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: products.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (ctx, i) => _ProductTile(
              product: products[i],
              onEdit: () => _openForm(context, products[i]),
              onToggle: () => provider.toggleStatus(products[i]),
              onDelete: () => _delete(context, products[i], provider),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'products_fab',
        onPressed: () => _openForm(context, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  void _openForm(BuildContext context, Product? product) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductFormScreen(product: product),
      ),
    );
  }

  Future<void> _delete(
      BuildContext context, Product product, ProductProvider provider) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Product',
      message:
          'Delete "${product.name}"? This cannot be undone. Past sale records will keep the product name.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed) await provider.deleteProduct(product.id!);
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _ProductTile({
    required this.product,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: product.isActive
                ? AppTheme.primaryColor.withValues(alpha: 0.1)
                : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.carpenter_outlined,
            color: product.isActive
                ? AppTheme.primaryColor
                : Colors.grey.shade400,
            size: 20,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                product.name,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: product.isActive
                      ? null
                      : Colors.grey.shade400,
                ),
              ),
            ),
            if (!product.isActive)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Inactive',
                  style: TextStyle(
                      fontSize: 10, color: Colors.grey.shade500),
                ),
              ),
          ],
        ),
        subtitle: Text(
          'Buy: ${formatCurrency(product.defaultPurchasePrice)}  ·  Sell: ${formatCurrency(product.defaultSellingPrice)}'
          '  ·  ${product.quantityInPieces} pcs',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Edit')),
            PopupMenuItem(
              value: 'toggle',
              child: Text(
                  product.isActive ? 'Deactivate' : 'Activate'),
            ),
            const PopupMenuItem(
              value: 'delete',
              child: Text('Delete',
                  style: TextStyle(color: Colors.red)),
            ),
          ],
          onSelected: (v) {
            if (v == 'edit') onEdit();
            if (v == 'toggle') onToggle();
            if (v == 'delete') onDelete();
          },
        ),
      ),
    );
  }
}

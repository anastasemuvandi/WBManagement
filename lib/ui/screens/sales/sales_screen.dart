import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/models/sale.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/closed_year.dart';
import 'create_sale_screen.dart';
import 'sale_detail_screen.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sales'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                _FilterChip(
                  label: 'All',
                  value: 'all',
                  current: _filter,
                  onTap: (v) => setState(() => _filter = v),
                ),
                const SizedBox(width: 8),
                _FilterChip(
                  label: 'Paid',
                  value: 'cash',
                  current: _filter,
                  onTap: (v) => setState(() => _filter = v),
                ),
                const SizedBox(width: 8),
                _FilterChip(
                  label: 'Debt',
                  value: 'debt',
                  current: _filter,
                  onTap: (v) => setState(() => _filter = v),
                ),
              ],
            ),
          ),
        ),
      ),
      body: Consumer<SaleProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final sales = _filter == 'all'
              ? provider.sales
              : provider.sales
                  .where((s) => s.paymentType == _filter)
                  .toList();

          if (sales.isEmpty) {
            return EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No sales yet',
              subtitle: 'Tap + to record your first sale',
              actionLabel: 'New Sale',
              onAction: () => _openCreate(context),
            );
          }

          return RefreshIndicator(
            onRefresh: () => provider.load(),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: sales.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (ctx, i) => _SaleTile(
                sale: sales[i],
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SaleDetailScreen(saleId: sales[i].id!),
                  ),
                ),
                onEdit: () => openSaleEditor(context, sales[i]),
                onDelete: () => _deleteSale(context, sales[i]),
              ),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'sales_fab',
        onPressed: () => _openCreate(context),
        icon: const Icon(Icons.add),
        label: const Text('New Sale'),
      ),
    );
  }

  void _openCreate(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CreateSaleScreen()),
    ).then((_) => context.read<DashboardProvider>().load());
  }

  Future<void> _deleteSale(BuildContext context, Sale sale) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Sale',
      message:
          'Delete this sale? Stock will be restored'
          '${sale.paidAmount > 0 ? ', its payments taken back out of their accounts' : ''}'
          '${sale.isDebt ? ' and the debt record removed' : ''}.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    if (!await confirmClosedYear(context, [sale.date]) || !context.mounted) {
      return;
    }

    final sales = context.read<SaleProvider>();
    final ok = await sales.deleteSale(sale.id!);
    if (ok && context.mounted) {
      context.read<ProductProvider>().load();
      context.read<CashAccountProvider>().load();
      context.read<ReceivableProvider>().load();
      context.read<DashboardProvider>().load();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sale deleted')),
      );
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(sales.error, 'Could not delete the sale')),
      ));
    }
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final String value;
  final String current;
  final ValueChanged<String> onTap;

  const _FilterChip({
    required this.label,
    required this.value,
    required this.current,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = current == value;
    return GestureDetector(
      onTap: () => onTap(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryColor
              : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? AppTheme.primaryColor
                : Colors.grey.shade300,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.grey.shade700,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  final Sale sale;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _SaleTile({
    required this.sale,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: sale.isCash
              ? AppTheme.cashColor.withValues(alpha: 0.12)
              : AppTheme.debtColor.withValues(alpha: 0.12),
          child: Icon(
            sale.isCash ? Icons.payments_outlined : Icons.credit_card_outlined,
            color: sale.isCash ? AppTheme.cashColor : AppTheme.debtColor,
            size: 20,
          ),
        ),
        title: Text(
          sale.customerName?.isNotEmpty == true
              ? sale.customerName!
              : 'Walk-in',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          sale.paymentMethodsLabel.isEmpty
              ? formatDate(sale.date)
              : '${formatDate(sale.date)}  ·  ${sale.paymentMethodsLabel}',
        ),
        trailing: SizedBox(
          width: 130,
          child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // Shrinks a long total to fit beside the menu button instead of
            // overflowing.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatCurrency(sale.totalAmount),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: sale.isCash
                            ? AppTheme.cashColor.withValues(alpha: 0.1)
                            : AppTheme.debtColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        sale.settlementLabel,
                        style: TextStyle(
                          fontSize: 10,
                          color: sale.isCash
                              ? AppTheme.cashColor
                              : AppTheme.debtColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
              itemBuilder: (_) => [
                const PopupMenuItem(
                    value: 'view', child: Text('View Details')),
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                const PopupMenuItem(
                    value: 'delete', child: Text('Delete')),
              ],
              onSelected: (v) {
                if (v == 'view') onTap();
                if (v == 'edit') onEdit();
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

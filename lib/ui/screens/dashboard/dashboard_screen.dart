import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/section_header.dart';
import '../sales/create_sale_screen.dart';
import '../inventory/restock_screen.dart';
import '../expenses/expense_form_screen.dart';
import '../settings/backup_section.dart';
import '../settings/settings_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('TimberB Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => context.read<DashboardProvider>().load(),
          ),
        ],
      ),
      body: Consumer2<DashboardProvider, ProductProvider>(
        builder: (context, dash, prod, _) {
          if (dash.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final m = dash.metrics;
          return RefreshIndicator(
            onRefresh: () => context.read<DashboardProvider>().load(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Quick Actions
                _QuickActions(),
                const SizedBox(height: 16),

                // Today's stats
                const SectionHeader(title: "TODAY'S SUMMARY"),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: "Today's Revenue",
                        value: formatCurrencyCompact(m.todayRevenue),
                        fullValue: formatCurrency(m.todayRevenue),
                        subtitle: '${m.todaySaleCount} sales',
                        icon: Icons.today,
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
                        title: 'Paid Sales',
                        value: formatCurrencyCompact(m.todayCash),
                        fullValue: formatCurrency(m.todayCash),
                        icon: Icons.payments_outlined,
                        color: AppTheme.cashColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        title: 'Credit Sales',
                        value: formatCurrencyCompact(m.todayDebt),
                        fullValue: formatCurrency(m.todayDebt),
                        icon: Icons.credit_card_outlined,
                        color: AppTheme.debtColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // This month
                const SectionHeader(title: 'THIS MONTH'),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: 'Revenue',
                        value: formatCurrencyCompact(m.monthRevenue),
                        fullValue: formatCurrency(m.monthRevenue),
                        icon: Icons.trending_up,
                        color: AppTheme.secondaryColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        title: 'Net Profit',
                        value: formatCurrencyCompact(m.monthProfit),
                        fullValue: formatCurrency(m.monthProfit),
                        icon: Icons.account_balance,
                        color: m.monthProfit >= 0
                            ? AppTheme.successColor
                            : AppTheme.errorColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: 'Expenses',
                        value: formatCurrencyCompact(m.monthExpenses),
                        fullValue: formatCurrency(m.monthExpenses),
                        icon: Icons.money_off_outlined,
                        color: AppTheme.warningColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        title: 'COGS',
                        value: formatCurrencyCompact(m.monthCogs),
                        fullValue: formatCurrency(m.monthCogs),
                        subtitle: 'Cost of wood sold',
                        icon: Icons.inventory_2_outlined,
                        color: AppTheme.warningColor,
                      ),
                    ),
                  ],
                ),
                if (m.monthStockLosses.abs() >= 0.005) ...[
                  const SizedBox(height: 8),
                  StockLossesCard(amount: m.monthStockLosses),
                ],
                const SizedBox(height: 16),

                // Financial position
                const SectionHeader(title: 'FINANCIAL POSITION'),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: 'Receivables',
                        value: formatCurrencyCompact(m.totalReceivables),
                        fullValue: formatCurrency(m.totalReceivables),
                        subtitle: 'Owed to you',
                        icon: Icons.call_received,
                        color: AppTheme.infoColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        title: 'Payables',
                        value: formatCurrencyCompact(m.totalPayables),
                        fullValue: formatCurrency(m.totalPayables),
                        subtitle: 'You owe',
                        icon: Icons.call_made,
                        color: AppTheme.debtColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        title: 'Stock Value',
                        value: formatCurrencyCompact(m.stockValue),
                        fullValue: formatCurrency(m.stockValue),
                        icon: Icons.inventory_2_outlined,
                        color: AppTheme.primaryColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        title: 'Asset Value',
                        value: formatCurrencyCompact(m.assetValue),
                        fullValue: formatCurrency(m.assetValue),
                        icon: Icons.business_outlined,
                        color: AppTheme.secondaryColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Alerts
                if (m.lowStockCount > 0 || dash.backupDue)
                  const SectionHeader(title: 'ALERTS'),
                if (dash.backupDue) ...[
                  Card(
                    color: AppTheme.infoColor.withValues(alpha: 0.1),
                    child: ListTile(
                      leading: const Icon(Icons.backup_outlined,
                          color: AppTheme.infoColor),
                      title: Text(
                        dash.lastBackup == null
                            ? 'Your records are not backed up yet'
                            : 'Last backup: ${formatDate(dash.lastBackup!)}',
                        style: const TextStyle(
                          color: AppTheme.infoColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text('Tap to back up now'),
                      onTap: () => backUp(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (m.lowStockCount > 0) ...[
                  Card(
                    color: AppTheme.lowStockColor.withValues(alpha: 0.1),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              color: AppTheme.lowStockColor),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${m.lowStockCount} product(s) are running low on stock',
                              style: const TextStyle(
                                color: AppTheme.lowStockColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Top products
                if (m.topProducts.isNotEmpty) ...[
                  const SectionHeader(title: 'TOP PRODUCTS THIS PERIOD'),
                  Card(
                    child: Column(
                      children: m.topProducts.asMap().entries.map((entry) {
                        final i = entry.key;
                        final p = entry.value;
                        return Column(
                          children: [
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                    AppTheme.primaryColor.withValues(alpha: 0.1),
                                child: Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    color: AppTheme.primaryColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              title: Text(p['name'] as String? ?? ''),
                              subtitle: Text(
                                  '${p['total_qty']} pcs sold'),
                              trailing: Text(
                                formatCurrencyCompact(
                                    (p['total_revenue'] as num).toDouble()),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.secondaryColor,
                                ),
                              ),
                            ),
                            if (i < m.topProducts.length - 1)
                              const Divider(height: 1),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'QUICK ACTIONS',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade600,
                    letterSpacing: 0.5,
                  ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _ActionBtn(
                  label: 'New Sale',
                  icon: Icons.add_shopping_cart,
                  color: AppTheme.secondaryColor,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const CreateSaleScreen()),
                  ),
                ),
                const SizedBox(width: 8),
                _ActionBtn(
                  label: 'Restock',
                  icon: Icons.add_box_outlined,
                  color: AppTheme.primaryColor,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const RestockScreen()),
                  ),
                ),
                const SizedBox(width: 8),
                _ActionBtn(
                  label: 'Expense',
                  icon: Icons.receipt_outlined,
                  color: AppTheme.warningColor,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const ExpenseFormScreen()),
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

class _ActionBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ActionBtn({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

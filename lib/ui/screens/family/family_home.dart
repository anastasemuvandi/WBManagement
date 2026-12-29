import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/family/family_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../theme/app_theme.dart';
import '../finance/cash_account_detail_screen.dart';
import '../reserve/reserve_card.dart';
import 'family_style.dart';
import 'budget_progress.dart';
import 'family_expense_tile.dart';
import 'family_expense_form_screen.dart';
import 'family_budget_screen.dart';
import 'family_expenses_screen.dart';
import 'family_insights_screen.dart';
import 'family_reports_screen.dart';
import 'family_settings_screen.dart';

/// The family side of the Expenses tab: this month's spending, the
/// business accounts it is paid from and the latest expenses, with the way to everything else.
class FamilyHome extends StatelessWidget {
  const FamilyHome({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    final cash = context.watch<CashAccountProvider>();
    final accounts = cash.accounts;
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthExpenses = provider.expensesInRange(monthStart, now);
    final spent = provider.totalFor(monthExpenses);
    final mk = monthKey(now);
    final overall = provider.overallBudget(mk);
    final recent = provider.expenses.take(5).toList();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => Future.wait([provider.loadAll(), cash.load()]),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final (icon, label, screen) in const [
                  (
                    Icons.receipt_long_outlined,
                    'All expenses',
                    FamilyExpensesScreen()
                  ),
                  (
                    Icons.account_balance_wallet_outlined,
                    'Budget',
                    FamilyBudgetScreen()
                  ),
                  (Icons.bar_chart_outlined, 'Reports', FamilyReportsScreen()),
                  (
                    Icons.lightbulb_outlined,
                    'Insights',
                    FamilyInsightsScreen()
                  ),
                  (Icons.settings_outlined, 'Settings', FamilySettingsScreen()),
                ])
                  ActionChip(
                    avatar: Icon(icon, size: 18, color: kPrimary),
                    label: Text(label),
                    onPressed: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => screen)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (provider.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('Could not load family expenses: ${provider.error}',
                    style: const TextStyle(color: kDanger)),
              ),

            // What there is to plan with
            const ReserveCard(),
            const SizedBox(height: 12),

            // Month summary card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppTheme.primaryDark, AppTheme.primaryColor],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formatFullMonth(now),
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.w500)),
                  const SizedBox(height: 4),
                  Text(formatCurrency(spent),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1)),
                  const SizedBox(height: 4),
                  const Text('spent this month',
                      style: TextStyle(color: Colors.white70, fontSize: 13)),
                  if (overall != null) ...[
                    const SizedBox(height: 16),
                    const Divider(color: Colors.white24),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Budget',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 11)),
                              Text(formatCurrency(overall.amount),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Remaining',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 11)),
                              Text(
                                formatCurrency(overall.amount - spent),
                                style: TextStyle(
                                    color: (overall.amount - spent) < 0
                                        ? const Color(0xFFFF8787)
                                        : Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: overall.amount > 0
                                  ? (spent / overall.amount).clamp(0, 1)
                                  : 0,
                              backgroundColor: Colors.white24,
                              valueColor:
                                  const AlwaysStoppedAnimation(Colors.white),
                              minHeight: 6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // The accounts expenses are paid from
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Funds',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: kTextPrimary)),
                Text('Total ${formatCurrency(cash.totalBalance)}',
                    style:
                        const TextStyle(fontSize: 12, color: kTextSecondary)),
              ],
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  if (accounts.isEmpty)
                    const ListTile(
                      leading: Icon(Icons.account_balance_wallet_outlined),
                      title: Text('No accounts yet'),
                      subtitle: Text('Add your MoMo, cash or bank in '
                          'Finance → Accounts'),
                    ),
                  for (final (i, a) in accounts.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 64),
                    ListTile(
                      leading: Icon(
                          switch (a.type) {
                            'momo' => Icons.phone_android,
                            'bank' => Icons.account_balance_outlined,
                            _ => Icons.payments_outlined,
                          },
                          color: kPrimary),
                      title: Text(a.name,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text(a.typeLabel,
                          style: const TextStyle(
                              fontSize: 12, color: kTextSecondary)),
                      trailing: Text(formatCurrency(a.balance),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: a.balance < 0 ? kDanger : kTextPrimary)),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                CashAccountDetailScreen(accountId: a.id!)),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Budget progress (if set)
            if (overall != null) ...[
              BudgetProgressCard(
                label: 'Overall Monthly Budget',
                spent: spent,
                budget: overall.amount,
              ),
              const SizedBox(height: 24),
            ],

            // Recent expenses
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Recent Expenses',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: kTextPrimary)),
                if (provider.expenses.isNotEmpty)
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const FamilyExpensesScreen()),
                    ),
                    child: Text('See all (${provider.expenses.length})'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (recent.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kDivider),
                ),
                child: Column(
                  children: [
                    Icon(Icons.receipt_outlined,
                        size: 48, color: kTextSecondary.withValues(alpha: 0.4)),
                    const SizedBox(height: 8),
                    const Text('No expenses yet',
                        style: TextStyle(color: kTextSecondary, fontSize: 14)),
                    const SizedBox(height: 4),
                    const Text('Tap + to add your first expense',
                        style: TextStyle(color: kTextSecondary, fontSize: 12)),
                  ],
                ),
              )
            else
              Card(
                child: Column(
                  children: recent.asMap().entries.map((e) {
                    return Column(
                      children: [
                        FamilyExpenseTile(
                          expense: e.value,
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => FamilyExpenseFormScreen(
                                      expense: e.value)),
                            );
                          },
                        ),
                        if (e.key < recent.length - 1)
                          const Divider(height: 1, indent: 64),
                      ],
                    );
                  }).toList(),
                ),
              ),
            // Room to scroll clear of the button.
            const SizedBox(height: 72),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'family-home',
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FamilyExpenseFormScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Add Expense',
            style: TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

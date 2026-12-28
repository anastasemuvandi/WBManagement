import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/family/family_models.dart';
import '../../../core/family/family_provider.dart';
import 'family_style.dart';
import 'budget_progress.dart';

class FamilyBudgetScreen extends StatefulWidget {
  const FamilyBudgetScreen({super.key});

  @override
  State<FamilyBudgetScreen> createState() => _FamilyBudgetScreenState();
}

class _FamilyBudgetScreenState extends State<FamilyBudgetScreen> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    _month = DateTime(DateTime.now().year, DateTime.now().month);
  }

  void _prevMonth() {
    setState(() => _month = DateTime(_month.year, _month.month - 1));
  }

  void _nextMonth() {
    final now = DateTime.now();
    if (_month.year < now.year ||
        (_month.year == now.year && _month.month < now.month)) {
      setState(() => _month = DateTime(_month.year, _month.month + 1));
    }
  }

  Future<void> _showBudgetDialog({
    int? categoryId,
    Budget? existing,
  }) async {
    final ctrl = TextEditingController(
        text: existing != null ? formatAmountInput(existing.amount) : '');
    final provider = context.read<FamilyProvider>();
    final mk = monthKey(_month);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(categoryId == null
            ? 'Overall Budget'
            : '${provider.categoryById(categoryId)?.name ?? ""} Budget'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            ThousandsSeparatorInputFormatter(),
          ],
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Monthly Budget (RWF)',
            prefixText: 'RWF ',
          ),
        ),
        actions: [
          if (existing != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await provider.deleteBudget(existing.id!);
              },
              child: const Text('Remove', style: TextStyle(color: kDanger)),
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final amount = parseAmount(ctrl.text);
              if (amount == null || amount <= 0) return;
              final budget = Budget(
                id: existing?.id,
                month: mk,
                categoryId: categoryId,
                amount: amount,
              );
              await provider.upsertBudget(budget);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    final mk = monthKey(_month);
    final monthStart = DateTime(_month.year, _month.month, 1);
    final monthEnd = DateTime(_month.year, _month.month + 1, 0);
    final monthExpenses = provider.expensesInRange(monthStart, monthEnd);
    final spent = provider.totalFor(monthExpenses);
    final catTotals = provider.categoryTotals(monthExpenses);
    final overall = provider.overallBudget(mk);
    final now = DateTime.now();
    final canGoNext = _month.year < now.year ||
        (_month.year == now.year && _month.month < now.month);

    return Scaffold(
      appBar: AppBar(title: const Text('Family Budget')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Month navigation
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                  onPressed: _prevMonth, icon: const Icon(Icons.chevron_left)),
              Text(formatFullMonth(_month),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              IconButton(
                  onPressed: canGoNext ? _nextMonth : null,
                  icon: const Icon(Icons.chevron_right)),
            ],
          ),
          const SizedBox(height: 12),

          // Overall budget
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Overall Budget',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: kTextPrimary)),
              TextButton.icon(
                onPressed: () => _showBudgetDialog(existing: overall),
                icon: Icon(overall == null ? Icons.add : Icons.edit_outlined,
                    size: 16),
                label: Text(overall == null ? 'Set Budget' : 'Edit'),
              ),
            ],
          ),
          BudgetProgressCard(
            label: 'Total Monthly Spending',
            spent: spent,
            budget: overall?.amount ?? 0,
          ),

          const SizedBox(height: 24),

          // Per-category budgets
          const Text('Category Budgets',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: kTextPrimary)),
          const SizedBox(height: 8),
          ...provider.categories.map((cat) {
            final catBudget = provider.categoryBudget(mk, cat.id!);
            final catSpent = catTotals[cat.id] ?? 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: BudgetProgressCard(
                label: cat.name,
                spent: catSpent,
                budget: catBudget?.amount ?? 0,
                onEdit: () => _showBudgetDialog(
                  categoryId: cat.id,
                  existing: catBudget,
                ),
              ),
            );
          }),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

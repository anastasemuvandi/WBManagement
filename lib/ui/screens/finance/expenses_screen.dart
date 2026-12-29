import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/models/expense.dart';
import '../../../core/providers/expense_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/closed_year.dart';
import '../expenses/expense_form_screen.dart';
import '../family/family_home.dart';

/// The Expenses tab: the business's expenses or the family's, which are kept
/// apart, one at a time.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen>
    with AutomaticKeepAliveClientMixin {
  bool _family = false;

  // Keeps the choice while another Finance tab is on show.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.storefront_outlined),
                  label: Text('Business Exp'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.family_restroom),
                  label: Text('Family Exp'),
                ),
              ],
              selected: {_family},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _family = s.first),
            ),
          ),
        ),
        Expanded(
          child: _family ? const FamilyHome() : const _BusinessExpenses(),
        ),
      ],
    );
  }
}

class _BusinessExpenses extends StatelessWidget {
  const _BusinessExpenses();

  @override
  Widget build(BuildContext context) {
    return Consumer<ExpenseProvider>(
      builder: (context, provider, _) {
        if (provider.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        final expenses = provider.expenses;

        return Scaffold(
          body: expenses.isEmpty
              ? EmptyState(
                  icon: Icons.receipt_outlined,
                  title: 'No expenses recorded',
                  subtitle: 'Track your business expenses here',
                  actionLabel: 'Add Expense',
                  onAction: () => _openForm(context, null),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: expenses.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (ctx, i) => _ExpenseTile(
                    expense: expenses[i],
                    onEdit: () => _openForm(context, expenses[i]),
                    onDelete: () => _delete(context, expenses[i], provider),
                  ),
                ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'expense_fab',
            onPressed: () => _openForm(context, null),
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }

  void _openForm(BuildContext context, Expense? expense) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen(expense: expense),
      ),
    );
  }

  Future<void> _delete(
      BuildContext context, Expense expense, ExpenseProvider provider) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Expense',
      message:
          'Delete this expense of ${formatCurrency(expense.amount)}?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    if (await confirmClosedYear(context, [expense.date])) {
      await provider.deleteExpense(expense.id!);
      if (context.mounted) {
        context.read<DashboardProvider>().load();
        context.read<CashAccountProvider>().load();
      }
    }
  }
}

class _ExpenseTile extends StatelessWidget {
  final Expense expense;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _ExpenseTile({
    required this.expense,
    required this.onEdit,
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
            color: AppTheme.warningColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            _categoryIcon(expense.category),
            color: AppTheme.warningColor,
            size: 20,
          ),
        ),
        title: Text(
          expense.category,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${formatDate(expense.date)}  ·  ${capitalize(expense.type)}'
          '${expense.paidFromAccounts ? '  ·  ${expense.methodsLabel}' : ''}'
          '${expense.note != null ? '  ·  ${expense.note}' : ''}',
          style: const TextStyle(fontSize: 11),
          overflow: TextOverflow.ellipsis,
        ),
        trailing: SizedBox(
          width: 120,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  formatCurrency(expense.amount),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 18),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete',
                          style: TextStyle(color: Colors.red))),
                ],
                onSelected: (v) {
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

  static IconData _categoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'rent':
        return Icons.home_outlined;
      case 'electricity':
        return Icons.electric_bolt_outlined;
      case 'wages':
        return Icons.people_outlined;
      case 'transport':
        return Icons.local_shipping_outlined;
      case 'fuel':
        return Icons.local_gas_station_outlined;
      case 'maintenance':
        return Icons.build_outlined;
      case 'taxes':
        return Icons.account_balance_outlined;
      default:
        return Icons.receipt_outlined;
    }
  }
}

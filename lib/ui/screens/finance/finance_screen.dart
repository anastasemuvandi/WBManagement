import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/expense_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../ui/theme/app_theme.dart';
import 'expenses_screen.dart';
import 'receivables_screen.dart';
import 'payables_screen.dart';
import 'cash_accounts_screen.dart';

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Finance'),
        bottom: TabBar(
          controller: _tab,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            Tab(
              child: Consumer<ExpenseProvider>(
                builder: (_, p, __) => const Text('Expenses'),
              ),
            ),
            Tab(
              child: Consumer<ReceivableProvider>(
                builder: (_, p, __) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Receivables'),
                    if (p.openReceivables.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${p.openReceivables.length}',
                          style: const TextStyle(
                              color: AppTheme.primaryColor,
                              fontSize: 10,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Tab(
              child: Consumer<PayableProvider>(
                builder: (_, p, __) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Payables'),
                    if (p.openPayables.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.red.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${p.openPayables.length}',
                          style: TextStyle(
                              color: Colors.red.shade800,
                              fontSize: 10,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Tab(
              child: Consumer<CashAccountProvider>(
                builder: (_, p, __) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Accounts'),
                    if (p.accounts.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${p.accounts.length}',
                          style: const TextStyle(
                              color: AppTheme.primaryColor,
                              fontSize: 10,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: const [
          ExpensesScreen(),
          ReceivablesScreen(),
          PayablesScreen(),
          CashAccountsScreen(),
        ],
      ),
    );
  }
}

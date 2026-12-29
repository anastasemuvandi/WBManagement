import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/family/family_provider.dart';
import '../../core/providers/product_provider.dart';
import '../../core/providers/sale_provider.dart';
import '../../core/providers/expense_provider.dart';
import '../../core/providers/receivable_provider.dart';
import '../../core/providers/payable_provider.dart';
import '../../core/providers/asset_provider.dart';
import '../../core/providers/dashboard_provider.dart';
import '../../core/providers/cash_account_provider.dart';
import '../../core/providers/reserve_provider.dart';
import 'dashboard/dashboard_screen.dart';
import 'sales/sales_screen.dart';
import 'inventory/inventory_screen.dart';
import 'finance/finance_screen.dart';
import 'reports/reports_screen.dart';
import 'standing/business_standing_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  Timer? _midnight;

  // Whatever is recorded can move the virtual accounts.
  late final Listenable _records = Listenable.merge([
    context.read<ProductProvider>(),
    context.read<SaleProvider>(),
    context.read<ExpenseProvider>(),
    context.read<ReceivableProvider>(),
    context.read<CashAccountProvider>(),
    context.read<FamilyProvider>(),
  ]);
  late final ReserveProvider _reserve = context.read<ReserveProvider>();

  final _screens = const [
    DashboardScreen(),
    SalesScreen(),
    InventoryScreen(),
    FinanceScreen(),
    ReportsScreen(),
    BusinessStandingScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _records.addListener(_reserve.load);
    WidgetsBinding.instance.addObserver(this);
    _awaitMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _records.removeListener(_reserve.load);
    super.dispose();
  }

  /// Timers stand still while the phone sleeps, so the day may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _reserve.load();
    _awaitMidnight();
  }

  /// At midnight the day's profit and contributions move.
  void _awaitMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    _midnight =
        Timer(DateTime(now.year, now.month, now.day + 1).difference(now), () {
      _reserve.load();
      _awaitMidnight();
    });
  }

  Future<void> _loadAll() async {
    if (!mounted) return;
    final futures = [
      context.read<ProductProvider>().load(),
      context.read<SaleProvider>().load(),
      context.read<ExpenseProvider>().load(),
      context.read<ReceivableProvider>().load(),
      context.read<PayableProvider>().load(),
      context.read<AssetProvider>().load(),
      context.read<DashboardProvider>().load(),
      context.read<CashAccountProvider>().load(),
      context.read<FamilyProvider>().loadAll(),
      _reserve.load(),
    ];
    await Future.wait(futures);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Sales',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Stock',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Finance',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Reports',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_outlined),
            selectedIcon: Icon(Icons.account_balance),
            label: 'Standing',
          ),
        ],
      ),
    );
  }
}

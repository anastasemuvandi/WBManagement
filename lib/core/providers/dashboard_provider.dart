import 'package:flutter/foundation.dart';
import '../backup/backup_service.dart';
import '../database/database_helper.dart';
import '../utils/forecasting.dart';

class DashboardMetrics {
  final double todayRevenue;
  final double todayCash;
  final double todayDebt;
  final int todaySaleCount;
  final double monthRevenue;
  // Expenses recorded this month, apart from the cost of the goods sold.
  final double monthExpenses;
  // What the goods sold this month cost to buy.
  final double monthCogs;
  // Stock lost, stolen or damaged this month, less stock found (see
  // DatabaseHelper.getStockLossesForPeriod).
  final double monthStockLosses;
  final double monthProfit;
  final double totalReceivables;
  final double totalPayables;
  final double stockValue;
  final double assetValue;
  final int lowStockCount;
  final List<Map<String, dynamic>> topProducts;
  final List<Map<String, dynamic>> monthlyMetrics;

  const DashboardMetrics({
    required this.todayRevenue,
    required this.todayCash,
    required this.todayDebt,
    required this.todaySaleCount,
    required this.monthRevenue,
    required this.monthExpenses,
    required this.monthCogs,
    this.monthStockLosses = 0,
    required this.monthProfit,
    required this.totalReceivables,
    required this.totalPayables,
    required this.stockValue,
    required this.assetValue,
    required this.lowStockCount,
    required this.topProducts,
    required this.monthlyMetrics,
  });

  static const empty = DashboardMetrics(
    todayRevenue: 0,
    todayCash: 0,
    todayDebt: 0,
    todaySaleCount: 0,
    monthRevenue: 0,
    monthExpenses: 0,
    monthCogs: 0,
    monthProfit: 0,
    totalReceivables: 0,
    totalPayables: 0,
    stockValue: 0,
    assetValue: 0,
    lowStockCount: 0,
    topProducts: [],
    monthlyMetrics: [],
  );
}

class DashboardProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  DashboardMetrics _metrics = DashboardMetrics.empty;
  bool _loading = false;
  String? _error;

  // Whether there are records and none, or none lately, were backed up.
  bool _backupDue = false;
  DateTime? _lastBackup;

  bool get backupDue => _backupDue;
  DateTime? get lastBackup => _lastBackup;

  DashboardMetrics get metrics => _metrics;
  bool get loading => _loading;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final todayEnd = todayStart.add(const Duration(days: 1));
      final monthStart = DateTime(now.year, now.month, 1);
      final monthEnd = DateTime(now.year, now.month + 1, 1);

      final futures = await Future.wait([
        _db.getSalesTotalsForPeriod(todayStart, todayEnd),
        _db.getTodaySaleCount(),
        _db.getSalesTotalsForPeriod(monthStart, monthEnd),
        _db.getExpensesTotalForPeriod(monthStart, monthEnd),
        _db.getCostOfGoodsSoldForPeriod(monthStart, monthEnd),
        _db.getTotalReceivablesBalance(),
        _db.getTotalPayablesBalance(),
        _db.getTotalStockValue(),
        _db.getTotalAssetValue(),
        _db.getTopProducts(5),
        _db.getMonthlyMetrics(6),
        _db.getStockLossesForPeriod(monthStart, monthEnd),
      ]);

      final todayTotals = futures[0] as Map<String, double>;
      final todayCount = futures[1] as int;
      final monthTotals = futures[2] as Map<String, double>;
      final monthExpenses = futures[3] as double;
      final monthCogs = futures[4] as double;
      final receivables = futures[5] as double;
      final payables = futures[6] as double;
      final stockVal = futures[7] as double;
      final assetVal = futures[8] as double;
      final topProds = futures[9] as List<Map<String, dynamic>>;
      final monthly = futures[10] as List<Map<String, dynamic>>;
      final monthLosses = futures[11] as double;

      final monthRev = monthTotals['total'] ?? 0;
      final monthProfit = monthRev - monthExpenses - monthCogs - monthLosses;

      // Count low stock products
      final products = await _db.getProducts(activeOnly: true);
      final lowStock =
          products.where((p) => p.quantityInPieces <= p.lowStockThreshold).length;

      _lastBackup = await BackupService().lastBackup();
      _backupDue = products.isNotEmpty &&
          (_lastBackup == null ||
              now.difference(_lastBackup!) > BackupService.remindAfter);

      _metrics = DashboardMetrics(
        todayRevenue: todayTotals['total'] ?? 0,
        todayCash: todayTotals['cash'] ?? 0,
        todayDebt: todayTotals['debt'] ?? 0,
        todaySaleCount: todayCount,
        monthRevenue: monthRev,
        monthExpenses: monthExpenses,
        monthCogs: monthCogs,
        monthStockLosses: monthLosses,
        monthProfit: monthProfit,
        totalReceivables: receivables,
        totalPayables: payables,
        stockValue: stockVal,
        assetValue: assetVal,
        lowStockCount: lowStock,
        topProducts: topProds,
        monthlyMetrics: monthly,
      );
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<ForecastResult?> getForecast(ForecastHorizon horizon) async {
    try {
      final rawMetrics = await _db.getMonthlyMetrics(24);
      final history = rawMetrics
          .map((m) => MonthlyMetric(
                month: m['month'] as String,
                revenue: (m['revenue'] as num).toDouble(),
                expenses: (m['expenses'] as num).toDouble(),
                cogs: (m['cogs'] as num).toDouble(),
                stockLosses: (m['stock_losses'] as num).toDouble(),
                profit: (m['profit'] as num).toDouble(),
              ))
          .toList();
      return ForecastingEngine.forecast(history, horizon);
    } catch (e) {
      return null;
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

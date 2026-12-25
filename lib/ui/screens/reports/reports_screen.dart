import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/section_header.dart';
import '../../widgets/stat_card.dart';
import 'forecasting_screen.dart';

final _shortMonth = DateFormat('MMM');

enum _Period { daily, weekly, monthly, yearly, custom }

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  _Period _period = _Period.monthly;
  // Chosen days for [_Period.custom], both ends included.
  DateTimeRange? _customRange;
  bool _loading = false;
  List<Map<String, dynamic>> _monthlyData = [];
  List<Map<String, dynamic>> _topProducts = [];
  List<Map<String, dynamic>> _expensesByCategory = [];
  double _revenue = 0, _expenses = 0, _cogs = 0, _stockLosses = 0;
  double _profit = 0;
  double _cashRev = 0, _debtRev = 0;

  final _db = DatabaseHelper();
  // Counts loads, so a slower earlier one never overwrites a later one.
  int _loadCount = 0;
  late final DashboardProvider _dashboard;

  @override
  void initState() {
    super.initState();
    // This tab is built when the app starts, so on its own it would only
    // ever show the data of that moment. Everything that changes the
    // figures reloads the dashboard, so reload along with it.
    _dashboard = context.read<DashboardProvider>();
    _dashboard.addListener(_onDashboardChanged);
    _load();
  }

  @override
  void dispose() {
    _dashboard.removeListener(_onDashboardChanged);
    super.dispose();
  }

  void _onDashboardChanged() {
    if (!_dashboard.loading) _load();
  }

  DateTimeRange _range() {
    final now = DateTime.now();
    switch (_period) {
      case _Period.daily:
        final d = DateTime(now.year, now.month, now.day);
        return DateTimeRange(start: d, end: d.add(const Duration(days: 1)));
      case _Period.weekly:
        final weekStart =
            now.subtract(Duration(days: now.weekday - 1));
        final d = DateTime(weekStart.year, weekStart.month, weekStart.day);
        return DateTimeRange(start: d, end: d.add(const Duration(days: 7)));
      case _Period.monthly:
        return DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: DateTime(now.year, now.month + 1, 1),
        );
      case _Period.yearly:
        return DateTimeRange(
          start: DateTime(now.year, 1, 1),
          end: DateTime(now.year + 1, 1, 1),
        );
      case _Period.custom:
        final c = _customRange!;
        final start = DateTime(c.start.year, c.start.month, c.start.day);
        final last = DateTime(c.end.year, c.end.month, c.end.day);
        return DateTimeRange(
            start: start, end: DateTime(last.year, last.month, last.day + 1));
    }
  }

  void _select(_Period p) {
    setState(() => _period = p);
    _load();
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _customRange ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month, now.day),
          ),
      helpText: 'Report period',
      saveText: 'Apply',
    );
    if (picked == null || !mounted) return;
    _customRange = picked;
    _select(_Period.custom);
  }

  String get _customLabel {
    final c = _customRange;
    if (_period != _Period.custom || c == null) return 'Custom';
    if (c.start.year == c.end.year &&
        c.start.month == c.end.month &&
        c.start.day == c.end.day) {
      return formatDate(c.start);
    }
    return '${formatDate(c.start)} – ${formatDate(c.end)}';
  }

  Future<void> _load() async {
    final load = ++_loadCount;
    setState(() => _loading = true);
    final r = _range();
    final results = await Future.wait([
      _db.getSalesTotalsForPeriod(r.start, r.end),
      _db.getExpensesTotalForPeriod(r.start, r.end),
      _db.getCostOfGoodsSoldForPeriod(r.start, r.end),
      _db.getMonthlyMetrics(12),
      _db.getTopProducts(8),
      _db.getExpensesByCategory(r.start, r.end),
      _db.getStockLossesForPeriod(r.start, r.end),
    ]);

    final totals = results[0] as Map<String, double>;
    final expTotal = results[1] as double;
    final cogsTotal = results[2] as double;
    final monthly = results[3] as List<Map<String, dynamic>>;
    final top = results[4] as List<Map<String, dynamic>>;
    final cats = results[5] as List<Map<String, dynamic>>;
    final lossTotal = results[6] as double;

    if (mounted && load == _loadCount) {
      setState(() {
        _revenue = totals['total'] ?? 0;
        _cashRev = totals['cash'] ?? 0;
        _debtRev = totals['debt'] ?? 0;
        _expenses = expTotal;
        _cogs = cogsTotal;
        _stockLosses = lossTotal;
        _profit = _revenue - _expenses - _cogs - _stockLosses;
        _monthlyData = monthly;
        _topProducts = top;
        _expensesByCategory = cats;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ForecastingScreen()),
            ),
            icon: const Icon(Icons.auto_graph, color: Colors.white),
            label: const Text('Forecast',
                style: TextStyle(color: Colors.white)),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _PeriodChip(
                    label: 'Today',
                    value: _Period.daily,
                    current: _period,
                    onTap: _select,
                  ),
                  const SizedBox(width: 8),
                  _PeriodChip(
                    label: 'This Week',
                    value: _Period.weekly,
                    current: _period,
                    onTap: _select,
                  ),
                  const SizedBox(width: 8),
                  _PeriodChip(
                    label: 'This Month',
                    value: _Period.monthly,
                    current: _period,
                    onTap: _select,
                  ),
                  const SizedBox(width: 8),
                  _PeriodChip(
                    label: 'This Year',
                    value: _Period.yearly,
                    current: _period,
                    onTap: _select,
                  ),
                  const SizedBox(width: 8),
                  _PeriodChip(
                    label: _customLabel,
                    icon: Icons.date_range,
                    value: _Period.custom,
                    current: _period,
                    onTap: (_) => _pickCustomRange(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Period summary
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          title: 'Revenue',
                          value: formatCurrencyCompact(_revenue),
                          fullValue: formatCurrency(_revenue),
                          icon: Icons.trending_up,
                          color: AppTheme.secondaryColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatCard(
                          title: 'Net Profit',
                          value: formatCurrencyCompact(_profit),
                          fullValue: formatCurrency(_profit),
                          icon: Icons.account_balance,
                          color: _profit >= 0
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
                          value: formatCurrencyCompact(_expenses),
                          fullValue: formatCurrency(_expenses),
                          icon: Icons.money_off_outlined,
                          color: AppTheme.warningColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatCard(
                          title: 'COGS',
                          value: formatCurrencyCompact(_cogs),
                          fullValue: formatCurrency(_cogs),
                          icon: Icons.inventory_outlined,
                          color: AppTheme.primaryColor,
                        ),
                      ),
                    ],
                  ),
                  if (_stockLosses.abs() >= 0.005) ...[
                    const SizedBox(height: 8),
                    StockLossesCard(amount: _stockLosses),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          title: 'Paid',
                          value: formatCurrencyCompact(_cashRev),
                          fullValue: formatCurrency(_cashRev),
                          icon: Icons.payments_outlined,
                          color: AppTheme.cashColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatCard(
                          title: 'Credit',
                          value: formatCurrencyCompact(_debtRev),
                          fullValue: formatCurrency(_debtRev),
                          icon: Icons.credit_card_outlined,
                          color: AppTheme.debtColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Revenue trend chart
                  if (_monthlyData.isNotEmpty) ...[
                    const SectionHeader(title: 'MONTHLY TREND (LAST 12 MONTHS)'),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: SizedBox(
                          height: 200,
                          child: _buildRevenueChart(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _Legend(color: AppTheme.secondaryColor, label: 'Revenue'),
                        SizedBox(width: 16),
                        _Legend(
                            color: AppTheme.primaryColor, label: 'All costs'),
                        SizedBox(width: 16),
                        _Legend(
                            color: AppTheme.cashColor, label: 'Profit'),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Expense breakdown
                  if (_expensesByCategory.isNotEmpty) ...[
                    const SectionHeader(title: 'EXPENSE BREAKDOWN'),
                    Card(
                      child: Column(
                        children: _expensesByCategory
                            .asMap()
                            .entries
                            .map((entry) {
                          final i = entry.key;
                          final cat = entry.value;
                          final total =
                              (cat['total'] as num).toDouble();
                          final maxExpense =
                              (_expensesByCategory.first['total'] as num)
                                  .toDouble();
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 8),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                            child: Text(
                                                cat['category']
                                                    as String,
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.w500))),
                                        Text(
                                          formatCurrency(total),
                                          style: const TextStyle(
                                              fontWeight:
                                                  FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    LinearProgressIndicator(
                                      value: maxExpense > 0
                                          ? total / maxExpense
                                          : 0,
                                      backgroundColor:
                                          Colors.grey.shade100,
                                      valueColor:
                                          AlwaysStoppedAnimation<Color>(
                                        Colors.primaries[
                                            i % Colors.primaries.length],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (i < _expensesByCategory.length - 1)
                                const Divider(height: 1),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Top products
                  if (_topProducts.isNotEmpty) ...[
                    const SectionHeader(title: 'TOP PRODUCTS (ALL TIME)'),
                    Card(
                      child: Column(
                        children: _topProducts
                            .asMap()
                            .entries
                            .map((entry) {
                          final i = entry.key;
                          final p = entry.value;
                          return Column(
                            children: [
                              ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: AppTheme.primaryColor
                                      .withValues(alpha: 0.1),
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      color: AppTheme.primaryColor,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                title: Text(p['name'] as String),
                                subtitle: Text(
                                    '${p['total_qty']} pcs  ·  Profit: ${formatCurrencyCompact((p['total_profit'] as num).toDouble())}'),
                                trailing: Text(
                                  formatCurrencyCompact(
                                      (p['total_revenue'] as num)
                                          .toDouble()),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.secondaryColor,
                                  ),
                                ),
                              ),
                              if (i < _topProducts.length - 1)
                                const Divider(height: 1),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 80),
                ],
              ),
            ),
    );
  }

  /// A month's expenses, COGS and stock losses together.
  static double _costs(Map<String, dynamic> month) =>
      (month['expenses'] as num).toDouble() +
      (month['cogs'] as num).toDouble() +
      ((month['stock_losses'] as num?)?.toDouble() ?? 0);

  Widget _buildRevenueChart() {
    if (_monthlyData.isEmpty) return const SizedBox.shrink();

    final data = _monthlyData;
    final maxY = data.fold<double>(
      0,
      (m, d) => [
        m,
        (d['revenue'] as num).toDouble(),
        _costs(d),
      ].reduce((a, b) => a > b ? a : b),
    );

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: Colors.grey.shade100,
            strokeWidth: 1,
          ),
        ),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 50,
              getTitlesWidget: (val, meta) {
                if (val == meta.max || val == meta.min) {
                  return Text(
                    formatCurrencyCompact(val),
                    style: const TextStyle(fontSize: 9),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: 1,
              getTitlesWidget: (val, meta) {
                final idx = val.toInt();
                if (idx != val || idx < 0 || idx >= data.length) {
                  return const SizedBox.shrink();
                }
                final month = data[idx]['month'] as String;
                final parsed = DateTime.tryParse('$month-01');
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    parsed == null ? month : _shortMonth.format(parsed),
                    style: const TextStyle(fontSize: 9),
                  ),
                );
              },
            ),
          ),
          topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        minX: 0,
        maxX: (data.length - 1).toDouble(),
        minY: 0,
        maxY: maxY * 1.1,
        lineBarsData: [
          // Revenue
          LineChartBarData(
            spots: data
                .asMap()
                .entries
                .map((e) => FlSpot(
                      e.key.toDouble(),
                      (e.value['revenue'] as num).toDouble(),
                    ))
                .toList(),
            isCurved: true,
            color: AppTheme.secondaryColor,
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: AppTheme.secondaryColor.withValues(alpha: 0.06),
            ),
          ),
          // Expenses + COGS + stock losses
          LineChartBarData(
            spots: data
                .asMap()
                .entries
                .map((e) => FlSpot(e.key.toDouble(), _costs(e.value)))
                .toList(),
            isCurved: true,
            color: AppTheme.primaryColor,
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
          ),
          // Profit
          LineChartBarData(
            spots: data
                .asMap()
                .entries
                .map((e) => FlSpot(
                      e.key.toDouble(),
                      ((e.value['profit'] as num).toDouble())
                          .clamp(0, double.infinity),
                    ))
                .toList(),
            isCurved: true,
            color: AppTheme.cashColor,
            barWidth: 2,
            dashArray: [4, 4],
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final _Period value;
  final _Period current;
  final ValueChanged<_Period> onTap;

  const _PeriodChip({
    required this.label,
    this.icon,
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? Colors.white : Colors.white54,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon,
                  size: 14,
                  color: selected ? AppTheme.primaryColor : Colors.white),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? AppTheme.primaryColor : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;

  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 3,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    );
  }
}

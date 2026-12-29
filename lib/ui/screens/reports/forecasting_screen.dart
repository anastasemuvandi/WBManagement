import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/utils/forecasting.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/stat_card.dart';

class ForecastingScreen extends StatefulWidget {
  const ForecastingScreen({super.key});

  @override
  State<ForecastingScreen> createState() => _ForecastingScreenState();
}

class _ForecastingScreenState extends State<ForecastingScreen> {
  ForecastHorizon _horizon = ForecastHorizon.month;
  ForecastResult? _result;
  List<Map<String, dynamic>> _history = [];
  bool _loading = false;
  double _businessValue = 0;

  final _db = DatabaseHelper();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final historyRaw = await _db.getMonthlyMetrics(24);
      final historyMetrics = historyRaw
          .map((m) => MonthlyMetric(
                month: m['month'] as String,
                revenue: (m['revenue'] as num).toDouble(),
                expenses: (m['expenses'] as num).toDouble(),
                cogs: (m['cogs'] as num).toDouble(),
                stockLosses: (m['stock_losses'] as num).toDouble(),
                profit: (m['profit'] as num).toDouble(),
              ))
          .toList();

      final result = ForecastingEngine.forecast(historyMetrics, _horizon);

      // Compute business value
      final stockVal = await _db.getTotalStockValue();
      final assetVal = await _db.getTotalAssetValue();
      final receivables = await _db.getTotalReceivablesBalance();
      final placed = await _db.getTotalCapitalPlaced();
      final payables = await _db.getTotalPayablesBalance();
      // Cash, MoMo and bank, as in Finance → Accounts.
      final accounts = await _db.getTotalCashBalance();
      final projectedProfit = result.projectedProfit
          .fold<double>(0, (a, b) => a + b);

      final bv = ForecastingEngine.computeBusinessValue(
        stockValue: stockVal,
        cashPosition: accounts,
        receivablesBalance: receivables,
        capitalPlaced: placed,
        assetValue: assetVal,
        payablesBalance: payables,
        projectedNetProfit: projectedProfit,
      );

      if (mounted) {
        setState(() {
          _result = result;
          _history = historyRaw;
          _businessValue = bv;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _horizonLabel() {
    switch (_horizon) {
      case ForecastHorizon.month:
        return 'Next Month';
      case ForecastHorizon.quarter:
        return 'Next Quarter';
      case ForecastHorizon.year:
        return 'Next Year';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Business Forecast')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Horizon selector
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'FORECAST HORIZON',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade600,
                                letterSpacing: 0.5,
                              ),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<ForecastHorizon>(
                          segments: const [
                            ButtonSegment(
                              value: ForecastHorizon.month,
                              label: Text('Month'),
                            ),
                            ButtonSegment(
                              value: ForecastHorizon.quarter,
                              label: Text('Quarter'),
                            ),
                            ButtonSegment(
                              value: ForecastHorizon.year,
                              label: Text('Year'),
                            ),
                          ],
                          selected: {_horizon},
                          onSelectionChanged: (s) {
                            setState(() => _horizon = s.first);
                            _load();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Confidence indicator
                if (_result != null) ...[
                  _ConfidenceCard(result: _result!),
                  const SizedBox(height: 12),

                  // Projections
                  Text(
                    'PROJECTIONS — ${_horizonLabel().toUpperCase()}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade600,
                          letterSpacing: 0.5,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          title: 'Projected Revenue',
                          value: formatCurrencyCompact(
                              _result!.projectedRevenue
                                  .fold(0, (a, b) => a + b)),
                          fullValue: formatCurrency(
                              _result!.projectedRevenue
                                  .fold(0, (a, b) => a + b)),
                          icon: Icons.trending_up,
                          color: AppTheme.secondaryColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          title: 'Projected Expenses',
                          value: formatCurrencyCompact(
                              _result!.projectedExpenses
                                  .fold(0, (a, b) => a + b)),
                          fullValue: formatCurrency(
                              _result!.projectedExpenses
                                  .fold(0, (a, b) => a + b)),
                          icon: Icons.money_off_outlined,
                          color: AppTheme.warningColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatCard(
                          title: 'Projected Profit',
                          value: formatCurrencyCompact(
                              _result!.projectedProfit
                                  .fold(0.0, (a, b) => a + b)),
                          fullValue: formatCurrency(
                              _result!.projectedProfit
                                  .fold(0.0, (a, b) => a + b)),
                          icon: Icons.account_balance,
                          color: (_result!.projectedProfit
                                      .fold(0.0, (a, b) => a + b)) >=
                                  0
                              ? AppTheme.successColor
                              : AppTheme.errorColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Forecast chart
                  Text(
                    'TREND & PROJECTION CHART',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade600,
                          letterSpacing: 0.5,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: SizedBox(
                        height: 220,
                        child: _buildForecastChart(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const _Legend(
                          color: AppTheme.secondaryColor, label: 'Revenue'),
                      const SizedBox(width: 12),
                      const _Legend(
                          color: AppTheme.cashColor, label: 'Profit'),
                      const SizedBox(width: 12),
                      _Legend(
                          color: AppTheme.secondaryColor.withValues(alpha: 0.4),
                          label: 'Projected',
                          dashed: true),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Method transparency
                  _MethodCard(result: _result!),
                  const SizedBox(height: 16),

                  // Business value
                  _BusinessValueCard(
                    businessValue: _businessValue,
                    projectedProfit: _result!.projectedProfit
                        .fold(0, (a, b) => a + b),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildForecastChart() {
    final histCount = _history.length;
    final forecastCount = _result?.projectedRevenue.length ?? 0;
    final totalPoints = histCount + forecastCount;

    if (totalPoints == 0) return const SizedBox.shrink();

    final allRevenues = [
      ..._history
          .map((m) => (m['revenue'] as num).toDouble()),
      ...?_result?.projectedRevenue,
    ];
    final maxY = [
      ...allRevenues,
      0.0,
    ].reduce((a, b) => a > b ? a : b);

    final historicalRevSpots = _history
        .asMap()
        .entries
        .map((e) => FlSpot(
              e.key.toDouble(),
              (e.value['revenue'] as num).toDouble(),
            ))
        .toList();

    final historicalProfitSpots = _history
        .asMap()
        .entries
        .map((e) => FlSpot(
              e.key.toDouble(),
              ((e.value['profit'] as num).toDouble())
                  .clamp(0, double.infinity),
            ))
        .toList();

    final projRevSpots = _result?.projectedRevenue
            .asMap()
            .entries
            .map((e) => FlSpot(
                  (histCount - 1 + e.key).toDouble(),
                  e.value,
                ))
            .toList() ??
        [];

    final projProfitSpots = _result?.projectedProfit
            .asMap()
            .entries
            .map((e) => FlSpot(
                  (histCount - 1 + e.key).toDouble(),
                  e.value.clamp(0, double.infinity),
                ))
            .toList() ??
        [];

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
                if (val == meta.max) {
                  return Text(
                    formatCurrencyCompact(val),
                    style: const TextStyle(fontSize: 9),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
          bottomTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        minX: 0,
        maxX: (totalPoints - 1).toDouble(),
        minY: 0,
        maxY: maxY * 1.2,
        lineBarsData: [
          // Historical revenue
          LineChartBarData(
            spots: historicalRevSpots,
            isCurved: true,
            color: AppTheme.secondaryColor,
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: AppTheme.secondaryColor.withValues(alpha: 0.06),
            ),
          ),
          // Historical profit
          LineChartBarData(
            spots: historicalProfitSpots,
            isCurved: true,
            color: AppTheme.cashColor,
            barWidth: 2,
            dotData: const FlDotData(show: false),
          ),
          // Projected revenue
          if (projRevSpots.length > 1)
            LineChartBarData(
              spots: projRevSpots,
              isCurved: true,
              color: AppTheme.secondaryColor.withValues(alpha: 0.4),
              barWidth: 2,
              dashArray: [6, 4],
              dotData: FlDotData(
                show: true,
                getDotPainter: (_, __, ___, ____) =>
                    FlDotCirclePainter(
                  radius: 3,
                  color: AppTheme.secondaryColor.withValues(alpha: 0.6),
                ),
              ),
            ),
          // Projected profit
          if (projProfitSpots.length > 1)
            LineChartBarData(
              spots: projProfitSpots,
              isCurved: true,
              color: AppTheme.cashColor.withValues(alpha: 0.4),
              barWidth: 2,
              dashArray: [6, 4],
              dotData: const FlDotData(show: false),
            ),
        ],
      ),
    );
  }
}

class _ConfidenceCard extends StatelessWidget {
  final ForecastResult result;

  const _ConfidenceCard({required this.result});

  Color get _color {
    switch (result.confidenceLevel) {
      case 'High':
        return AppTheme.successColor;
      case 'Good':
        return AppTheme.secondaryColor;
      case 'Moderate':
        return AppTheme.warningColor;
      default:
        return AppTheme.debtColor;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: _color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: _color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Confidence: ${result.confidenceLevel}',
                    style: TextStyle(
                      color: _color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    result.confidenceNote,
                    style: TextStyle(fontSize: 12, color: _color),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MethodCard extends StatelessWidget {
  final ForecastResult result;

  const _MethodCard({required this.result});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'METHOD & ASSUMPTIONS',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade600,
                    letterSpacing: 0.5,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              result.method,
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            Text(
              'Based on ${result.dataMonths} months of historical data. '
              'Revenue and expenses are projected separately. '
              'COGS uses the purchase price of the stock batch each sale '
              'came from.',
              style: TextStyle(
                  fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}

class _BusinessValueCard extends StatelessWidget {
  final double businessValue;
  final double projectedProfit;

  const _BusinessValueCard({
    required this.businessValue,
    required this.projectedProfit,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppTheme.primaryColor.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ESTIMATED BUSINESS VALUE',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryColor,
                    letterSpacing: 0.5,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              formatCurrency(businessValue),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Formula: Stock Value + Account Balances + Receivables + Investments & Saving + Assets − Payables + Projected Profit',
              style: TextStyle(
                  fontSize: 11, color: Colors.grey.shade600),
            ),
            const Divider(height: 16),
            Text(
              'Projected net profit included: ${formatCurrency(projectedProfit)}',
              style: const TextStyle(fontSize: 12),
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
  final bool dashed;

  const _Legend({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 14, height: 2, color: color),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    );
  }
}

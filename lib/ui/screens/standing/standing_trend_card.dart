import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/report_period.dart';
import '../../theme/app_theme.dart';

const _line = AppTheme.infoColor;

String _signed(double v) => '${v > 0 ? '+' : ''}${formatCurrency(v)}';

/// How the net position went up and down, step by step.
class StandingTrendCard extends StatelessWidget {
  final String title;
  final List<PeriodStep> steps;
  // The net position as the first step starts and as each one ends.
  final List<double> values;

  const StandingTrendCard({
    super.key,
    required this.title,
    required this.steps,
    required this.values,
  }) : assert(values.length == steps.length + 1);

  @override
  Widget build(BuildContext context) {
    // From before anything was recorded there is nothing to show.
    var from = 0;
    while (from < values.length - 1 && values[from].abs() < 0.005) {
      from++;
    }
    final points = values.sublist(from);
    // The step that ends in each point; none for the opening.
    PeriodStep? stepOf(int i) => i + from == 0 ? null : steps[i + from - 1];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.show_chart, size: 18, color: _line),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          letterSpacing: 0.5)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (points.length < 2)
              Text(
                'There are not enough records yet to show a change.',
                style: TextStyle(color: Colors.grey.shade700),
              )
            else ...[
              Container(
                height: 200,
                // Room for half of the last label.
                padding: const EdgeInsets.only(right: 14),
                child: LayoutBuilder(
                  builder: (_, box) => _chart(points, stepOf, box.maxWidth),
                ),
              ),
              const SizedBox(height: 12),
              // Latest first, as in the other lists.
              for (var i = points.length - 1; i > 0; i--)
                _ChangeRow(
                  label: stepOf(i)!.label,
                  value: points[i],
                  change: points[i] - points[i - 1],
                ),
              if (from > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Records start in ${stepOf(0)!.label}.',
                    style:
                        TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chart(List<double> points, PeriodStep? Function(int i) stepOf,
      double width) {
    final low = points.reduce(min), high = points.reduce(max);
    final spread = high - low < 1 ? max(high.abs() * 0.1, 10.0) : high - low;
    final tick = _niceTick(spread / 3);
    final minY = ((low - spread * 0.1) / tick).floor() * tick;
    final maxY = ((high + spread * 0.1) / tick).ceil() * tick;
    final style = TextStyle(fontSize: 11, color: Colors.grey.shade700);
    // Only as many labels as there is room for, the last always.
    const axis = 52.0;
    final every =
        max(1, (points.length * 44 / max(width - axis, 1)).ceil());

    return LineChart(
      duration: Duration.zero,
      LineChartData(
        minX: 0,
        maxX: points.length - 1,
        minY: minY,
        maxY: maxY,
        clipData: const FlClipData.none(),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: tick,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: Colors.grey.shade300, strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: axis,
              interval: tick,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                axisSide: meta.axisSide,
                child: Text(_axisAmount(v, tick, max(low.abs(), high.abs())),
                    style: style),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 1,
              getTitlesWidget: (x, meta) {
                final i = x.round();
                if ((points.length - 1 - i) % every != 0) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  axisSide: meta.axisSide,
                  child: Text(stepOf(i)?.short ?? 'Start', style: style),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchSpotThreshold: 40,
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipColor: (_) => AppTheme.primaryDark,
            getTooltipItems: (spots) => [
              for (final s in spots)
                LineTooltipItem(
                  [
                    stepOf(s.spotIndex)?.label ?? 'Start',
                    formatCurrency(s.y),
                    if (s.spotIndex > 0)
                      _signed(s.y - points[s.spotIndex - 1]),
                  ].join('\n'),
                  const TextStyle(color: Colors.white, fontSize: 12),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (final (i, v) in points.indexed) FlSpot(i.toDouble(), v),
            ],
            color: _line,
            barWidth: 2,
            isStrokeCapRound: true,
            dotData: FlDotData(
              getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                  radius: 4,
                  color: _line,
                  strokeWidth: 2,
                  strokeColor: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// 1, 2 or 5 times a power of ten, at least [raw].
double _niceTick(double raw) {
  final power = pow(10, (log(raw) / ln10).floor()).toDouble();
  for (final m in [1, 2, 5]) {
    if (m * power >= raw) return m * power;
  }
  return 10 * power;
}

/// An amount on the axis, with the decimals that tell its ticks apart.
String _axisAmount(double v, double tick, double largest) {
  final (unit, suffix) = largest >= 1000000
      ? (1000000.0, 'M')
      : largest >= 1000
          ? (1000.0, 'K')
          : (1.0, '');
  var decimals = 0;
  while (decimals < 4 &&
      ((tick / unit * pow(10, decimals)) % 1).abs() > 0.0001) {
    decimals++;
  }
  return '${(v / unit).toStringAsFixed(decimals)}$suffix';
}

class _ChangeRow extends StatelessWidget {
  final String label;
  final double value;
  final double change;

  const _ChangeRow(
      {required this.label, required this.value, required this.change});

  @override
  Widget build(BuildContext context) {
    final none = change.abs() < 0.5;
    final color = none
        ? Colors.grey.shade700
        : change > 0
            ? AppTheme.cashColor
            : AppTheme.debtColor;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
              none
                  ? Icons.remove
                  : change > 0
                      ? Icons.arrow_upward
                      : Icons.arrow_downward,
              size: 14,
              color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(none ? 'No change' : _signed(change),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: color)),
              Text(formatCurrency(value),
                  style:
                      TextStyle(fontSize: 11, color: Colors.grey.shade700)),
            ],
          ),
        ],
      ),
    );
  }
}

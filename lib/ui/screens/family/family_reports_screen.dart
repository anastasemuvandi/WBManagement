import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/family/family_models.dart';
import '../../../core/family/family_provider.dart';
import 'family_style.dart';
import 'period_selector.dart';

class FamilyReportsScreen extends StatefulWidget {
  const FamilyReportsScreen({super.key});

  @override
  State<FamilyReportsScreen> createState() => _FamilyReportsScreenState();
}

class _FamilyReportsScreenState extends State<FamilyReportsScreen> {
  Period _period = Period.month;
  late DateTime _anchor;
  DateTimeRange? _custom; // chosen start/end dates for Period.custom

  @override
  void initState() {
    super.initState();
    _anchor = DateTime.now();
  }

  DateTimeRange _range() {
    switch (_period) {
      case Period.day:
        final d = DateTime(_anchor.year, _anchor.month, _anchor.day);
        return DateTimeRange(start: d, end: d);
      case Period.week:
        final wd = _anchor.weekday;
        final start = _anchor.subtract(Duration(days: wd - 1));
        final s = DateTime(start.year, start.month, start.day);
        return DateTimeRange(start: s, end: s.add(const Duration(days: 6)));
      case Period.month:
        final s = DateTime(_anchor.year, _anchor.month, 1);
        final e = DateTime(_anchor.year, _anchor.month + 1, 0);
        return DateTimeRange(start: s, end: e);
      case Period.year:
        return DateTimeRange(
            start: DateTime(_anchor.year, 1, 1),
            end: DateTime(_anchor.year, 12, 31));
      case Period.custom:
        final now = DateTime.now();
        return _custom ??
            DateTimeRange(
                start: DateTime(now.year, now.month, 1),
                end: DateTime(now.year, now.month, now.day));
    }
  }

  /// Opens the start/end date picker. Returns false if cancelled.
  Future<bool> _pickCustomRange() async {
    final picked = await pickReportRange(context, _custom ?? _range());
    if (picked == null) return false;
    setState(() {
      _custom = DateTimeRange(
          start:
              DateTime(picked.start.year, picked.start.month, picked.start.day),
          end: DateTime(picked.end.year, picked.end.month, picked.end.day));
      _period = Period.custom;
    });
    return true;
  }

  void _prev() {
    setState(() {
      switch (_period) {
        case Period.day:
          _anchor = _anchor.subtract(const Duration(days: 1));
        case Period.week:
          _anchor = _anchor.subtract(const Duration(days: 7));
        case Period.month:
          _anchor = DateTime(_anchor.year, _anchor.month - 1, 1);
        case Period.year:
          _anchor = DateTime(_anchor.year - 1, 1, 1);
        case Period.custom:
          break;
      }
    });
  }

  void _next() {
    setState(() {
      switch (_period) {
        case Period.day:
          _anchor = _anchor.add(const Duration(days: 1));
        case Period.week:
          _anchor = _anchor.add(const Duration(days: 7));
        case Period.month:
          _anchor = DateTime(_anchor.year, _anchor.month + 1, 1);
        case Period.year:
          _anchor = DateTime(_anchor.year + 1, 1, 1);
        case Period.custom:
          break;
      }
    });
  }

  String _rangeLabel(DateTimeRange r) {
    switch (_period) {
      case Period.day:
        return formatDate(r.start);
      case Period.week:
        return '${formatDateShort(r.start)} – ${formatDateShort(r.end)}';
      case Period.month:
        return formatFullMonth(r.start);
      case Period.year:
        return '${r.start.year}';
      case Period.custom:
        return '${formatDate(r.start)} – ${formatDate(r.end)}';
    }
  }

  bool get _canGoNext {
    final r = _range();
    final today = DateTime.now();
    return r.end.isBefore(DateTime(today.year, today.month, today.day));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    final r = _range();
    final expenses = provider.expensesInRange(r.start, r.end);
    final total = provider.totalFor(expenses);
    final catTotals = provider.categoryTotals(expenses);
    // Only positive amounts can be drawn; fully refunded categories net to 0.
    final sortedCats = catTotals.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Scaffold(
      appBar: AppBar(title: const Text('Family Reports')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          // Period controls
          Row(
            children: [
              Expanded(
                child: PeriodSelector(
                  selected: _period,
                  options: Period.values,
                  onChanged: (p) {
                    if (p == Period.custom) {
                      _pickCustomRange();
                    } else {
                      setState(() {
                        _period = p;
                        _anchor = DateTime.now();
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_period == Period.custom)
            Center(
              child: OutlinedButton.icon(
                onPressed: _pickCustomRange,
                icon: const Icon(Icons.date_range, size: 18),
                label: Text(_rangeLabel(r),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15)),
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: _prev,
                  icon: const Icon(Icons.chevron_left),
                  padding: EdgeInsets.zero,
                ),
                Text(_rangeLabel(r),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15)),
                IconButton(
                  onPressed: _canGoNext ? _next : null,
                  icon: const Icon(Icons.chevron_right),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          const SizedBox(height: 8),

          // Total
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Total Spending',
                            style:
                                TextStyle(fontSize: 12, color: kTextSecondary)),
                        const SizedBox(height: 4),
                        Text(formatCurrency(total),
                            style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: kTextPrimary,
                                letterSpacing: -0.5)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('Transactions',
                          style:
                              TextStyle(fontSize: 12, color: kTextSecondary)),
                      const SizedBox(height: 4),
                      Text('${expenses.length}',
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: kTextPrimary)),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Pie chart
          if (sortedCats.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('By Category',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: kTextPrimary)),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 170,
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: PieChart(
                              PieChartData(
                                sections:
                                    sortedCats.asMap().entries.map((entry) {
                                  final catId = entry.value.key;
                                  final amt = entry.value.value;
                                  final idx = provider.categories
                                      .indexWhere((c) => c.id == catId);
                                  final color = categoryColor(idx);
                                  final pct =
                                      total > 0 ? (amt / total * 100) : 0.0;
                                  return PieChartSectionData(
                                    value: amt,
                                    title: pct >= 8
                                        ? '${pct.toStringAsFixed(0)}%'
                                        : '',
                                    color: color,
                                    radius: 48,
                                    titleStyle: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white),
                                  );
                                }).toList(),
                                centerSpaceRadius: 26,
                                sectionsSpace: 2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 4,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: sortedCats.take(6).map((e) {
                                final idx = provider.categories
                                    .indexWhere((c) => c.id == e.key);
                                final cat = provider.categoryById(e.key);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: categoryColor(idx),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          cat?.name ?? '?',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: kTextPrimary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Bar chart (daily / weekly breakdown)
          if (expenses.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        switch (_period) {
                          Period.day => 'Hourly Breakdown',
                          Period.week => 'Daily Breakdown',
                          Period.month => 'Weekly Breakdown',
                          Period.year => 'Monthly Breakdown',
                          Period.custom => switch (_customGrouping(r)) {
                              _Grouping.day => 'Daily Breakdown',
                              _Grouping.week => 'Weekly Breakdown',
                              _Grouping.month => 'Monthly Breakdown',
                            },
                        },
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: kTextPrimary),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 180,
                      child: _buildBarChart(provider, expenses, r),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // FamilyCategory breakdown list
          if (sortedCats.isNotEmpty) ...[
            const Text('Category Breakdown',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: kTextPrimary)),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: sortedCats.asMap().entries.map((entry) {
                  final catId = entry.value.key;
                  final amt = entry.value.value;
                  final cat = provider.categoryById(catId);
                  final idx =
                      provider.categories.indexWhere((c) => c.id == catId);
                  final color = categoryColor(idx);
                  final pct = total > 0 ? amt / total : 0.0;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                      color: color, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                    child: Text(cat?.name ?? '?',
                                        style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500))),
                                Text(formatCurrency(amt),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: pct,
                                backgroundColor: const Color(0xFFE9ECEF),
                                valueColor: AlwaysStoppedAnimation(color),
                                minHeight: 4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (entry.key < sortedCats.length - 1)
                        const Divider(height: 1, indent: 16),
                    ],
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 24),
          ],

          if (expenses.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Text('No expenses in this period',
                    style: TextStyle(color: kTextSecondary, fontSize: 15)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBarChart(
      FamilyProvider provider, List<FamilyExpense> expenses, DateTimeRange r) {
    final Map<int, double> buckets = {};
    List<String> labels = [];

    if (_period == Period.day) {
      for (int h = 0; h < 24; h++) {
        buckets[h] = 0;
      }
      for (final e in expenses) {
        buckets[e.date.hour] =
            (buckets[e.date.hour] ?? 0) + provider.netAmount(e);
      }
      labels = List.generate(24, (i) => i % 6 == 0 ? '$i' : '');
    } else if (_period == Period.week) {
      final days = List.generate(7, (i) => r.start.add(Duration(days: i)));
      for (int i = 0; i < 7; i++) {
        buckets[i] = 0;
      }
      for (final e in expenses) {
        final offset = e.date
            .difference(DateTime(r.start.year, r.start.month, r.start.day))
            .inDays;
        if (offset >= 0 && offset < 7) {
          buckets[offset] = (buckets[offset] ?? 0) + provider.netAmount(e);
        }
      }
      labels = days.map((d) => dayLabel(d)).toList();
    } else if (_period == Period.year) {
      for (int m = 0; m < 12; m++) {
        buckets[m] = 0;
      }
      for (final e in expenses) {
        buckets[e.date.month - 1] =
            buckets[e.date.month - 1]! + provider.netAmount(e);
      }
      labels = List.generate(
          12, (m) => DateFormat('MMM').format(DateTime(2000, m + 1)));
    } else if (_period == Period.custom) {
      final start = DateTime(r.start.year, r.start.month, r.start.day);
      final grouping = _customGrouping(r);
      final days = r.end.difference(start).inDays + 1;
      final List<DateTime> bucketStarts;
      int indexOf(DateTime d) {
        switch (grouping) {
          case _Grouping.day:
            return DateTime(d.year, d.month, d.day).difference(start).inDays;
          case _Grouping.week:
            return DateTime(d.year, d.month, d.day).difference(start).inDays ~/
                7;
          case _Grouping.month:
            return (d.year - start.year) * 12 + d.month - start.month;
        }
      }

      switch (grouping) {
        case _Grouping.day:
          bucketStarts =
              List.generate(days, (i) => start.add(Duration(days: i)));
        case _Grouping.week:
          bucketStarts = List.generate(
              (days / 7).ceil(), (i) => start.add(Duration(days: i * 7)));
        case _Grouping.month:
          bucketStarts = List.generate(indexOf(r.end) + 1,
              (i) => DateTime(start.year, start.month + i, 1));
      }
      for (int i = 0; i < bucketStarts.length; i++) {
        buckets[i] = 0;
      }
      for (final e in expenses) {
        final i = indexOf(e.date);
        if (buckets.containsKey(i)) {
          buckets[i] = buckets[i]! + provider.netAmount(e);
        }
      }
      // Label at most ~7 bars so the axis stays readable.
      final step = (bucketStarts.length / 7).ceil().clamp(1, 1000);
      final fmt = grouping == _Grouping.month
          ? DateFormat('MMM yy')
          : DateFormat('MMM d');
      labels = [
        for (int i = 0; i < bucketStarts.length; i++)
          i % step == 0 ? fmt.format(bucketStarts[i]) : '',
      ];
    } else {
      // Month: group by week number
      final weeksInMonth =
          ((DateTime(r.end.year, r.end.month + 1, 0).day) / 7).ceil();
      for (int i = 0; i < weeksInMonth; i++) {
        buckets[i] = 0;
      }
      for (final e in expenses) {
        final weekOffset = ((e.date.day - 1) / 7).floor();
        buckets[weekOffset] =
            (buckets[weekOffset] ?? 0) + provider.netAmount(e);
      }
      labels = List.generate(weeksInMonth, (i) => 'W${i + 1}');
    }

    final keys = buckets.keys.toList()..sort();
    final maxY = buckets.values.fold(0.0, (m, v) => v > m ? v : m);

    if (maxY == 0) {
      return const Center(
          child: Text('No data', style: TextStyle(color: kTextSecondary)));
    }

    return BarChart(
      BarChartData(
        barGroups: keys.map((k) {
          return BarChartGroupData(
            x: k,
            barRods: [
              BarChartRodData(
                toY: buckets[k]!,
                color: kPrimary,
                width: buckets.length > 12 ? 6 : 18,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ],
          );
        }).toList(),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (val, _) {
                final i = val.toInt();
                if (i < 0 || i >= labels.length || labels[i].isEmpty) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(labels[i],
                      style:
                          const TextStyle(fontSize: 10, color: kTextSecondary)),
                );
              },
              reservedSize: 22,
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (val, meta) {
                if (val == 0 || val == meta.max) {
                  return Text(NumberFormat.compact().format(val),
                      style:
                          const TextStyle(fontSize: 10, color: kTextSecondary));
                }
                return const SizedBox.shrink();
              },
            ),
          ),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        maxY: maxY * 1.2,
      ),
    );
  }
}

enum _Grouping { day, week, month }

/// How bars are grouped for a custom range: by day up to a month,
/// by week up to ~6 months, by month beyond that.
_Grouping _customGrouping(DateTimeRange r) {
  final days = r.end.difference(r.start).inDays + 1;
  if (days <= 31) return _Grouping.day;
  if (days <= 182) return _Grouping.week;
  return _Grouping.month;
}

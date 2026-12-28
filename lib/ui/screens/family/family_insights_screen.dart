import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/family/family_provider.dart';
import 'family_style.dart';
import 'insight_card.dart';
import 'period_selector.dart';

class FamilyInsightsScreen extends StatefulWidget {
  const FamilyInsightsScreen({super.key});

  @override
  State<FamilyInsightsScreen> createState() => _FamilyInsightsScreenState();
}

class _FamilyInsightsScreenState extends State<FamilyInsightsScreen> {
  Period _period = Period.month;
  DateTimeRange? _custom; // chosen start/end dates for Period.custom

  Future<void> _pickCustomRange() async {
    final picked = await pickReportRange(context, _custom ?? _range());
    if (picked == null || !mounted) return;
    setState(() {
      _custom = picked;
      _period = Period.custom;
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

  DateTimeRange _range() {
    final now = DateTime.now();
    switch (_period) {
      case Period.day:
        final d = DateTime(now.year, now.month, now.day);
        return DateTimeRange(start: d, end: d);
      case Period.week:
        final wd = now.weekday;
        final start = now.subtract(Duration(days: wd - 1));
        final s = DateTime(start.year, start.month, start.day);
        return DateTimeRange(start: s, end: s.add(const Duration(days: 6)));
      case Period.month:
        final s = DateTime(now.year, now.month, 1);
        final e = DateTime(now.year, now.month + 1, 0);
        return DateTimeRange(start: s, end: e);
      case Period.year:
        return DateTimeRange(
            start: DateTime(now.year, 1, 1), end: DateTime(now.year, 12, 31));
      case Period.custom:
        return _custom ?? thisMonthToDate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    final r = _range();
    final expenses = provider.expensesInRange(r.start, r.end);
    final total = provider.totalFor(expenses);
    final catTotals = provider.categoryTotals(expenses);
    final catFreqs = provider.categoryFrequencies(expenses);

    // Top spending category
    int? topCatId;
    double topAmt = 0;
    catTotals.forEach((id, amt) {
      if (amt > topAmt) {
        topAmt = amt;
        topCatId = id;
      }
    });

    // High-frequency low-value categories (potential leaking spend)
    final avgPerTransaction = expenses.isEmpty ? 0.0 : total / expenses.length;
    final leakingCategories = <int>[];
    catFreqs.forEach((id, freq) {
      if (freq >= 3) {
        final catTotal = catTotals[id] ?? 0.0;
        final catAvg = catTotal / freq;
        if (catAvg < avgPerTransaction) {
          leakingCategories.add(id);
        }
      }
    });
    // Sort by frequency desc
    leakingCategories
        .sort((a, b) => (catFreqs[b] ?? 0).compareTo(catFreqs[a] ?? 0));

    // Budget insight
    final mk = monthKey(DateTime.now());
    final overall = provider.overallBudget(mk);

    return Scaffold(
      appBar: AppBar(title: const Text('Family Insights')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PeriodSelector(
            selected: _period,
            options: Period.values,
            onChanged: (p) {
              if (p == Period.custom) {
                _pickCustomRange();
              } else {
                setState(() => _period = p);
              }
            },
          ),
          const SizedBox(height: 12),
          Center(
            child: _period == Period.custom
                ? OutlinedButton.icon(
                    onPressed: _pickCustomRange,
                    icon: const Icon(Icons.date_range, size: 18),
                    label: Text(_rangeLabel(r),
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15)),
                  )
                : Text(_rangeLabel(r),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15)),
          ),
          const SizedBox(height: 20),
          if (expenses.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(Icons.lightbulb_outline,
                        size: 56, color: kTextSecondary),
                    SizedBox(height: 12),
                    Text('No data for this period',
                        style: TextStyle(color: kTextSecondary, fontSize: 15)),
                  ],
                ),
              ),
            )
          else ...[
            const Text('Spending Highlights',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: kTextSecondary,
                    letterSpacing: 0.4)),
            const SizedBox(height: 10),

            // Top spending
            if (topCatId != null)
              InsightCard(
                icon: Icons.trending_up_rounded,
                iconColor: kDanger,
                title: 'Highest Spending',
                subtitle:
                    '${provider.categoryById(topCatId!)?.name ?? "Unknown"} is your largest expense category this period.',
                value: formatCurrency(topAmt),
                valueColor: kDanger,
              ),

            const SizedBox(height: 10),

            // Budget status
            if (overall != null) ...[
              Builder(builder: (ctx) {
                final spent = provider.totalFor(provider.expensesInRange(
                    DateTime(DateTime.now().year, DateTime.now().month, 1),
                    DateTime.now()));
                final ratio = spent / overall.amount;
                if (ratio > 1) {
                  return InsightCard(
                    icon: Icons.warning_amber_rounded,
                    iconColor: kDanger,
                    title: 'Over Budget',
                    subtitle:
                        'You have exceeded your monthly budget of ${formatCurrency(overall.amount)} by ${formatCurrency(spent - overall.amount)}.',
                  );
                } else if (ratio >= 0.75) {
                  return InsightCard(
                    icon: Icons.info_outline_rounded,
                    iconColor: kWarning,
                    title: 'Nearing Budget Limit',
                    subtitle:
                        '${(ratio * 100).toStringAsFixed(0)}% of your monthly budget used. ${formatCurrency(overall.amount - spent)} remaining.',
                  );
                } else {
                  return InsightCard(
                    icon: Icons.check_circle_outline_rounded,
                    iconColor: kSuccess,
                    title: 'On Track',
                    subtitle:
                        'Good job! You\'ve used ${(ratio * 100).toStringAsFixed(0)}% of your budget with ${formatCurrency(overall.amount - spent)} remaining.',
                  );
                }
              }),
              const SizedBox(height: 10),
            ],

            // Leaking spend
            if (leakingCategories.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Watch Out',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: kTextSecondary,
                      letterSpacing: 0.4)),
              const SizedBox(height: 10),
              ...leakingCategories.take(3).map((catId) {
                final cat = provider.categoryById(catId);
                final freq = catFreqs[catId] ?? 0;
                final catTotal = catTotals[catId] ?? 0.0;
                final avg = freq > 0 ? catTotal / freq : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InsightCard(
                    icon: Icons.repeat_rounded,
                    iconColor: kAccent,
                    title: 'Frequent Small Purchases',
                    subtitle:
                        '${cat?.name ?? "Unknown"} — $freq transactions with an average of ${formatCurrency(avg)} each. These small amounts add up quickly.',
                  ),
                );
              }),
            ],

            const SizedBox(height: 8),
            const Text('Summary',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: kTextSecondary,
                    letterSpacing: 0.4)),
            const SizedBox(height: 10),

            InsightCard(
              icon: Icons.receipt_long_outlined,
              iconColor: kPrimary,
              title: 'Period Total',
              subtitle:
                  '${expenses.length} transaction${expenses.length == 1 ? '' : 's'} with an average of ${formatCurrency(expenses.isEmpty ? 0 : total / expenses.length)} per purchase.',
              value: formatCurrency(total),
              valueColor: kPrimary,
            ),

            if (catTotals.length > 1) ...[
              const SizedBox(height: 10),
              Builder(builder: (ctx) {
                int? lowestId;
                double lowestAmt = double.infinity;
                catTotals.forEach((id, amt) {
                  if (amt < lowestAmt) {
                    lowestAmt = amt;
                    lowestId = id;
                  }
                });
                return InsightCard(
                  icon: Icons.savings_outlined,
                  iconColor: kSuccess,
                  title: 'Lowest Spending',
                  subtitle:
                      '${provider.categoryById(lowestId!)?.name ?? "Unknown"} has your lowest total spending this period.',
                  value: formatCurrency(lowestAmt),
                  valueColor: kSuccess,
                );
              }),
            ],
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

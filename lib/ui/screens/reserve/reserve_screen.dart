import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/reserve_ledger.dart';
import '../../../core/providers/reserve_provider.dart';
import '../../../core/utils/closing_report.dart';
import '../../../core/utils/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/section_header.dart';
import 'reserve_card.dart';
import 'year_closing_screen.dart';

String _signed(double v) =>
    v > 0 ? '+${formatCurrency(v)}' : formatCurrency(v);

/// The virtual accounts, the progress of the targets and what moved each day.
class ReserveScreen extends StatelessWidget {
  const ReserveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReserveProvider>();
    final l = provider.ledger;
    final year = l.currentYear;
    final history = l.days.reversed.toList();
    void open(Widget screen) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    void setTargets() => open(targetsScreen(l));
    final toClose = l.yearToClose;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reserve & Targets'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'Targets',
            onPressed: setTargets,
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: history.length + 1,
        itemBuilder: (context, i) {
          if (i > 0) return _DayCard(history[i - 1]);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (provider.error != null)
                Text('Could not work out the reserve: ${provider.error}',
                    style: const TextStyle(color: AppTheme.errorColor)),
              if (!l.hasStarted)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.event_outlined),
                    title: Text(l.isSet
                        ? 'Starts on ${formatDate(l.years.first.start)}'
                        : 'No targets set yet'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: setTargets,
                  ),
                )
              else ...[
                if (toClose != null)
                  Card(
                    color: AppTheme.errorColor.withValues(alpha: 0.08),
                    child: ListTile(
                      leading: const Icon(Icons.event_available,
                          color: AppTheme.errorColor),
                      title: const Text('Close the business year'),
                      subtitle: Text('It ended on '
                          '${formatDate(lastDayOf(toClose))}. What is left in '
                          'the two funds then goes to the reserve.'),
                      onTap: () => open(YearClosingScreen(year: toClose)),
                    ),
                  )
                else if (l.endsInDays != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.event_outlined,
                          color: AppTheme.warningColor),
                      title: Text(
                          'The business year ends in ${l.endsInDays} day(s)'),
                      subtitle: const Text('See what to prepare for closing'),
                      onTap: () => open(YearClosingScreen(year: year!)),
                    ),
                  )
                else if (l.yearEnded)
                  Card(
                    color: AppTheme.errorColor.withValues(alpha: 0.08),
                    child: ListTile(
                      leading: const Icon(Icons.event_repeat,
                          color: AppTheme.errorColor),
                      title: const Text('Set the new business year'),
                      subtitle: Text(
                          'The last one ended on ${formatDate(lastDayOf(l.years.last))}. '
                          'Nothing goes to the targets '
                          'until you set them.'),
                      onTap: setTargets,
                    ),
                  ),
                _AccountCard(
                  icon: Icons.savings_outlined,
                  title: 'Reserve',
                  balance: l.reserve,
                  color: reserveColor(l.status),
                  lines: [
                    reserveAdvice(l),
                    'Safe to spend now: ${formatCurrency(l.safeToSpend)}',
                    "Today's profit so far: ${_signed(l.profitToday)} "
                        '(moves in at midnight)',
                  ],
                ),
                _AccountCard(
                  icon: Icons.school_outlined,
                  title: 'School fees',
                  balance: l.school,
                  color: l.school < 0
                      ? AppTheme.errorColor
                      : AppTheme.primaryColor,
                  lines: [
                    if (year != null)
                      '${formatCurrency(year.dailySchool)} a day',
                  ],
                  put: l.schoolThisYear,
                  target: year?.schoolTarget,
                ),
                _AccountCard(
                  icon: Icons.account_balance_outlined,
                  title: 'Business saving',
                  balance: l.saving,
                  color: l.saving < 0
                      ? AppTheme.errorColor
                      : AppTheme.primaryColor,
                  lines: [
                    if (year != null)
                      '${formatCurrency(year.dailySaving)} a day',
                  ],
                  put: l.savingThisYear,
                  target: year?.savingTarget,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'These accounts are virtual: they show what your money is '
                    'set aside for. Your MoMo, bank and cash do not change.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                if (l.closings.isNotEmpty) ...[
                  const SectionHeader(title: 'CLOSED YEARS'),
                  for (final c in l.closings.reversed)
                    for (final y in l.years.where((y) => y.id == c.yearId))
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.lock_clock_outlined),
                          title: Text(yearLabel(y)),
                          subtitle: Text('Closed on ${formatDate(c.closedAt)}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => open(YearClosingScreen(year: y)),
                        ),
                      ),
                ],
                const SectionHeader(title: 'DAY BY DAY'),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final double balance;
  final Color color;
  final List<String> lines;
  // What went in this business year, of its target.
  final double put;
  final double? target;

  const _AccountCard({
    required this.icon,
    required this.title,
    required this.balance,
    required this.color,
    required this.lines,
    this.put = 0,
    this.target,
  });

  @override
  Widget build(BuildContext context) {
    final target = this.target ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Text(formatCurrency(balance),
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: color)),
              ],
            ),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(line, style: const TextStyle(fontSize: 13)),
              ),
            if (target > 0) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: (put / target).clamp(0.0, 1.0)),
              const SizedBox(height: 4),
              Text(
                'Set aside this year: ${formatCurrency(put)} of '
                '${formatCurrency(target)} '
                '(${formatPercent(put / target * 100)})',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  final ReserveDay day;

  const _DayCard(this.day);

  @override
  Widget build(BuildContext context) {
    final r = day.records;
    final rows = [
      if (day.schoolReleased != 0)
        ('Left over from school fees', day.schoolReleased),
      if (day.savingReleased != 0)
        ('Left over from business saving', day.savingReleased),
      if (!day.isToday) (r.profit < 0 ? 'Loss' : 'Profit', r.profit),
      if (day.toSchool > 0) ('To school fees', -day.toSchool),
      if (day.toSaving > 0) ('To business saving', -day.toSaving),
      if (r.family != 0) ('Family expenses', -r.family),
    ];
    // These leave the funds, not the reserve.
    final funds = [
      if (r.schoolFees != 0) ('School fees fund: paid', -r.schoolFees),
      if (r.savingPlaced != 0) ('Business saving: placed', -r.savingPlaced),
    ];
    Widget line((String, double) row, {bool muted = false}) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(row.$1,
                    style: TextStyle(
                        fontSize: 13, color: muted ? Colors.grey : null)),
              ),
              Text(_signed(row.$2),
                  style: TextStyle(
                      fontSize: 13,
                      color: muted
                          ? Colors.grey
                          : row.$2 < 0
                              ? AppTheme.errorColor
                              : AppTheme.successColor)),
            ],
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                      day.isToday ? 'Today' : formatDate(day.date),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Text('Reserve ${formatCurrency(day.reserve)}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
              ],
            ),
            for (final row in rows) line(row),
            for (final row in funds) line(row, muted: true),
          ],
        ),
      ),
    );
  }
}

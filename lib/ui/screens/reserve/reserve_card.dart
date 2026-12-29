import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/reserve_ledger.dart';
import '../../../core/providers/reserve_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../theme/app_theme.dart';
import 'reserve_screen.dart';
import 'targets_screen.dart';
import 'year_closing_screen.dart';

/// Where targets are set: first the year that is over is closed.
Widget targetsScreen(ReserveLedger l) {
  final year = l.yearToClose;
  return year != null && year == l.years.last
      ? YearClosingScreen(year: year)
      : const TargetsScreen();
}

Color reserveColor(ReserveStatus status) => switch (status) {
      ReserveStatus.healthy => AppTheme.successColor,
      ReserveStatus.low => AppTheme.warningColor,
      ReserveStatus.belowZero => AppTheme.errorColor,
    };

/// How the reserve stands, in words for planning family expenses.
String reserveAdvice(ReserveLedger l) {
  final covered = l.daysCovered;
  return switch (l.status) {
    ReserveStatus.belowZero =>
      'Below zero. The next profits fill the gap first, so hold back on '
          'family expenses.',
    _ when l.reserve < 0.005 =>
      'Empty. Wait for new profit before family expenses.',
    ReserveStatus.low => 'Low: about $covered day(s) of usual family spending.',
    ReserveStatus.healthy when covered != null =>
      'Healthy: about $covered days of usual family spending.',
    ReserveStatus.healthy => 'Healthy.',
  };
}

/// The balances of the virtual accounts in short; tapping it shows them in
/// full.
class ReserveCard extends StatelessWidget {
  const ReserveCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.watch<ReserveProvider>().ledger;
    void open(Widget screen) => Navigator.push(
        context, MaterialPageRoute(builder: (_) => screen));

    if (!l.isSet) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.flag_outlined, color: AppTheme.infoColor),
          title: const Text('Set your targets'),
          subtitle: const Text(
              'School fees, business saving and a reserve for the family'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(const TargetsScreen()),
        ),
      );
    }
    if (!l.hasStarted) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.flag_outlined, color: AppTheme.infoColor),
          title: const Text('Reserve'),
          subtitle: Text('Starts on ${formatDate(l.years.first.start)}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(const ReserveScreen()),
        ),
      );
    }
    final color = reserveColor(l.status);
    return Card(
      color: color.withValues(alpha: 0.08),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => open(const ReserveScreen()),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.savings_outlined, color: color, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Reserve',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const Icon(Icons.chevron_right, size: 20),
                ],
              ),
              const SizedBox(height: 4),
              Text(formatCurrency(l.reserve),
                  style: TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold, color: color)),
              const SizedBox(height: 4),
              Text(reserveAdvice(l), style: const TextStyle(fontSize: 13)),
              if (l.reserve > 0 && l.safeToSpend < l.reserve - 0.5)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Safe to spend now: ${formatCurrency(l.safeToSpend)}. The '
                    'rest is not in your accounts as money yet.',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              const Divider(height: 20),
              _FundRow(name: 'School fees', balance: l.school),
              const SizedBox(height: 4),
              _FundRow(name: 'Business saving', balance: l.saving),
              if (l.yearEnded || l.yearToClose != null || l.endsInDays != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    l.yearToClose != null
                        ? 'The business year is over. Tap to close it.'
                        : l.yearEnded
                            ? 'Tap to set the targets of the new year.'
                            : 'The business year ends in ${l.endsInDays} '
                                'day(s). Tap to prepare.',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.errorColor),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The name of a fund and what is in it, red when below zero.
class _FundRow extends StatelessWidget {
  final String name;
  final double balance;

  const _FundRow({required this.name, required this.balance});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(name, style: const TextStyle(fontSize: 13))),
          const SizedBox(width: 8),
          Text(
            formatCurrency(balance),
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: balance < 0 ? AppTheme.errorColor : null),
          ),
        ],
      );
}

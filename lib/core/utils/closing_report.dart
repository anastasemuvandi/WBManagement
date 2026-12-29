import '../models/business_year.dart';
import '../models/target_change.dart';
import '../models/year_closing.dart';
import 'formatters.dart';

typedef ReportSection = ({String title, List<(String, String)> rows});

/// The last day of [year].
DateTime lastDayOf(BusinessYear year) =>
    DateTime(year.end.year, year.end.month, year.end.day - 1);

String yearLabel(BusinessYear year) =>
    '${formatDate(year.start)} - ${formatDate(lastDayOf(year))}';

/// The closing report, for the screen and the PDF alike.
List<ReportSection> closingReport(
    BusinessYear year, YearClosing c, List<TargetChange> changes) {
  final growth = c.valueAtEnd - year.businessValue;
  String percent(double p) => '${formatAmountInput(p)}%';
  (String, String) row(String label, double amount) =>
      (label, formatCurrency(amount));
  return [
    (
      title: 'Business value',
      rows: [
        row('When the targets were set', year.businessValue),
        row('At the end of the year', c.valueAtEnd),
        (
          growth < 0 ? 'Decrease' : 'Growth',
          '${formatCurrency(growth)} '
              '(${formatPercent(growth / year.businessValue * 100)})'
        ),
      ],
    ),
    (
      title: 'Reserve',
      rows: [
        row('At the start', c.reserveStart),
        row(c.profit < 0 ? 'Loss' : 'Profit', c.profit),
        row('To school fees', -c.toSchool),
        row('To business saving', -c.toSaving),
        row('Family expenses', -c.family),
        row('At the end', c.reserveLeft),
      ],
    ),
    (
      title: 'School fees (${percent(year.schoolPercent)})',
      rows: [
        row('At the start', c.schoolStart),
        row('Set aside', c.toSchool),
        row('School fees paid', -c.schoolFees),
        row('Left over', c.schoolLeft),
      ],
    ),
    (
      title: 'Business saving (${percent(year.savingPercent)})',
      rows: [
        row('At the start', c.savingStart),
        row('Set aside', c.toSaving),
        row('Placed (receivables)', -c.savingPlaced),
        row('Left over', c.savingLeft),
      ],
    ),
    (
      title: 'Settlement',
      rows: [
        row('Reserve before', c.reserveLeft),
        row('From school fees', c.schoolReleased),
        row('From business saving', c.savingLeft),
        row('Reserve after', c.reserveAfter),
        row('School fees kept for the new year', c.schoolKept),
      ],
    ),
    if (changes.isNotEmpty)
      (
        title: 'Targets changed during the year',
        rows: [
          for (final change in changes) ...[
            ('Reason: ${change.reason}', formatDate(change.changedAt)),
            for (final line in change.lines) (line, ''),
          ],
        ],
      ),
  ];
}

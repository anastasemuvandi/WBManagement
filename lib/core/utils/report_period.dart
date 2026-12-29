import 'package:flutter/material.dart' show DateTimeRange;
import 'package:intl/intl.dart';

/// How long a report period is.
enum PeriodKind { daily, weekly, monthly, yearly }

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// The Monday that starts the week holding [d].
DateTime weekStart(DateTime d) {
  final day = _day(d);
  return DateTime(day.year, day.month, day.day - (day.weekday - 1));
}

/// The month a week counts towards: the one holding its Thursday, so every
/// week belongs to exactly one month and a month has four or five weeks.
DateTime weekMonth(DateTime d) {
  final thursday = weekStart(d).add(const Duration(days: 3));
  return DateTime(thursday.year, thursday.month);
}

/// The Mondays of the weeks that count towards the month of [month].
List<DateTime> weeksOfMonth(DateTime month) {
  final first = DateTime(month.year, month.month, 1);
  var monday = weekStart(first);
  // A week starting before the 1st belongs here only if its Thursday does.
  if (monday.add(const Duration(days: 3)).month != month.month) {
    monday = DateTime(monday.year, monday.month, monday.day + 7);
  }
  final weeks = <DateTime>[];
  while (monday.add(const Duration(days: 3)).month == month.month) {
    weeks.add(monday);
    monday = DateTime(monday.year, monday.month, monday.day + 7);
  }
  return weeks;
}

/// The period of [kind] that holds [anchor]: start included, end excluded.
DateTimeRange periodRange(PeriodKind kind, DateTime anchor) {
  switch (kind) {
    case PeriodKind.daily:
      final d = _day(anchor);
      return DateTimeRange(start: d, end: DateTime(d.year, d.month, d.day + 1));
    case PeriodKind.weekly:
      final s = weekStart(anchor);
      return DateTimeRange(start: s, end: DateTime(s.year, s.month, s.day + 7));
    case PeriodKind.monthly:
      return DateTimeRange(
        start: DateTime(anchor.year, anchor.month, 1),
        end: DateTime(anchor.year, anchor.month + 1, 1),
      );
    case PeriodKind.yearly:
      return DateTimeRange(
        start: DateTime(anchor.year, 1, 1),
        end: DateTime(anchor.year + 1, 1, 1),
      );
  }
}

/// [anchor] moved [steps] periods of [kind] forward (backward if negative).
DateTime shiftPeriod(PeriodKind kind, DateTime anchor, int steps) {
  final a = _day(anchor);
  switch (kind) {
    case PeriodKind.daily:
      return DateTime(a.year, a.month, a.day + steps);
    case PeriodKind.weekly:
      final s = weekStart(a);
      return DateTime(s.year, s.month, s.day + 7 * steps);
    case PeriodKind.monthly:
      return DateTime(a.year, a.month + steps, 1);
    case PeriodKind.yearly:
      return DateTime(a.year + steps, 1, 1);
  }
}

/// Whether the period of [kind] holding [anchor] is the one holding [now]
/// or a later one, so there is nothing after it to move to.
bool isCurrentOrLater(PeriodKind kind, DateTime anchor, DateTime now) =>
    !periodRange(kind, anchor).end.isBefore(periodRange(kind, now).end);

final _dayFmt = DateFormat('EEE, dd MMM yyyy');
final _monthFmt = DateFormat('MMMM yyyy');
final _shortMonthFmt = DateFormat('MMM yyyy');
final _dMonFmt = DateFormat('d MMM');

/// "21 – 27 Dec", or "29 Dec – 4 Jan" across months.
String weekSpanLabel(DateTime monday) {
  final sunday = DateTime(monday.year, monday.month, monday.day + 6);
  if (monday.month == sunday.month) {
    return '${monday.day} – ${_dMonFmt.format(sunday)}';
  }
  return '${_dMonFmt.format(monday)} – ${_dMonFmt.format(sunday)}';
}

/// A heading for the period of [kind] holding [anchor], e.g. "Week 4,
/// Dec 2026".
String periodLabel(PeriodKind kind, DateTime anchor, DateTime now) {
  switch (kind) {
    case PeriodKind.daily:
      final d = _day(anchor);
      final today = _day(now);
      if (d == today) return 'Today';
      if (d == DateTime(today.year, today.month, today.day - 1)) {
        return 'Yesterday';
      }
      return _dayFmt.format(d);
    case PeriodKind.weekly:
      final month = weekMonth(anchor);
      final n = weeksOfMonth(month).indexOf(weekStart(anchor)) + 1;
      return 'Week $n, ${_shortMonthFmt.format(month)}';
    case PeriodKind.monthly:
      return _monthFmt.format(anchor);
    case PeriodKind.yearly:
      return '${anchor.year}';
  }
}

/// The period chosen on a screen: one of a [kind], days of one's own, or all
/// dates.
class PeriodSelection {
  /// Null for days of one's own and for all dates.
  final PeriodKind? kind;

  /// A day inside the period; unused for days of one's own.
  final DateTime anchor;

  /// The days chosen, both ends included. Null with no [kind] either means
  /// all dates.
  final DateTimeRange? customDays;

  const PeriodSelection(PeriodKind this.kind, this.anchor) : customDays = null;

  /// The period of [kind] going on now.
  PeriodSelection.current(PeriodKind this.kind)
      : anchor = DateTime.now(),
        customDays = null;

  PeriodSelection.custom(DateTimeRange days)
      : kind = null,
        anchor = days.start,
        customDays = days;

  PeriodSelection.all()
      : kind = null,
        anchor = DateTime.now(),
        customDays = null;

  bool get isAll => kind == null && customDays == null;

  /// Start included, end excluded.
  DateTimeRange get range {
    if (isAll) return DateTimeRange(start: DateTime(1), end: DateTime(9999));
    final k = kind;
    if (k != null) return periodRange(k, anchor);
    final last = customDays!.end;
    return DateTimeRange(
      start: _day(customDays!.start),
      end: DateTime(last.year, last.month, last.day + 1),
    );
  }
}

/// One step of a period on a graph: [start] included, [end] excluded.
/// [short] fits under an axis.
typedef PeriodStep = ({
  DateTime start,
  DateTime end,
  String short,
  String label
});

final _weekdayFmt = DateFormat('EEE');
final _weekdayDayFmt = DateFormat('EEE d MMM');
final _monthOnlyFmt = DateFormat('MMM');

/// What [selection] is made of, up to the step holding [now]: a week its
/// days, a month its weeks, a year its months. A single day comes with the
/// six before it. Days of one's own go by day, week, month or year, however
/// many they are. A week over the edge of the period is cut there.
List<PeriodStep> periodSteps(PeriodSelection selection, DateTime now) {
  final range = selection.range;
  final days = DateTime.utc(range.end.year, range.end.month, range.end.day)
      .difference(
          DateTime.utc(range.start.year, range.start.month, range.start.day))
      .inDays;
  var start = range.start;
  if (selection.kind == PeriodKind.daily) {
    start = DateTime(start.year, start.month, start.day - 6);
  }
  final by = switch (selection.kind) {
    PeriodKind.daily || PeriodKind.weekly => PeriodKind.daily,
    PeriodKind.monthly => PeriodKind.weekly,
    PeriodKind.yearly => PeriodKind.monthly,
    null when days <= 14 => PeriodKind.daily,
    null when days <= 92 => PeriodKind.weekly,
    null when days <= 731 => PeriodKind.monthly,
    null => PeriodKind.yearly,
  };
  final steps = <PeriodStep>[];
  while (start.isBefore(range.end) && !start.isAfter(now)) {
    var end = periodRange(by, start).end;
    if (end.isAfter(range.end)) end = range.end;
    final last = DateTime(end.year, end.month, end.day - 1);
    final (short, label) = switch (by) {
      PeriodKind.daily => (
          days <= 7 ? _weekdayFmt.format(start) : _dMonFmt.format(start),
          _weekdayDayFmt.format(start)
        ),
      PeriodKind.weekly => (
          start == last ? '${start.day}' : '${start.day}–${last.day}',
          start == last
              ? _dMonFmt.format(start)
              : start.month == last.month
                  ? '${start.day} – ${_dMonFmt.format(last)}'
                  : '${_dMonFmt.format(start)} – ${_dMonFmt.format(last)}'
        ),
      PeriodKind.monthly => (
          _monthOnlyFmt.format(start),
          _shortMonthFmt.format(start)
        ),
      PeriodKind.yearly => ('${start.year}', '${start.year}'),
    };
    steps.add((start: start, end: end, short: short, label: label));
    start = end;
  }
  return steps;
}

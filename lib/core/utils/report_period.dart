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

/// The period chosen on a screen: one of a [kind], or days of one's own.
class PeriodSelection {
  /// Null for days of one's own.
  final PeriodKind? kind;

  /// A day inside the period; unused for days of one's own.
  final DateTime anchor;

  /// The days chosen, both ends included, when [kind] is null.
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

  /// Start included, end excluded.
  DateTimeRange get range {
    final k = kind;
    if (k != null) return periodRange(k, anchor);
    final last = customDays!.end;
    return DateTimeRange(
      start: _day(customDays!.start),
      end: DateTime(last.year, last.month, last.day + 1),
    );
  }
}

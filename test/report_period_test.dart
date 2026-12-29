import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:timberb_management/core/utils/report_period.dart';

void main() {
  group('weeks of a month', () {
    test('a week belongs to the month holding its Thursday', () {
      // Mon 29 Dec 2025 – Sun 4 Jan 2026: Thursday is 1 Jan.
      expect(weekMonth(DateTime(2025, 12, 30)), DateTime(2026, 1));
      // Mon 24 Nov – Sun 30 Nov 2025 is November's.
      expect(weekMonth(DateTime(2025, 11, 30)), DateTime(2025, 11));
    });

    test('December 2026 has weeks 1–5 starting on Mondays', () {
      final weeks = weeksOfMonth(DateTime(2026, 12));
      expect(weeks, [
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 21),
        DateTime(2026, 12, 28),
      ]);
      expect(periodLabel(PeriodKind.weekly, DateTime(2026, 12, 26),
          DateTime(2026, 12, 26)), 'Week 4, Dec 2026');
    });

    test('every week of a year falls in exactly one month', () {
      final all = [
        for (var m = 1; m <= 12; m++) ...weeksOfMonth(DateTime(2027, m)),
      ];
      expect(all.toSet().length, all.length);
      for (var i = 1; i < all.length; i++) {
        expect(all[i].difference(all[i - 1]).inDays, 7);
      }
    });
  });

  group('moving between periods', () {
    test('daily steps cross month and year ends', () {
      expect(shiftPeriod(PeriodKind.daily, DateTime(2026, 12, 31), 1),
          DateTime(2027, 1, 1));
      expect(shiftPeriod(PeriodKind.daily, DateTime(2026, 3, 1), -1),
          DateTime(2026, 2, 28));
    });

    test('monthly steps from the 31st land on the next month', () {
      final next = shiftPeriod(PeriodKind.monthly, DateTime(2026, 1, 31), 1);
      expect(periodRange(PeriodKind.monthly, next).start, DateTime(2026, 2, 1));
    });

    test('weekly and yearly ranges', () {
      final w = periodRange(PeriodKind.weekly, DateTime(2026, 12, 26));
      expect(w.start, DateTime(2026, 12, 21));
      expect(w.end, DateTime(2026, 12, 28));
      final y = periodRange(PeriodKind.yearly,
          shiftPeriod(PeriodKind.yearly, DateTime(2026, 6, 1), -1));
      expect(y.start, DateTime(2025, 1, 1));
      expect(y.end, DateTime(2026, 1, 1));
    });

    test('there is no moving past the current period', () {
      final now = DateTime(2026, 12, 26, 15);
      expect(isCurrentOrLater(PeriodKind.daily, DateTime(2026, 12, 26), now),
          isTrue);
      expect(isCurrentOrLater(PeriodKind.daily, DateTime(2026, 12, 25), now),
          isFalse);
      expect(isCurrentOrLater(PeriodKind.weekly, DateTime(2026, 12, 21), now),
          isTrue);
      expect(isCurrentOrLater(PeriodKind.monthly, DateTime(2026, 11, 30), now),
          isFalse);
    });
  });

  test('day headings', () {
    final now = DateTime(2026, 12, 26, 9);
    expect(periodLabel(PeriodKind.daily, now, now), 'Today');
    expect(periodLabel(PeriodKind.daily, DateTime(2026, 12, 25), now),
        'Yesterday');
    expect(periodLabel(PeriodKind.daily, DateTime(2026, 12, 20), now),
        'Sun, 20 Dec 2026');
  });

  group('the steps of a graph', () {
    final later = DateTime(2030);
    List<String> labels(PeriodSelection s, [DateTime? now]) =>
        periodSteps(s, now ?? later).map((x) => x.label).toList();

    test('a week goes by day, a month by week, a year by month', () {
      final wednesday = DateTime(2026, 12, 16);
      expect(labels(PeriodSelection(PeriodKind.weekly, wednesday)), [
        'Mon 14 Dec', 'Tue 15 Dec', 'Wed 16 Dec', 'Thu 17 Dec', //
        'Fri 18 Dec', 'Sat 19 Dec', 'Sun 20 Dec',
      ]);
      // Cut at both ends of the month.
      expect(labels(PeriodSelection(PeriodKind.monthly, wednesday)), [
        '1 – 6 Dec', '7 – 13 Dec', '14 – 20 Dec', '21 – 27 Dec', //
        '28 – 31 Dec',
      ]);
      expect(labels(PeriodSelection(PeriodKind.yearly, wednesday)),
          hasLength(12));
      // 1 November 2026 is a Sunday.
      expect(
          labels(PeriodSelection(PeriodKind.monthly, DateTime(2026, 11))).first,
          '1 Nov');
    });

    test('a day comes with the six before it', () {
      final steps = periodSteps(
          PeriodSelection(PeriodKind.daily, DateTime(2026, 3, 3)), later);
      expect(steps, hasLength(7));
      expect(steps.first.start, DateTime(2026, 2, 25));
      expect(steps.last.end, DateTime(2026, 3, 4));
    });

    test('the steps follow each other, and stop at the one going on', () {
      final now = DateTime(2026, 12, 16, 10);
      for (final kind in PeriodKind.values) {
        final steps = periodSteps(PeriodSelection(kind, now), now);
        for (var i = 1; i < steps.length; i++) {
          expect(steps[i].start, steps[i - 1].end);
        }
        expect(steps.last.start.isAfter(now), isFalse);
        expect(steps.last.end.isAfter(now), isTrue);
      }
    });

    test('days of ones own go by what suits how many there are', () {
      PeriodSelection own(DateTime from, DateTime to) =>
          PeriodSelection.custom(DateTimeRange(start: from, end: to));
      final jan = DateTime(2026);
      expect(labels(own(jan, DateTime(2026, 1, 14))), hasLength(14));
      expect(labels(own(jan, DateTime(2026, 1, 31))), hasLength(5));
      expect(labels(own(jan, DateTime(2026, 6, 30))), hasLength(6));
      expect(labels(own(jan, DateTime(2029, 12, 31))),
          ['2026', '2027', '2028', '2029']);
    });
  });
}

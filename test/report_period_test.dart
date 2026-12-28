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
}

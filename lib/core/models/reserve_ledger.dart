import 'package:collection/collection.dart';
import 'business_year.dart';
import 'target_change.dart';
import 'year_closing.dart';

/// What was recorded on one day that moves the virtual accounts.
class DayRecords {
  // Negative for a loss.
  final double profit;
  // Family expenses less their refunds, apart from school fees.
  final double family;
  final double schoolFees;
  // Business saving placed through a receivable. What is repaid of it goes
  // to the business's real accounts, not back into the fund.
  final double savingPlaced;

  const DayRecords({
    this.profit = 0,
    this.family = 0,
    this.schoolFees = 0,
    this.savingPlaced = 0,
  });
}

/// One day of the virtual accounts, with their balances at its end.
class ReserveDay {
  final DateTime date;
  // The day is not over: its profit and contributions move at midnight.
  final bool isToday;
  final DayRecords records;
  final double toSchool;
  final double toSaving;
  // What closing the year before moved from the funds to the reserve, at the
  // start of this day. Below zero when the reserve covered a fund.
  final double schoolReleased;
  final double savingReleased;
  final double reserve;
  final double school;
  final double saving;

  const ReserveDay({
    required this.date,
    required this.isToday,
    required this.records,
    required this.toSchool,
    required this.toSaving,
    this.schoolReleased = 0,
    this.savingReleased = 0,
    required this.reserve,
    required this.school,
    required this.saving,
  });
}

enum ReserveStatus { healthy, low, belowZero }

/// The virtual accounts: the reserve, school fees and business saving. They
/// only earmark money; the real accounts are not touched.
///
/// Everything is worked out from the records and the calendar. A day's profit
/// and contributions move once the day is over, whether or not the app was
/// running at midnight, so none can be missed or moved twice.
class ReserveLedger {
  /// Below this many days of usual family spending the reserve is low.
  static const lowDays = 7;

  final List<BusinessYear> years;
  final List<YearClosing> closings;
  // Changes to the targets of years already started, oldest first.
  final List<TargetChange> changes;
  // From day 1 to today, oldest first. Empty before day 1.
  final List<ReserveDay> days;
  // The year today falls in, if its targets are set.
  final BusinessYear? currentYear;
  // What went to each fund since the current year started.
  final double schoolThisYear;
  final double savingThisYear;
  // What the real accounts hold.
  final double cash;

  const ReserveLedger._({
    required this.years,
    required this.closings,
    required this.changes,
    required this.days,
    required this.currentYear,
    required this.schoolThisYear,
    required this.savingThisYear,
    required this.cash,
  });

  static const empty = ReserveLedger._(
    years: [],
    closings: [],
    changes: [],
    days: [],
    currentYear: null,
    schoolThisYear: 0,
    savingThisYear: 0,
    cash: 0,
  );

  /// [records] are by day, at midnight; [years] are oldest first.
  factory ReserveLedger.compute({
    required List<BusinessYear> years,
    required Map<DateTime, DayRecords> records,
    required DateTime now,
    List<YearClosing> closings = const [],
    List<TargetChange> changes = const [],
    double cash = 0,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    BusinessYear? yearOf(DateTime day) {
      for (final y in years.reversed) {
        if (y.contains(day)) return y;
      }
      return null;
    }

    final current = yearOf(today);
    final days = <ReserveDay>[];
    var reserve = 0.0, school = 0.0, saving = 0.0;
    var schoolThisYear = 0.0, savingThisYear = 0.0;
    if (years.isNotEmpty) {
      for (var day = years.first.start;
          !day.isAfter(today);
          day = DateTime(day.year, day.month, day.day + 1)) {
        final r = records[day] ?? const DayRecords();
        final isToday = day == today;
        final year = isToday ? null : yearOf(day);
        // Settled by the balances there are, so a late change to a closed
        // year ends up in the reserve.
        final closed = years.firstWhereOrNull((y) => y.end == day);
        final closing =
            closings.firstWhereOrNull((c) => c.yearId == closed?.id);
        var schoolReleased = 0.0, savingReleased = 0.0;
        if (closing != null) {
          schoolReleased = school - closing.schoolKept;
          savingReleased = saving;
          reserve += schoolReleased + savingReleased;
          school = closing.schoolKept;
          saving = 0;
        }
        final toSchool = year?.dailySchool ?? 0;
        final toSaving = year?.dailySaving ?? 0;
        reserve +=
            (isToday ? 0 : r.profit) - toSchool - toSaving - r.family;
        school += toSchool - r.schoolFees;
        saving += toSaving - r.savingPlaced;
        if (year != null && year == current) {
          schoolThisYear += toSchool;
          savingThisYear += toSaving;
        }
        days.add(ReserveDay(
          date: day,
          isToday: isToday,
          records: r,
          toSchool: toSchool,
          toSaving: toSaving,
          schoolReleased: schoolReleased,
          savingReleased: savingReleased,
          reserve: reserve,
          school: school,
          saving: saving,
        ));
      }
    }
    return ReserveLedger._(
      years: years,
      closings: closings,
      changes: changes,
      days: days,
      currentYear: current,
      schoolThisYear: schoolThisYear,
      savingThisYear: savingThisYear,
      cash: cash,
    );
  }

  bool get isSet => years.isNotEmpty;
  bool get hasStarted => days.isNotEmpty;

  /// Whether the last year is over and the next one's targets are not set.
  bool get yearEnded => hasStarted && currentYear == null;

  bool _isClosed(BusinessYear y) => closings.any((c) => c.yearId == y.id);

  /// The first year that is over and not closed yet.
  BusinessYear? get yearToClose => days.isEmpty
      ? null
      : years.firstWhereOrNull(
          (y) => !y.end.isAfter(days.last.date) && !_isClosed(y));

  List<TargetChange> changesOf(BusinessYear year) =>
      changes.where((c) => c.yearId == year.id).toList();

  /// The closed year [date] falls in, if any.
  BusinessYear? closedYearOf(DateTime date) =>
      years.firstWhereOrNull((y) => y.contains(date) && _isClosed(y));

  /// How many days the current year has left, when it is about to end.
  int? get endsInDays {
    final year = currentYear;
    if (year == null || year != years.last) return null;
    final today = days.last.date;
    final left = DateTime.utc(year.end.year, year.end.month, year.end.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
    return left <= 30 ? left : null;
  }

  double get reserve => days.isEmpty ? 0 : days.last.reserve;
  double get school => days.isEmpty ? 0 : days.last.school;
  double get saving => days.isEmpty ? 0 : days.last.saving;

  /// Today's profit so far, which moves into the reserve at midnight.
  double get profitToday => days.isEmpty ? 0 : days.last.records.profit;

  /// What the family can spend: the reserve, but no more than the real money
  /// there is beside the two funds, as profit on credit is not paid yet.
  double get safeToSpend {
    final free =
        cash - (school > 0 ? school : 0) - (saving > 0 ? saving : 0);
    final safe = free < reserve ? free : reserve;
    return safe > 0 ? safe : 0;
  }

  /// What the family spent a day over the last 30 days, or since day 1.
  double get usualFamilySpending {
    if (days.isEmpty) return 0;
    final last = days.length > 30 ? days.sublist(days.length - 30) : days;
    return last.fold(0.0, (sum, d) => sum + d.records.family) / last.length;
  }

  /// How many days of usual family spending the reserve covers, or null when
  /// there was none.
  int? get daysCovered {
    final usual = usualFamilySpending;
    if (usual < 0.005) return null;
    return reserve <= 0 ? 0 : reserve ~/ usual;
  }

  ReserveStatus get status {
    if (reserve < -0.005) return ReserveStatus.belowZero;
    if (reserve < 0.005 || (daysCovered ?? lowDays) < lowDays) {
      return ReserveStatus.low;
    }
    return ReserveStatus.healthy;
  }
}

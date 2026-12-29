import 'business_year.dart';
import 'reserve_ledger.dart';

/// A business year that was closed. What was left in the two funds, apart
/// from [schoolKept], went to the reserve. The figures are those of the
/// moment it was closed and do not follow later changes.
class YearClosing {
  final int? id;
  final int yearId;
  final DateTime closedAt;
  // Left in the school fees fund for a coming term.
  final double schoolKept;
  // What the business was worth at the end of the year.
  final double valueAtEnd;
  final double profit;
  final double toSchool;
  final double toSaving;
  final double schoolFees;
  final double savingPlaced;
  final double family;
  // The balances at the end of the last day, before they were settled.
  final double schoolLeft;
  final double savingLeft;
  final double reserveLeft;

  const YearClosing({
    this.id,
    required this.yearId,
    required this.closedAt,
    required this.schoolKept,
    required this.valueAtEnd,
    required this.profit,
    required this.toSchool,
    required this.toSaving,
    required this.schoolFees,
    required this.savingPlaced,
    required this.family,
    required this.schoolLeft,
    required this.savingLeft,
    required this.reserveLeft,
  });

  /// The figures of [year] as [ledger] has them, up to today when it is not
  /// over yet.
  factory YearClosing.of(
    BusinessYear year,
    ReserveLedger ledger, {
    required DateTime closedAt,
    required double valueAtEnd,
    double schoolKept = 0,
  }) {
    final days = ledger.days.where((d) => year.contains(d.date)).toList();
    double sum(double Function(ReserveDay d) of) =>
        days.fold(0, (total, d) => total + of(d));
    return YearClosing(
      yearId: year.id!,
      closedAt: closedAt,
      schoolKept: schoolKept,
      valueAtEnd: valueAtEnd,
      profit: sum((d) => d.isToday ? 0 : d.records.profit),
      toSchool: sum((d) => d.toSchool),
      toSaving: sum((d) => d.toSaving),
      schoolFees: sum((d) => d.records.schoolFees),
      savingPlaced: sum((d) => d.records.savingPlaced),
      family: sum((d) => d.records.family),
      schoolLeft: days.isEmpty ? 0 : days.last.school,
      savingLeft: days.isEmpty ? 0 : days.last.saving,
      reserveLeft: days.isEmpty ? 0 : days.last.reserve,
    );
  }

  // What the year began with: carried over, or 0 in the first one.
  double get schoolStart => schoolLeft - toSchool + schoolFees;
  double get savingStart => savingLeft - toSaving + savingPlaced;
  double get reserveStart =>
      reserveLeft - profit + toSchool + toSaving + family;

  /// Below zero when the reserve had to cover the fund.
  double get schoolReleased => schoolLeft - schoolKept;
  double get reserveAfter => reserveLeft + schoolReleased + savingLeft;

  factory YearClosing.fromMap(Map<String, dynamic> map) {
    double number(String key) => (map[key] as num).toDouble();
    return YearClosing(
      id: map['id'] as int?,
      yearId: map['year_id'] as int,
      closedAt: DateTime.parse(map['closed_at'] as String),
      schoolKept: number('school_kept'),
      valueAtEnd: number('value_at_end'),
      profit: number('profit'),
      toSchool: number('to_school'),
      toSaving: number('to_saving'),
      schoolFees: number('school_fees'),
      savingPlaced: number('saving_placed'),
      family: number('family'),
      schoolLeft: number('school_left'),
      savingLeft: number('saving_left'),
      reserveLeft: number('reserve_left'),
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'year_id': yearId,
        'closed_at': closedAt.toIso8601String(),
        'school_kept': schoolKept,
        'value_at_end': valueAtEnd,
        'profit': profit,
        'to_school': toSchool,
        'to_saving': toSaving,
        'school_fees': schoolFees,
        'saving_placed': savingPlaced,
        'family': family,
        'school_left': schoolLeft,
        'saving_left': savingLeft,
        'reserve_left': reserveLeft,
      };
}

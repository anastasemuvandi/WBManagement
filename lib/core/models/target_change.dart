import '../utils/formatters.dart';
import 'business_year.dart';

/// A change to the targets of a business year that had already started, with
/// the reason given for it.
class TargetChange {
  final int? id;
  final int yearId;
  final DateTime changedAt;
  final String reason;
  final BusinessYear before;
  final BusinessYear after;

  const TargetChange({
    this.id,
    required this.yearId,
    required this.changedAt,
    required this.reason,
    required this.before,
    required this.after,
  });

  /// What changed, a line for each: "School fees: from 12.5% to 10%".
  List<String> get lines {
    String percent(double p) => '${formatAmountInput(p)}%';
    return [
      for (final (label, from, to) in [
        ('Day 1', formatDate(before.start), formatDate(after.start)),
        (
          'Business value',
          formatCurrency(before.businessValue),
          formatCurrency(after.businessValue)
        ),
        (
          'School fees',
          percent(before.schoolPercent),
          percent(after.schoolPercent)
        ),
        (
          'Business saving',
          percent(before.savingPercent),
          percent(after.savingPercent)
        ),
      ])
        if (from != to) '$label: from $from to $to',
    ];
  }

  static BusinessYear _year(Map<String, dynamic> map, String prefix) =>
      BusinessYear(
        id: map['year_id'] as int,
        start: DateTime.parse(map['${prefix}_start'] as String),
        businessValue: (map['${prefix}_value'] as num).toDouble(),
        schoolPercent: (map['${prefix}_school'] as num).toDouble(),
        savingPercent: (map['${prefix}_saving'] as num).toDouble(),
        setAt: DateTime.parse(map['changed_at'] as String),
      );

  factory TargetChange.fromMap(Map<String, dynamic> map) => TargetChange(
        id: map['id'] as int?,
        yearId: map['year_id'] as int,
        changedAt: DateTime.parse(map['changed_at'] as String),
        reason: map['reason'] as String,
        before: _year(map, 'old'),
        after: _year(map, 'new'),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'year_id': yearId,
        'changed_at': changedAt.toIso8601String(),
        'reason': reason,
        for (final (prefix, y) in [('old', before), ('new', after)]) ...{
          '${prefix}_start': y.start.toIso8601String(),
          '${prefix}_value': y.businessValue,
          '${prefix}_school': y.schoolPercent,
          '${prefix}_saving': y.savingPercent,
        },
      };
}

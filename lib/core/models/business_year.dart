/// The targets of one business year: how much of the business's value, as it
/// was when they were set, goes to school fees and to business saving.
class BusinessYear {
  final int? id;
  // Midnight at the start of day 1.
  final DateTime start;
  // Kept as it was when the targets were set, so they do not move daily.
  final double businessValue;
  final double schoolPercent;
  final double savingPercent;
  final DateTime setAt;

  const BusinessYear({
    this.id,
    required this.start,
    required this.businessValue,
    required this.schoolPercent,
    required this.savingPercent,
    required this.setAt,
  });

  /// The first day after the year.
  DateTime get end => DateTime(start.year + 1, start.month, start.day);

  // In UTC, where every day has 24 hours.
  int get days => DateTime.utc(end.year, end.month, end.day)
      .difference(DateTime.utc(start.year, start.month, start.day))
      .inDays;

  double get schoolTarget => businessValue * schoolPercent / 100;
  double get savingTarget => businessValue * savingPercent / 100;
  double get dailySchool => schoolTarget / days;
  double get dailySaving => savingTarget / days;

  /// Whether [other] sets the same targets.
  bool sameTargets(BusinessYear other) =>
      start == other.start &&
      businessValue == other.businessValue &&
      schoolPercent == other.schoolPercent &&
      savingPercent == other.savingPercent;

  bool contains(DateTime day) => !day.isBefore(start) && day.isBefore(end);

  factory BusinessYear.fromMap(Map<String, dynamic> map) => BusinessYear(
        id: map['id'] as int?,
        start: DateTime.parse(map['start_date'] as String),
        businessValue: (map['business_value'] as num).toDouble(),
        schoolPercent: (map['school_percent'] as num).toDouble(),
        savingPercent: (map['saving_percent'] as num).toDouble(),
        setAt: DateTime.parse(map['set_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'start_date': start.toIso8601String(),
        'business_value': businessValue,
        'school_percent': schoolPercent,
        'saving_percent': savingPercent,
        'set_at': setAt.toIso8601String(),
      };
}

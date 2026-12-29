/// How near the debts of customers are to the limit set for them.
enum DebtLevel { safe, high, over }

/// What customers owe for sales, against the [percent] of the business [value]
/// it should stay within. Advances, loans and investments are no debts.
class DebtLimit {
  final double debts;
  final double value;
  final double percent;

  const DebtLimit(
      {required this.debts, required this.value, required this.percent});

  /// The most the debts should be.
  double get allowed => value <= 0 ? 0 : value * percent / 100;

  /// What may still be lent, negative when over the limit.
  double get left => allowed - debts;

  /// The debts in percent of the value, null when there is no value to
  /// compare them with.
  double? get used => debts <= 0
      ? 0
      : value <= 0
          ? null
          : debts / value * 100;

  /// Safe up to half of the limit, high from there up to the limit.
  DebtLevel get level => debts <= allowed / 2 + 0.005
      ? DebtLevel.safe
      : debts <= allowed + 0.005
          ? DebtLevel.high
          : DebtLevel.over;
}

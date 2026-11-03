class PayablePayment {
  final int? id;
  final int payableId;
  final DateTime date;
  final double amount;
  // Which accounts [amount] came out of. All zero when paid outside the
  // accounts, or recorded before methods were tracked.
  final double cashAmount;
  final double momoAmount;
  final double bankAmount;

  const PayablePayment({
    this.id,
    required this.payableId,
    required this.date,
    required this.amount,
    this.cashAmount = 0,
    this.momoAmount = 0,
    this.bankAmount = 0,
  });

  /// The methods the payment went out by, e.g. 'Cash + MoMo'; empty when no
  /// account was used.
  String get methodsLabel => [
        if (cashAmount > 0) 'Cash',
        if (momoAmount > 0) 'MoMo',
        if (bankAmount > 0) 'Bank',
      ].join(' + ');

  PayablePayment copyWith({
    int? id,
    int? payableId,
    DateTime? date,
    double? amount,
    double? cashAmount,
    double? momoAmount,
    double? bankAmount,
  }) =>
      PayablePayment(
        id: id ?? this.id,
        payableId: payableId ?? this.payableId,
        date: date ?? this.date,
        amount: amount ?? this.amount,
        cashAmount: cashAmount ?? this.cashAmount,
        momoAmount: momoAmount ?? this.momoAmount,
        bankAmount: bankAmount ?? this.bankAmount,
      );

  factory PayablePayment.fromMap(Map<String, dynamic> map) => PayablePayment(
        id: map['id'] as int?,
        payableId: map['payable_id'] as int,
        date: DateTime.parse(map['date'] as String),
        amount: (map['amount'] as num).toDouble(),
        cashAmount: (map['cash_amount'] as num?)?.toDouble() ?? 0,
        momoAmount: (map['momo_amount'] as num?)?.toDouble() ?? 0,
        bankAmount: (map['bank_amount'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'payable_id': payableId,
        'date': date.toIso8601String(),
        'amount': amount,
        'cash_amount': cashAmount,
        'momo_amount': momoAmount,
        'bank_amount': bankAmount,
      };
}

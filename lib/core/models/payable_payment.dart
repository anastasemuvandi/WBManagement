class PayablePayment {
  final int? id;
  final int payableId;
  final DateTime date;
  final double amount;

  const PayablePayment({
    this.id,
    required this.payableId,
    required this.date,
    required this.amount,
  });

  PayablePayment copyWith({
    int? id,
    int? payableId,
    DateTime? date,
    double? amount,
  }) =>
      PayablePayment(
        id: id ?? this.id,
        payableId: payableId ?? this.payableId,
        date: date ?? this.date,
        amount: amount ?? this.amount,
      );

  factory PayablePayment.fromMap(Map<String, dynamic> map) => PayablePayment(
        id: map['id'] as int?,
        payableId: map['payable_id'] as int,
        date: DateTime.parse(map['date'] as String),
        amount: (map['amount'] as num).toDouble(),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'payable_id': payableId,
        'date': date.toIso8601String(),
        'amount': amount,
      };
}

class ReceivablePayment {
  final int? id;
  final int receivableId;
  final DateTime date;
  final double amount;

  const ReceivablePayment({
    this.id,
    required this.receivableId,
    required this.date,
    required this.amount,
  });

  ReceivablePayment copyWith({
    int? id,
    int? receivableId,
    DateTime? date,
    double? amount,
  }) =>
      ReceivablePayment(
        id: id ?? this.id,
        receivableId: receivableId ?? this.receivableId,
        date: date ?? this.date,
        amount: amount ?? this.amount,
      );

  factory ReceivablePayment.fromMap(Map<String, dynamic> map) =>
      ReceivablePayment(
        id: map['id'] as int?,
        receivableId: map['receivable_id'] as int,
        date: DateTime.parse(map['date'] as String),
        amount: (map['amount'] as num).toDouble(),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'receivable_id': receivableId,
        'date': date.toIso8601String(),
        'amount': amount,
      };
}

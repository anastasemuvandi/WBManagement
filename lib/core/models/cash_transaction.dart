class CashTransaction {
  final int? id;
  final int accountId;
  final DateTime date;
  final String type; // 'deposit', 'withdrawal'
  final double amount;
  final String? note;
  // Set when the transaction is a sale's payment, so deleting the sale can
  // take it back out.
  final int? saleId;

  const CashTransaction({
    this.id,
    required this.accountId,
    required this.date,
    required this.type,
    required this.amount,
    this.note,
    this.saleId,
  });

  bool get isDeposit => type == 'deposit';

  CashTransaction copyWith({
    int? id,
    int? accountId,
    DateTime? date,
    String? type,
    double? amount,
    String? note,
    int? saleId,
  }) =>
      CashTransaction(
        id: id ?? this.id,
        accountId: accountId ?? this.accountId,
        date: date ?? this.date,
        type: type ?? this.type,
        amount: amount ?? this.amount,
        note: note ?? this.note,
        saleId: saleId ?? this.saleId,
      );

  factory CashTransaction.fromMap(Map<String, dynamic> map) => CashTransaction(
        id: map['id'] as int?,
        accountId: map['account_id'] as int,
        date: DateTime.parse(map['date'] as String),
        type: map['type'] as String,
        amount: (map['amount'] as num).toDouble(),
        note: map['note'] as String?,
        saleId: map['sale_id'] as int?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'account_id': accountId,
        'date': date.toIso8601String(),
        'type': type,
        'amount': amount,
        'note': note,
        'sale_id': saleId,
      };
}

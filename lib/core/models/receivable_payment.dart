class ReceivablePayment {
  final int? id;
  final int receivableId;
  final DateTime date;
  final double amount;
  // How [amount] came in. All zero on payments recorded before methods were
  // tracked.
  final double cashAmount;
  final double momoAmount;
  final double bankAmount;
  // Set when the payment is goods received against a supplier advance.
  final int? stockEntryId;

  const ReceivablePayment({
    this.id,
    required this.receivableId,
    required this.date,
    required this.amount,
    this.cashAmount = 0,
    this.momoAmount = 0,
    this.bankAmount = 0,
    this.stockEntryId,
  });

  /// The methods the payment came in, e.g. 'Cash + MoMo'; empty when unknown.
  String get methodsLabel => [
        if (stockEntryId != null) 'Goods received',
        if (cashAmount > 0) 'Cash',
        if (momoAmount > 0) 'MoMo',
        if (bankAmount > 0) 'Bank',
      ].join(' + ');

  ReceivablePayment copyWith({
    int? id,
    int? receivableId,
    DateTime? date,
    double? amount,
    double? cashAmount,
    double? momoAmount,
    double? bankAmount,
    int? stockEntryId,
  }) =>
      ReceivablePayment(
        id: id ?? this.id,
        receivableId: receivableId ?? this.receivableId,
        date: date ?? this.date,
        amount: amount ?? this.amount,
        cashAmount: cashAmount ?? this.cashAmount,
        momoAmount: momoAmount ?? this.momoAmount,
        bankAmount: bankAmount ?? this.bankAmount,
        stockEntryId: stockEntryId ?? this.stockEntryId,
      );

  factory ReceivablePayment.fromMap(Map<String, dynamic> map) =>
      ReceivablePayment(
        id: map['id'] as int?,
        receivableId: map['receivable_id'] as int,
        date: DateTime.parse(map['date'] as String),
        amount: (map['amount'] as num).toDouble(),
        cashAmount: (map['cash_amount'] as num?)?.toDouble() ?? 0,
        momoAmount: (map['momo_amount'] as num?)?.toDouble() ?? 0,
        bankAmount: (map['bank_amount'] as num?)?.toDouble() ?? 0,
        stockEntryId: map['stock_entry_id'] as int?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'receivable_id': receivableId,
        'date': date.toIso8601String(),
        'amount': amount,
        'cash_amount': cashAmount,
        'momo_amount': momoAmount,
        'bank_amount': bankAmount,
        'stock_entry_id': stockEntryId,
      };
}

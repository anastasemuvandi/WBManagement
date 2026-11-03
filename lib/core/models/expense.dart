class Expense {
  final int? id;
  final DateTime date;
  final String category;
  final String type;
  final double amount;
  final String? note;
  // Which accounts [amount] was paid from. All zero when paid outside the
  // accounts, or recorded before methods were tracked.
  final double cashAmount;
  final double momoAmount;
  final double bankAmount;

  const Expense({
    this.id,
    required this.date,
    required this.category,
    required this.type,
    required this.amount,
    this.note,
    this.cashAmount = 0,
    this.momoAmount = 0,
    this.bankAmount = 0,
  });

  bool get paidFromAccounts => cashAmount + momoAmount + bankAmount > 0;

  /// The methods it was paid by, e.g. 'Cash + MoMo'; empty when no account
  /// was used.
  String get methodsLabel => [
        if (cashAmount > 0) 'Cash',
        if (momoAmount > 0) 'MoMo',
        if (bankAmount > 0) 'Bank',
      ].join(' + ');

  Expense copyWith({
    int? id,
    DateTime? date,
    String? category,
    String? type,
    double? amount,
    String? note,
    double? cashAmount,
    double? momoAmount,
    double? bankAmount,
  }) =>
      Expense(
        id: id ?? this.id,
        date: date ?? this.date,
        category: category ?? this.category,
        type: type ?? this.type,
        amount: amount ?? this.amount,
        note: note ?? this.note,
        cashAmount: cashAmount ?? this.cashAmount,
        momoAmount: momoAmount ?? this.momoAmount,
        bankAmount: bankAmount ?? this.bankAmount,
      );

  factory Expense.fromMap(Map<String, dynamic> map) => Expense(
        id: map['id'] as int?,
        date: DateTime.parse(map['date'] as String),
        category: map['category'] as String,
        type: map['type'] as String,
        amount: (map['amount'] as num).toDouble(),
        note: map['note'] as String?,
        cashAmount: (map['cash_amount'] as num?)?.toDouble() ?? 0,
        momoAmount: (map['momo_amount'] as num?)?.toDouble() ?? 0,
        bankAmount: (map['bank_amount'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'type': type,
        'amount': amount,
        'note': note,
        'cash_amount': cashAmount,
        'momo_amount': momoAmount,
        'bank_amount': bankAmount,
      };
}

class Expense {
  final int? id;
  final DateTime date;
  final String category;
  final String type;
  final double amount;
  final String? note;

  const Expense({
    this.id,
    required this.date,
    required this.category,
    required this.type,
    required this.amount,
    this.note,
  });

  Expense copyWith({
    int? id,
    DateTime? date,
    String? category,
    String? type,
    double? amount,
    String? note,
  }) =>
      Expense(
        id: id ?? this.id,
        date: date ?? this.date,
        category: category ?? this.category,
        type: type ?? this.type,
        amount: amount ?? this.amount,
        note: note ?? this.note,
      );

  factory Expense.fromMap(Map<String, dynamic> map) => Expense(
        id: map['id'] as int?,
        date: DateTime.parse(map['date'] as String),
        category: map['category'] as String,
        type: map['type'] as String,
        amount: (map['amount'] as num).toDouble(),
        note: map['note'] as String?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'type': type,
        'amount': amount,
        'note': note,
      };
}

class FamilyCategory {
  final int? id;
  final String name;
  final bool isCustom;

  const FamilyCategory({this.id, required this.name, required this.isCustom});

  factory FamilyCategory.fromMap(Map<String, dynamic> map) => FamilyCategory(
        id: map['id'] as int?,
        name: map['name'] as String,
        isCustom: (map['is_custom'] as int) == 1,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'is_custom': isCustom ? 1 : 0,
      };

  FamilyCategory copyWith({int? id, String? name, bool? isCustom}) =>
      FamilyCategory(
        id: id ?? this.id,
        name: name ?? this.name,
        isCustom: isCustom ?? this.isCustom,
      );

  @override
  String toString() => name;
}

/// Money spent on the family, paid from the business's
/// accounts. Not a business expense, so it does not count in the profit.
class FamilyExpense {
  final int? id;
  final double amount;
  final DateTime date;
  final int categoryId;
  final String? note;
  // How much each account, by id, paid of [amount]. An account deleted since
  // is gone from here.
  final Map<int, double> payments;

  const FamilyExpense({
    this.id,
    required this.amount,
    required this.date,
    required this.categoryId,
    this.note,
    this.payments = const {},
  });

  factory FamilyExpense.fromMap(Map<String, dynamic> map,
          {Map<int, double> payments = const {}}) =>
      FamilyExpense(
        id: map['id'] as int?,
        amount: (map['amount'] as num).toDouble(),
        date: DateTime.parse(map['date'] as String),
        categoryId: map['category_id'] as int,
        note: map['note'] as String?,
        payments: payments,
      );

  /// Its own row; [payments] are saved apart.
  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'amount': amount,
        'date': date.toIso8601String(),
        'category_id': categoryId,
        'note': note,
      };

  FamilyExpense copyWith({
    int? id,
    double? amount,
    DateTime? date,
    int? categoryId,
    String? note,
    Map<int, double>? payments,
  }) =>
      FamilyExpense(
        id: id ?? this.id,
        amount: amount ?? this.amount,
        date: date ?? this.date,
        categoryId: categoryId ?? this.categoryId,
        note: note ?? this.note,
        payments: payments ?? this.payments,
      );
}

/// Money returned on an expense (e.g. returned item, overcharge paid back).
/// It goes back into an account and reduces the expense's net cost.
class Refund {
  final int? id;
  final int expenseId;
  final double amount;
  final DateTime date;
  final String? note;
  // The account it went into; null once that account is deleted.
  final int? accountId;

  const Refund({
    this.id,
    required this.expenseId,
    required this.amount,
    required this.date,
    this.note,
    this.accountId,
  });

  factory Refund.fromMap(Map<String, dynamic> map) => Refund(
        id: map['id'] as int?,
        expenseId: map['expense_id'] as int,
        amount: (map['amount'] as num).toDouble(),
        date: DateTime.parse(map['date'] as String),
        note: map['note'] as String?,
        accountId: map['account_id'] as int?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'expense_id': expenseId,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
        'account_id': accountId,
      };

  Refund copyWith({int? id}) => Refund(
        id: id ?? this.id,
        expenseId: expenseId,
        amount: amount,
        date: date,
        note: note,
        accountId: accountId,
      );
}

class Budget {
  final int? id;
  final String month; // "YYYY-MM"
  final int? categoryId; // null = overall monthly budget
  final double amount;

  const Budget({
    this.id,
    required this.month,
    this.categoryId,
    required this.amount,
  });

  factory Budget.fromMap(Map<String, dynamic> map) => Budget(
        id: map['id'] as int?,
        month: map['month'] as String,
        categoryId: map['category_id'] as int?,
        amount: (map['amount'] as num).toDouble(),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'month': month,
        'category_id': categoryId,
        'amount': amount,
      };

  Budget copyWith({int? id, String? month, int? categoryId, double? amount}) =>
      Budget(
        id: id ?? this.id,
        month: month ?? this.month,
        categoryId: categoryId ?? this.categoryId,
        amount: amount ?? this.amount,
      );
}

class CashAccount {
  final int? id;
  final String name;
  final String type; // 'momo', 'bank', 'cash'
  final String? description;
  final double balance;
  final DateTime createdAt;

  const CashAccount({
    this.id,
    required this.name,
    required this.type,
    this.description,
    this.balance = 0,
    required this.createdAt,
  });

  String get typeLabel {
    switch (type) {
      case 'momo':
        return 'Mobile Money';
      case 'bank':
        return 'Bank';
      case 'cash':
        return 'Cash in Hand';
      default:
        return type;
    }
  }

  CashAccount copyWith({
    int? id,
    String? name,
    String? type,
    String? description,
    double? balance,
    DateTime? createdAt,
  }) =>
      CashAccount(
        id: id ?? this.id,
        name: name ?? this.name,
        type: type ?? this.type,
        description: description ?? this.description,
        balance: balance ?? this.balance,
        createdAt: createdAt ?? this.createdAt,
      );

  factory CashAccount.fromMap(Map<String, dynamic> map) => CashAccount(
        id: map['id'] as int?,
        name: map['name'] as String,
        type: map['type'] as String,
        description: map['description'] as String?,
        balance: (map['balance'] as num).toDouble(),
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'type': type,
        'description': description,
        'balance': balance,
        'created_at': createdAt.toIso8601String(),
      };
}

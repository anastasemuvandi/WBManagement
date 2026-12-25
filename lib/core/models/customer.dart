class Customer {
  final int? id;
  final String name;
  final String? phone;
  final DateTime createdAt;

  const Customer({
    this.id,
    required this.name,
    this.phone,
    required this.createdAt,
  });

  Customer copyWith({
    int? id,
    String? name,
    String? phone,
    DateTime? createdAt,
  }) =>
      Customer(
        id: id ?? this.id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        createdAt: createdAt ?? this.createdAt,
      );

  factory Customer.fromMap(Map<String, dynamic> map) => Customer(
        id: map['id'] as int?,
        name: map['name'] as String,
        phone: map['phone'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        // Names are kept in capitals.
        'name': name.toUpperCase(),
        'phone': phone,
        'created_at': createdAt.toIso8601String(),
      };
}

class Asset {
  final int? id;
  final String name;
  final String category;
  final DateTime purchaseDate;
  final double purchaseCost;
  final double currentValue;
  final double? depreciationRate;
  final String status;
  final String? note;

  const Asset({
    this.id,
    required this.name,
    required this.category,
    required this.purchaseDate,
    required this.purchaseCost,
    required this.currentValue,
    this.depreciationRate,
    this.status = 'active',
    this.note,
  });

  bool get isActive => status == 'active';

  double computeDepreciatedValue(DateTime asOf) {
    if (depreciationRate == null || depreciationRate! <= 0) return currentValue;
    final years = asOf.difference(purchaseDate).inDays / 365.25;
    final depreciated = purchaseCost * (1 - depreciationRate! / 100) * years;
    final value = purchaseCost - depreciated;
    return value < 0 ? 0 : value;
  }

  Asset copyWith({
    int? id,
    String? name,
    String? category,
    DateTime? purchaseDate,
    double? purchaseCost,
    double? currentValue,
    double? depreciationRate,
    String? status,
    String? note,
  }) =>
      Asset(
        id: id ?? this.id,
        name: name ?? this.name,
        category: category ?? this.category,
        purchaseDate: purchaseDate ?? this.purchaseDate,
        purchaseCost: purchaseCost ?? this.purchaseCost,
        currentValue: currentValue ?? this.currentValue,
        depreciationRate: depreciationRate ?? this.depreciationRate,
        status: status ?? this.status,
        note: note ?? this.note,
      );

  factory Asset.fromMap(Map<String, dynamic> map) => Asset(
        id: map['id'] as int?,
        name: map['name'] as String,
        category: map['category'] as String,
        purchaseDate: DateTime.parse(map['purchase_date'] as String),
        purchaseCost: (map['purchase_cost'] as num).toDouble(),
        currentValue: (map['current_value'] as num).toDouble(),
        depreciationRate: map['depreciation_rate'] != null
            ? (map['depreciation_rate'] as num).toDouble()
            : null,
        status: map['status'] as String? ?? 'active',
        note: map['note'] as String?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'category': category,
        'purchase_date': purchaseDate.toIso8601String(),
        'purchase_cost': purchaseCost,
        'current_value': currentValue,
        'depreciation_rate': depreciationRate,
        'status': status,
        'note': note,
      };
}

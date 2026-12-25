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
  // What was paid for it from each kind of account. All zero for an asset
  // the business already had, or bought outside the accounts.
  final double cashAmount;
  final double momoAmount;
  final double bankAmount;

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
    this.cashAmount = 0,
    this.momoAmount = 0,
    this.bankAmount = 0,
  });

  bool get isActive => status == 'active';

  bool get hasDepreciation => depreciationRate != null && depreciationRate! > 0;

  bool get paidFromAccounts => cashAmount + momoAmount + bankAmount > 0;

  /// The accounts it was paid from, e.g. 'Cash + MoMo'; empty when none.
  String get methodsLabel => [
        if (cashAmount > 0) 'Cash',
        if (momoAmount > 0) 'MoMo',
        if (bankAmount > 0) 'Bank',
      ].join(' + ');

  /// Straight-line depreciation: the purchase cost loses [depreciationRate]
  /// percent of itself each year since the purchase date, down to zero.
  /// Without a rate, the value entered by hand.
  double computeDepreciatedValue(DateTime asOf) {
    if (!hasDepreciation) return currentValue;
    final days = asOf.difference(purchaseDate).inDays;
    final years = days < 0 ? 0 : days / 365.25;
    final value = purchaseCost * (1 - depreciationRate! / 100 * years);
    return value < 0 ? 0 : value;
  }

  /// What the asset counts for in the business's worth today: its
  /// depreciated value when it has a rate, else the value entered. Zero once
  /// sold or disposed.
  double get value => isActive ? computeDepreciatedValue(DateTime.now()) : 0;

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
    double? cashAmount,
    double? momoAmount,
    double? bankAmount,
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
        cashAmount: cashAmount ?? this.cashAmount,
        momoAmount: momoAmount ?? this.momoAmount,
        bankAmount: bankAmount ?? this.bankAmount,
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
        cashAmount: (map['cash_amount'] as num?)?.toDouble() ?? 0,
        momoAmount: (map['momo_amount'] as num?)?.toDouble() ?? 0,
        bankAmount: (map['bank_amount'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        // Names are kept in capitals.
        'name': name.toUpperCase(),
        'category': category,
        'purchase_date': purchaseDate.toIso8601String(),
        'purchase_cost': purchaseCost,
        'current_value': currentValue,
        'depreciation_rate': depreciationRate,
        'status': status,
        'note': note,
        'cash_amount': cashAmount,
        'momo_amount': momoAmount,
        'bank_amount': bankAmount,
      };
}

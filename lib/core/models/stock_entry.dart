class StockEntry {
  final int? id;
  final int productId;
  final String productName;
  final DateTime date;
  final int quantity;
  final double purchasePrice;
  final double totalCost;

  const StockEntry({
    this.id,
    required this.productId,
    required this.productName,
    required this.date,
    required this.quantity,
    required this.purchasePrice,
    required this.totalCost,
  });

  StockEntry copyWith({
    int? id,
    int? productId,
    String? productName,
    DateTime? date,
    int? quantity,
    double? purchasePrice,
    double? totalCost,
  }) =>
      StockEntry(
        id: id ?? this.id,
        productId: productId ?? this.productId,
        productName: productName ?? this.productName,
        date: date ?? this.date,
        quantity: quantity ?? this.quantity,
        purchasePrice: purchasePrice ?? this.purchasePrice,
        totalCost: totalCost ?? this.totalCost,
      );

  factory StockEntry.fromMap(Map<String, dynamic> map) => StockEntry(
        id: map['id'] as int?,
        productId: map['product_id'] as int,
        productName: map['product_name'] as String? ?? '',
        date: DateTime.parse(map['date'] as String),
        quantity: map['quantity'] as int,
        purchasePrice: (map['purchase_price'] as num).toDouble(),
        totalCost: (map['total_cost'] as num).toDouble(),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'product_id': productId,
        'product_name': productName,
        'date': date.toIso8601String(),
        'quantity': quantity,
        'purchase_price': purchasePrice,
        'total_cost': totalCost,
      };
}

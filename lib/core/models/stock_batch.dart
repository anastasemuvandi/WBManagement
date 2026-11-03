/// Stock of one product bought at one purchase price. Restocks at a price the
/// product already has go into that batch; a new price opens a new batch, so
/// stock bought at different costs is valued and sold separately.
class StockBatch {
  final int? id;
  final int productId;
  final double purchasePrice;
  final double sellingPrice;
  final int quantity;
  final DateTime createdAt;

  const StockBatch({
    this.id,
    required this.productId,
    required this.purchasePrice,
    required this.sellingPrice,
    required this.quantity,
    required this.createdAt,
  });

  double get stockValue => quantity * purchasePrice;

  StockBatch copyWith({
    int? id,
    int? productId,
    double? purchasePrice,
    double? sellingPrice,
    int? quantity,
    DateTime? createdAt,
  }) =>
      StockBatch(
        id: id ?? this.id,
        productId: productId ?? this.productId,
        purchasePrice: purchasePrice ?? this.purchasePrice,
        sellingPrice: sellingPrice ?? this.sellingPrice,
        quantity: quantity ?? this.quantity,
        createdAt: createdAt ?? this.createdAt,
      );

  factory StockBatch.fromMap(Map<String, dynamic> map) => StockBatch(
        id: map['id'] as int?,
        productId: map['product_id'] as int,
        purchasePrice: (map['purchase_price'] as num).toDouble(),
        sellingPrice: (map['selling_price'] as num).toDouble(),
        quantity: map['quantity'] as int,
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'product_id': productId,
        'purchase_price': purchasePrice,
        'selling_price': sellingPrice,
        'quantity': quantity,
        'created_at': createdAt.toIso8601String(),
      };
}

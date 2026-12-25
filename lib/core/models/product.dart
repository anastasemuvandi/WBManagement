class Product {
  final int? id;
  final String name;
  final String? description;
  final double defaultPurchasePrice;
  final double defaultSellingPrice;
  final int quantityInPieces;
  final int lowStockThreshold;
  final String status;
  // The product this one was split from when restocked at different prices,
  // or null for an original product.
  final int? variantOf;

  const Product({
    this.id,
    required this.name,
    this.description,
    required this.defaultPurchasePrice,
    required this.defaultSellingPrice,
    this.quantityInPieces = 0,
    this.lowStockThreshold = 10,
    this.status = 'active',
    this.variantOf,
  });

  /// The original product this one and its price variants share.
  int? get rootId => variantOf ?? id;

  bool get isActive => status == 'active';
  bool get isLowStock => quantityInPieces <= lowStockThreshold;

  Product copyWith({
    int? id,
    String? name,
    String? description,
    double? defaultPurchasePrice,
    double? defaultSellingPrice,
    int? quantityInPieces,
    int? lowStockThreshold,
    String? status,
    int? variantOf,
  }) =>
      Product(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        defaultPurchasePrice: defaultPurchasePrice ?? this.defaultPurchasePrice,
        defaultSellingPrice: defaultSellingPrice ?? this.defaultSellingPrice,
        quantityInPieces: quantityInPieces ?? this.quantityInPieces,
        lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
        status: status ?? this.status,
        variantOf: variantOf ?? this.variantOf,
      );

  factory Product.fromMap(Map<String, dynamic> map) => Product(
        id: map['id'] as int?,
        name: map['name'] as String,
        description: map['description'] as String?,
        defaultPurchasePrice: (map['default_purchase_price'] as num).toDouble(),
        defaultSellingPrice: (map['default_selling_price'] as num).toDouble(),
        quantityInPieces: map['quantity_in_pieces'] as int? ?? 0,
        lowStockThreshold: map['low_stock_threshold'] as int? ?? 10,
        status: map['status'] as String? ?? 'active',
        variantOf: map['variant_of'] as int?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        // Names are kept in capitals.
        'name': name.toUpperCase(),
        'description': description,
        'default_purchase_price': defaultPurchasePrice,
        'default_selling_price': defaultSellingPrice,
        'quantity_in_pieces': quantityInPieces,
        'low_stock_threshold': lowStockThreshold,
        'status': status,
        'variant_of': variantOf,
      };
}

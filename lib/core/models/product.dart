class Product {
  final int? id;
  final String name;
  final String? description;
  final double defaultPurchasePrice;
  final double defaultSellingPrice;
  final int quantityInPieces;
  final int lowStockThreshold;
  final String status;

  const Product({
    this.id,
    required this.name,
    this.description,
    required this.defaultPurchasePrice,
    required this.defaultSellingPrice,
    this.quantityInPieces = 0,
    this.lowStockThreshold = 10,
    this.status = 'active',
  });

  bool get isActive => status == 'active';
  bool get isLowStock => quantityInPieces <= lowStockThreshold;
  double get stockValue => quantityInPieces * defaultPurchasePrice;

  Product copyWith({
    int? id,
    String? name,
    String? description,
    double? defaultPurchasePrice,
    double? defaultSellingPrice,
    int? quantityInPieces,
    int? lowStockThreshold,
    String? status,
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
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'description': description,
        'default_purchase_price': defaultPurchasePrice,
        'default_selling_price': defaultSellingPrice,
        'quantity_in_pieces': quantityInPieces,
        'low_stock_threshold': lowStockThreshold,
        'status': status,
      };
}

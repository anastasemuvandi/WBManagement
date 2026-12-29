class SaleItem {
  final int? id;
  final int saleId;
  final int productId;
  final String productName;
  final int quantity;
  final double unitPrice;
  final double lineTotal;
  // The batch the pieces came from and its purchase price at the time of the
  // sale. Null on sales recorded before price batches existed.
  final int? batchId;
  final double? unitCost;

  const SaleItem({
    this.id,
    required this.saleId,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.batchId,
    this.unitCost,
  });

  /// What the pieces sold for above their purchase cost, negative for a loss.
  /// Null when that cost was not recorded.
  double? get profit =>
      unitCost == null ? null : lineTotal - quantity * unitCost!;

  SaleItem copyWith({
    int? id,
    int? saleId,
    int? productId,
    String? productName,
    int? quantity,
    double? unitPrice,
    double? lineTotal,
    int? batchId,
    double? unitCost,
  }) =>
      SaleItem(
        id: id ?? this.id,
        saleId: saleId ?? this.saleId,
        productId: productId ?? this.productId,
        productName: productName ?? this.productName,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice ?? this.unitPrice,
        lineTotal: lineTotal ?? this.lineTotal,
        batchId: batchId ?? this.batchId,
        unitCost: unitCost ?? this.unitCost,
      );

  factory SaleItem.fromMap(Map<String, dynamic> map) => SaleItem(
        id: map['id'] as int?,
        saleId: map['sale_id'] as int,
        productId: map['product_id'] as int,
        productName: map['product_name'] as String? ?? '',
        quantity: map['quantity'] as int,
        unitPrice: (map['unit_price'] as num).toDouble(),
        lineTotal: (map['line_total'] as num).toDouble(),
        batchId: map['batch_id'] as int?,
        unitCost: (map['unit_cost'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'sale_id': saleId,
        'product_id': productId,
        // Names are kept in capitals.
        'product_name': productName.toUpperCase(),
        'quantity': quantity,
        'unit_price': unitPrice,
        'line_total': lineTotal,
        'batch_id': batchId,
        'unit_cost': unitCost,
      };
}

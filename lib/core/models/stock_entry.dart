class StockEntry {
  final int? id;
  final int productId;
  final String productName;
  final DateTime date;
  final int quantity;
  final double purchasePrice;
  final double totalCost;
  final int? batchId;
  final double? sellingPrice;
  // How [totalCost] was paid: the part covered by an advance already given to
  // the supplier, and the rest by method. All zero on restocks recorded
  // before payments were tracked.
  final int? advanceReceivableId;
  final double advanceAmount;
  final double cashAmount;
  final double momoAmount;
  final double bankAmount;

  const StockEntry({
    this.id,
    required this.productId,
    required this.productName,
    required this.date,
    required this.quantity,
    required this.purchasePrice,
    required this.totalCost,
    this.batchId,
    this.sellingPrice,
    this.advanceReceivableId,
    this.advanceAmount = 0,
    this.cashAmount = 0,
    this.momoAmount = 0,
    this.bankAmount = 0,
  });

  StockEntry copyWith({
    int? id,
    int? productId,
    String? productName,
    DateTime? date,
    int? quantity,
    double? purchasePrice,
    double? totalCost,
    int? batchId,
    double? sellingPrice,
    int? advanceReceivableId,
    double? advanceAmount,
    double? cashAmount,
    double? momoAmount,
    double? bankAmount,
  }) =>
      StockEntry(
        id: id ?? this.id,
        productId: productId ?? this.productId,
        productName: productName ?? this.productName,
        date: date ?? this.date,
        quantity: quantity ?? this.quantity,
        purchasePrice: purchasePrice ?? this.purchasePrice,
        totalCost: totalCost ?? this.totalCost,
        batchId: batchId ?? this.batchId,
        sellingPrice: sellingPrice ?? this.sellingPrice,
        advanceReceivableId: advanceReceivableId ?? this.advanceReceivableId,
        advanceAmount: advanceAmount ?? this.advanceAmount,
        cashAmount: cashAmount ?? this.cashAmount,
        momoAmount: momoAmount ?? this.momoAmount,
        bankAmount: bankAmount ?? this.bankAmount,
      );

  factory StockEntry.fromMap(Map<String, dynamic> map) => StockEntry(
        id: map['id'] as int?,
        productId: map['product_id'] as int,
        productName: map['product_name'] as String? ?? '',
        date: DateTime.parse(map['date'] as String),
        quantity: map['quantity'] as int,
        purchasePrice: (map['purchase_price'] as num).toDouble(),
        totalCost: (map['total_cost'] as num).toDouble(),
        batchId: map['batch_id'] as int?,
        sellingPrice: (map['selling_price'] as num?)?.toDouble(),
        advanceReceivableId: map['advance_receivable_id'] as int?,
        advanceAmount: (map['advance_amount'] as num?)?.toDouble() ?? 0,
        cashAmount: (map['cash_amount'] as num?)?.toDouble() ?? 0,
        momoAmount: (map['momo_amount'] as num?)?.toDouble() ?? 0,
        bankAmount: (map['bank_amount'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'product_id': productId,
        // Names are kept in capitals.
        'product_name': productName.toUpperCase(),
        'date': date.toIso8601String(),
        'quantity': quantity,
        'purchase_price': purchasePrice,
        'total_cost': totalCost,
        'batch_id': batchId,
        'selling_price': sellingPrice,
        'advance_receivable_id': advanceReceivableId,
        'advance_amount': advanceAmount,
        'cash_amount': cashAmount,
        'momo_amount': momoAmount,
        'bank_amount': bankAmount,
      };
}

import '../constants.dart';

/// Stock added to or taken out of one batch by hand, for a reason that is
/// neither a restock nor a sale. [quantity] is positive when stock was added
/// and negative when it was taken out.
class StockAdjustment {
  final int? id;
  final int productId;
  final String productName;
  final int? batchId;
  final DateTime date;
  final int quantity;
  // The purchase price of the batch adjusted, so the value gained or lost
  // stays known after the batch's price or stock changes.
  final double unitCost;
  final String reason;
  final String? note;

  const StockAdjustment({
    this.id,
    required this.productId,
    required this.productName,
    this.batchId,
    required this.date,
    required this.quantity,
    required this.unitCost,
    required this.reason,
    this.note,
  });

  bool get isIncrease => quantity > 0;

  /// The value of the stock added (positive) or taken out (negative).
  double get value => quantity * unitCost;

  String get reasonLabel =>
      (isIncrease ? kStockIncreaseReasons : kStockDecreaseReasons)[reason] ??
      reason;

  factory StockAdjustment.fromMap(Map<String, dynamic> map) => StockAdjustment(
        id: map['id'] as int?,
        productId: map['product_id'] as int,
        productName: map['product_name'] as String? ?? '',
        batchId: map['batch_id'] as int?,
        date: DateTime.parse(map['date'] as String),
        quantity: map['quantity'] as int,
        unitCost: (map['unit_cost'] as num).toDouble(),
        reason: map['reason'] as String,
        note: map['note'] as String?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'product_id': productId,
        // Names are kept in capitals.
        'product_name': productName.toUpperCase(),
        'batch_id': batchId,
        'date': date.toIso8601String(),
        'quantity': quantity,
        'unit_cost': unitCost,
        'reason': reason,
        'note': note,
      };
}

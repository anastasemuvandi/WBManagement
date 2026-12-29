/// One product of a purchase: what was paid for, and what really arrived.
class PurchaseLine {
  final int paidQuantity;
  final double unitPrice;

  /// The pieces that go into stock, which can differ from those paid for.
  final int realQuantity;

  const PurchaseLine({
    required this.paidQuantity,
    required this.unitPrice,
    required this.realQuantity,
  });

  double get total => paidQuantity * unitPrice;
}

/// A [PurchaseLine] with its part of the expenses added.
class CostedLine {
  final PurchaseLine line;
  final double expenseShare;

  const CostedLine(this.line, this.expenseShare);

  double get newTotal => line.total + expenseShare;

  /// What each piece in stock really cost, to the nearest whole franc.
  int get realUnitPrice => (newTotal / line.realQuantity).round();

  /// What the stock comes to at the rounded [realUnitPrice].
  int get roundedTotal => realUnitPrice * line.realQuantity;

  /// What rounding left out: positive when [roundedTotal] is less than the
  /// real total, negative when it is more.
  double get roundingDifference => newTotal - roundedTotal;
}

/// Spreads the expenses of a purchase (transport, loading, taxes) over its
/// products, in proportion to what was paid for each.
class PurchaseCosting {
  final List<PurchaseLine> lines;
  final double expenses;

  const PurchaseCosting({required this.lines, required this.expenses});

  double get goodsTotal => lines.fold(0, (sum, l) => sum + l.total);

  double get grandTotal => goodsTotal + expenses;

  /// Every line with its share, in the same order. Needs a [goodsTotal]
  /// above zero and real quantities above zero.
  List<CostedLine> get costed {
    final goods = goodsTotal;
    return [
      for (final l in lines) CostedLine(l, expenses * l.total / goods),
    ];
  }
}

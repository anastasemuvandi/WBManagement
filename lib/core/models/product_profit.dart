/// What a product sold over a period, and the gross profit on it.
class ProductProfit {
  final String name;
  final int quantity;
  final double sold;
  final double profit;

  const ProductProfit(
      {required this.name,
      required this.quantity,
      required this.sold,
      required this.profit});

  factory ProductProfit.fromMap(Map<String, dynamic> map) => ProductProfit(
        name: map['name'] as String,
        quantity: (map['quantity'] as num).toInt(),
        sold: (map['sold'] as num).toDouble(),
        profit: (map['profit'] as num).toDouble(),
      );
}

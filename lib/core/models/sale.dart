class Sale {
  final int? id;
  final DateTime date;
  final String? customerName;
  final String paymentType;
  final double totalAmount;
  final String? notes;

  const Sale({
    this.id,
    required this.date,
    this.customerName,
    required this.paymentType,
    required this.totalAmount,
    this.notes,
  });

  bool get isCash => paymentType == 'cash';
  bool get isDebt => paymentType == 'debt';

  Sale copyWith({
    int? id,
    DateTime? date,
    String? customerName,
    String? paymentType,
    double? totalAmount,
    String? notes,
  }) =>
      Sale(
        id: id ?? this.id,
        date: date ?? this.date,
        customerName: customerName ?? this.customerName,
        paymentType: paymentType ?? this.paymentType,
        totalAmount: totalAmount ?? this.totalAmount,
        notes: notes ?? this.notes,
      );

  factory Sale.fromMap(Map<String, dynamic> map) => Sale(
        id: map['id'] as int?,
        date: DateTime.parse(map['date'] as String),
        customerName: map['customer_name'] as String?,
        paymentType: map['payment_type'] as String,
        totalAmount: (map['total_amount'] as num).toDouble(),
        notes: map['notes'] as String?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'date': date.toIso8601String(),
        'customer_name': customerName,
        'payment_type': paymentType,
        'total_amount': totalAmount,
        'notes': notes,
      };
}

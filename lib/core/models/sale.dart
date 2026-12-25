class Sale {
  final int? id;
  final DateTime date;
  final int? customerId;
  final String? customerName;
  final String? customerPhone;
  // 'debt' when any part of the total is owed, otherwise 'cash'.
  final String paymentType;
  final double totalAmount;
  // How the total was settled: the part left owed, and the part paid split
  // by method. They add up to [totalAmount].
  final double debtAmount;
  final double cashAmount;
  final double momoAmount;
  final double bankAmount;
  final String? notes;

  const Sale({
    this.id,
    required this.date,
    this.customerId,
    this.customerName,
    this.customerPhone,
    required this.paymentType,
    required this.totalAmount,
    this.debtAmount = 0,
    this.cashAmount = 0,
    this.momoAmount = 0,
    this.bankAmount = 0,
    this.notes,
  });

  bool get isCash => paymentType == 'cash';
  bool get isDebt => paymentType == 'debt';
  double get paidAmount => totalAmount - debtAmount;

  /// 'Paid', 'Debt' or 'Part debt', for chips and filters.
  String get settlementLabel => debtAmount <= 0
      ? 'Paid'
      : debtAmount >= totalAmount
          ? 'Debt'
          : 'Part debt';

  /// The methods the paid part came in, e.g. 'Cash + MoMo'.
  String get paymentMethodsLabel => [
        if (cashAmount > 0) 'Cash',
        if (momoAmount > 0) 'MoMo',
        if (bankAmount > 0) 'Bank',
        if (debtAmount > 0) 'Debt',
      ].join(' + ');

  Sale copyWith({
    int? id,
    DateTime? date,
    int? customerId,
    String? customerName,
    String? customerPhone,
    String? paymentType,
    double? totalAmount,
    double? debtAmount,
    double? cashAmount,
    double? momoAmount,
    double? bankAmount,
    String? notes,
  }) =>
      Sale(
        id: id ?? this.id,
        date: date ?? this.date,
        customerId: customerId ?? this.customerId,
        customerName: customerName ?? this.customerName,
        customerPhone: customerPhone ?? this.customerPhone,
        paymentType: paymentType ?? this.paymentType,
        totalAmount: totalAmount ?? this.totalAmount,
        debtAmount: debtAmount ?? this.debtAmount,
        cashAmount: cashAmount ?? this.cashAmount,
        momoAmount: momoAmount ?? this.momoAmount,
        bankAmount: bankAmount ?? this.bankAmount,
        notes: notes ?? this.notes,
      );

  factory Sale.fromMap(Map<String, dynamic> map) => Sale(
        id: map['id'] as int?,
        date: DateTime.parse(map['date'] as String),
        customerId: map['customer_id'] as int?,
        customerName: map['customer_name'] as String?,
        customerPhone: map['customer_phone'] as String?,
        paymentType: map['payment_type'] as String,
        totalAmount: (map['total_amount'] as num).toDouble(),
        debtAmount: (map['debt_amount'] as num?)?.toDouble() ?? 0,
        cashAmount: (map['cash_amount'] as num?)?.toDouble() ?? 0,
        momoAmount: (map['momo_amount'] as num?)?.toDouble() ?? 0,
        bankAmount: (map['bank_amount'] as num?)?.toDouble() ?? 0,
        notes: map['notes'] as String?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'date': date.toIso8601String(),
        'customer_id': customerId,
        // Names are kept in capitals.
        'customer_name': customerName?.toUpperCase(),
        'customer_phone': customerPhone,
        'payment_type': paymentType,
        'total_amount': totalAmount,
        'debt_amount': debtAmount,
        'cash_amount': cashAmount,
        'momo_amount': momoAmount,
        'bank_amount': bankAmount,
        'notes': notes,
      };
}

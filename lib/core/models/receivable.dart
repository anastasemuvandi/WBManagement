import '../constants.dart';
import '../utils/formatters.dart';

class Receivable {
  final int? id;
  final int? saleId;
  final String debtorName;
  final String? debtorPhone;
  final double originalAmount;
  final double amountPaid;
  final double balance;
  final String status;
  final DateTime date;
  final String category; // 'sale' or one of kReceivableCategories
  final String? note;
  // The day it should be paid by, if one was agreed.
  final DateTime? dueDate;

  const Receivable({
    this.id,
    this.saleId,
    required this.debtorName,
    this.debtorPhone,
    required this.originalAmount,
    required this.amountPaid,
    required this.balance,
    required this.status,
    required this.date,
    this.category = 'sale',
    this.note,
    this.dueDate,
  });

  String get categoryLabel {
    switch (category) {
      case 'advance_supplier':
        return 'Advance to Supplier';
      case 'loan':
        return 'Money Lent';
      case 'investment':
        return 'Investment';
      case kBusinessSavingCategory:
        return 'Business Saving';
      default:
        return 'Debt Sale';
    }
  }

  /// Capital placed for a return rather than money a debtor owes, so it is
  /// tracked apart from the receivables (debt) totals.
  bool get isInvestment => category == 'investment';

  /// Business saving placed somewhere, also not money a debtor owes.
  bool get isSaving => category == kBusinessSavingCategory;

  /// Money given out to come back: paid to a supplier ahead of goods, or
  /// lent. Not a debt either, as nothing was sold.
  bool get isGiven => category == 'advance_supplier' || category == 'loan';

  /// What a customer still owes for a sale, the only thing called a debt.
  bool get isDebt => !isGiven && !isInvestment && !isSaving;

  /// A sale on credit to somebody whose name was not taken.
  bool get isUnnamed => debtorName.trim().toUpperCase() == 'UNKNOWN';

  bool get isOpen => status == 'open';
  bool get isPartial => status == 'partial';
  bool get isPaid => status == 'paid';

  /// Days until it is due, negative once overdue. Null when it is paid or
  /// has no due date.
  int? get daysLeft => isPaid || dueDate == null ? null : daysUntil(dueDate!);

  bool get isOverdue => (daysLeft ?? 0) < 0;

  double get paymentPercentage =>
      originalAmount > 0 ? (amountPaid / originalAmount * 100) : 0;

  Receivable copyWith({
    int? id,
    int? saleId,
    String? debtorName,
    String? debtorPhone,
    double? originalAmount,
    double? amountPaid,
    double? balance,
    String? status,
    DateTime? date,
    String? category,
    String? note,
    DateTime? dueDate,
  }) =>
      Receivable(
        id: id ?? this.id,
        saleId: saleId ?? this.saleId,
        debtorName: debtorName ?? this.debtorName,
        debtorPhone: debtorPhone ?? this.debtorPhone,
        originalAmount: originalAmount ?? this.originalAmount,
        amountPaid: amountPaid ?? this.amountPaid,
        balance: balance ?? this.balance,
        status: status ?? this.status,
        date: date ?? this.date,
        category: category ?? this.category,
        note: note ?? this.note,
        dueDate: dueDate ?? this.dueDate,
      );

  factory Receivable.fromMap(Map<String, dynamic> map) => Receivable(
        id: map['id'] as int?,
        saleId: map['sale_id'] as int?,
        debtorName: map['debtor_name'] as String,
        debtorPhone: map['debtor_phone'] as String?,
        originalAmount: (map['original_amount'] as num).toDouble(),
        amountPaid: (map['amount_paid'] as num).toDouble(),
        balance: (map['balance'] as num).toDouble(),
        status: map['status'] as String,
        date: DateTime.parse(map['date'] as String),
        category: map['category'] as String? ?? 'sale',
        note: map['note'] as String?,
        dueDate: DateTime.tryParse(map['due_date'] as String? ?? ''),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'sale_id': saleId,
        // Names are kept in capitals.
        'debtor_name': debtorName.toUpperCase(),
        'debtor_phone': debtorPhone,
        'original_amount': originalAmount,
        'amount_paid': amountPaid,
        'balance': balance,
        'status': status,
        'date': date.toIso8601String(),
        'category': category,
        'note': note,
        'due_date': dueDate?.toIso8601String(),
      };
}

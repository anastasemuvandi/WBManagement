import '../constants.dart';
import '../utils/formatters.dart';

class Payable {
  final int? id;
  final String creditorName;
  final String? creditorPhone;
  final String? description;
  // A key of [kPayableReasons].
  final String reason;
  final double originalAmount;
  final double amountPaid;
  final double balance;
  final String status;
  final DateTime dateIncurred;
  // The day it should be paid by, if one was agreed.
  final DateTime? dueDate;

  const Payable({
    this.id,
    required this.creditorName,
    this.creditorPhone,
    this.description,
    this.reason = 'other',
    required this.originalAmount,
    required this.amountPaid,
    required this.balance,
    required this.status,
    required this.dateIncurred,
    this.dueDate,
  });

  String get reasonLabel => kPayableReasons[reason]?.label ?? 'Other';

  bool get isOpen => status == 'open';
  bool get isPartial => status == 'partial';
  bool get isPaid => status == 'paid';

  /// Days until it is due, negative once overdue. Null when it is paid or
  /// has no due date.
  int? get daysLeft => isPaid || dueDate == null ? null : daysUntil(dueDate!);

  bool get isOverdue => (daysLeft ?? 0) < 0;

  double get paymentPercentage =>
      originalAmount > 0 ? (amountPaid / originalAmount * 100) : 0;

  Payable copyWith({
    int? id,
    String? creditorName,
    String? creditorPhone,
    String? description,
    String? reason,
    double? originalAmount,
    double? amountPaid,
    double? balance,
    String? status,
    DateTime? dateIncurred,
    DateTime? dueDate,
  }) =>
      Payable(
        id: id ?? this.id,
        creditorName: creditorName ?? this.creditorName,
        creditorPhone: creditorPhone ?? this.creditorPhone,
        description: description ?? this.description,
        reason: reason ?? this.reason,
        originalAmount: originalAmount ?? this.originalAmount,
        amountPaid: amountPaid ?? this.amountPaid,
        balance: balance ?? this.balance,
        status: status ?? this.status,
        dateIncurred: dateIncurred ?? this.dateIncurred,
        dueDate: dueDate ?? this.dueDate,
      );

  factory Payable.fromMap(Map<String, dynamic> map) => Payable(
        id: map['id'] as int?,
        creditorName: map['creditor_name'] as String,
        creditorPhone: map['creditor_phone'] as String?,
        description: map['description'] as String?,
        reason: map['reason'] as String? ?? 'other',
        originalAmount: (map['original_amount'] as num).toDouble(),
        amountPaid: (map['amount_paid'] as num).toDouble(),
        balance: (map['balance'] as num).toDouble(),
        status: map['status'] as String,
        dateIncurred: DateTime.parse(map['date_incurred'] as String),
        dueDate: DateTime.tryParse(map['due_date'] as String? ?? ''),
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        // Names are kept in capitals.
        'creditor_name': creditorName.toUpperCase(),
        'creditor_phone': creditorPhone,
        'description': description,
        'reason': reason,
        'original_amount': originalAmount,
        'amount_paid': amountPaid,
        'balance': balance,
        'status': status,
        'date_incurred': dateIncurred.toIso8601String(),
        'due_date': dueDate?.toIso8601String(),
      };
}

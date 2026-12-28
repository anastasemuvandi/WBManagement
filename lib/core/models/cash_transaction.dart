import '../constants.dart';

class CashTransaction {
  final int? id;
  final int accountId;
  final DateTime date;
  final String type; // 'deposit', 'withdrawal'
  final double amount;
  final String? note;
  // For a top up or top down made by hand, a key of [kTopUpReasons] or
  // [kTopDownReasons].
  final String? reason;
  // Set when the transaction is a sale's payment, a debt repayment, a
  // restock's payment, money received with a payable or a payable repayment,
  // money given out as a receivable or an expense paid, so deleting the
  // sale, payable or expense can undo it. [assetId] is set on an asset's
  // purchase (a withdrawal) and its sale (a deposit).
  final int? saleId;
  final int? receivablePaymentId;
  final int? stockEntryId;
  final int? payableId;
  final int? payablePaymentId;
  final int? receivableId;
  final int? expenseId;
  final int? assetId;
  // Set on a family expense's payment and on its refunds.
  final int? familyExpenseId;
  // Shared by the withdrawal, the deposit and the fee of a transfer between
  // accounts: the id of its withdrawal.
  final int? transferId;

  const CashTransaction({
    this.id,
    required this.accountId,
    required this.date,
    required this.type,
    required this.amount,
    this.note,
    this.reason,
    this.saleId,
    this.receivablePaymentId,
    this.stockEntryId,
    this.payableId,
    this.payablePaymentId,
    this.receivableId,
    this.expenseId,
    this.assetId,
    this.familyExpenseId,
    this.transferId,
  });

  bool get isDeposit => type == 'deposit';

  String? get reasonLabel => reason == null
      ? null
      : (isDeposit ? kTopUpReasons : kTopDownReasons)[reason] ?? reason;

  CashTransaction copyWith({
    int? id,
    int? accountId,
    DateTime? date,
    String? type,
    double? amount,
    String? note,
    String? reason,
    int? saleId,
    int? receivablePaymentId,
    int? stockEntryId,
    int? payableId,
    int? payablePaymentId,
    int? receivableId,
    int? expenseId,
    int? assetId,
    int? familyExpenseId,
    int? transferId,
  }) =>
      CashTransaction(
        id: id ?? this.id,
        accountId: accountId ?? this.accountId,
        date: date ?? this.date,
        type: type ?? this.type,
        amount: amount ?? this.amount,
        note: note ?? this.note,
        reason: reason ?? this.reason,
        saleId: saleId ?? this.saleId,
        receivablePaymentId: receivablePaymentId ?? this.receivablePaymentId,
        stockEntryId: stockEntryId ?? this.stockEntryId,
        payableId: payableId ?? this.payableId,
        payablePaymentId: payablePaymentId ?? this.payablePaymentId,
        receivableId: receivableId ?? this.receivableId,
        expenseId: expenseId ?? this.expenseId,
        assetId: assetId ?? this.assetId,
        familyExpenseId: familyExpenseId ?? this.familyExpenseId,
        transferId: transferId ?? this.transferId,
      );

  factory CashTransaction.fromMap(Map<String, dynamic> map) => CashTransaction(
        id: map['id'] as int?,
        accountId: map['account_id'] as int,
        date: DateTime.parse(map['date'] as String),
        type: map['type'] as String,
        amount: (map['amount'] as num).toDouble(),
        note: map['note'] as String?,
        reason: map['reason'] as String?,
        saleId: map['sale_id'] as int?,
        receivablePaymentId: map['receivable_payment_id'] as int?,
        stockEntryId: map['stock_entry_id'] as int?,
        payableId: map['payable_id'] as int?,
        payablePaymentId: map['payable_payment_id'] as int?,
        receivableId: map['receivable_id'] as int?,
        expenseId: map['expense_id'] as int?,
        assetId: map['asset_id'] as int?,
        familyExpenseId: map['family_expense_id'] as int?,
        transferId: map['transfer_id'] as int?,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'account_id': accountId,
        'date': date.toIso8601String(),
        'type': type,
        'amount': amount,
        'note': note,
        'reason': reason,
        'sale_id': saleId,
        'receivable_payment_id': receivablePaymentId,
        'stock_entry_id': stockEntryId,
        'payable_id': payableId,
        'payable_payment_id': payablePaymentId,
        'receivable_id': receivableId,
        'expense_id': expenseId,
        'asset_id': assetId,
        'family_expense_id': familyExpenseId,
        'transfer_id': transferId,
      };
}

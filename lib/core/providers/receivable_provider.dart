import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/receivable.dart';
import '../models/receivable_payment.dart';

class ReceivableProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Receivable> _receivables = [];
  bool _loading = false;
  String? _error;

  List<Receivable> get receivables => _receivables;
  bool get loading => _loading;
  String? get error => _error;

  List<Receivable> get openReceivables =>
      _receivables.where((r) => !r.isPaid).toList();

  double get totalOutstanding =>
      openReceivables.fold(0, (sum, r) => sum + r.balance);

  double get totalOriginal =>
      _receivables.fold(0, (sum, r) => sum + r.originalAmount);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _receivables = await _db.getReceivables();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<bool> createManual({
    required String debtorName,
    required double amount,
    required String category,
    required DateTime date,
    String? note,
  }) async {
    final receivable = Receivable(
      debtorName: debtorName,
      originalAmount: amount,
      amountPaid: 0,
      balance: amount,
      status: 'open',
      date: date,
      category: category,
      note: note,
    );
    return addReceivable(receivable);
  }

  Future<bool> addReceivable(Receivable receivable) async {
    try {
      final id = await _db.insertReceivable(receivable);
      _receivables.insert(0, receivable.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> recordPayment({
    required int receivableId,
    required double amount,
    DateTime? date,
  }) async {
    try {
      final idx = _receivables.indexWhere((r) => r.id == receivableId);
      if (idx == -1) return false;

      final current = _receivables[idx];
      final newPaid = current.amountPaid + amount;
      final newBalance = current.originalAmount - newPaid;
      final newStatus = newBalance <= 0
          ? 'paid'
          : newPaid > 0
              ? 'partial'
              : 'open';

      final payment = ReceivablePayment(
        receivableId: receivableId,
        date: date ?? DateTime.now(),
        amount: amount,
      );
      await _db.insertReceivablePayment(payment);

      final updated = current.copyWith(
        amountPaid: newPaid,
        balance: newBalance < 0 ? 0 : newBalance,
        status: newStatus,
      );
      await _db.updateReceivable(updated);
      _receivables[idx] = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<List<ReceivablePayment>> getPayments(int receivableId) async {
    return _db.getReceivablePayments(receivableId);
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/payable.dart';
import '../models/payable_payment.dart';

class PayableProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Payable> _payables = [];
  bool _loading = false;
  String? _error;

  List<Payable> get payables => _payables;
  bool get loading => _loading;
  String? get error => _error;

  List<Payable> get openPayables =>
      _payables.where((p) => !p.isPaid).toList();

  double get totalOutstanding =>
      openPayables.fold(0, (sum, p) => sum + p.balance);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _payables = await _db.getPayables();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<bool> addPayable(Payable payable) async {
    try {
      final id = await _db.insertPayable(payable);
      _payables.insert(0, payable.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updatePayable(Payable payable) async {
    try {
      await _db.updatePayable(payable);
      final idx = _payables.indexWhere((p) => p.id == payable.id);
      if (idx != -1) _payables[idx] = payable;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deletePayable(int id) async {
    try {
      await _db.deletePayable(id);
      _payables.removeWhere((p) => p.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// The cached payable with [id], or null when it is not in memory.
  Payable? payableById(int id) {
    final idx = _payables.indexWhere((p) => p.id == id);
    return idx == -1 ? null : _payables[idx];
  }

  /// Resolves [id] from the cache, falling back to the database when the
  /// payable was created outside this provider or after the cache went stale.
  Future<Payable?> getById(int id) async {
    final cached = payableById(id);
    if (cached != null) return cached;
    try {
      final fromDb = await _db.getPayable(id);
      if (fromDb != null) _cache(fromDb);
      return fromDb;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  void _cache(Payable payable) {
    _payables.add(payable);
    _payables.sort((a, b) => b.dateIncurred.compareTo(a.dateIncurred));
    notifyListeners();
  }

  Future<bool> recordPayment({
    required int payableId,
    required double amount,
    DateTime? date,
  }) async {
    try {
      var idx = _payables.indexWhere((p) => p.id == payableId);
      if (idx == -1) {
        final fromDb = await _db.getPayable(payableId);
        if (fromDb == null) return false;
        _cache(fromDb);
        idx = _payables.indexWhere((p) => p.id == payableId);
      }

      final current = _payables[idx];
      final newPaid = current.amountPaid + amount;
      final newBalance = current.originalAmount - newPaid;
      final newStatus = newBalance <= 0
          ? 'paid'
          : newPaid > 0
              ? 'partial'
              : 'open';

      final payment = PayablePayment(
        payableId: payableId,
        date: date ?? DateTime.now(),
        amount: amount,
      );
      await _db.insertPayablePayment(payment);

      final updated = current.copyWith(
        amountPaid: newPaid,
        balance: newBalance < 0 ? 0 : newBalance,
        status: newStatus,
      );
      await _db.updatePayable(updated);
      _payables[idx] = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<List<PayablePayment>> getPayments(int payableId) async {
    return _db.getPayablePayments(payableId);
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

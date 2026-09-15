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

  /// Open entries that are actually debt owed to the business.
  List<Receivable> get openDebtReceivables =>
      openReceivables.where((r) => !r.isInvestment).toList();

  List<Receivable> get openInvestments =>
      openReceivables.where((r) => r.isInvestment).toList();

  double get totalOutstanding =>
      openDebtReceivables.fold(0, (sum, r) => sum + r.balance);

  double get totalInvestments =>
      openInvestments.fold(0, (sum, r) => sum + r.balance);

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

  /// The cached receivable with [id], or null when it is not in memory.
  Receivable? receivableById(int id) {
    final idx = _receivables.indexWhere((r) => r.id == id);
    return idx == -1 ? null : _receivables[idx];
  }

  /// Resolves [id] from the cache, falling back to the database when the
  /// receivable was created outside this provider (e.g. by a debt sale) or
  /// after the cache went stale.
  Future<Receivable?> getById(int id) async {
    final cached = receivableById(id);
    if (cached != null) return cached;
    try {
      final fromDb = await _db.getReceivable(id);
      if (fromDb != null) _cache(fromDb);
      return fromDb;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  void _cache(Receivable receivable) {
    _receivables.add(receivable);
    _receivables.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
  }

  Future<bool> recordPayment({
    required int receivableId,
    required double amount,
    DateTime? date,
  }) async {
    try {
      var idx = _receivables.indexWhere((r) => r.id == receivableId);
      if (idx == -1) {
        final fromDb = await _db.getReceivable(receivableId);
        if (fromDb == null) return false;
        _cache(fromDb);
        idx = _receivables.indexWhere((r) => r.id == receivableId);
      }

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

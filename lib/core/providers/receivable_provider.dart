import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/receivable.dart';
import '../models/receivable_payment.dart';

class ReceivableProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Receivable> _receivables = [];
  double? _debtLimitPercent;
  bool _loading = false;
  String? _error;

  List<Receivable> get receivables => _receivables;
  bool get loading => _loading;
  String? get error => _error;

  /// The percent of the business value that customers' debts should stay
  /// within, null when none is set.
  double? get debtLimitPercent => _debtLimitPercent;

  /// Sets the limit on debts, or with null removes it.
  Future<bool> setDebtLimit(double? percent) async {
    try {
      await _db.setDebtLimitPercent(percent);
      _debtLimitPercent = percent;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Names already used, to pick from when adding a receivable.
  Future<List<Party>> knownParties() => _db.getKnownParties();

  List<Receivable> get openReceivables =>
      _receivables.where((r) => !r.isPaid).toList();

  /// What customers still owe for sales.
  List<Receivable> get openDebtReceivables =>
      openReceivables.where((r) => r.isDebt).toList();

  /// Money given to suppliers ahead of goods, still to be received.
  List<Receivable> get openSupplierAdvances => openReceivables
      .where((r) => r.category == 'advance_supplier' && r.balance > 0)
      .toList();

  List<Receivable> get openInvestments =>
      openReceivables.where((r) => r.isInvestment).toList();

  double get totalDebts =>
      openDebtReceivables.fold(0, (sum, r) => sum + r.balance);

  /// Advances to suppliers and money lent, still to come back.
  double get totalGiven => openReceivables
      .where((r) => r.isGiven)
      .fold(0, (sum, r) => sum + r.balance);

  double get totalInvestments =>
      openInvestments.fold(0, (sum, r) => sum + r.balance);

  List<Receivable> get openSavings =>
      openReceivables.where((r) => r.isSaving).toList();

  double get totalSavings =>
      openSavings.fold(0, (sum, r) => sum + r.balance);

  double get totalOriginal =>
      _receivables.fold(0, (sum, r) => sum + r.originalAmount);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _debtLimitPercent = await _db.getDebtLimitPercent();
      _receivables = await _db.getReceivables();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  /// Adds a receivable not tied to a sale: an advance to a supplier, money
  /// lent or an investment. The money given out is taken out of the
  /// accounts: [momoAmount] and [bankAmount] by those methods and
  /// [cashAmount] in cash, each from the account in [accountIds], else the
  /// first of its method. All zero touches no account. Fails, saving nothing,
  /// when the parts are more than [amount]. Callers reload the cash account
  /// provider afterwards.
  Future<bool> createManual({
    required String debtorName,
    String? debtorPhone,
    required double amount,
    required String category,
    required DateTime date,
    DateTime? dueDate,
    String? note,
    double cashAmount = 0,
    double momoAmount = 0,
    double bankAmount = 0,
    Map<String, int> accountIds = const {},
  }) async {
    final receivable = Receivable(
      debtorName: debtorName,
      debtorPhone: debtorPhone,
      originalAmount: amount,
      amountPaid: 0,
      balance: amount,
      status: 'open',
      date: date,
      category: category,
      note: note,
      dueDate: dueDate,
    );
    try {
      if (cashAmount < 0 ||
          momoAmount < 0 ||
          bankAmount < 0 ||
          cashAmount + momoAmount + bankAmount > amount + 0.005) {
        throw ArgumentError('Paid out more than the amount');
      }
      final dbRaw = await _db.database;
      final id = await dbRaw.transaction((txn) async {
        final id = await txn.insert('receivables', receivable.toMap());
        for (final (type, part) in [
          ('cash', cashAmount),
          ('momo', momoAmount),
          ('bank', bankAmount),
        ]) {
          if (part <= 0) continue;
          await DatabaseHelper.depositPayment(
            txn,
            type: type,
            accountId: accountIds[type],
            amount: part,
            date: date,
            note: '${receivable.categoryLabel}: $debtorName',
            withdraw: true,
            receivableId: id,
          );
        }
        return id;
      });
      _receivables.insert(0, receivable.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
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

  /// Sets when the receivable is due, or with null that it has no due date.
  Future<bool> setDueDate(int id, DateTime? dueDate) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.update('receivables', {'due_date': dueDate?.toIso8601String()},
          where: 'id = ?', whereArgs: [id]);
      final updated = await _db.getReceivable(id);
      final idx = _receivables.indexWhere((x) => x.id == id);
      if (idx != -1 && updated != null) _receivables[idx] = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Corrects the name of the debtor of [receivable] to [name], wherever it
  /// is written that way. Callers reload the sale and payable providers.
  Future<bool> renameDebtor(Receivable receivable, String name) async {
    try {
      await _db.renameParty(receivable.debtorName, name,
          unnamed: receivable.isUnnamed ? receivable : null);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
    await load();
    return true;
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

  /// Records a repayment of [amount]. With [intoAccounts], of which
  /// [momoAmount] and [bankAmount] came by MoMo and bank and the rest in cash,
  /// each part is deposited into an account of its method — the one in
  /// [accountIds], else the first. Without it, no account is touched.
  /// Fails, saving nothing, when [amount] is more than the balance or the
  /// MoMo and bank parts are more than [amount]. Callers reload the cash
  /// account provider afterwards.
  Future<bool> recordPayment({
    required int receivableId,
    required double amount,
    bool intoAccounts = true,
    double momoAmount = 0,
    double bankAmount = 0,
    Map<String, int> accountIds = const {},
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
      if (!intoAccounts) momoAmount = bankAmount = 0;
      final cashAmount = intoAccounts ? amount - momoAmount - bankAmount : 0.0;
      if (amount <= 0 ||
          amount > current.balance + 0.005 ||
          momoAmount < 0 ||
          bankAmount < 0 ||
          cashAmount < -0.005) {
        throw ArgumentError('Invalid repayment amounts');
      }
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
        cashAmount: cashAmount < 0 ? 0 : cashAmount,
        momoAmount: momoAmount,
        bankAmount: bankAmount,
      );
      final updated = current.copyWith(
        amountPaid: newPaid,
        balance: newBalance < 0 ? 0 : newBalance,
        status: newStatus,
      );

      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        final paymentId =
            await txn.insert('receivable_payments', payment.toMap());
        await txn.update('receivables', updated.toMap(),
            where: 'id = ?', whereArgs: [receivableId]);
        for (final (type, part) in [
          ('cash', payment.cashAmount),
          ('momo', payment.momoAmount),
          ('bank', payment.bankAmount),
        ]) {
          if (part <= 0) continue;
          await DatabaseHelper.depositPayment(
            txn,
            type: type,
            accountId: accountIds[type],
            amount: part,
            date: payment.date,
            note: 'Debt repayment: ${current.debtorName}',
            receivablePaymentId: paymentId,
          );
        }
      });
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

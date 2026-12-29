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

  /// Names already used, to pick from when adding a payable.
  Future<List<Party>> knownParties() => _db.getKnownParties();

  List<Payable> get openPayables =>
      _payables.where((p) => !p.isPaid).toList();

  double get totalOutstanding =>
      openPayables.fold(0, (sum, p) => sum + p.balance);

  /// Everyone owed money before, once however their name was cased (under
  /// its latest spelling), with what is still owed to them, sorted by name.
  List<({String name, double owed})> get creditors {
    final byKey = <String, ({String name, double owed})>{};
    for (final p in _payables) {
      final name = p.creditorName.trim();
      final key = name.toLowerCase();
      final owed = p.isPaid ? 0.0 : p.balance;
      final seen = byKey[key];
      byKey[key] = (name: seen?.name ?? name, owed: (seen?.owed ?? 0) + owed);
    }
    return byKey.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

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

  /// Adds the payable. Money received with it, such as a loan, is deposited
  /// into the accounts: [momoAmount] and [bankAmount] by those methods and
  /// [cashAmount] in cash, each into the account in [accountIds], else the
  /// first of its method. All zero, as for goods bought on credit, touches no
  /// account. Fails, saving nothing, when the parts are more than the amount
  /// owed. Callers reload the cash account provider afterwards.
  Future<bool> addPayable(
    Payable payable, {
    double cashAmount = 0,
    double momoAmount = 0,
    double bankAmount = 0,
    Map<String, int> accountIds = const {},
  }) async {
    try {
      if (cashAmount < 0 ||
          momoAmount < 0 ||
          bankAmount < 0 ||
          cashAmount + momoAmount + bankAmount >
              payable.originalAmount + 0.005) {
        throw ArgumentError('Received more than is owed');
      }
      final dbRaw = await _db.database;
      final id = await dbRaw.transaction((txn) async {
        final id = await txn.insert('payables', payable.toMap());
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
            date: payable.dateIncurred,
            note: '${payable.reasonLabel}: ${payable.creditorName}',
            payableId: id,
          );
        }
        return id;
      });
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

  /// Sets when the payable is due, or with null that it has no due date.
  Future<bool> setDueDate(int id, DateTime? dueDate) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.update('payables', {'due_date': dueDate?.toIso8601String()},
          where: 'id = ?', whereArgs: [id]);
      final updated = await _db.getPayable(id);
      final idx = _payables.indexWhere((x) => x.id == id);
      if (idx != -1 && updated != null) _payables[idx] = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Corrects the name of the creditor of [payable] to [name], wherever it is
  /// written that way. Callers reload the sale and receivable providers.
  Future<bool> renameCreditor(Payable payable, String name) async {
    try {
      await _db.renameParty(payable.creditorName, name);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
    await load();
    return true;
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

  /// Records a repayment of [amount] to the creditor. With [fromAccounts],
  /// it is taken out of the accounts: [momoAmount] and [bankAmount] by those
  /// methods and the rest in cash, each from the account in [accountIds],
  /// else the first of its method. Fails, saving nothing, when [amount] is
  /// more than the balance or MoMo and bank are more than [amount]. Callers
  /// reload the cash account provider afterwards.
  Future<bool> recordPayment({
    required int payableId,
    required double amount,
    bool fromAccounts = false,
    double momoAmount = 0,
    double bankAmount = 0,
    Map<String, int> accountIds = const {},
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
      final cashAmount = fromAccounts ? amount - momoAmount - bankAmount : 0.0;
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

      final payment = PayablePayment(
        payableId: payableId,
        date: date ?? DateTime.now(),
        amount: amount,
        cashAmount: cashAmount < 0 ? 0 : cashAmount,
        momoAmount: fromAccounts ? momoAmount : 0,
        bankAmount: fromAccounts ? bankAmount : 0,
      );
      final updated = current.copyWith(
        amountPaid: newPaid,
        balance: newBalance < 0 ? 0 : newBalance,
        status: newStatus,
      );

      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        final paymentId = await txn.insert('payable_payments', payment.toMap());
        await txn.update('payables', updated.toMap(),
            where: 'id = ?', whereArgs: [payableId]);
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
            note: 'Paid ${current.creditorName}',
            withdraw: true,
            payablePaymentId: paymentId,
          );
        }
      });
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

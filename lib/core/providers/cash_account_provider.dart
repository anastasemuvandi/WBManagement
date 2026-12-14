import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/cash_account.dart';
import '../models/cash_transaction.dart';

class CashAccountProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<CashAccount> _accounts = [];
  bool _loading = false;
  String? _error;

  List<CashAccount> get accounts => _accounts;
  bool get loading => _loading;
  String? get error => _error;

  double get totalBalance =>
      _accounts.fold(0, (sum, a) => sum + a.balance);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _accounts = await _db.getCashAccounts();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<bool> addAccount(CashAccount account) async {
    try {
      final id = await _db.insertCashAccount(account);
      _accounts.add(account.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteAccount(int id) async {
    try {
      await _db.deleteCashAccount(id);
      _accounts.removeWhere((a) => a.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> recordTransaction({
    required int accountId,
    required String type,
    required double amount,
    required DateTime date,
    String? reason,
    String? note,
  }) async {
    try {
      final idx = _accounts.indexWhere((a) => a.id == accountId);
      if (idx == -1) return false;

      final tx = CashTransaction(
        accountId: accountId,
        date: date,
        type: type,
        amount: amount,
        reason: reason,
        note: note,
      );
      final delta = type == 'deposit' ? amount : -amount;
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await txn.insert('cash_transactions', tx.toMap());
        // Refuses a withdrawal larger than the balance.
        await DatabaseHelper.changeBalance(txn, accountId, delta);
      });

      final current = _accounts[idx];
      _accounts[idx] = current.copyWith(balance: current.balance + delta);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteTransaction({
    required int transactionId,
    required int accountId,
    required String type,
    required double amount,
  }) async {
    try {
      // Deleting a deposit takes its money back out, which the balance must
      // still hold.
      final delta = type == 'deposit' ? -amount : amount;
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await txn.delete('cash_transactions',
            where: 'id = ?', whereArgs: [transactionId]);
        await DatabaseHelper.changeBalance(txn, accountId, delta);
      });
      final idx = _accounts.indexWhere((a) => a.id == accountId);
      if (idx != -1) {
        final current = _accounts[idx];
        _accounts[idx] = current.copyWith(balance: current.balance + delta);
      }
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<List<CashTransaction>> getTransactions(int accountId) =>
      _db.getCashTransactions(accountId);

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

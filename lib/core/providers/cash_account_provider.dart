import 'package:flutter/foundation.dart';
import '../constants.dart';
import '../database/database_helper.dart';
import '../models/cash_account.dart';
import '../models/cash_transaction.dart';
import '../models/expense.dart';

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

  /// Moves [amount] from one account to another. A [fee] is taken from the
  /// sending account on top of it and recorded as an expense; callers then
  /// reload the expense provider. Fails, saving nothing, when the sending
  /// account does not hold both.
  Future<bool> transfer({
    required int fromId,
    required int toId,
    required double amount,
    double fee = 0,
    required DateTime date,
    String? note,
  }) async {
    try {
      if (fromId == toId) throw ArgumentError('Choose two different accounts');
      if (amount <= 0 || fee < 0) throw ArgumentError('Invalid amount');
      final from = _accounts.firstWhere((a) => a.id == fromId);
      final to = _accounts.firstWhere((a) => a.id == toId);
      String described(String text) =>
          note == null || note.isEmpty ? text : '$text · $note';

      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        // Checked together, so a refusal names all that is needed.
        await DatabaseHelper.changeBalance(txn, fromId, -(amount + fee));
        await DatabaseHelper.changeBalance(txn, toId, amount);

        final sent = CashTransaction(
          accountId: fromId,
          date: date,
          type: 'withdrawal',
          amount: amount,
          note: described('Transfer to ${to.name}'),
        );
        final id = await txn.insert('cash_transactions', sent.toMap());
        await txn.update('cash_transactions', {'transfer_id': id},
            where: 'id = ?', whereArgs: [id]);
        await txn.insert(
          'cash_transactions',
          CashTransaction(
            accountId: toId,
            date: date,
            type: 'deposit',
            amount: amount,
            note: described('Transfer from ${from.name}'),
            transferId: id,
          ).toMap(),
        );
        if (fee > 0) {
          final expense = Expense(
            date: date,
            category: kTransferFeeCategory,
            type: 'operating',
            amount: fee,
            note: described('${from.name} to ${to.name}'),
            cashAmount: from.type == 'cash' ? fee : 0,
            momoAmount: from.type == 'momo' ? fee : 0,
            bankAmount: from.type == 'bank' ? fee : 0,
          );
          final expenseId = await txn
              .insert('expenses', {...expense.toMap(), 'transfer_id': id});
          await txn.insert(
            'cash_transactions',
            CashTransaction(
              accountId: fromId,
              date: date,
              type: 'withdrawal',
              amount: fee,
              note: 'Fee for transfer to ${to.name}',
              expenseId: expenseId,
              transferId: id,
            ).toMap(),
          );
        }
      });
      _accounts = await _db.getCashAccounts();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Deletes a whole transfer, its fee included, and puts the money back.
  /// Callers then reload the expense provider.
  Future<bool> deleteTransfer(int transferId) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.transaction(
          (txn) => DatabaseHelper.reverseTransfer(txn, transferId));
      _accounts = await _db.getCashAccounts();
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

import 'package:flutter/foundation.dart';
import '../constants.dart';
import '../database/database_helper.dart';
import '../models/cash_account.dart';
import '../models/cash_transaction.dart';
import '../models/expense.dart';

/// What an account's transaction was recorded for.
enum LineSource {
  sale,
  expense,
  asset,
  payable,
  receivable,
  restock,
  familyExpense,
  debtRepayment,
  payableRepayment,
}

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

  /// The record [tx] belongs to, with its id, or null when it was made by
  /// hand or that record no longer exists. Transfers have their own id (see
  /// CashTransaction.transferId).
  Future<(LineSource, int)?> sourceOf(CashTransaction tx) async {
    final dbRaw = await _db.database;
    for (final (source, id, table) in [
      (LineSource.debtRepayment, tx.receivablePaymentId, 'receivable_payments'),
      (LineSource.payableRepayment, tx.payablePaymentId, 'payable_payments'),
      (LineSource.sale, tx.saleId, 'sales'),
      (LineSource.expense, tx.expenseId, 'expenses'),
      (LineSource.asset, tx.assetId, 'assets'),
      (LineSource.payable, tx.payableId, 'payables'),
      (LineSource.receivable, tx.receivableId, 'receivables'),
      (LineSource.restock, tx.stockEntryId, 'stock_entries'),
      (LineSource.familyExpense, tx.familyExpenseId, 'family_expenses'),
    ]) {
      if (id == null) continue;
      final rows = await dbRaw
          .query(table, columns: ['id'], where: 'id = ?', whereArgs: [id]);
      if (rows.isNotEmpty) return (source, id);
    }
    return null;
  }

  /// Deletes a whole repayment, [received] from a debtor or else paid to a
  /// creditor, so the debt is owed again. Callers then reload the receivable
  /// or payable provider.
  Future<bool> deleteRepayment(int paymentId, {required bool received}) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) =>
          DatabaseHelper.reverseRepayment(txn, paymentId, received: received));
      _accounts = await _db.getCashAccounts();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Deletes a transaction made by hand. Refuses one that belongs to another
  /// record (see [sourceOf]), which would then no longer match the accounts.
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
      final rows = await dbRaw.query('cash_transactions',
          where: 'id = ?', whereArgs: [transactionId]);
      final tx = CashTransaction.fromMap(rows.single);
      if (tx.transferId != null || await sourceOf(tx) != null) {
        throw StateError('The transaction belongs to another record');
      }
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

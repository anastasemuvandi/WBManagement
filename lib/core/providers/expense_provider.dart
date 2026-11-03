import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;
import '../database/database_helper.dart';
import '../models/expense.dart';

class ExpenseProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Expense> _expenses = [];
  bool _loading = false;
  String? _error;

  List<Expense> get expenses => _expenses;
  bool get loading => _loading;
  String? get error => _error;

  double get totalAmount =>
      _expenses.fold(0, (sum, e) => sum + e.amount);

  double get operatingTotal => _expenses
      .where((e) => e.type == 'operating')
      .fold(0, (sum, e) => sum + e.amount);

  double get capitalTotal => _expenses
      .where((e) => e.type == 'capital')
      .fold(0, (sum, e) => sum + e.amount);

  Future<void> load({DateTime? from, DateTime? to}) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _expenses = await _db.getExpenses(from: from, to: to);
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  /// Adds the expense and takes its cash, MoMo and bank parts out of those
  /// accounts — the one in [accountIds] for each, else the first of its
  /// method. All zero touches no account. Fails, saving nothing, when the
  /// parts are more than the amount. Callers reload the cash account provider
  /// afterwards.
  Future<bool> addExpense(
    Expense expense, {
    Map<String, int> accountIds = const {},
  }) async {
    try {
      _checkParts(expense);
      final dbRaw = await _db.database;
      final id = await dbRaw.transaction((txn) async {
        final id = await txn.insert('expenses', expense.toMap());
        await _payFromAccounts(txn, expense.copyWith(id: id), accountIds);
        return id;
      });
      _expenses.insert(0, expense.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Updates the expense, replacing what it took out of the accounts with its
  /// new parts.
  Future<bool> updateExpense(
    Expense expense, {
    Map<String, int> accountIds = const {},
  }) async {
    try {
      _checkParts(expense);
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await DatabaseHelper.reverseExpensePayments(txn, expense.id!);
        await txn.update('expenses', expense.toMap(),
            where: 'id = ?', whereArgs: [expense.id]);
        await _payFromAccounts(txn, expense, accountIds);
      });
      final idx = _expenses.indexWhere((e) => e.id == expense.id);
      if (idx != -1) _expenses[idx] = expense;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Deletes the expense and puts what it took out back into its accounts.
  Future<bool> deleteExpense(int id) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await DatabaseHelper.reverseExpensePayments(txn, id);
        await txn.delete('expenses', where: 'id = ?', whereArgs: [id]);
      });
      _expenses.removeWhere((e) => e.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  static void _checkParts(Expense e) {
    if (e.cashAmount < 0 ||
        e.momoAmount < 0 ||
        e.bankAmount < 0 ||
        e.cashAmount + e.momoAmount + e.bankAmount > e.amount + 0.005) {
      throw ArgumentError('Paid more than the expense');
    }
  }

  static Future<void> _payFromAccounts(
      DatabaseExecutor txn, Expense e, Map<String, int> accountIds) async {
    for (final (type, part) in [
      ('cash', e.cashAmount),
      ('momo', e.momoAmount),
      ('bank', e.bankAmount),
    ]) {
      if (part <= 0) continue;
      await DatabaseHelper.depositPayment(
        txn,
        type: type,
        accountId: accountIds[type],
        amount: part,
        date: e.date,
        note: 'Expense: ${e.category}',
        withdraw: true,
        expenseId: e.id,
      );
    }
  }

  List<Expense> getForPeriod(DateTime from, DateTime to) {
    return _expenses.where((e) {
      return !e.date.isBefore(from) && !e.date.isAfter(to);
    }).toList();
  }

  Map<String, double> getTotalsByCategory(DateTime from, DateTime to) {
    final filtered = getForPeriod(from, to);
    final map = <String, double>{};
    for (final e in filtered) {
      map[e.category] = (map[e.category] ?? 0) + e.amount;
    }
    return map;
  }

  Future<List<Map<String, dynamic>>> getCategoryBreakdown(
      DateTime from, DateTime to) async {
    return _db.getExpensesByCategory(from, to);
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

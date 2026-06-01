import 'package:flutter/foundation.dart';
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

  Future<bool> addExpense(Expense expense) async {
    try {
      final id = await _db.insertExpense(expense);
      _expenses.insert(0, expense.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateExpense(Expense expense) async {
    try {
      await _db.updateExpense(expense);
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

  Future<bool> deleteExpense(int id) async {
    try {
      await _db.deleteExpense(id);
      _expenses.removeWhere((e) => e.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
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

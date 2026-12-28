import 'dart:io';

import 'package:flutter/foundation.dart';

import 'family_database.dart';
import 'family_models.dart';

/// The family's expenses. They are paid from the business's accounts, so
/// callers reload the cash account provider after changing one.
class FamilyProvider extends ChangeNotifier {
  final _db = FamilyDatabase();

  List<FamilyExpense> _expenses = [];
  List<FamilyCategory> _categories = [];
  List<Budget> _budgets = [];
  List<Refund> _refunds = [];
  bool _loading = false;
  String? _error;

  List<FamilyExpense> get expenses => _expenses;
  List<FamilyCategory> get categories => _categories;
  List<Budget> get budgets => _budgets;
  List<Refund> get refunds => _refunds;
  bool get loading => _loading;
  String? get error => _error;

  // ── Init ─────────────────────────────────────────────────────────────────────

  Future<void> loadAll() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _expenses = await _db.getExpenses();
      _categories = await _db.getCategories();
      _refunds = await _db.getRefunds();
      _budgets = await _db.getBudgets();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  // Newest first, as the database gives them, wherever a date falls.
  void _sortExpenses() => _expenses.sort((a, b) => b.date.compareTo(a.date));

  // ── Expenses ──────────────────────────────────────────────────────────────────

  /// Saves the expense, new or changed, and takes its payments out of their
  /// accounts. Fails, saving nothing, when one does not hold enough or they
  /// do not add up to the amount.
  Future<bool> saveExpense(FamilyExpense expense) => _try(() async {
        final id = await _db.saveExpense(expense);
        _expenses = [
          expense.copyWith(id: id),
          ..._expenses.where((e) => e.id != id),
        ];
        _sortExpenses();
      });

  /// Deletes the expense and puts what it cost back into the
  /// accounts.
  Future<bool> deleteExpense(int id) => _try(() async {
        await _db.deleteExpense(id);
        _expenses.removeWhere((e) => e.id == id);
        _refunds.removeWhere((r) => r.expenseId == id);
      });

  /// Runs [change]; when it fails, keeps why in [error] and returns false.
  Future<bool> _try(Future<void> Function() change) async {
    var ok = true;
    _error = null;
    try {
      await change();
    } catch (e) {
      _error = e.toString();
      ok = false;
    }
    notifyListeners();
    return ok;
  }

  // ── Refunds ───────────────────────────────────────────────────────────────────

  /// Records money returned on an expense, into the refund's account.
  Future<bool> addRefund(Refund refund) => _try(() async {
        final id = await _db.insertRefund(refund);
        _refunds = [refund.copyWith(id: id), ..._refunds]
          ..sort((a, b) => b.date.compareTo(a.date));
      });

  /// Removes the refund, taking it back out of the account. Fails when the
  /// account no longer holds it.
  Future<bool> deleteRefund(Refund refund) => _try(() async {
        await _db.deleteRefund(refund);
        _refunds.removeWhere((r) => r.id == refund.id);
      });

  List<Refund> refundsFor(int expenseId) =>
      _refunds.where((r) => r.expenseId == expenseId).toList();

  double refundedFor(int? expenseId) => expenseId == null
      ? 0
      : _refunds
          .where((r) => r.expenseId == expenseId)
          .fold(0.0, (s, r) => s + r.amount);

  /// What the expense actually cost after refunds.
  double netAmount(FamilyExpense e) => e.amount - refundedFor(e.id);

  // ── Categories ────────────────────────────────────────────────────────────────

  /// Adds a category, unless there is one by that name. Returns whether it
  /// was added.
  Future<bool> addCategory(String name) async {
    if (_categories.any((c) => c.name.toLowerCase() == name.toLowerCase())) {
      return false;
    }
    final cat = FamilyCategory(name: name, isCustom: true);
    final id = await _db.insertCategory(cat);
    _categories.add(cat.copyWith(id: id));
    notifyListeners();
    return true;
  }

  /// Deletes the category, unless expenses or budgets use it: they would be
  /// left without one. Returns whether it was deleted.
  Future<bool> deleteCategory(int id) async {
    if (_expenses.any((e) => e.categoryId == id) ||
        _budgets.any((b) => b.categoryId == id)) {
      return false;
    }
    await _db.deleteCategory(id);
    _categories.removeWhere((c) => c.id == id);
    notifyListeners();
    return true;
  }

  FamilyCategory? categoryById(int id) {
    try {
      return _categories.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  // ── Budgets ───────────────────────────────────────────────────────────────────

  Future<void> upsertBudget(Budget budget) async {
    if (budget.id != null) {
      await _db.updateBudget(budget);
      final i = _budgets.indexWhere((b) => b.id == budget.id);
      if (i != -1) _budgets[i] = budget;
    } else {
      final id = await _db.insertBudget(budget);
      _budgets.add(budget.copyWith(id: id));
    }
    notifyListeners();
  }

  Future<void> deleteBudget(int id) async {
    await _db.deleteBudget(id);
    _budgets.removeWhere((b) => b.id == id);
    notifyListeners();
  }

  Budget? overallBudget(String month) {
    try {
      return _budgets
          .firstWhere((b) => b.month == month && b.categoryId == null);
    } catch (_) {
      return null;
    }
  }

  Budget? categoryBudget(String month, int categoryId) {
    try {
      return _budgets
          .firstWhere((b) => b.month == month && b.categoryId == categoryId);
    } catch (_) {
      return null;
    }
  }

  // ── Analytics ─────────────────────────────────────────────────────────────────

  List<FamilyExpense> expensesInRange(DateTime from, DateTime to) {
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day, 23, 59, 59);
    return _expenses
        .where((e) => !e.date.isBefore(start) && !e.date.isAfter(end))
        .toList();
  }

  double totalFor(List<FamilyExpense> list) =>
      list.fold(0.0, (s, e) => s + netAmount(e));

  Map<int, double> categoryTotals(List<FamilyExpense> list) {
    final m = <int, double>{};
    for (final e in list) {
      m[e.categoryId] = (m[e.categoryId] ?? 0) + netAmount(e);
    }
    return m;
  }

  Map<int, int> categoryFrequencies(List<FamilyExpense> list) {
    final m = <int, int>{};
    for (final e in list) {
      m[e.categoryId] = (m[e.categoryId] ?? 0) + 1;
    }
    return m;
  }

  Future<File> exportCsv() => _db.exportToCsv();
}

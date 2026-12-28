import 'dart:io';

import 'package:csv/csv.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../models/cash_account.dart';
import '../models/cash_transaction.dart';
import 'family_models.dart';

/// Reads and writes the family's expenses, keeping the accounts they are
/// paid from in step.
class FamilyDatabase {
  Future<Database> get _database => DatabaseHelper().database;

  // ── Expenses ──────────────────────────────────────────────────────────────

  Future<List<FamilyExpense>> getExpenses() async {
    final db = await _database;
    final payments = <int, Map<int, double>>{};
    for (final r in await db.query('family_expense_payments')) {
      (payments[r['expense_id'] as int] ??= {})[r['account_id'] as int] =
          (r['amount'] as num).toDouble();
    }
    final rows = await db.query('family_expenses', orderBy: 'date DESC');
    return [
      for (final r in rows)
        FamilyExpense.fromMap(r, payments: payments[r['id']] ?? const {}),
    ];
  }

  /// Saves the expense, new or changed, and takes its payments out of their
  /// accounts. Returns its id. Fails when they do not add up to its amount.
  Future<int> saveExpense(FamilyExpense e) => _moveMoney((txn) async {
        final paid = e.payments.values.fold(0.0, (sum, v) => sum + v);
        if (e.payments.values.any((v) => v <= 0) ||
            (paid - e.amount).abs() > 0.005) {
          throw ArgumentError('Payments do not add up to the amount');
        }
        final int id;
        if (e.id == null) {
          id = await txn.insert('family_expenses', e.toMap());
        } else {
          id = e.id!;
          await txn.update('family_expenses', e.toMap(),
              where: 'id = ?', whereArgs: [id]);
          await txn.delete('family_expense_payments',
              where: 'expense_id = ?', whereArgs: [id]);
        }
        for (final MapEntry(:key, :value) in e.payments.entries) {
          await txn.insert('family_expense_payments',
              {'expense_id': id, 'account_id': key, 'amount': value});
        }
        await _settle(txn, id);
        return id;
      });

  /// Deletes the expense and its refunds, and puts what it cost back into
  /// the accounts.
  Future<void> deleteExpense(int id) => _moveMoney((txn) async {
        await _undo(txn, id);
        await txn
            .delete('family_refunds', where: 'expense_id = ?', whereArgs: [id]);
        await txn.delete('family_expense_payments',
            where: 'expense_id = ?', whereArgs: [id]);
        await txn.delete('family_expenses', where: 'id = ?', whereArgs: [id]);
      });

  // ── Refunds ───────────────────────────────────────────────────────────────

  Future<List<Refund>> getRefunds() async {
    final db = await _database;
    final rows = await db.query('family_refunds', orderBy: 'date DESC');
    return rows.map(Refund.fromMap).toList();
  }

  /// Records the refund and puts it into its account.
  Future<int> insertRefund(Refund r) => _moveMoney((txn) async {
        final id = await txn.insert('family_refunds', r.toMap());
        await _settle(txn, r.expenseId);
        return id;
      });

  Future<void> deleteRefund(Refund r) => _moveMoney((txn) async {
        await txn.delete('family_refunds', where: 'id = ?', whereArgs: [r.id]);
        await _settle(txn, r.expenseId);
      });

  // ── Accounts ──────────────────────────────────────────────────────────────

  /// Runs [body] as one transaction. Fails, changing nothing, when it leaves
  /// an account below zero that it took money out of. Only the end result
  /// counts, as a payment may be undone and made again on the way.
  Future<T> _moveMoney<T>(Future<T> Function(Transaction txn) body) async {
    final db = await _database;
    return db.transaction((txn) async {
      Future<List<CashAccount>> accounts() async =>
          (await txn.query('cash_accounts')).map(CashAccount.fromMap).toList();
      final before = {for (final a in await accounts()) a.id: a};
      final result = await body(txn);
      for (final a in await accounts()) {
        final was = before[a.id]!;
        if (a.balance < -0.005 && a.balance < was.balance - 0.005) {
          throw InsufficientFundsException(
              was.name, was.balance, was.balance - a.balance);
        }
      }
      return result;
    });
  }

  /// Makes the account transactions of expense [id] match what is saved of
  /// it: a withdrawal for each payment and a deposit for each refund.
  Future<void> _settle(Transaction txn, int id) async {
    await _undo(txn, id);
    final rows = await txn.rawQuery('''
      SELECT e.*, c.name AS category FROM family_expenses e
      LEFT JOIN family_categories c ON c.id = e.category_id
      WHERE e.id = ?
    ''', [id]);
    final expense = FamilyExpense.fromMap(rows.single);

    Future<void> record(int accountId,
        {required bool deposit,
        required double amount,
        required DateTime date,
        required String what,
        String? note}) async {
      await txn.insert(
        'cash_transactions',
        CashTransaction(
          accountId: accountId,
          date: date,
          type: deposit ? 'deposit' : 'withdrawal',
          amount: amount,
          note: [
            '$what: ${rows.single['category'] ?? 'Other'}',
            if (note != null) note,
          ].join(' · '),
          familyExpenseId: id,
        ).toMap(),
      );
      await DatabaseHelper.changeBalance(
          txn, accountId, deposit ? amount : -amount,
          checkFunds: false);
    }

    for (final p in await txn.query('family_expense_payments',
        where: 'expense_id = ?', whereArgs: [id])) {
      await record(p['account_id'] as int,
          deposit: false,
          amount: (p['amount'] as num).toDouble(),
          date: expense.date,
          what: 'Family',
          note: expense.note);
    }
    final refunds = await txn
        .query('family_refunds', where: 'expense_id = ?', whereArgs: [id]);
    for (final r in refunds.map(Refund.fromMap)) {
      if (r.accountId == null) continue;
      await record(r.accountId!,
          deposit: true,
          amount: r.amount,
          date: r.date,
          what: 'Family refund',
          note: r.note);
    }
  }

  Future<void> _undo(Transaction txn, int id) async {
    final rows = await txn.query('cash_transactions',
        where: 'family_expense_id = ?', whereArgs: [id]);
    for (final tx in rows.map(CashTransaction.fromMap)) {
      await DatabaseHelper.changeBalance(
          txn, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount,
          checkFunds: false);
    }
    await txn.delete('cash_transactions',
        where: 'family_expense_id = ?', whereArgs: [id]);
  }

  // ── Categories ────────────────────────────────────────────────────────────

  Future<List<FamilyCategory>> getCategories() async {
    final db = await _database;
    final rows = await db.query('family_categories',
        orderBy: 'is_custom ASC, sort_order ASC, name ASC');
    return rows.map(FamilyCategory.fromMap).toList();
  }

  Future<int> insertCategory(FamilyCategory c) async {
    final db = await _database;
    return db.insert('family_categories', c.toMap());
  }

  Future<void> deleteCategory(int id) async {
    final db = await _database;
    await db.delete('family_categories', where: 'id = ?', whereArgs: [id]);
  }

  // ── Budgets ───────────────────────────────────────────────────────────────

  Future<List<Budget>> getBudgets() async {
    final db = await _database;
    final rows = await db.query('family_budgets');
    return rows.map(Budget.fromMap).toList();
  }

  Future<int> insertBudget(Budget b) async {
    final db = await _database;
    return db.insert('family_budgets', b.toMap());
  }

  Future<void> updateBudget(Budget b) async {
    final db = await _database;
    await db.update('family_budgets', b.toMap(),
        where: 'id = ?', whereArgs: [b.id]);
  }

  Future<void> deleteBudget(int id) async {
    final db = await _database;
    await db.delete('family_budgets', where: 'id = ?', whereArgs: [id]);
  }

  // ── Export ────────────────────────────────────────────────────────────────

  /// Writes the expenses to a CSV file in a temporary folder.
  Future<File> exportToCsv() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT e.id, e.amount, e.date, e.note, c.name AS category,
             (SELECT GROUP_CONCAT(a.name || ' ' || CAST(p.amount AS INTEGER),
                                  ' + ')
              FROM family_expense_payments p
              JOIN cash_accounts a ON a.id = p.account_id
              WHERE p.expense_id = e.id) AS account,
             COALESCE((SELECT SUM(r.amount) FROM family_refunds r
                       WHERE r.expense_id = e.id), 0) AS refunded
      FROM family_expenses e
      LEFT JOIN family_categories c ON c.id = e.category_id
      ORDER BY e.date DESC
    ''');
    final date = DateFormat('yyyy-MM-dd HH:mm');
    final csv = const ListToCsvConverter().convert([
      [
        'ID',
        'Date',
        'Category',
        'Paid from',
        'Amount',
        'Refunded',
        'Net',
        'Note'
      ],
      for (final r in rows)
        [
          r['id'],
          date.format(DateTime.parse(r['date'] as String)),
          r['category'] ?? '',
          r['account'] ?? '',
          r['amount'],
          r['refunded'],
          (r['amount'] as num) - (r['refunded'] as num),
          r['note'] ?? '',
        ],
    ]);
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'family_expenses.csv'));
    return file.writeAsString(csv);
  }
}

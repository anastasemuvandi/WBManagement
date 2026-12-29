import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../constants.dart';
import '../utils/formatters.dart';
import '../models/product.dart';
import '../models/product_profit.dart';
import '../models/sale.dart';
import '../models/sale_item.dart';
import '../models/stock_adjustment.dart';
import '../models/stock_entry.dart';
import '../models/stock_batch.dart';
import '../models/expense.dart';
import '../models/receivable.dart';
import '../models/receivable_payment.dart';
import '../models/payable.dart';
import '../models/payable_payment.dart';
import '../models/asset.dart';
import '../models/business_standing.dart';
import '../models/business_year.dart';
import '../models/reserve_ledger.dart';
import '../models/target_change.dart';
import '../models/year_closing.dart';
import '../models/cash_account.dart';
import '../models/cash_transaction.dart';
import '../models/customer.dart';

/// Thrown when taking money out of an account would leave it below zero.
class InsufficientFundsException implements Exception {
  static const prefix = 'Not enough money in';

  final String accountName;
  final double balance;
  final double needed;

  const InsufficientFundsException(this.accountName, this.balance, this.needed);

  String get message => '$prefix $accountName: it holds '
      '${formatCurrency(balance)}, ${formatCurrency(needed)} is needed.';

  @override
  String toString() => message;
}

/// Thrown when a restock cannot be undone, with the reason for the user.
class RestockUndoException implements Exception {
  final String message;

  const RestockUndoException(this.message);

  @override
  String toString() => message;
}

/// What to tell the user about a provider's last [error]: the reason when an
/// account did not hold enough, else [fallback].
String failureText(String? error, String fallback) =>
    error != null && error.startsWith(InsufficientFundsException.prefix)
        ? error
        : fallback;

/// Someone the business has dealt with, as picked when naming a debtor.
typedef Party = ({String name, String? phone});

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  static Database? _database;

  factory DatabaseHelper() => _instance;
  DatabaseHelper._internal();

  // Set while the database file itself is being copied or replaced.
  static Future<void>? _fileWork;

  Future<Database> get database async {
    while (_fileWork != null) {
      await _fileWork;
    }
    _database ??= await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, kDbName);
    return openDatabase(
      path,
      version: kDbVersion,
      onCreate: _createTables,
      onUpgrade: _onUpgrade,
    );
  }

  /// Closes the database and runs [work] on its file, which is then complete
  /// and still. Whatever asks for the database meanwhile waits, and opens it
  /// again afterwards.
  Future<T> withClosedFile<T>(Future<T> Function(String path) work) async {
    while (_fileWork != null) {
      await _fileWork;
    }
    final done = Completer<void>();
    // Set before anything is awaited, so nobody gets the database from here on.
    _fileWork = done.future;
    try {
      final db = _database ??= await _initDatabase();
      final path = db.path;
      // Whoever got it just before starts and finishes with it first.
      await Future<void>.delayed(Duration.zero);
      await db.transaction((_) async {});
      await close();
      return await work(path);
    } finally {
      _fileWork = null;
      done.complete();
    }
  }

  /// Brings the database file at [path], not the app's own, up to this
  /// version.
  Future<void> upgradeFile(String path) async {
    final db = await openDatabase(path,
        version: kDbVersion, onUpgrade: _onUpgrade, singleInstance: false);
    await db.close();
  }

  Future<void> _createTables(Database db, int version) async {
    await db.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT,
        default_purchase_price REAL NOT NULL DEFAULT 0,
        default_selling_price REAL NOT NULL DEFAULT 0,
        quantity_in_pieces INTEGER NOT NULL DEFAULT 0,
        low_stock_threshold INTEGER NOT NULL DEFAULT 10,
        status TEXT NOT NULL DEFAULT 'active',
        variant_of INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE sales (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        customer_id INTEGER,
        customer_name TEXT,
        customer_phone TEXT,
        payment_type TEXT NOT NULL DEFAULT 'cash',
        total_amount REAL NOT NULL DEFAULT 0,
        debt_amount REAL NOT NULL DEFAULT 0,
        cash_amount REAL NOT NULL DEFAULT 0,
        momo_amount REAL NOT NULL DEFAULT 0,
        bank_amount REAL NOT NULL DEFAULT 0,
        notes TEXT
      )
    ''');

    await _createCustomersTable(db);

    await db.execute('''
      CREATE TABLE sale_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL DEFAULT '',
        quantity INTEGER NOT NULL,
        unit_price REAL NOT NULL,
        line_total REAL NOT NULL,
        batch_id INTEGER,
        unit_cost REAL,
        FOREIGN KEY (sale_id) REFERENCES sales(id),
        FOREIGN KEY (product_id) REFERENCES products(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE stock_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL DEFAULT '',
        date TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        purchase_price REAL NOT NULL,
        total_cost REAL NOT NULL,
        batch_id INTEGER,
        selling_price REAL,
        advance_receivable_id INTEGER,
        advance_amount REAL NOT NULL DEFAULT 0,
        cash_amount REAL NOT NULL DEFAULT 0,
        momo_amount REAL NOT NULL DEFAULT 0,
        bank_amount REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (product_id) REFERENCES products(id)
      )
    ''');

    await _createStockBatchesTable(db);
    await _createStockAdjustmentsTable(db);

    await db.execute('''
      CREATE TABLE expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        category TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'operating',
        amount REAL NOT NULL,
        note TEXT,
        cash_amount REAL NOT NULL DEFAULT 0,
        momo_amount REAL NOT NULL DEFAULT 0,
        bank_amount REAL NOT NULL DEFAULT 0,
        transfer_id INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE receivables (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER,
        debtor_name TEXT NOT NULL,
        debtor_phone TEXT,
        original_amount REAL NOT NULL,
        amount_paid REAL NOT NULL DEFAULT 0,
        balance REAL NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        date TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'sale',
        note TEXT,
        due_date TEXT,
        FOREIGN KEY (sale_id) REFERENCES sales(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE receivable_payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        receivable_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        amount REAL NOT NULL,
        cash_amount REAL NOT NULL DEFAULT 0,
        momo_amount REAL NOT NULL DEFAULT 0,
        bank_amount REAL NOT NULL DEFAULT 0,
        stock_entry_id INTEGER,
        FOREIGN KEY (receivable_id) REFERENCES receivables(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE payables (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        creditor_name TEXT NOT NULL,
        creditor_phone TEXT,
        description TEXT,
        reason TEXT NOT NULL DEFAULT 'other',
        original_amount REAL NOT NULL,
        amount_paid REAL NOT NULL DEFAULT 0,
        balance REAL NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        date_incurred TEXT NOT NULL,
        due_date TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE payable_payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payable_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        amount REAL NOT NULL,
        cash_amount REAL NOT NULL DEFAULT 0,
        momo_amount REAL NOT NULL DEFAULT 0,
        bank_amount REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (payable_id) REFERENCES payables(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE assets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        purchase_date TEXT NOT NULL,
        purchase_cost REAL NOT NULL,
        current_value REAL NOT NULL,
        depreciation_rate REAL,
        status TEXT NOT NULL DEFAULT 'active',
        note TEXT,
        cash_amount REAL NOT NULL DEFAULT 0,
        momo_amount REAL NOT NULL DEFAULT 0,
        bank_amount REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE cash_accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'cash',
        description TEXT,
        balance REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE cash_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        type TEXT NOT NULL,
        amount REAL NOT NULL,
        note TEXT,
        reason TEXT,
        sale_id INTEGER,
        receivable_payment_id INTEGER,
        stock_entry_id INTEGER,
        payable_id INTEGER,
        payable_payment_id INTEGER,
        receivable_id INTEGER,
        expense_id INTEGER,
        asset_id INTEGER,
        family_expense_id INTEGER,
        transfer_id INTEGER,
        FOREIGN KEY (account_id) REFERENCES cash_accounts(id)
      )
    ''');

    await _createFamilyTables(db);
    await _createBusinessYearsTable(db);
    await _createYearClosingsTable(db);
    await _createTargetChangesTable(db);
    await _createSettingsTable(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        ALTER TABLE receivables ADD COLUMN category TEXT NOT NULL DEFAULT 'sale'
      ''');
      await db.execute('''
        ALTER TABLE receivables ADD COLUMN note TEXT
      ''');
      await db.execute('''
        CREATE TABLE cash_accounts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          type TEXT NOT NULL DEFAULT 'cash',
          description TEXT,
          balance REAL NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE cash_transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          account_id INTEGER NOT NULL,
          date TEXT NOT NULL,
          type TEXT NOT NULL,
          amount REAL NOT NULL,
          note TEXT,
          FOREIGN KEY (account_id) REFERENCES cash_accounts(id)
        )
      ''');
    }
    if (oldVersion < 3) {
      await _createStockBatchesTable(db);
      // Existing stock has a single known cost, the product's default
      // purchase price, so it becomes each product's first batch.
      await db.rawInsert('''
        INSERT INTO stock_batches
          (product_id, purchase_price, selling_price, quantity, created_at)
        SELECT id, default_purchase_price, default_selling_price,
               quantity_in_pieces, ?
        FROM products
        WHERE quantity_in_pieces > 0
      ''', [DateTime.now().toIso8601String()]);

      await db.execute('ALTER TABLE sale_items ADD COLUMN batch_id INTEGER');
      await db.execute('ALTER TABLE sale_items ADD COLUMN unit_cost REAL');
      // Freeze the cost of past sales at today's default price, which is what
      // reports were already charging them, so later price changes leave
      // their COGS alone.
      await db.execute('''
        UPDATE sale_items SET unit_cost = (
          SELECT default_purchase_price FROM products
          WHERE products.id = sale_items.product_id
        )
      ''');

      await db.execute(
          'ALTER TABLE stock_entries ADD COLUMN batch_id INTEGER');
      await db.execute(
          'ALTER TABLE stock_entries ADD COLUMN selling_price REAL');
    }
    if (oldVersion < 4) {
      await _createCustomersTable(db);
      for (final column in [
        'customer_id INTEGER',
        'customer_phone TEXT',
        'debt_amount REAL NOT NULL DEFAULT 0',
        'cash_amount REAL NOT NULL DEFAULT 0',
        'momo_amount REAL NOT NULL DEFAULT 0',
        'bank_amount REAL NOT NULL DEFAULT 0',
      ]) {
        await db.execute('ALTER TABLE sales ADD COLUMN $column');
      }
      // Until now a sale was either fully owed or fully paid in cash.
      await db.execute('''
        UPDATE sales SET
          debt_amount = CASE WHEN payment_type = 'debt' THEN total_amount ELSE 0 END,
          cash_amount = CASE WHEN payment_type = 'debt' THEN 0 ELSE total_amount END
      ''');
      // Past customers become pickable, one per name however it was cased.
      await db.rawInsert('''
        INSERT INTO customers (name, created_at)
        SELECT MIN(TRIM(customer_name)), ?
        FROM sales
        WHERE TRIM(COALESCE(customer_name, '')) != ''
        GROUP BY LOWER(TRIM(customer_name))
      ''', [DateTime.now().toIso8601String()]);
      await db.execute('''
        UPDATE sales SET customer_id = (
          SELECT id FROM customers
          WHERE LOWER(customers.name) = LOWER(TRIM(sales.customer_name))
        )
      ''');
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN sale_id INTEGER');
    }
    if (oldVersion < 5) {
      // Earlier repayments never reached an account, so their method stays
      // unknown (all zero).
      for (final column in ['cash_amount', 'momo_amount', 'bank_amount']) {
        await db.execute('ALTER TABLE receivable_payments '
            'ADD COLUMN $column REAL NOT NULL DEFAULT 0');
      }
      await db.execute('ALTER TABLE cash_transactions '
          'ADD COLUMN receivable_payment_id INTEGER');
    }
    if (oldVersion < 6) {
      // Earlier restocks never touched an account or advance, so how they
      // were paid stays unknown (all zero).
      for (final column in [
        'advance_receivable_id INTEGER',
        'advance_amount REAL NOT NULL DEFAULT 0',
        'cash_amount REAL NOT NULL DEFAULT 0',
        'momo_amount REAL NOT NULL DEFAULT 0',
        'bank_amount REAL NOT NULL DEFAULT 0',
      ]) {
        await db.execute('ALTER TABLE stock_entries ADD COLUMN $column');
      }
      await db.execute(
          'ALTER TABLE receivable_payments ADD COLUMN stock_entry_id INTEGER');
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN stock_entry_id INTEGER');
    }
    if (oldVersion < 7) {
      // Why earlier payables were owed was never asked.
      await db.execute("ALTER TABLE payables "
          "ADD COLUMN reason TEXT NOT NULL DEFAULT 'other'");
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN payable_id INTEGER');
    }
    if (oldVersion < 8) {
      // Earlier payable repayments never left an account.
      for (final column in ['cash_amount', 'momo_amount', 'bank_amount']) {
        await db.execute('ALTER TABLE payable_payments '
            'ADD COLUMN $column REAL NOT NULL DEFAULT 0');
      }
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN payable_payment_id INTEGER');
    }
    if (oldVersion < 9) {
      await db.execute('ALTER TABLE cash_transactions ADD COLUMN reason TEXT');
    }
    if (oldVersion < 10) {
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN receivable_id INTEGER');
    }
    if (oldVersion < 11) {
      // Earlier expenses never left an account.
      for (final column in ['cash_amount', 'momo_amount', 'bank_amount']) {
        await db.execute('ALTER TABLE expenses '
            'ADD COLUMN $column REAL NOT NULL DEFAULT 0');
      }
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN expense_id INTEGER');
    }
    if (oldVersion < 12) {
      await db.execute('ALTER TABLE products ADD COLUMN variant_of INTEGER');
    }
    if (oldVersion < 13) {
      // Assets registered before this were never paid from an account.
      for (final column in ['cash_amount', 'momo_amount', 'bank_amount']) {
        await db.execute('ALTER TABLE assets '
            'ADD COLUMN $column REAL NOT NULL DEFAULT 0');
      }
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN asset_id INTEGER');
    }
    if (oldVersion < 14) {
      await db.execute('ALTER TABLE receivables ADD COLUMN debtor_phone TEXT');
      // Debts from sales take the phone the sale was recorded with.
      await db.execute('''
        UPDATE receivables SET debtor_phone = (
          SELECT NULLIF(TRIM(customer_phone), '') FROM sales
          WHERE sales.id = receivables.sale_id
        )
        WHERE sale_id IS NOT NULL
      ''');
    }
    if (oldVersion < 15) {
      await db.execute('ALTER TABLE payables ADD COLUMN creditor_phone TEXT');
    }
    if (oldVersion < 16) {
      await _createStockAdjustmentsTable(db);
    }
    if (oldVersion < 17) {
      // Names are kept in capitals; those saved before are capitalized.
      for (final (table, column) in [
        ('products', 'name'),
        ('sales', 'customer_name'),
        ('sale_items', 'product_name'),
        ('stock_entries', 'product_name'),
        ('stock_adjustments', 'product_name'),
        ('customers', 'name'),
        ('receivables', 'debtor_name'),
        ('payables', 'creditor_name'),
        ('assets', 'name'),
      ]) {
        // Skip a column the table lacks rather than fail to open.
        final columns = await db.rawQuery('PRAGMA table_info($table)');
        if (!columns.any((c) => c['name'] == column)) continue;
        await db.execute('UPDATE $table SET $column = UPPER($column) '
            'WHERE $column IS NOT NULL');
      }
    }
    if (oldVersion < 18) {
      await _createFamilyTables(db);
      await db.execute(
          'ALTER TABLE cash_transactions ADD COLUMN family_expense_id INTEGER');
    }
    if (oldVersion == 18) {
      // Version 18 had one account pay the whole of a family expense and
      // take its refunds. Its column stays behind, unused, as older SQLite
      // cannot drop one.
      await _createFamilyPaymentsTable(db);
      await db.execute('''
        INSERT INTO family_expense_payments (expense_id, account_id, amount)
        SELECT id, account_id, amount FROM family_expenses
        WHERE account_id IS NOT NULL
      ''');
      await db
          .execute('ALTER TABLE family_refunds ADD COLUMN account_id INTEGER');
      await db.execute('''
        UPDATE family_refunds SET account_id = (
          SELECT account_id FROM family_expenses
          WHERE family_expenses.id = family_refunds.expense_id
        )
      ''');
    }
    if (oldVersion < 20) {
      for (final table in ['cash_transactions', 'expenses']) {
        await db.execute('ALTER TABLE $table ADD COLUMN transfer_id INTEGER');
      }
    }
    if (oldVersion < 21) {
      for (final table in ['receivables', 'payables']) {
        await db.execute('ALTER TABLE $table ADD COLUMN due_date TEXT');
      }
    }
    if (oldVersion < 22) await _createBusinessYearsTable(db);
    if (oldVersion < 23) await _createYearClosingsTable(db);
    if (oldVersion < 24) await _createTargetChangesTable(db);
    if (oldVersion < 25) await _createSettingsTable(db);
  }

  /// Choices kept with the records, so that backups hold them too.
  Future<void> _createSettingsTable(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');

  /// The targets set for each business year.
  Future<void> _createBusinessYearsTable(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS business_years (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          start_date TEXT NOT NULL UNIQUE,
          business_value REAL NOT NULL,
          school_percent REAL NOT NULL,
          saving_percent REAL NOT NULL,
          set_at TEXT NOT NULL
        )
      ''');

  /// The business years closed, with their figures at that moment.
  Future<void> _createYearClosingsTable(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS year_closings (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          year_id INTEGER NOT NULL UNIQUE,
          closed_at TEXT NOT NULL,
          school_kept REAL NOT NULL,
          value_at_end REAL NOT NULL,
          profit REAL NOT NULL,
          to_school REAL NOT NULL,
          to_saving REAL NOT NULL,
          school_fees REAL NOT NULL,
          saving_placed REAL NOT NULL,
          family REAL NOT NULL,
          school_left REAL NOT NULL,
          saving_left REAL NOT NULL,
          reserve_left REAL NOT NULL,
          FOREIGN KEY (year_id) REFERENCES business_years(id)
        )
      ''');

  /// Changes to the targets of a year already started, and why.
  Future<void> _createTargetChangesTable(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS target_changes (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          year_id INTEGER NOT NULL,
          changed_at TEXT NOT NULL,
          reason TEXT NOT NULL,
          old_start TEXT NOT NULL,
          old_value REAL NOT NULL,
          old_school REAL NOT NULL,
          old_saving REAL NOT NULL,
          new_start TEXT NOT NULL,
          new_value REAL NOT NULL,
          new_school REAL NOT NULL,
          new_saving REAL NOT NULL,
          FOREIGN KEY (year_id) REFERENCES business_years(id)
        )
      ''');

  /// How much of a family expense each account paid.
  Future<void> _createFamilyPaymentsTable(Database db) => db.execute('''
        CREATE TABLE family_expense_payments (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          expense_id INTEGER NOT NULL,
          account_id INTEGER NOT NULL,
          amount REAL NOT NULL,
          FOREIGN KEY (expense_id) REFERENCES family_expenses(id),
          FOREIGN KEY (account_id) REFERENCES cash_accounts(id)
        )
      ''');

  /// What the family spends. It is paid from the business's accounts but is
  /// not a business expense, so it has tables of its own.
  Future<void> _createFamilyTables(Database db) async {
    await db.execute('''
      CREATE TABLE family_categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        is_custom INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 1000
      )
    ''');
    for (var i = 0; i < kFamilyCategories.length; i++) {
      await db.insert('family_categories',
          {'name': kFamilyCategories[i], 'is_custom': 0, 'sort_order': i});
    }
    await db.execute('''
      CREATE TABLE family_expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        category_id INTEGER NOT NULL,
        note TEXT,
        FOREIGN KEY (category_id) REFERENCES family_categories(id)
      )
    ''');
    await _createFamilyPaymentsTable(db);
    await db.execute('''
      CREATE TABLE family_refunds (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        expense_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT,
        account_id INTEGER,
        FOREIGN KEY (expense_id) REFERENCES family_expenses(id),
        FOREIGN KEY (account_id) REFERENCES cash_accounts(id)
      )
    ''');
    await db.execute('''
      CREATE TABLE family_budgets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        month TEXT NOT NULL,
        category_id INTEGER,
        amount REAL NOT NULL
      )
    ''');
  }

  Future<void> _createStockAdjustmentsTable(Database db) async {
    await db.execute('''
      CREATE TABLE stock_adjustments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL DEFAULT '',
        batch_id INTEGER,
        date TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        unit_cost REAL NOT NULL,
        reason TEXT NOT NULL,
        note TEXT,
        FOREIGN KEY (product_id) REFERENCES products(id)
      )
    ''');
  }

  Future<void> _createCustomersTable(Database db) async {
    await db.execute('''
      CREATE TABLE customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createStockBatchesTable(Database db) async {
    await db.execute('''
      CREATE TABLE stock_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        purchase_price REAL NOT NULL,
        selling_price REAL NOT NULL,
        quantity INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (product_id) REFERENCES products(id)
      )
    ''');
  }

  // ─── Products ───────────────────────────────────────────────────────────────

  Future<List<Product>> getProducts({bool activeOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'products',
      where: activeOnly ? 'status = ?' : null,
      whereArgs: activeOnly ? ['active'] : null,
      orderBy: 'name ASC',
    );
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> getProduct(int id) async {
    final db = await database;
    final rows =
        await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty ? Product.fromMap(rows.first) : null;
  }

  /// Updates the product's details. Its quantity is left alone: stock only
  /// changes through restocks, sales and stock adjustments, which keep it in
  /// step with batches.
  Future<int> updateProduct(Product product) async {
    final db = await database;
    return db.update(
      'products',
      product.toMap()..remove('quantity_in_pieces'),
      where: 'id = ?',
      whereArgs: [product.id],
    );
  }

  Future<int> deleteProduct(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn
          .delete('stock_batches', where: 'product_id = ?', whereArgs: [id]);
      return txn.delete('products', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ─── Stock Batches ───────────────────────────────────────────────────────────

  /// Oldest batch first, so pickers offer older stock before newer.
  Future<List<StockBatch>> getStockBatches({int? productId}) async {
    final db = await database;
    final rows = await db.query(
      'stock_batches',
      where: productId != null ? 'product_id = ?' : null,
      whereArgs: productId != null ? [productId] : null,
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(StockBatch.fromMap).toList();
  }

  /// Adds [quantity] pieces to the product's batch at [purchasePrice],
  /// opening a new batch when the product has none at that price, and
  /// returns the batch id. A given [sellingPrice] replaces the batch's; when
  /// null, an existing batch keeps its own and a new one takes the product's
  /// default. Does not touch the product's total quantity.
  static Future<int> addToBatch(
    DatabaseExecutor db, {
    required int productId,
    required double purchasePrice,
    double? sellingPrice,
    required int quantity,
  }) async {
    // Prices are typed with at most two decimals, so anything closer than
    // half a cent is the same price.
    final existing = await db.query(
      'stock_batches',
      columns: ['id'],
      where: 'product_id = ? AND ABS(purchase_price - ?) < 0.005',
      whereArgs: [productId, purchasePrice],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      await db.rawUpdate(
        'UPDATE stock_batches SET quantity = quantity + ?'
        '${sellingPrice != null ? ', selling_price = ?' : ''} WHERE id = ?',
        [quantity, if (sellingPrice != null) sellingPrice, id],
      );
      return id;
    }

    var price = sellingPrice;
    if (price == null) {
      final rows = await db.query(
        'products',
        columns: ['default_selling_price'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      price = rows.isNotEmpty
          ? (rows.first['default_selling_price'] as num).toDouble()
          : 0;
    }
    return db.insert(
      'stock_batches',
      StockBatch(
        productId: productId,
        purchasePrice: purchasePrice,
        sellingPrice: price,
        quantity: quantity,
        createdAt: DateTime.now(),
      ).toMap(),
    );
  }

  // ─── Customers ───────────────────────────────────────────────────────────────

  Future<List<Customer>> getCustomers() async {
    final db = await database;
    final rows = await db.query('customers', orderBy: 'name COLLATE NOCASE');
    return rows.map(Customer.fromMap).toList();
  }

  /// Returns the id of the customer a sale is for. A [selectedId] picked from
  /// the list is used as is, taking [phone] when one is typed. Otherwise an
  /// existing customer with the same name and phone is reused, and failing
  /// that a new one is added.
  static Future<int> resolveCustomer(
    DatabaseExecutor db, {
    int? selectedId,
    required String name,
    String? phone,
  }) async {
    if (selectedId != null) {
      if (phone != null) {
        await db.update('customers', {'phone': phone},
            where: 'id = ?', whereArgs: [selectedId]);
      }
      return selectedId;
    }
    final existing = await db.query(
      'customers',
      columns: ['id'],
      where: "LOWER(name) = LOWER(?) AND COALESCE(phone, '') = ?",
      whereArgs: [name, phone ?? ''],
      limit: 1,
    );
    if (existing.isNotEmpty) return existing.first['id'] as int;
    return db.insert(
      'customers',
      Customer(name: name, phone: phone, createdAt: DateTime.now()).toMap(),
    );
  }

  // ─── Sales ───────────────────────────────────────────────────────────────────

  Future<int> insertSale(Sale sale) async {
    final db = await database;
    return db.insert('sales', sale.toMap());
  }

  Future<List<Sale>> getSales({DateTime? from, DateTime? to}) async {
    final db = await database;
    String? where;
    List<Object?>? args;
    if (from != null && to != null) {
      where = 'date >= ? AND date <= ?';
      args = [from.toIso8601String(), to.toIso8601String()];
    } else if (from != null) {
      where = 'date >= ?';
      args = [from.toIso8601String()];
    }
    final rows = await db.query(
      'sales',
      where: where,
      whereArgs: args,
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(Sale.fromMap).toList();
  }

  Future<Sale?> getSale(int id) async {
    final db = await database;
    final rows =
        await db.query('sales', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty ? Sale.fromMap(rows.first) : null;
  }

  Future<int> deleteSale(int id) async {
    final db = await database;
    return db.delete('sales', where: 'id = ?', whereArgs: [id]);
  }

  // ─── Sale Items ──────────────────────────────────────────────────────────────

  Future<int> insertSaleItem(SaleItem item) async {
    final db = await database;
    return db.insert('sale_items', item.toMap());
  }

  Future<List<SaleItem>> getSaleItems(int saleId) async {
    final db = await database;
    final rows = await db.query(
      'sale_items',
      where: 'sale_id = ?',
      whereArgs: [saleId],
    );
    return rows.map(SaleItem.fromMap).toList();
  }

  /// What was sold in every sale, by the sale's id.
  Future<Map<int, List<SaleItem>>> getItemsBySale() async {
    final db = await database;
    final items = <int, List<SaleItem>>{};
    for (final row in await db.query('sale_items', orderBy: 'id')) {
      final item = SaleItem.fromMap(row);
      (items[item.saleId] ??= []).add(item);
    }
    return items;
  }

  Future<void> deleteSaleItems(int saleId) async {
    final db = await database;
    await db.delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
  }

  // ─── Stock Entries ───────────────────────────────────────────────────────────

  Future<int> insertStockEntry(StockEntry entry) async {
    final db = await database;
    return db.insert('stock_entries', entry.toMap());
  }

  Future<List<StockEntry>> getStockEntries({int? productId}) async {
    final db = await database;
    final rows = await db.query(
      'stock_entries',
      where: productId != null ? 'product_id = ?' : null,
      whereArgs: productId != null ? [productId] : null,
      orderBy: 'date DESC',
    );
    return rows.map(StockEntry.fromMap).toList();
  }

  // ─── Stock Adjustments ───────────────────────────────────────────────────────

  /// Newest first.
  Future<List<StockAdjustment>> getStockAdjustments({int? productId}) async {
    final db = await database;
    final rows = await db.query(
      'stock_adjustments',
      where: productId != null ? 'product_id = ?' : null,
      whereArgs: productId != null ? [productId] : null,
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(StockAdjustment.fromMap).toList();
  }

  // ─── Expenses ────────────────────────────────────────────────────────────────

  Future<int> insertExpense(Expense expense) async {
    final db = await database;
    return db.insert('expenses', expense.toMap());
  }

  Future<List<Expense>> getExpenses({DateTime? from, DateTime? to}) async {
    final db = await database;
    String? where;
    List<Object?>? args;
    if (from != null && to != null) {
      where = 'date >= ? AND date <= ?';
      args = [from.toIso8601String(), to.toIso8601String()];
    }
    final rows = await db.query(
      'expenses',
      where: where,
      whereArgs: args,
      orderBy: 'date DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  Future<int> updateExpense(Expense expense) async {
    final db = await database;
    return db.update(
      'expenses',
      expense.toMap(),
      where: 'id = ?',
      whereArgs: [expense.id],
    );
  }

  Future<int> deleteExpense(int id) async {
    final db = await database;
    return db.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  // ─── Receivables ─────────────────────────────────────────────────────────────

  /// Everyone the business has dealt with, by name: debtors, customers and
  /// creditors, once each however the name was cased, with the latest phone
  /// known for them. Sorted by name.
  Future<List<Party>> getKnownParties() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT name, phone FROM (
        SELECT debtor_name AS name, debtor_phone AS phone, date AS at
          FROM receivables WHERE debtor_name != 'Unknown'
        UNION ALL
        SELECT name, phone, created_at FROM customers
        UNION ALL
        SELECT creditor_name, creditor_phone, date_incurred FROM payables
      )
      WHERE TRIM(name) != ''
      ORDER BY at DESC
    ''');
    final byName = <String, Party>{};
    for (final row in rows) {
      final name = (row['name'] as String).trim();
      final phone = (row['phone'] as String?)?.trim();
      final key = name.toLowerCase();
      final known = byName[key];
      if (known == null) {
        byName[key] = (name: name, phone: phone?.isEmpty == true ? null : phone);
      } else if (known.phone == null && phone?.isNotEmpty == true) {
        byName[key] = (name: known.name, phone: phone);
      }
    }
    return byName.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Corrects the name [current] to [name]: on every receivable, payable,
  /// sale and customer that has it, as a name is all that tells people apart.
  /// With [unnamed], a receivable whose debtor had no name, only on it and
  /// its sale.
  Future<void> renameParty(String current, String name,
      {Receivable? unnamed}) async {
    final to = name.trim().toUpperCase();
    if (to.isEmpty) throw ArgumentError('A name is needed');
    final from = current.trim().toUpperCase();
    if (to == from) return;
    final db = await database;
    await db.transaction((txn) async {
      if (unnamed != null) {
        await txn.update('receivables', {'debtor_name': to},
            where: 'id = ?', whereArgs: [unnamed.id]);
        if (unnamed.saleId != null) {
          await txn.update('sales', {'customer_name': to},
              where: 'id = ?', whereArgs: [unnamed.saleId]);
        }
        return;
      }
      for (final (table, column) in [
        ('receivables', 'debtor_name'),
        ('payables', 'creditor_name'),
        ('sales', 'customer_name'),
      ]) {
        await txn.update(table, {column: to},
            where: 'UPPER(TRIM($column)) = ?', whereArgs: [from]);
      }
      // The same customer once, unless their phones say they are two.
      Future<List<Map<String, Object?>>> customers(String n) =>
          txn.query('customers',
              where: 'UPPER(TRIM(name)) = ?', whereArgs: [n], orderBy: 'id');
      for (final old in await customers(from)) {
        final phone = (old['phone'] as String?)?.trim() ?? '';
        Map<String, Object?>? same;
        for (final c in await customers(to)) {
          final other = (c['phone'] as String?)?.trim() ?? '';
          if (phone.isEmpty || other.isEmpty || phone == other) {
            same ??= c;
          }
        }
        if (same == null) {
          await txn.update('customers', {'name': to},
              where: 'id = ?', whereArgs: [old['id']]);
          continue;
        }
        if (((same['phone'] as String?)?.trim() ?? '').isEmpty &&
            phone.isNotEmpty) {
          await txn.update('customers', {'phone': phone},
              where: 'id = ?', whereArgs: [same['id']]);
        }
        await txn.update('sales', {'customer_id': same['id']},
            where: 'customer_id = ?', whereArgs: [old['id']]);
        await txn
            .delete('customers', where: 'id = ?', whereArgs: [old['id']]);
      }
    });
  }

  Future<int> insertReceivable(Receivable r) async {
    final db = await database;
    return db.insert('receivables', r.toMap());
  }

  Future<List<Receivable>> getReceivables({bool openOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'receivables',
      where: openOnly ? "status != 'paid'" : null,
      orderBy: 'date DESC',
    );
    return rows.map(Receivable.fromMap).toList();
  }

  Future<Receivable?> getReceivable(int id) async {
    final db = await database;
    final rows = await db
        .query('receivables', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty ? Receivable.fromMap(rows.first) : null;
  }

  Future<Receivable?> getReceivableBySaleId(int saleId) async {
    final db = await database;
    final rows = await db.query(
      'receivables',
      where: 'sale_id = ?',
      whereArgs: [saleId],
      limit: 1,
    );
    return rows.isNotEmpty ? Receivable.fromMap(rows.first) : null;
  }

  Future<int> updateReceivable(Receivable r) async {
    final db = await database;
    return db.update(
      'receivables',
      r.toMap(),
      where: 'id = ?',
      whereArgs: [r.id],
    );
  }

  Future<void> deleteReceivableBySaleId(int saleId) async {
    final db = await database;
    await db.delete('receivables', where: 'sale_id = ?', whereArgs: [saleId]);
  }

  // ─── Receivable Payments ─────────────────────────────────────────────────────

  Future<int> insertReceivablePayment(ReceivablePayment p) async {
    final db = await database;
    return db.insert('receivable_payments', p.toMap());
  }

  Future<List<ReceivablePayment>> getReceivablePayments(
      int receivableId) async {
    final db = await database;
    final rows = await db.query(
      'receivable_payments',
      where: 'receivable_id = ?',
      whereArgs: [receivableId],
      orderBy: 'date DESC',
    );
    return rows.map(ReceivablePayment.fromMap).toList();
  }

  // ─── Payables ────────────────────────────────────────────────────────────────

  Future<int> insertPayable(Payable p) async {
    final db = await database;
    return db.insert('payables', p.toMap());
  }

  Future<List<Payable>> getPayables({bool openOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'payables',
      where: openOnly ? "status != 'paid'" : null,
      orderBy: 'date_incurred DESC',
    );
    return rows.map(Payable.fromMap).toList();
  }

  Future<Payable?> getPayable(int id) async {
    final db = await database;
    final rows = await db
        .query('payables', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty ? Payable.fromMap(rows.first) : null;
  }

  Future<int> updatePayable(Payable p) async {
    final db = await database;
    return db.update(
      'payables',
      p.toMap(),
      where: 'id = ?',
      whereArgs: [p.id],
    );
  }

  /// Deletes the payable with its repayments, undoing what they did to the
  /// accounts: money received with it comes back out, and repayments made
  /// from them go back in.
  Future<int> deletePayable(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      const where = 'payable_id = ? OR payable_payment_id IN '
          '(SELECT id FROM payable_payments WHERE payable_id = ?)';
      final rows = await txn
          .query('cash_transactions', where: where, whereArgs: [id, id]);
      // Repayments go back in before the money received comes out, so an
      // account that can cover the end result is not refused on the way.
      final txs = rows.map(CashTransaction.fromMap).toList()
        ..sort((a, b) => a.isDeposit == b.isDeposit ? 0 : a.isDeposit ? 1 : -1);
      for (final tx in txs) {
        await changeBalance(
            txn, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount);
      }
      await txn.delete('cash_transactions', where: where, whereArgs: [id, id]);
      await txn
          .delete('payable_payments', where: 'payable_id = ?', whereArgs: [id]);
      return txn.delete('payables', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ─── Payable Payments ────────────────────────────────────────────────────────

  Future<int> insertPayablePayment(PayablePayment p) async {
    final db = await database;
    return db.insert('payable_payments', p.toMap());
  }

  Future<List<PayablePayment>> getPayablePayments(int payableId) async {
    final db = await database;
    final rows = await db.query(
      'payable_payments',
      where: 'payable_id = ?',
      whereArgs: [payableId],
      orderBy: 'date DESC',
    );
    return rows.map(PayablePayment.fromMap).toList();
  }

  // ─── Assets ──────────────────────────────────────────────────────────────────

  Future<int> insertAsset(Asset a) async {
    final db = await database;
    return db.insert('assets', a.toMap());
  }

  Future<List<Asset>> getAssets() async {
    final db = await database;
    final rows =
        await db.query('assets', orderBy: 'purchase_date DESC');
    return rows.map(Asset.fromMap).toList();
  }

  Future<Asset?> getAsset(int id) async {
    final db = await database;
    final rows =
        await db.query('assets', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty ? Asset.fromMap(rows.first) : null;
  }

  Future<int> updateAsset(Asset a) async {
    final db = await database;
    return db.update('assets', a.toMap(), where: 'id = ?', whereArgs: [a.id]);
  }

  Future<int> deleteAsset(int id) async {
    final db = await database;
    return db.delete('assets', where: 'id = ?', whereArgs: [id]);
  }

  // ─── Analytics ───────────────────────────────────────────────────────────────

  // Periods include their start and exclude their end, so what is dated at
  // midnight between two of them counts in the later one only.

  Future<Map<String, double>> getSalesTotalsForPeriod(
      DateTime from, DateTime to) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT
        SUM(total_amount) as total,
        SUM(total_amount - debt_amount) as cash,
        SUM(debt_amount) as debt
      FROM sales
      WHERE date >= ? AND date < ?
    ''', [from.toIso8601String(), to.toIso8601String()]);

    final row = result.first;
    return {
      'total': (row['total'] as num?)?.toDouble() ?? 0,
      'cash': (row['cash'] as num?)?.toDouble() ?? 0,
      'debt': (row['debt'] as num?)?.toDouble() ?? 0,
    };
  }

  Future<double> getExpensesTotalForPeriod(DateTime from, DateTime to) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM expenses WHERE date >= ? AND date < ?',
      [from.toIso8601String(), to.toIso8601String()],
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<double> getCostOfGoodsSoldForPeriod(
      DateTime from, DateTime to) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT SUM(si.quantity * COALESCE(si.unit_cost, p.default_purchase_price)) as cogs
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      JOIN products p ON p.id = si.product_id
      WHERE s.date >= ? AND s.date < ?
    ''', [from.toIso8601String(), to.toIso8601String()]);
    return (result.first['cogs'] as num?)?.toDouble() ?? 0;
  }

  /// The value of stock taken out by hand in the period (stolen, damaged,
  /// used...), less the value of stock added by hand (found, received free).
  /// Negative when more was added than taken out.
  Future<double> getStockLossesForPeriod(DateTime from, DateTime to) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT -SUM(quantity * unit_cost) as loss FROM stock_adjustments '
      'WHERE date >= ? AND date < ?',
      [from.toIso8601String(), to.toIso8601String()],
    );
    return (result.first['loss'] as num?)?.toDouble() ?? 0;
  }

  /// Per month: revenue, expenses, COGS, stock losses (see
  /// [getStockLossesForPeriod]) and the profit they leave.
  Future<List<Map<String, dynamic>>> getMonthlyMetrics(int months) async {
    final db = await database;
    final cutoff = DateTime.now().subtract(Duration(days: months * 30));
    final salesRows = await db.rawQuery('''
      SELECT strftime('%Y-%m', date) as month,
             SUM(total_amount) as revenue,
             SUM(total_amount - debt_amount) as cash,
             SUM(debt_amount) as debt
      FROM sales
      WHERE date >= ?
      GROUP BY month
      ORDER BY month ASC
    ''', [cutoff.toIso8601String()]);

    final expenseRows = await db.rawQuery('''
      SELECT strftime('%Y-%m', date) as month,
             SUM(amount) as total_expenses
      FROM expenses
      WHERE date >= ?
      GROUP BY month
      ORDER BY month ASC
    ''', [cutoff.toIso8601String()]);

    final cogsRows = await db.rawQuery('''
      SELECT strftime('%Y-%m', s.date) as month,
             SUM(si.quantity * COALESCE(si.unit_cost, p.default_purchase_price)) as cogs
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      JOIN products p ON p.id = si.product_id
      WHERE s.date >= ?
      GROUP BY month
      ORDER BY month ASC
    ''', [cutoff.toIso8601String()]);

    final lossRows = await db.rawQuery('''
      SELECT strftime('%Y-%m', date) as month,
             -SUM(quantity * unit_cost) as loss
      FROM stock_adjustments
      WHERE date >= ?
      GROUP BY month
    ''', [cutoff.toIso8601String()]);

    final expenseMap = {for (var r in expenseRows) r['month']: r};
    final cogsMap = {for (var r in cogsRows) r['month']: r};
    final lossMap = {for (var r in lossRows) r['month']: r};

    final allMonths = <String>{};
    for (var r in salesRows) {
      allMonths.add(r['month'] as String);
    }
    for (var r in expenseRows) {
      allMonths.add(r['month'] as String);
    }
    for (var r in lossRows) {
      allMonths.add(r['month'] as String);
    }

    final sorted = allMonths.toList()..sort();

    return sorted.map((month) {
      final s = salesRows.firstWhere(
        (r) => r['month'] == month,
        orElse: () => {'month': month, 'revenue': 0.0, 'cash': 0.0, 'debt': 0.0},
      );
      final e = expenseMap[month];
      final c = cogsMap[month];
      final revenue = (s['revenue'] as num?)?.toDouble() ?? 0;
      final expenses = (e?['total_expenses'] as num?)?.toDouble() ?? 0;
      final cogs = (c?['cogs'] as num?)?.toDouble() ?? 0;
      final losses = (lossMap[month]?['loss'] as num?)?.toDouble() ?? 0;
      return {
        'month': month,
        'revenue': revenue,
        'cash': (s['cash'] as num?)?.toDouble() ?? 0,
        'debt': (s['debt'] as num?)?.toDouble() ?? 0,
        'expenses': expenses,
        'cogs': cogs,
        'stock_losses': losses,
        'profit': revenue - expenses - cogs - losses,
      };
    }).toList();
  }

  /// What each product sold in the period, the most profitable first, at the
  /// cost [getCostOfGoodsSoldForPeriod] counts.
  Future<List<ProductProfit>> getProductProfits(
      DateTime from, DateTime to) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT p.name AS name,
             SUM(si.quantity) AS quantity,
             SUM(si.line_total) AS sold,
             SUM(si.line_total - si.quantity * COALESCE(si.unit_cost, p.default_purchase_price)) AS profit
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      JOIN products p ON p.id = si.product_id
      WHERE s.date >= ? AND s.date < ?
      GROUP BY si.product_id
      ORDER BY profit DESC, name
    ''', [from.toIso8601String(), to.toIso8601String()]);
    return rows.map(ProductProfit.fromMap).toList();
  }

  Future<List<Map<String, dynamic>>> getTopProducts(int limit) async {
    final db = await database;
    return db.rawQuery('''
      SELECT p.name,
             SUM(si.quantity) as total_qty,
             SUM(si.line_total) as total_revenue,
             SUM(si.quantity * COALESCE(si.unit_cost, p.default_purchase_price)) as total_cost,
             SUM(si.line_total - si.quantity * COALESCE(si.unit_cost, p.default_purchase_price)) as total_profit
      FROM sale_items si
      JOIN products p ON p.id = si.product_id
      GROUP BY si.product_id
      ORDER BY total_revenue DESC
      LIMIT ?
    ''', [limit]);
  }

  Future<int> getTodaySaleCount() async {
    final db = await database;
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    final end = start.add(const Duration(days: 1));
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM sales WHERE date >= ? AND date < ?',
      [start.toIso8601String(), end.toIso8601String()],
    );
    return (result.first['cnt'] as int?) ?? 0;
  }

  Future<String?> _getSetting(String key) async {
    final db = await database;
    final rows =
        await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  /// Keeps [value] under [key], or with null forgets it.
  Future<void> _setSetting(String key, String? value) async {
    final db = await database;
    if (value == null) {
      await db.delete('settings', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('settings', {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  static const _debtLimitKey = 'debt_limit_percent';
  static const _showProfitsKey = 'show_profits';

  /// The percent of the business value that customers' debts should stay
  /// within, null when none is set.
  Future<double?> getDebtLimitPercent() async =>
      double.tryParse(await _getSetting(_debtLimitKey) ?? '');

  Future<void> setDebtLimitPercent(double? percent) =>
      _setSetting(_debtLimitKey, percent?.toString());

  /// Whether the sales screens show profits; not until asked for.
  Future<bool> getShowProfits() async =>
      await _getSetting(_showProfitsKey) == 'true';

  Future<void> setShowProfits(bool show) =>
      _setSetting(_showProfitsKey, '$show');

  Future<double> getTotalReceivablesBalance() async {
    final db = await database;
    final result = await db.rawQuery(
      // Investments and business saving are capital placed, not debt owed to
      // the business, so they stay out of the receivables total.
      "SELECT SUM(balance) as total FROM receivables "
      "WHERE status != 'paid' "
      "AND category NOT IN ('investment', '$kBusinessSavingCategory')",
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0;
  }

  /// The investments and business saving placed and not repaid yet.
  Future<double> getTotalCapitalPlaced() async {
    final db = await database;
    final result = await db.rawQuery(
      "SELECT SUM(balance) as total FROM receivables "
      "WHERE status != 'paid' "
      "AND category IN ('investment', '$kBusinessSavingCategory')",
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<double> getTotalPayablesBalance() async {
    final db = await database;
    final result = await db.rawQuery(
      "SELECT SUM(balance) as total FROM payables WHERE status != 'paid'",
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<double> getTotalStockValue() async {
    final db = await database;
    final result = await db.rawQuery(
      "SELECT SUM(b.quantity * b.purchase_price) as val FROM stock_batches b "
      "JOIN products p ON p.id = b.product_id WHERE p.status = 'active'",
    );
    return (result.first['val'] as num?)?.toDouble() ?? 0;
  }

  /// The worth of the active assets today, depreciated where they have a
  /// rate (see [Asset.value]).
  Future<double> getTotalAssetValue() async {
    final assets = await getAssets();
    return assets.fold<double>(0, (sum, a) => sum + a.value);
  }

  /// What the business had and owed just before [moment], worked out by
  /// undoing, from today's balances, everything dated since. Entries dated
  /// back count from their date. A product or account deleted since is left
  /// out, as its records went with it.
  Future<BusinessStanding> getStandingBefore(DateTime moment) async {
    final db = await database;
    final at = moment.toIso8601String();
    // One transaction, so nothing is recorded between the queries.
    return db.transaction((txn) async {
      double number(Object? v) => (v as num?)?.toDouble() ?? 0;

      // An account opened later had nothing yet, whatever it opened with,
      // except for what was dated back into it.
      final accountRows = await txn.rawQuery('''
        SELECT a.*,
          (SELECT COUNT(*) FROM cash_transactions t
           WHERE t.account_id = a.id AND t.date < ?1) AS earlier,
          COALESCE((SELECT SUM(CASE WHEN t.type = 'deposit'
              THEN t.amount ELSE -t.amount END)
           FROM cash_transactions t
           WHERE t.account_id = a.id AND t.date < ?1), 0) AS moved_before,
          COALESCE((SELECT SUM(CASE WHEN t.type = 'deposit'
              THEN t.amount ELSE -t.amount END)
           FROM cash_transactions t
           WHERE t.account_id = a.id AND t.date >= ?1), 0) AS moved_since
        FROM cash_accounts a ORDER BY a.created_at ASC
      ''', [at]);
      final accounts = <CashAccount>[];
      for (final r in accountRows) {
        final account = CashAccount.fromMap(r);
        final existed = account.createdAt.isBefore(moment);
        if (!existed && r['earlier'] == 0) continue;
        accounts.add(account.copyWith(
          balance: existed
              ? account.balance - number(r['moved_since'])
              : number(r['moved_before']),
        ));
      }

      final stockRows = await txn.rawQuery('''
        SELECT p.status,
          p.quantity_in_pieces
          + COALESCE((SELECT SUM(si.quantity) FROM sale_items si
              JOIN sales s ON s.id = si.sale_id
              WHERE si.product_id = p.id AND s.date >= ?1), 0)
          - COALESCE((SELECT SUM(e.quantity) FROM stock_entries e
              WHERE e.product_id = p.id AND e.date >= ?1), 0)
          - COALESCE((SELECT SUM(j.quantity) FROM stock_adjustments j
              WHERE j.product_id = p.id AND j.date >= ?1), 0) AS pieces,
          COALESCE((SELECT SUM(b.quantity * b.purchase_price)
              FROM stock_batches b WHERE b.product_id = p.id), 0)
          + COALESCE((SELECT SUM(si.quantity
                * COALESCE(si.unit_cost, p.default_purchase_price))
              FROM sale_items si JOIN sales s ON s.id = si.sale_id
              WHERE si.product_id = p.id AND s.date >= ?1), 0)
          - COALESCE((SELECT SUM(e.total_cost) FROM stock_entries e
              WHERE e.product_id = p.id AND e.date >= ?1), 0)
          - COALESCE((SELECT SUM(j.quantity * j.unit_cost)
              FROM stock_adjustments j
              WHERE j.product_id = p.id AND j.date >= ?1), 0) AS value
        FROM products p
      ''', [at]);
      var stockValue = 0.0;
      var pieces = 0, productCount = 0;
      for (final r in stockRows) {
        stockValue += number(r['value']);
        final n = (r['pieces'] as num).toInt();
        if (r['status'] != 'active' || n == 0) continue;
        pieces += n;
        productCount++;
      }

      final receivableRows = await txn.rawQuery('''
        SELECT r.category, r.balance + COALESCE((
            SELECT SUM(rp.amount) FROM receivable_payments rp
            WHERE rp.receivable_id = r.id AND rp.date >= ?1), 0) AS owed
        FROM receivables r WHERE r.date < ?1
      ''', [at]);
      var saleDebts = 0.0, otherDebts = 0.0, investments = 0.0;
      var savingPlaced = 0.0;
      var investmentCount = 0;
      for (final r in receivableRows) {
        final owed = number(r['owed']);
        if (owed < 0.005) continue;
        switch (r['category']) {
          case 'sale':
            saleDebts += owed;
          case 'investment':
            investments += owed;
            investmentCount++;
          case kBusinessSavingCategory:
            savingPlaced += owed;
          default:
            otherDebts += owed;
        }
      }

      final payableRows = await txn.rawQuery('''
        SELECT p.balance + COALESCE((
            SELECT SUM(pp.amount) FROM payable_payments pp
            WHERE pp.payable_id = p.id AND pp.date >= ?1), 0) AS owed
        FROM payables p WHERE p.date_incurred < ?1
      ''', [at]);
      final owedOut =
          payableRows.map((r) => number(r['owed'])).where((v) => v >= 0.005);

      // Only money received for an asset says when it was sold.
      final assetRows = await txn.rawQuery('''
        SELECT a.*, (SELECT MIN(t.date) FROM cash_transactions t
            WHERE t.asset_id = a.id AND t.type = 'deposit') AS sold_on
        FROM assets a WHERE a.purchase_date < ?1
      ''', [at]);
      var assetValue = 0.0;
      var assetCount = 0, undated = 0;
      for (final r in assetRows) {
        final asset = Asset.fromMap(r);
        if (!asset.isActive) {
          final soldOn = r['sold_on'] as String?;
          if (soldOn == null) undated++;
          if (soldOn == null || soldOn.compareTo(at) < 0) continue;
        }
        assetCount++;
        // Selling replaced the value entered by hand with the sale's, so
        // what it cost stands in for it.
        assetValue += asset.isActive || asset.hasDepreciation
            ? asset.computeDepreciatedValue(moment)
            : asset.purchaseCost;
      }

      return BusinessStanding(
        accounts: accounts,
        stockValue: stockValue,
        stockPieces: pieces,
        productCount: productCount,
        saleDebts: saleDebts,
        otherDebts: otherDebts,
        savingPlaced: savingPlaced,
        investments: investments,
        investmentCount: investmentCount,
        assetValue: assetValue,
        assetCount: assetCount,
        undatedAssetCount: undated,
        payables: owedOut.fold(0.0, (sum, v) => sum + v),
        payableCount: owedOut.length,
      );
    });
  }

  Future<List<Map<String, dynamic>>> getExpensesByCategory(
      DateTime from, DateTime to) async {
    final db = await database;
    return db.rawQuery('''
      SELECT category, SUM(amount) as total
      FROM expenses
      WHERE date >= ? AND date < ?
      GROUP BY category
      ORDER BY total DESC
    ''', [from.toIso8601String(), to.toIso8601String()]);
  }

  // ─── Cash Accounts ───────────────────────────────────────────────────────────

  Future<int> insertCashAccount(CashAccount account) async {
    final db = await database;
    return db.insert('cash_accounts', account.toMap());
  }

  Future<List<CashAccount>> getCashAccounts() async {
    final db = await database;
    final rows = await db.query('cash_accounts', orderBy: 'created_at ASC');
    return rows.map(CashAccount.fromMap).toList();
  }

  Future<int> updateCashAccount(CashAccount account) async {
    final db = await database;
    return db.update('cash_accounts', account.toMap(),
        where: 'id = ?', whereArgs: [account.id]);
  }

  Future<int> deleteCashAccount(int id) async {
    final db = await database;
    await db.delete('cash_transactions', where: 'account_id = ?', whereArgs: [id]);
    await db.delete('family_expense_payments',
        where: 'account_id = ?', whereArgs: [id]);
    await db.update('family_refunds', {'account_id': null},
        where: 'account_id = ?', whereArgs: [id]);
    return db.delete('cash_accounts', where: 'id = ?', whereArgs: [id]);
  }

  // ─── Cash Transactions ────────────────────────────────────────────────────────

  Future<int> insertCashTransaction(CashTransaction tx) async {
    final db = await database;
    return db.insert('cash_transactions', tx.toMap());
  }

  Future<List<CashTransaction>> getCashTransactions(int accountId) async {
    final db = await database;
    final rows = await db.query(
      'cash_transactions',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'date DESC',
    );
    return rows.map(CashTransaction.fromMap).toList();
  }

  Future<int> deleteCashTransaction(int id) async {
    final db = await database;
    return db.delete('cash_transactions', where: 'id = ?', whereArgs: [id]);
  }

  /// Deposits [amount] into an account of [type] ('cash', 'momo' or 'bank'),
  /// or takes it out when [withdraw] is set: [accountId] when given, else the
  /// oldest account of that type, else a new one opened for it. The
  /// transaction is recorded against the sale, debt repayment or restock it
  /// belongs to.
  static Future<void> depositPayment(
    DatabaseExecutor db, {
    required String type,
    int? accountId,
    required double amount,
    required DateTime date,
    required String note,
    bool withdraw = false,
    int? saleId,
    int? receivablePaymentId,
    int? stockEntryId,
    int? payableId,
    int? payablePaymentId,
    int? receivableId,
    int? expenseId,
    int? assetId,
  }) async {
    var id = accountId;
    if (id == null) {
      final rows = await db.query(
        'cash_accounts',
        columns: ['id'],
        where: 'type = ?',
        whereArgs: [type],
        orderBy: 'created_at ASC, id ASC',
        limit: 1,
      );
      if (rows.isNotEmpty) {
        id = rows.first['id'] as int;
      } else {
        final account =
            CashAccount(name: '', type: type, createdAt: DateTime.now());
        id = await db.insert(
          'cash_accounts',
          account.copyWith(name: account.typeLabel).toMap(),
        );
      }
    }
    await db.insert(
      'cash_transactions',
      CashTransaction(
        accountId: id,
        date: date,
        type: withdraw ? 'withdrawal' : 'deposit',
        amount: amount,
        note: note,
        saleId: saleId,
        receivablePaymentId: receivablePaymentId,
        stockEntryId: stockEntryId,
        payableId: payableId,
        payablePaymentId: payablePaymentId,
        receivableId: receivableId,
        expenseId: expenseId,
        assetId: assetId,
      ).toMap(),
    );
    await changeBalance(db, id, withdraw ? -amount : amount);
  }

  /// Adds [delta] to the account's balance. Refuses, by throwing
  /// [InsufficientFundsException], to take the balance below zero, so the
  /// transaction it runs in is rolled back.
  static Future<void> changeBalance(
      DatabaseExecutor db, int accountId, double delta,
      {bool checkFunds = true}) async {
    if (delta < 0 && checkFunds) {
      final rows = await db.query('cash_accounts',
          columns: ['name', 'balance'],
          where: 'id = ?',
          whereArgs: [accountId],
          limit: 1);
      final balance =
          rows.isEmpty ? 0.0 : (rows.first['balance'] as num).toDouble();
      if (balance + delta < -0.005) {
        throw InsufficientFundsException(
          rows.isEmpty ? 'the account' : rows.first['name'] as String,
          balance,
          -delta,
        );
      }
    }
    await db.rawUpdate(
      'UPDATE cash_accounts SET balance = balance + ? WHERE id = ?',
      [delta, accountId],
    );
  }

  /// Undoes a transfer between accounts: its money and any fee go back where
  /// they came from, and the fee's expense is deleted. Withdrawals are undone
  /// first, so an account that can cover the end result is not refused on
  /// the way. Refuses when the account it went to no longer holds the money.
  static Future<void> reverseTransfer(
      DatabaseExecutor db, int transferId) async {
    // An edited fee is only known by its expense.
    const where = 'transfer_id = ? OR expense_id IN '
        '(SELECT id FROM expenses WHERE transfer_id = ?)';
    final args = [transferId, transferId];
    final rows = await db.query('cash_transactions',
        where: where, whereArgs: args, orderBy: "type = 'deposit'");
    for (final tx in rows.map(CashTransaction.fromMap)) {
      await changeBalance(
          db, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount);
    }
    await db.delete('cash_transactions', where: where, whereArgs: args);
    await db.delete('expenses',
        where: 'transfer_id = ?', whereArgs: [transferId]);
  }

  /// Undoes a repayment, of a receivable when [received] and else of a
  /// payable: its money leaves or returns to the accounts and the debt is
  /// owed again.
  static Future<void> reverseRepayment(DatabaseExecutor db, int paymentId,
      {required bool received}) async {
    final (payments, debts, debtId, link) = received
        ? (
            'receivable_payments',
            'receivables',
            'receivable_id',
            'receivable_payment_id'
          )
        : ('payable_payments', 'payables', 'payable_id', 'payable_payment_id');
    final payment = (await db
            .query(payments, where: 'id = ?', whereArgs: [paymentId]))
        .single;
    final rows = await db.query('cash_transactions',
        where: '$link = ?', whereArgs: [paymentId]);
    for (final tx in rows.map(CashTransaction.fromMap)) {
      await changeBalance(
          db, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount);
    }
    await db.delete('cash_transactions',
        where: '$link = ?', whereArgs: [paymentId]);
    await db.delete(payments, where: 'id = ?', whereArgs: [paymentId]);
    await db.rawUpdate(
        'UPDATE $debts SET amount_paid = MAX(0, amount_paid - ?) WHERE id = ?',
        [payment['amount'], payment[debtId]]);
    await db.rawUpdate(
        'UPDATE $debts SET balance = original_amount - amount_paid, '
        "status = CASE WHEN amount_paid > 0.005 THEN 'partial' ELSE 'open' END "
        'WHERE id = ?',
        [payment[debtId]]);
  }

  /// Undoes a restock: its pieces leave the stock, what it took from the
  /// accounts and from a supplier advance goes back, and a product that only
  /// existed for it is deleted. Selling prices stay as they are, since what
  /// they were before is not recorded. Throws a [RestockUndoException] when
  /// not all its pieces are left.
  static Future<void> reverseRestock(DatabaseExecutor db, int entryId) async {
    final entries = await db
        .query('stock_entries', where: 'id = ?', whereArgs: [entryId]);
    if (entries.isEmpty) {
      throw const RestockUndoException('This restock was already undone.');
    }
    final entry = StockEntry.fromMap(entries.single);

    // Older restocks do not say which batch they went to, but a product has
    // only one at each price.
    final batches = await db.query('stock_batches',
        where: 'product_id = ? AND '
            '(id = ? OR (? IS NULL AND ABS(purchase_price - ?) < 0.005))',
        whereArgs: [
          entry.productId,
          entry.batchId,
          entry.batchId,
          entry.purchasePrice,
        ],
        limit: 1);
    if (batches.isEmpty) {
      throw const RestockUndoException(
          'The product of this restock was deleted, so it cannot be undone.');
    }
    final batch = StockBatch.fromMap(batches.single);
    if (batch.quantity < entry.quantity) {
      throw RestockUndoException(
          'Only ${batch.quantity} of the ${entry.quantity} pieces are left. '
          'The rest were sold or taken out of stock, so this restock cannot '
          'be undone.');
    }
    await db.rawUpdate(
        'UPDATE stock_batches SET quantity = quantity - ? WHERE id = ?',
        [entry.quantity, batch.id]);
    await db.rawUpdate(
        'UPDATE products SET quantity_in_pieces = quantity_in_pieces - ? '
        'WHERE id = ?',
        [entry.quantity, entry.productId]);

    final paid = await db.query('cash_transactions',
        where: 'stock_entry_id = ?', whereArgs: [entryId]);
    for (final tx in paid.map(CashTransaction.fromMap)) {
      await changeBalance(
          db, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount);
    }
    await db.delete('cash_transactions',
        where: 'stock_entry_id = ?', whereArgs: [entryId]);
    final fromAdvance = await db.query('receivable_payments',
        columns: ['id'], where: 'stock_entry_id = ?', whereArgs: [entryId]);
    for (final row in fromAdvance) {
      await reverseRepayment(db, row['id'] as int, received: true);
    }
    await db.delete('stock_entries', where: 'id = ?', whereArgs: [entryId]);

    // A restock at a new price made a product of its own; with nothing else
    // recorded on it, it goes too.
    final unused = await db.rawQuery('''
      SELECT id FROM products p
      WHERE p.id = ? AND p.variant_of IS NOT NULL AND p.quantity_in_pieces = 0
        AND NOT EXISTS (SELECT 1 FROM stock_entries WHERE product_id = p.id)
        AND NOT EXISTS (SELECT 1 FROM sale_items WHERE product_id = p.id)
        AND NOT EXISTS (SELECT 1 FROM stock_adjustments WHERE product_id = p.id)
    ''', [entry.productId]);
    if (unused.isNotEmpty) {
      await db.delete('stock_batches',
          where: 'product_id = ?', whereArgs: [entry.productId]);
      await db
          .delete('products', where: 'id = ?', whereArgs: [entry.productId]);
    }
  }

  /// Undoes an expense's withdrawals, putting the money back into their
  /// accounts.
  static Future<void> reverseExpensePayments(
      DatabaseExecutor db, int expenseId) async {
    final rows = await db.query('cash_transactions',
        where: 'expense_id = ?', whereArgs: [expenseId]);
    for (final tx in rows.map(CashTransaction.fromMap)) {
      await changeBalance(
          db, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount);
    }
    await db.delete('cash_transactions',
        where: 'expense_id = ?', whereArgs: [expenseId]);
  }

  /// Undoes an asset's account transactions: its purchase money goes back
  /// in and, unless [purchaseOnly], the money its sale brought in comes back
  /// out. Purchases are undone first, so an account that can cover the end
  /// result is not refused on the way.
  static Future<void> reverseAssetPayments(DatabaseExecutor db, int assetId,
      {bool purchaseOnly = false}) async {
    final where = purchaseOnly
        ? "asset_id = ? AND type = 'withdrawal'"
        : 'asset_id = ?';
    final rows =
        await db.query('cash_transactions', where: where, whereArgs: [assetId]);
    final txs = rows.map(CashTransaction.fromMap).toList()
      ..sort((a, b) => a.isDeposit == b.isDeposit ? 0 : a.isDeposit ? 1 : -1);
    for (final tx in txs) {
      await changeBalance(
          db, tx.accountId, tx.isDeposit ? -tx.amount : tx.amount);
    }
    await db.delete('cash_transactions', where: where, whereArgs: [assetId]);
  }

  /// Takes a sale's deposits back out of their accounts, together with those
  /// of the repayments made on its debt.
  /// Takes the sale's payments, and its debt's repayments, back out of their
  /// accounts. Without [checkFunds] an account may go below zero: the caller
  /// checks the balances once it has put money back in.
  static Future<void> reverseSalePayments(DatabaseExecutor db, int saleId,
      {bool checkFunds = true}) async {
    const where = 'sale_id = ? OR receivable_payment_id IN ('
        'SELECT rp.id FROM receivable_payments rp '
        'JOIN receivables r ON r.id = rp.receivable_id WHERE r.sale_id = ?)';
    final rows = await db
        .query('cash_transactions', where: where, whereArgs: [saleId, saleId]);
    for (final tx in rows.map(CashTransaction.fromMap)) {
      await changeBalance(db, tx.accountId, -tx.amount,
          checkFunds: checkFunds);
    }
    await db
        .delete('cash_transactions', where: where, whereArgs: [saleId, saleId]);
  }

  Future<double> getTotalCashBalance() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT SUM(balance) as total FROM cash_accounts',
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0;
  }

  // ─── Targets and Reserve ─────────────────────────────────────────────────────

  Future<List<BusinessYear>> getBusinessYears() async {
    final db = await database;
    final rows = await db.query('business_years', orderBy: 'start_date ASC');
    return rows.map(BusinessYear.fromMap).toList();
  }

  Future<List<YearClosing>> getYearClosings() async {
    final db = await database;
    final rows = await db.query('year_closings', orderBy: 'closed_at ASC');
    return rows.map(YearClosing.fromMap).toList();
  }

  Future<void> insertYearClosing(YearClosing closing) async {
    final db = await database;
    await db.insert('year_closings', closing.toMap());
  }

  Future<void> deleteYearClosing(int id) async {
    final db = await database;
    await db.delete('year_closings', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<TargetChange>> getTargetChanges() async {
    final db = await database;
    final rows = await db.query('target_changes', orderBy: 'id ASC');
    return rows.map(TargetChange.fromMap).toList();
  }

  /// Saves the year, new or changed. Fails when it overlaps another, or is
  /// closed. Once it has started at [now], changing it takes a [reason],
  /// which is kept with what changed.
  Future<void> saveBusinessYear(BusinessYear year,
      {String? reason, DateTime? now}) async {
    final db = await database;
    final at = now ?? DateTime.now();
    await db.transaction((txn) async {
      final years =
          (await txn.query('business_years')).map(BusinessYear.fromMap);
      final others = years.where((y) => y.id != year.id);
      if (others.any(
          (y) => y.start.isBefore(year.end) && year.start.isBefore(y.end))) {
        throw ArgumentError('Overlaps another business year');
      }
      if ((await txn.query('year_closings',
              where: 'year_id = ?', whereArgs: [year.id ?? -1]))
          .isNotEmpty) {
        throw ArgumentError('This business year is closed');
      }
      if (year.id == null) {
        await txn.insert('business_years', year.toMap());
      } else {
        final before = years.firstWhere((y) => y.id == year.id);
        if (before.sameTargets(year)) return;
        if (!before.start.isAfter(at)) {
          final why = reason?.trim() ?? '';
          if (why.isEmpty) {
            throw ArgumentError('Changing a started year takes a reason');
          }
          await txn.insert(
              'target_changes',
              TargetChange(
                yearId: year.id!,
                changedAt: at,
                reason: why,
                before: before,
                after: year,
              ).toMap());
        }
        await txn.update('business_years', year.toMap(),
            where: 'id = ?', whereArgs: [year.id]);
      }
    });
  }

  /// The virtual accounts at [now], from day 1 of the first business year.
  Future<ReserveLedger> getReserveLedger(DateTime now) async {
    final years = await getBusinessYears();
    if (years.isEmpty) return ReserveLedger.empty;
    final db = await database;
    // The profit is the one the reports show: sales less expenses, cost of
    // goods sold and stock losses. An expense from before day 1 stays out
    // with its refunds.
    final rows = await db.rawQuery('''
      SELECT day, kind, SUM(amount) AS total FROM (
        SELECT substr(date, 1, 10) AS day, 'profit' AS kind,
          total_amount AS amount
        FROM sales WHERE date >= ?1
        UNION ALL
        SELECT substr(date, 1, 10), 'profit', -amount
        FROM expenses WHERE date >= ?1
        UNION ALL
        SELECT substr(s.date, 1, 10), 'profit',
          -si.quantity * COALESCE(si.unit_cost, p.default_purchase_price)
        FROM sale_items si
        JOIN sales s ON s.id = si.sale_id
        JOIN products p ON p.id = si.product_id
        WHERE s.date >= ?1
        UNION ALL
        SELECT substr(date, 1, 10), 'profit', quantity * unit_cost
        FROM stock_adjustments WHERE date >= ?1
        UNION ALL
        SELECT substr(e.date, 1, 10),
          CASE WHEN c.name = ?2 THEN 'school' ELSE 'family' END, e.amount
        FROM family_expenses e
        LEFT JOIN family_categories c ON c.id = e.category_id
        WHERE e.date >= ?1
        UNION ALL
        SELECT substr(r.date, 1, 10),
          CASE WHEN c.name = ?2 THEN 'school' ELSE 'family' END, -r.amount
        FROM family_refunds r
        JOIN family_expenses e ON e.id = r.expense_id
        LEFT JOIN family_categories c ON c.id = e.category_id
        WHERE e.date >= ?1
        UNION ALL
        SELECT substr(date, 1, 10), 'placed', original_amount
        FROM receivables WHERE category = ?3 AND date >= ?1
      ) GROUP BY day, kind
    ''', [
      years.first.start.toIso8601String(),
      kSchoolCategory,
      kBusinessSavingCategory,
    ]);
    final byDay = <DateTime, Map<String, double>>{};
    for (final r in rows) {
      (byDay[DateTime.parse(r['day'] as String)] ??= {})[r['kind'] as String] =
          (r['total'] as num).toDouble();
    }
    return ReserveLedger.compute(
      years: years,
      records: byDay.map((day, m) => MapEntry(
          day,
          DayRecords(
            profit: m['profit'] ?? 0,
            family: m['family'] ?? 0,
            schoolFees: m['school'] ?? 0,
            savingPlaced: m['placed'] ?? 0,
          ))),
      now: now,
      closings: await getYearClosings(),
      changes: await getTargetChanges(),
      cash: await getTotalCashBalance(),
    );
  }

  // ─── Clear All Data ──────────────────────────────────────────────────────────

  Future<void> clearAllData() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in [
        'settings',
        'target_changes',
        'year_closings',
        'business_years',
        'family_budgets',
        'family_refunds',
        'family_expense_payments',
        'family_expenses',
        'cash_transactions',
        'cash_accounts',
        'payable_payments',
        'receivable_payments',
        'sale_items',
        'stock_entries',
        'stock_adjustments',
        'stock_batches',
        'sales',
        'customers',
        'expenses',
        'receivables',
        'payables',
        'assets',
        'products',
      ]) {
        await txn.delete(table);
      }
    });
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}

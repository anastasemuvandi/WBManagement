import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/utils/formatters.dart';

/// Names (products, customers, debtors, creditors, assets) are kept in
/// capitals: new ones as they are saved, older ones when the database is
/// upgraded to version 17.
void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_capital_names_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  test('names are saved in capitals', () async {
    final db = DatabaseHelper();
    await db.clearAllData();
    final raw = await db.database;
    await raw.insert(
        'products',
        const Product(
                name: 'Pine Plank',
                defaultPurchasePrice: 1,
                defaultSellingPrice: 2)
            .toMap());
    await db.insertPayable(Payable(
      creditorName: 'Kigali Timber Ltd',
      originalAmount: 100,
      amountPaid: 0,
      balance: 100,
      status: 'open',
      dateIncurred: DateTime.now(),
    ));

    expect((await db.getProducts()).single.name, 'PINE PLANK');
    expect((await db.getPayables()).single.creditorName, 'KIGALI TIMBER LTD');
  });

  test('upgrading to version 17 capitalizes names saved before', () async {
    final db = DatabaseHelper();
    await db.clearAllData();
    final raw = await db.database;
    final now = DateTime.now().toIso8601String();
    // Written straight to the tables, as version 16 saved them.
    final productId = await raw.rawInsert(
        'INSERT INTO products (name, default_purchase_price, '
        'default_selling_price) VALUES (?, 1, 2)',
        ['Pine Plank']);
    final saleId = await raw.rawInsert(
        "INSERT INTO sales (date, customer_name, payment_type, total_amount) "
        "VALUES (?, ?, 'cash', 2)",
        [now, 'Jean Uwimana']);
    await raw.rawInsert(
        'INSERT INTO sale_items (sale_id, product_id, product_name, quantity, '
        'unit_price, line_total) VALUES (?, ?, ?, 1, 2, 2)',
        [saleId, productId, 'Pine Plank']);
    await raw.rawInsert(
        'INSERT INTO customers (name, created_at) VALUES (?, ?)',
        ['Jean Uwimana', now]);
    await raw.rawInsert(
        "INSERT INTO receivables (debtor_name, original_amount, amount_paid, "
        "balance, status, date) VALUES (?, 5, 0, 5, 'open', ?)",
        ['Alice Mukamana', now]);
    await raw.rawInsert(
        "INSERT INTO payables (creditor_name, original_amount, amount_paid, "
        "balance, status, date_incurred) VALUES (?, 5, 0, 5, 'open', ?)",
        ['Kigali Timber Ltd', now]);
    // Versions 18 and 19 brought these.
    for (final table in [
      'budgets',
      'refunds',
      'expense_payments',
      'expenses',
      'categories'
    ]) {
      await raw.execute('DROP TABLE family_$table');
    }
    await raw.execute(
        'ALTER TABLE cash_transactions DROP COLUMN family_expense_id');
    for (final table in ['cash_transactions', 'expenses']) {
      await raw.execute('ALTER TABLE $table DROP COLUMN transfer_id');
    }
    for (final table in ['receivables', 'payables']) {
      await raw.execute('ALTER TABLE $table DROP COLUMN due_date');
    }
    await raw.execute('PRAGMA user_version = 16');
    await db.close();

    // Opening runs the upgrade.
    final upgraded = await db.database;
    expect(await upgraded.getVersion(), kDbVersion);
    expect((await db.getProducts()).single.name, 'PINE PLANK');
    expect((await db.getSales()).single.customerName, 'JEAN UWIMANA');
    expect((await db.getSaleItems(saleId)).single.productName, 'PINE PLANK');
    expect((await db.getCustomers()).single.name, 'JEAN UWIMANA');
    expect((await db.getReceivables()).single.debtorName, 'ALICE MUKAMANA');
    expect((await db.getPayables()).single.creditorName, 'KIGALI TIMBER LTD');
    expect(File(join(dir.path, kDbName)).existsSync(), isTrue);
  });

  test('typed names turn into capitals', () {
    final formatter = UpperCaseTextFormatter();
    final out = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: 'jean uwimana'),
    );
    expect(out.text, 'JEAN UWIMANA');
  });
}

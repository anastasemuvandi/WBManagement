import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:wb_management/core/database/database_helper.dart';
import 'package:wb_management/core/models/cash_account.dart';
import 'package:wb_management/core/models/product.dart';
import 'package:wb_management/core/models/sale.dart';
import 'package:wb_management/core/models/sale_item.dart';
import 'package:wb_management/core/providers/product_provider.dart';
import 'package:wb_management/core/providers/sale_provider.dart';

/// Covers how a sale is settled: any part left owed becomes a receivable,
/// the paid part is split across cash, MoMo and bank and deposited into those
/// accounts, and the customer is picked from past ones or added.
void main() {
  late Directory dir;
  late ProductProvider products;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // A folder of our own, so this file never shares a database with tests
    // running alongside it.
    dir = await Directory.systemTemp.createTemp('wb_payments_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    await DatabaseHelper().clearAllData();
    products = ProductProvider();
    await products.addProduct(const Product(
      name: 'Pine Plank',
      defaultPurchasePrice: 5000,
      defaultSellingPrice: 10000,
      quantityInPieces: 20,
    ));
  });

  /// A sale of three planks, 30,000 RWF, settled as given.
  Future<int?> sell({
    double debt = 0,
    double cash = 0,
    double momo = 0,
    double bank = 0,
    int? customerId,
    String? name,
    String? phone,
    Map<String, int> accountIds = const {},
  }) {
    final batch = products.batchesFor(products.products.single.id!).single;
    return SaleProvider().createSale(
      sale: Sale(
        date: DateTime.now(),
        customerId: customerId,
        customerName: name,
        customerPhone: phone,
        paymentType: debt > 0 ? 'debt' : 'cash',
        totalAmount: 30000,
        debtAmount: debt,
        cashAmount: cash,
        momoAmount: momo,
        bankAmount: bank,
      ),
      items: [
        SaleItem(
          saleId: 0,
          productId: batch.productId,
          productName: 'Pine Plank',
          quantity: 3,
          unitPrice: 10000,
          lineTotal: 30000,
          batchId: batch.id,
          unitCost: batch.purchasePrice,
        ),
      ],
      accountIds: accountIds,
    );
  }

  Future<Map<String, double>> balancesByType() async {
    final accounts = await DatabaseHelper().getCashAccounts();
    return {
      for (final a in accounts) a.type: a.balance,
    };
  }

  Future<Map<String, double>> todayTotals() {
    final now = DateTime.now();
    return DatabaseHelper().getSalesTotalsForPeriod(
        now.subtract(const Duration(days: 1)),
        now.add(const Duration(days: 1)));
  }

  test('a fully paid sale needs no customer and fills each account',
      () async {
    final id = await sell(cash: 15000, momo: 10000, bank: 5000);

    expect(id, isNotNull);
    // No accounts existed, so one was opened per method used.
    expect(await balancesByType(),
        {'cash': 15000.0, 'momo': 10000.0, 'bank': 5000.0});
    expect(await DatabaseHelper().getReceivables(), isEmpty);
    expect(await DatabaseHelper().getCustomers(), isEmpty);
    expect(await todayTotals(), {'total': 30000, 'cash': 30000, 'debt': 0});
  });

  test('a part-debt sale owes the debt and deposits the rest', () async {
    final id = await sell(
        debt: 20000, cash: 6000, momo: 4000, name: 'Jean', phone: '0788');

    final receivable = (await DatabaseHelper().getReceivableBySaleId(id!))!;
    expect(receivable.debtorName, 'Jean');
    expect(receivable.originalAmount, 20000);
    expect(receivable.balance, 20000);
    expect(await balancesByType(), {'cash': 6000.0, 'momo': 4000.0});
    expect(await todayTotals(), {'total': 30000, 'cash': 10000, 'debt': 20000});

    final sale = (await DatabaseHelper().getSale(id))!;
    expect(sale.settlementLabel, 'Part debt');
    expect(sale.paymentMethodsLabel, 'Cash + MoMo + Debt');
  });

  test('a new customer is added once and found again by name and phone',
      () async {
    await sell(cash: 30000, name: 'Jean', phone: '0788');
    await sell(cash: 30000, name: 'jean', phone: '0788');
    // Same name, different phone: another person.
    await sell(cash: 30000, name: 'Jean', phone: '0722');

    final customers = await DatabaseHelper().getCustomers();
    expect(customers.map((c) => (c.name, c.phone)),
        unorderedEquals([('Jean', '0788'), ('Jean', '0722')]));
    final sales = await DatabaseHelper().getSales();
    expect(sales.map((s) => s.customerId).toSet().length, 2);
  });

  test('a customer picked from the list keeps their id and takes a new phone',
      () async {
    await sell(cash: 30000, name: 'Jean', phone: '0788');
    final jean = (await DatabaseHelper().getCustomers()).single;

    final id = await sell(
        cash: 30000, customerId: jean.id, name: 'Jean', phone: '0799');

    expect((await DatabaseHelper().getSale(id!))!.customerId, jean.id);
    final customers = await DatabaseHelper().getCustomers();
    expect(customers.single.phone, '0799');
  });

  test('a payment goes to the chosen account of its method', () async {
    final db = DatabaseHelper();
    await db.insertCashAccount(
        CashAccount(name: 'MTN', type: 'momo', createdAt: DateTime(2026)));
    final airtel = await db.insertCashAccount(
        CashAccount(name: 'Airtel', type: 'momo', createdAt: DateTime(2026, 2)));

    await sell(momo: 30000, accountIds: {'momo': airtel});
    await sell(momo: 30000);

    final accounts = {for (final a in await db.getCashAccounts()) a.name: a};
    expect(accounts['Airtel']!.balance, 30000);
    // Without a choice, the oldest account of the method.
    expect(accounts['MTN']!.balance, 30000);
    final txs = await db.getCashTransactions(airtel);
    expect(txs.single.saleId, isNotNull);
  });

  test('parts that do not add up to the total save nothing', () async {
    expect(await sell(cash: 10000, momo: 10000), isNull);

    expect(await DatabaseHelper().getSales(), isEmpty);
    expect(await DatabaseHelper().getCashAccounts(), isEmpty);
    await products.load();
    expect(products.products.single.quantityInPieces, 20);
  });

  test('deleting a sale takes its payments back out of their accounts',
      () async {
    final id = await sell(debt: 10000, cash: 15000, bank: 5000, name: 'Jean');

    expect(await SaleProvider().deleteSale(id!), isTrue);

    expect(await balancesByType(), {'cash': 0.0, 'bank': 0.0});
    final accounts = await DatabaseHelper().getCashAccounts();
    for (final a in accounts) {
      expect(await DatabaseHelper().getCashTransactions(a.id!), isEmpty);
    }
    expect(await DatabaseHelper().getReceivables(), isEmpty);
  });
}

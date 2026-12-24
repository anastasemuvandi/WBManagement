import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/asset.dart';
import 'package:timberb_management/core/models/expense.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/sale.dart';
import 'package:timberb_management/core/models/sale_item.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';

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

  /// What each account type starts with in tests that take money out.
  const funds = 100000.0;

  /// Opens a cash, MoMo and bank account each holding [funds].
  Future<void> fund() async {
    for (final type in ['cash', 'momo', 'bank']) {
      await DatabaseHelper().insertCashAccount(CashAccount(
          name: '$type account',
          type: type,
          balance: funds,
          createdAt: DateTime(2026)));
    }
  }

  /// How each funded account's balance moved, leaving out the unmoved ones.
  Future<Map<String, double>> moved() async => {
        for (final a in await DatabaseHelper().getCashAccounts())
          if ((a.balance - funds).abs() > 0.005) a.type: a.balance - funds,
      };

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

  group('debt repayments', () {
    Future<int> owedSale() async {
      final id = await sell(debt: 30000, name: 'Jean');
      return (await DatabaseHelper().getReceivableBySaleId(id!))!.id!;
    }

    test('are cash by default and go into the cash account', () async {
      final receivableId = await owedSale();

      expect(
          await ReceivableProvider()
              .recordPayment(receivableId: receivableId, amount: 12000),
          isTrue);

      expect(await balancesByType(), {'cash': 12000.0});
      final payment =
          (await DatabaseHelper().getReceivablePayments(receivableId)).single;
      expect(payment.methodsLabel, 'Cash');
      final receivable = (await DatabaseHelper().getReceivable(receivableId))!;
      expect((receivable.balance, receivable.status), (18000.0, 'partial'));
    });

    test('split across MoMo, bank and cash fill each account', () async {
      final receivableId = await owedSale();

      await ReceivableProvider().recordPayment(
          receivableId: receivableId,
          amount: 30000,
          momoAmount: 10000,
          bankAmount: 5000);

      expect(await balancesByType(),
          {'cash': 15000.0, 'momo': 10000.0, 'bank': 5000.0});
      final payment =
          (await DatabaseHelper().getReceivablePayments(receivableId)).single;
      expect(payment.methodsLabel, 'Cash + MoMo + Bank');
      expect((await DatabaseHelper().getReceivable(receivableId))!.status,
          'paid');
    });

    test('more than the balance, or parts above the amount, save nothing',
        () async {
      final receivableId = await owedSale();
      final provider = ReceivableProvider();

      expect(
          await provider.recordPayment(
              receivableId: receivableId, amount: 30001),
          isFalse);
      expect(
          await provider.recordPayment(
              receivableId: receivableId, amount: 10000, momoAmount: 10001),
          isFalse);

      expect(await DatabaseHelper().getReceivablePayments(receivableId),
          isEmpty);
      expect(await DatabaseHelper().getCashAccounts(), isEmpty);
      expect((await DatabaseHelper().getReceivable(receivableId))!.balance,
          30000);
    });

    test('with no account touch no balance', () async {
      final receivableId = await owedSale();

      expect(
          await ReceivableProvider().recordPayment(
              receivableId: receivableId,
              amount: 10000,
              intoAccounts: false,
              momoAmount: 4000),
          isTrue);

      expect(await DatabaseHelper().getCashAccounts(), isEmpty);
      final payment =
          (await DatabaseHelper().getReceivablePayments(receivableId)).single;
      expect((payment.amount, payment.methodsLabel), (10000.0, ''));
      expect((await DatabaseHelper().getReceivable(receivableId))!.balance,
          20000);
    });

    test('are taken back out of their accounts when the sale is deleted',
        () async {
      final saleId = await sell(debt: 20000, cash: 10000, name: 'Jean');
      final receivable =
          (await DatabaseHelper().getReceivableBySaleId(saleId!))!;
      await ReceivableProvider().recordPayment(
          receivableId: receivable.id!, amount: 20000, momoAmount: 8000);
      expect(await balancesByType(), {'cash': 22000.0, 'momo': 8000.0});

      expect(await SaleProvider().deleteSale(saleId), isTrue);

      expect(await balancesByType(), {'cash': 0.0, 'momo': 0.0});
    });
  });

  group('restock payments', () {
    setUp(fund);

    /// Restocks 4 planks at their own prices, 5,000 RWF: 20,000 RWF.
    Future<bool> restock({
      int? advanceId,
      double? fromAdvance,
      double momo = 0,
      double bank = 0,
    }) =>
        products.restock(
          productId: products.products.single.id!,
          quantity: 4,
          purchasePrice: 5000,
          sellingPrice: 10000,
          advanceReceivableId: advanceId,
          advanceAmount: fromAdvance,
          momoAmount: momo,
          bankAmount: bank,
        );

    Future<int> giveAdvance(double amount) async {
      await ReceivableProvider().createManual(
        debtorName: 'Kigali Timber Ltd',
        amount: amount,
        category: 'advance_supplier',
        date: DateTime.now(),
      );
      return (await DatabaseHelper().getReceivables()).single.id!;
    }

    test('without an advance are taken out of the accounts', () async {
      expect(await restock(momo: 4000), isTrue);

      expect(await moved(), {'cash': -16000.0, 'momo': -4000.0});
      // Newest first: the restock, after the product's initial stock.
      final entry = (await products.getStockHistory(
              products.products.single.id!))
          .first;
      expect((entry.cashAmount, entry.momoAmount, entry.advanceAmount),
          (16000.0, 4000.0, 0.0));
      final cashTx = (await DatabaseHelper().getCashTransactions(
              (await DatabaseHelper().getCashAccounts())
                  .firstWhere((a) => a.type == 'cash')
                  .id!))
          .single;
      expect((cashTx.type, cashTx.stockEntryId), ('withdrawal', entry.id));
    });

    test('an advance larger than the cost covers it all', () async {
      final advanceId = await giveAdvance(50000);

      expect(await restock(advanceId: advanceId), isTrue);

      expect(await moved(), isEmpty);
      final advance = (await DatabaseHelper().getReceivable(advanceId))!;
      expect((advance.balance, advance.status), (30000.0, 'partial'));
      final payment =
          (await DatabaseHelper().getReceivablePayments(advanceId)).single;
      expect((payment.amount, payment.methodsLabel), (20000.0, 'Goods received'));
      expect(products.products.single.quantityInPieces, 24);
    });

    test('a smaller advance is used up and the rest paid by account',
        () async {
      final advanceId = await giveAdvance(10000);

      expect(await restock(advanceId: advanceId, bank: 10000), isTrue);

      final advance = (await DatabaseHelper().getReceivable(advanceId))!;
      expect((advance.balance, advance.status), (0.0, 'paid'));
      expect(await moved(), {'bank': -10000.0});
      // Newest first: the restock, after the product's initial stock.
      final entry = (await products.getStockHistory(
              products.products.single.id!))
          .first;
      expect((entry.advanceReceivableId, entry.advanceAmount, entry.bankAmount),
          (advanceId, 10000.0, 10000.0));
    });

    test('can take only part of an advance and pay the rest by account',
        () async {
      final advanceId = await giveAdvance(50000);

      expect(
          await restock(advanceId: advanceId, fromAdvance: 10000, momo: 4000),
          isTrue);

      final advance = (await DatabaseHelper().getReceivable(advanceId))!;
      expect((advance.balance, advance.status), (40000.0, 'partial'));
      expect(await moved(), {'cash': -6000.0, 'momo': -4000.0});
      final entry = (await products.getStockHistory(
              products.products.single.id!))
          .first;
      expect((entry.advanceAmount, entry.cashAmount, entry.momoAmount),
          (10000.0, 6000.0, 4000.0));
    });

    test('more from the advance than it can cover saves nothing', () async {
      final advanceId = await giveAdvance(20000);

      expect(await restock(advanceId: advanceId, fromAdvance: 20001), isFalse);

      expect((await DatabaseHelper().getReceivable(advanceId))!.balance, 20000);
      expect(await moved(), isEmpty);
      await products.load();
      expect(products.products.single.quantityInPieces, 20);
    });

    test('MoMo and bank above what is left to pay save nothing', () async {
      final advanceId = await giveAdvance(20000);

      expect(await restock(advanceId: advanceId, momo: 5000), isFalse);

      expect((await DatabaseHelper().getReceivable(advanceId))!.balance, 20000);
      expect(await moved(), isEmpty);
      await products.load();
      expect(products.products.single.quantityInPieces, 20);
    });
  });

  group('payables', () {
    setUp(fund);

    Payable owed(String reason) => Payable(
          creditorName: 'BK Loan',
          reason: reason,
          originalAmount: 100000,
          amountPaid: 0,
          balance: 100000,
          status: 'open',
          dateIncurred: DateTime.now(),
        );

    test('money received with a loan goes into the accounts', () async {
      final provider = PayableProvider();

      expect(
          await provider.addPayable(owed('loan'),
              cashAmount: 30000, bankAmount: 70000),
          isTrue);

      expect(await moved(), {'cash': 30000.0, 'bank': 70000.0});
      final saved = (await DatabaseHelper().getPayables()).single;
      expect((saved.reason, saved.reasonLabel), ('loan', 'Loan received'));
    });

    test('goods on credit with no account touch no balance', () async {
      expect(await PayableProvider().addPayable(owed('goods_credit')), isTrue);

      expect(await moved(), isEmpty);
      expect(await DatabaseHelper().getPayables(), hasLength(1));
    });

    test('receiving more than is owed saves nothing', () async {
      expect(
          await PayableProvider()
              .addPayable(owed('loan'), cashAmount: 60000, momoAmount: 50000),
          isFalse);

      expect(await DatabaseHelper().getPayables(), isEmpty);
      expect(await moved(), isEmpty);
    });

    test('deleting a payable takes its money back out', () async {
      final provider = PayableProvider();
      await provider.addPayable(owed('loan'), momoAmount: 100000);
      final id = (await DatabaseHelper().getPayables()).single.id!;

      expect(await provider.deletePayable(id), isTrue);

      expect(await moved(), isEmpty);
    });

    test('repaid from the accounts comes out of them', () async {
      final provider = PayableProvider();
      await provider.addPayable(owed('goods_credit'));
      final id = (await DatabaseHelper().getPayables()).single.id!;

      expect(
          await provider.recordPayment(
              payableId: id,
              amount: 40000,
              fromAccounts: true,
              bankAmount: 15000),
          isTrue);

      expect(await moved(), {'cash': -25000.0, 'bank': -15000.0});
      final payment = (await DatabaseHelper().getPayablePayments(id)).single;
      expect(payment.methodsLabel, 'Cash + Bank');
      final payable = (await DatabaseHelper().getPayable(id))!;
      expect((payable.balance, payable.status), (60000.0, 'partial'));
    });

    test('repaid outside the accounts touches no balance', () async {
      final provider = PayableProvider();
      await provider.addPayable(owed('goods_credit'));
      final id = (await DatabaseHelper().getPayables()).single.id!;

      expect(await provider.recordPayment(payableId: id, amount: 100000),
          isTrue);

      expect(await moved(), isEmpty);
      expect((await DatabaseHelper().getPayable(id))!.status, 'paid');
    });

    test('a repayment above the balance saves nothing', () async {
      final provider = PayableProvider();
      await provider.addPayable(owed('goods_credit'));
      final id = (await DatabaseHelper().getPayables()).single.id!;

      expect(
          await provider.recordPayment(
              payableId: id, amount: 100001, fromAccounts: true),
          isFalse);

      expect(await DatabaseHelper().getPayablePayments(id), isEmpty);
      expect(await moved(), isEmpty);
    });

    test('deleting a payable undoes its loan and its repayments', () async {
      final provider = PayableProvider();
      await provider.addPayable(owed('loan'), cashAmount: 100000);
      final id = (await DatabaseHelper().getPayables()).single.id!;
      await provider.recordPayment(
          payableId: id, amount: 30000, fromAccounts: true);
      expect(await moved(), {'cash': 70000.0});

      expect(await provider.deletePayable(id), isTrue);

      expect(await moved(), isEmpty);
      expect(await DatabaseHelper().getPayablePayments(id), isEmpty);
    });
  });

  group('manual receivables', () {
    setUp(fund);

    Future<bool> give({double cash = 0, double momo = 0, double bank = 0}) =>
        ReceivableProvider().createManual(
          debtorName: 'Kigali Timber Ltd',
          amount: 50000,
          category: 'advance_supplier',
          date: DateTime.now(),
          cashAmount: cash,
          momoAmount: momo,
          bankAmount: bank,
        );

    test('money given out comes out of the accounts', () async {
      expect(await give(cash: 20000, momo: 30000), isTrue);

      expect(await moved(), {'cash': -20000.0, 'momo': -30000.0});
      final receivable = (await DatabaseHelper().getReceivables()).single;
      expect(receivable.balance, 50000);
      final momoAccount = (await DatabaseHelper().getCashAccounts())
          .firstWhere((a) => a.type == 'momo');
      final tx =
          (await DatabaseHelper().getCashTransactions(momoAccount.id!)).single;
      expect((tx.type, tx.receivableId, tx.note),
          ('withdrawal', receivable.id, 'Advance to Supplier: Kigali Timber Ltd'));
    });

    test('with no account touch no balance', () async {
      expect(await give(), isTrue);

      expect(await moved(), isEmpty);
      expect(await DatabaseHelper().getReceivables(), hasLength(1));
    });

    test('paying out more than the amount saves nothing', () async {
      expect(await give(cash: 30000, bank: 30000), isFalse);

      expect(await DatabaseHelper().getReceivables(), isEmpty);
      expect(await moved(), isEmpty);
    });
  });

  group('initial stock payments', () {
    setUp(fund);

    // 10 beams at 3,000 RWF: 30,000 RWF.
    Future<bool> addBeam({
      int? advanceId,
      bool fromAccounts = false,
      double momo = 0,
    }) =>
        products.addProduct(
          const Product(
            name: 'Oak Beam',
            defaultPurchasePrice: 3000,
            defaultSellingPrice: 4500,
            quantityInPieces: 10,
          ),
          advanceReceivableId: advanceId,
          fromAccounts: fromAccounts,
          momoAmount: momo,
        );

    Product beam() => products.products.firstWhere((p) => p.name == 'Oak Beam');

    test('touch no account by default', () async {
      expect(await addBeam(), isTrue);

      expect(await moved(), isEmpty);
      expect(beam().quantityInPieces, 10);
      expect(products.batchesFor(beam().id!).single.quantity, 10);
      final entry = (await products.getStockHistory(beam().id!)).single;
      expect((entry.totalCost, entry.cashAmount), (30000.0, 0.0));
    });

    test('can be paid from the accounts', () async {
      expect(await addBeam(fromAccounts: true, momo: 10000), isTrue);

      expect(await moved(), {'cash': -20000.0, 'momo': -10000.0});
    });

    test('can be paid from a supplier advance, the rest by account',
        () async {
      await ReceivableProvider().createManual(
        debtorName: 'Kigali Timber Ltd',
        amount: 25000,
        category: 'advance_supplier',
        date: DateTime.now(),
      );
      final advanceId = (await DatabaseHelper().getReceivables()).single.id!;

      expect(await addBeam(advanceId: advanceId, fromAccounts: true), isTrue);

      expect((await DatabaseHelper().getReceivable(advanceId))!.status, 'paid');
      expect(await moved(), {'cash': -5000.0});
    });

    test('MoMo above the cost saves nothing, not even the product', () async {
      expect(await addBeam(fromAccounts: true, momo: 30001), isFalse);

      await products.load();
      expect(products.products.where((p) => p.name == 'Oak Beam'), isEmpty);
      expect(await moved(), isEmpty);
    });
  });

  group('expenses', () {
    setUp(fund);

    Expense rent({double cash = 0, double momo = 0, double bank = 0}) =>
        Expense(
          date: DateTime.now(),
          category: 'Rent',
          type: 'operating',
          amount: 50000,
          cashAmount: cash,
          momoAmount: momo,
          bankAmount: bank,
        );

    test('paid from the accounts come out of them', () async {
      expect(await ExpenseProvider().addExpense(rent(cash: 20000, bank: 30000)),
          isTrue);

      expect(await moved(), {'cash': -20000.0, 'bank': -30000.0});
      expect((await DatabaseHelper().getExpenses()).single.methodsLabel,
          'Cash + Bank');
    });

    test('paid outside the accounts touch no balance', () async {
      expect(await ExpenseProvider().addExpense(rent()), isTrue);

      expect(await moved(), isEmpty);
    });

    test('paying more than the amount saves nothing', () async {
      expect(await ExpenseProvider().addExpense(rent(cash: 40000, momo: 20000)),
          isFalse);

      expect(await DatabaseHelper().getExpenses(), isEmpty);
      expect(await moved(), isEmpty);
    });

    test('editing replaces what was paid, deleting puts it back', () async {
      final provider = ExpenseProvider();
      await provider.addExpense(rent(cash: 50000));
      final saved = (await DatabaseHelper().getExpenses()).single;

      expect(
          await provider.updateExpense(
              saved.copyWith(cashAmount: 10000, momoAmount: 40000)),
          isTrue);
      expect(await moved(), {'cash': -10000.0, 'momo': -40000.0});

      expect(await provider.deleteExpense(saved.id!), isTrue);
      expect(await moved(), isEmpty);
      for (final a in await DatabaseHelper().getCashAccounts()) {
        expect(await DatabaseHelper().getCashTransactions(a.id!), isEmpty);
      }
    });
  });

  group('assets', () {
    setUp(fund);

    Asset truck({double cash = 0, double momo = 0, double bank = 0}) => Asset(
          name: 'Truck',
          category: 'Vehicle',
          purchaseDate: DateTime.now(),
          purchaseCost: 60000,
          currentValue: 60000,
          cashAmount: cash,
          momoAmount: momo,
          bankAmount: bank,
        );

    test('bought from the accounts comes out of them', () async {
      expect(await AssetProvider().addAsset(truck(cash: 10000, bank: 50000)),
          isTrue);

      expect(await moved(), {'cash': -10000.0, 'bank': -50000.0});
      expect((await DatabaseHelper().getAssets()).single.methodsLabel,
          'Cash + Bank');
    });

    test('an asset already owned is recorded without touching an account',
        () async {
      expect(await AssetProvider().addAsset(truck()), isTrue);

      expect(await moved(), isEmpty);
      expect(await DatabaseHelper().getTotalAssetValue(), 60000);
    });

    test('costing more than an account holds saves nothing', () async {
      expect(await AssetProvider().addAsset(truck(cash: funds + 1)), isFalse);

      expect(await DatabaseHelper().getAssets(), isEmpty);
      expect(await moved(), isEmpty);
    });

    test('selling puts the money in, deleting undoes both', () async {
      final provider = AssetProvider();
      await provider.addAsset(truck(cash: 60000));
      await provider.load();
      final id = provider.assets.single.id!;

      expect(await provider.markSold(id, 45000, momo: 45000), isTrue);
      expect(await moved(), {'cash': -60000.0, 'momo': 45000.0});
      expect(await DatabaseHelper().getTotalAssetValue(), 0);

      // Editing a sold asset replaces only what its purchase took out.
      expect(
          await provider.updateAsset(provider.assets.single
              .copyWith(cashAmount: 20000, bankAmount: 40000)),
          isTrue);
      expect(await moved(),
          {'cash': -20000.0, 'momo': 45000.0, 'bank': -40000.0});

      expect(await provider.deleteAsset(id), isTrue);
      expect(await moved(), isEmpty);
    });
  });

  test('depreciation takes the yearly rate off the cost, down to zero', () {
    Asset bought(int daysAgo) => Asset(
          name: 'Saw',
          category: 'Tools',
          purchaseDate: DateTime(2026, 1, 1).subtract(Duration(days: daysAgo)),
          purchaseCost: 100000,
          currentValue: 1,
          depreciationRate: 20,
        );
    final asOf = DateTime(2026, 1, 1);

    expect(bought(0).computeDepreciatedValue(asOf), 100000);
    expect(bought(365).computeDepreciatedValue(asOf), closeTo(80000, 100));
    expect(bought(730).computeDepreciatedValue(asOf), closeTo(60000, 100));
    expect(bought(365 * 6).computeDepreciatedValue(asOf), 0);
    // Without a rate, the value entered counts.
    expect(
        Asset(
          name: 'Desk',
          category: 'Furniture',
          purchaseDate: asOf,
          purchaseCost: 5000,
          currentValue: 3000,
        ).computeDepreciatedValue(asOf),
        3000);
  });

  group('no account goes below zero', () {
    Future<int> cashHolding(double balance) => DatabaseHelper()
        .insertCashAccount(CashAccount(
            name: 'Cash in Hand',
            type: 'cash',
            balance: balance,
            createdAt: DateTime(2026)));

    Future<double> cashBalance() async =>
        (await DatabaseHelper().getCashAccounts()).single.balance;

    test('a withdrawal larger than the balance is refused, saving nothing',
        () async {
      await cashHolding(10000);
      final provider = ExpenseProvider();

      expect(
          await provider.addExpense(Expense(
              date: DateTime.now(),
              category: 'Rent',
              type: 'operating',
              amount: 30000,
              cashAmount: 30000)),
          isFalse);

      expect(provider.error,
          'Not enough money in Cash in Hand: it holds 10,000 RWF, '
          '30,000 RWF is needed.');
      expect(failureText(provider.error, 'fallback'), provider.error);
      expect(await DatabaseHelper().getExpenses(), isEmpty);
      expect(await cashBalance(), 10000);
    });

    test('the whole balance can be taken out, down to zero', () async {
      await cashHolding(10000);

      expect(
          await ExpenseProvider().addExpense(Expense(
              date: DateTime.now(),
              category: 'Rent',
              type: 'operating',
              amount: 10000,
              cashAmount: 10000)),
          isTrue);
      expect(await cashBalance(), 0);
    });

    test('a top down above the balance is refused', () async {
      final id = await cashHolding(500);
      final provider = CashAccountProvider();
      await provider.load();

      expect(
          await provider.recordTransaction(
              accountId: id,
              type: 'withdrawal',
              amount: 501,
              date: DateTime.now(),
              reason: 'owner_drawing'),
          isFalse);

      expect(await cashBalance(), 500);
      expect(await DatabaseHelper().getCashTransactions(id), isEmpty);
      expect(provider.accounts.single.balance, 500);
    });

    test('a sale whose cash was spent cannot be deleted', () async {
      final saleId = await sell(cash: 30000);
      await ExpenseProvider().addExpense(Expense(
          date: DateTime.now(),
          category: 'Rent',
          type: 'operating',
          amount: 20000,
          cashAmount: 20000));

      final sales = SaleProvider();
      expect(await sales.deleteSale(saleId!), isFalse);

      expect(sales.error, startsWith('Not enough money in Cash in Hand'));
      expect(await DatabaseHelper().getSale(saleId), isNotNull);
      expect(await cashBalance(), 10000);
      await products.load();
      expect(products.products.single.quantityInPieces, 17);
    });

    test('a deposit that was spent cannot be deleted', () async {
      final id = await cashHolding(0);
      final provider = CashAccountProvider();
      await provider.load();
      await provider.recordTransaction(
          accountId: id,
          type: 'deposit',
          amount: 5000,
          date: DateTime.now(),
          reason: 'owner_capital');
      await provider.recordTransaction(
          accountId: id,
          type: 'withdrawal',
          amount: 3000,
          date: DateTime.now(),
          reason: 'owner_drawing');
      final deposit = (await DatabaseHelper().getCashTransactions(id))
          .firstWhere((t) => t.isDeposit);

      expect(
          await provider.deleteTransaction(
              transactionId: deposit.id!,
              accountId: id,
              type: deposit.type,
              amount: deposit.amount),
          isFalse);
      expect(await cashBalance(), 2000);
      expect(await DatabaseHelper().getCashTransactions(id), hasLength(2));
    });

    test('deleting a part-repaid loan payable is not refused on the way',
        () async {
      final provider = PayableProvider();
      await provider.addPayable(
          Payable(
            creditorName: 'BK Loan',
            reason: 'loan',
            originalAmount: 100000,
            amountPaid: 0,
            balance: 100000,
            status: 'open',
            dateIncurred: DateTime.now(),
          ),
          cashAmount: 100000);
      final id = (await DatabaseHelper().getPayables()).single.id!;
      await provider.recordPayment(
          payableId: id, amount: 30000, fromAccounts: true);
      expect(await cashBalance(), 70000);

      // Taking the loan out first would dip to -30,000 before the repayment
      // came back in.
      expect(await provider.deletePayable(id), isTrue);
      expect(await cashBalance(), 0);
    });
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/asset.dart';
import 'package:timberb_management/core/models/cash_account.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/models/sale.dart';
import 'package:timberb_management/core/models/sale_item.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/core/utils/formatters.dart';
import 'package:timberb_management/core/utils/report_period.dart';
import 'package:timberb_management/ui/screens/standing/business_standing_screen.dart';
import 'package:timberb_management/ui/screens/standing/standing_trend_card.dart';

/// Past standings are worked out by undoing what was recorded since.
void main() {
  late Directory dir;
  final db = DatabaseHelper();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_standing_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  /// In January: 1000 cash, 10 pieces at 50, 300 owed to a creditor and an
  /// asset of 400. In February: 4 pieces sold at 80, 200 paid in cash and 120
  /// owed, 5 pieces restocked, 1 piece damaged, 100 of the debt to the
  /// creditor repaid and 20 of the customer's. In March: the asset is sold
  /// for 350.
  Future<void> record() async {
    await db.clearAllData();
    final cash = CashAccountProvider();
    await cash.addAccount(CashAccount(
        name: 'Till',
        type: 'cash',
        balance: 1000,
        createdAt: DateTime(2025, 1, 1)));

    final products = ProductProvider();
    await products.addProduct(const Product(
        name: 'Plank',
        defaultPurchasePrice: 50,
        defaultSellingPrice: 80,
        quantityInPieces: 10));
    final raw = await db.database;
    // The initial stock is dated the day it is entered.
    await raw.update(
        'stock_entries', {'date': DateTime(2025, 1, 2).toIso8601String()});
    final plank = products.products.single;
    final batch = products.batchesFor(plank.id!).single;

    final payables = PayableProvider();
    await payables.addPayable(Payable(
        creditorName: 'Mill',
        originalAmount: 300,
        amountPaid: 0,
        balance: 300,
        status: 'open',
        dateIncurred: DateTime(2025, 1, 5)));
    final assets = AssetProvider();
    await assets.addAsset(Asset(
        name: 'Saw',
        category: 'Tools',
        purchaseDate: DateTime(2025, 1, 6),
        purchaseCost: 400,
        currentValue: 400));

    final saleId = await SaleProvider().createSale(
      sale: Sale(
          date: DateTime(2025, 2, 3),
          customerName: 'Ann',
          paymentType: 'mixed',
          totalAmount: 320,
          cashAmount: 200,
          debtAmount: 120),
      items: [
        SaleItem(
            saleId: 0,
            productId: plank.id!,
            productName: plank.name,
            quantity: 4,
            unitPrice: 80,
            lineTotal: 320,
            batchId: batch.id,
            unitCost: 50),
      ],
    );
    expect(saleId, isNotNull);
    expect(
        await products.restock(
            productId: plank.id!,
            quantity: 5,
            purchasePrice: 50,
            sellingPrice: 80,
            date: DateTime(2025, 2, 4)),
        isTrue);
    expect(
        await products.adjustStock(
            productId: plank.id!,
            quantity: -1,
            reason: 'damaged',
            date: DateTime(2025, 2, 5)),
        isTrue);
    expect(
        await payables.recordPayment(
            payableId: payables.payables.single.id!,
            amount: 100,
            fromAccounts: true,
            date: DateTime(2025, 2, 6)),
        isTrue);
    final receivables = ReceivableProvider();
    await receivables.load();
    expect(
        await receivables.recordPayment(
            receivableId: receivables.receivables.single.id!,
            amount: 20,
            date: DateTime(2025, 2, 7)),
        isTrue);
    expect(
        await assets.markSold(assets.assets.single.id!, 350,
            cash: 350, date: DateTime(2025, 3, 1)),
        isTrue);
  }

  test('undoes what was recorded since', () async {
    await record();

    final before = await db.getStandingBefore(DateTime(2025, 1, 1));
    expect(before.accounts, isEmpty);
    expect(before.net, 0);

    final jan = await db.getStandingBefore(DateTime(2025, 2, 1));
    expect(jan.cash, 1000);
    expect(jan.stockPieces, 10);
    expect(jan.stockValue, 500);
    expect(jan.receivables, 0);
    expect(jan.payables, 300);
    expect(jan.assetValue, 400);
    expect(jan.net, 1600);

    // 1000 + 200 - 250 restock - 100 repaid + 20 received.
    final feb = await db.getStandingBefore(DateTime(2025, 3, 1));
    expect(feb.cash, 870);
    expect(feb.stockPieces, 10);
    expect(feb.stockValue, 500);
    expect(feb.saleDebts, 100);
    expect(feb.payables, 200);
    expect(feb.assetValue, 400);
    expect(feb.net, 1670);

    final mar = await db.getStandingBefore(DateTime(2025, 4, 1));
    expect(mar.cash, 1220);
    expect(mar.assetCount, 0);
    expect(mar.net, 1620);
  });

  test('says when an asset left on an unknown date', () async {
    await record();
    final assets = AssetProvider();
    await assets.addAsset(Asset(
        name: 'Old cart',
        category: 'Tools',
        purchaseDate: DateTime(2025, 1, 6),
        purchaseCost: 90,
        currentValue: 90));
    await assets.markDisposed(assets.assets.first.id!);

    final jan = await db.getStandingBefore(DateTime(2025, 2, 1));
    expect(jan.undatedAssetCount, 1);
    expect(jan.assetValue, 400);
  });

  testWidgets('steps to an earlier period and back', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final cash = CashAccountProvider();
    await tester.runAsync(() async {
      await db.clearAllData();
      await cash.addAccount(CashAccount(
          name: 'Till',
          type: 'cash',
          balance: 1000,
          createdAt: DateTime(now.year - 1, 1, 1)));
      await cash.recordTransaction(
          accountId: cash.accounts.single.id!,
          type: 'deposit',
          amount: 234,
          date: DateTime(now.year, now.month, 1));
    });

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump();
      }
    }

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: cash),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => ReceivableProvider()),
        ChangeNotifierProvider(create: (_) => PayableProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
      ],
      child: const MaterialApp(home: BusinessStandingScreen()),
    ));
    await settle();
    expect(find.text(formatCurrency(1234)), findsWidgets);
    // Over the period, and once the graph is there, in its week.
    expect(find.text('+${formatCurrency(234)}'), findsWidgets);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await settle();
    expect(find.text(formatCurrency(1000)), findsWidgets);
    expect(find.text(formatCurrency(1234)), findsNothing);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await settle();
    expect(find.text(formatCurrency(1234)), findsWidgets);
  });

  testWidgets('the graph lists each rise and fall, up to the total shown',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final cash = CashAccountProvider();
    final receivables = ReceivableProvider();
    await tester.runAsync(() async {
      await db.clearAllData();
      await cash.addAccount(CashAccount(
          name: 'Till',
          type: 'cash',
          balance: 1000,
          createdAt: DateTime(now.year, now.month, now.day - 3)));
      for (final (type, amount, ago) in [
        ('deposit', 234.0, 1),
        ('withdrawal', 100.0, 0),
      ]) {
        await cash.recordTransaction(
            accountId: cash.accounts.single.id!,
            type: type,
            amount: amount,
            date: DateTime(now.year, now.month, now.day - ago));
      }
      await receivables.createManual(
          debtorName: 'SACCO',
          amount: 300,
          category: 'business_saving',
          date: now,
          cashAmount: 300);
      await cash.load();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: cash),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider.value(value: receivables),
        ChangeNotifierProvider(create: (_) => PayableProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
      ],
      child: const MaterialApp(home: BusinessStandingScreen()),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    await tester.tap(find.text('Daily'));
    await settle();
    final card =
        tester.widget<StandingTrendCard>(find.byType(StandingTrendCard));
    // Placing the saving moved money without changing the total.
    expect(card.values, [0, 0, 0, 0, 1000, 1000, 1234, 1134]);
    Finder inCard(String text) => find.descendant(
        of: find.byType(StandingTrendCard), matching: find.text(text));
    expect(inCard('+234 RWF'), findsOneWidget);
    expect(inCard('-100 RWF'), findsOneWidget);
    expect(inCard('No change'), findsOneWidget);
    expect(find.textContaining('Records start in'), findsOneWidget);
    // Listed in the total too.
    expect(find.text('Business saving'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the graph fits a phone, whatever the values', (tester) async {
    final december = PeriodSelection(PeriodKind.yearly, DateTime(2026));
    final steps = periodSteps(december, DateTime(2027));
    for (final values in [
      List.filled(13, 0.0),
      List.filled(13, 5000.0),
      [for (var i = 0; i < 13; i++) 7600000.0 + i * 900 * (i.isEven ? 1 : -1)],
      [for (var i = 0; i < 13; i++) -5000000.0 + i * 1000000],
    ]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: SizedBox(
                      width: 330,
                      child: StandingTrendCard(
                          title: 'X', steps: steps, values: values))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}

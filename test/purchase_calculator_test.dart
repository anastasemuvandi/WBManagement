import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:timberb_management/core/models/purchase_costing.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/ui/screens/inventory/purchase_calculator_screen.dart';

void main() {
  test('expenses are shared in proportion to what was paid', () {
    const costing = PurchaseCosting(lines: [
      PurchaseLine(paidQuantity: 100, unitPrice: 3000, realQuantity: 110),
      PurchaseLine(paidQuantity: 50, unitPrice: 2000, realQuantity: 40),
    ], expenses: 80000);

    expect(costing.goodsTotal, 400000);
    expect(costing.grandTotal, 480000);
    final [a, b] = costing.costed;
    expect((a.expenseShare, b.expenseShare), (60000, 20000));
    expect((a.newTotal, b.newTotal), (360000, 120000));
    // 3,272.73 rounds up, so the stock comes to more than it cost.
    expect((a.realUnitPrice, a.roundedTotal), (3273, 360030));
    expect(a.roundingDifference, -30);
    expect((b.realUnitPrice, b.roundingDifference), (3000, 0));
  });

  test('every product divides by the same total of all products', () {
    const costing = PurchaseCosting(lines: [
      PurchaseLine(paidQuantity: 100, unitPrice: 3000, realQuantity: 100),
      PurchaseLine(paidQuantity: 50, unitPrice: 2000, realQuantity: 50),
      PurchaseLine(paidQuantity: 20, unitPrice: 5000, realQuantity: 25),
    ], expenses: 50000);

    expect(costing.goodsTotal, 500000);
    expect(costing.costed.map((c) => c.expenseShare), [30000, 10000, 10000]);
    expect(costing.costed.map((c) => c.realUnitPrice), [3300, 2200, 4400]);
  });

  test('rounding down leaves a positive difference', () {
    const costing = PurchaseCosting(lines: [
      PurchaseLine(paidQuantity: 100, unitPrice: 3000, realQuantity: 110),
    ], expenses: 0);
    final line = costing.costed.single;
    expect((line.realUnitPrice, line.roundedTotal), (2727, 299970));
    expect(line.roundingDifference, 30);
  });

  Future<void> open(WidgetTester tester) async {
    // A narrow phone, tall enough to show everything.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 2600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ProductProvider(),
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const PurchaseCalculatorScreen()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> fill(WidgetTester tester, int index, String name, String paid,
      String price, String real) async {
    await tester.enterText(field('Product ${index + 1} name'), name);
    await tester.enterText(field('Items paid for').at(index), paid);
    await tester.enterText(field('Unit price').at(index), price);
    await tester.enterText(
        field('Real items to add in stock').at(index), real);
    await tester.pump();
  }

  testWidgets('any number of products and expenses', (tester) async {
    await open(tester);
    await fill(tester, 0, 'pine', '100', '3000', '110');
    // Without expenses: 300,000 / 110.
    expect(find.text('2,727 RWF'), findsOneWidget);
    // Once for the product, once for the whole purchase.
    expect(find.text('+30 RWF'), findsNWidgets(2));

    await tester.tap(find.text('Add product'));
    await tester.pump();
    await tester.enterText(field('Product 2 name'), 'cypress');
    await tester.pump();
    expect(find.textContaining('Still to complete: CYPRESS'), findsOneWidget);
    expect(find.text('Real unit price'), findsNothing);
    await fill(tester, 1, 'cypress', '50', '2000', '40');

    await tester.enterText(field('Amount'), '50000');
    await tester.tap(find.text('Add expense'));
    await tester.pump();
    await tester.enterText(field('Amount').at(1), '30000');
    await tester.pump();

    expect(find.text('3,273 RWF'), findsOneWidget);
    expect(find.text('−30 RWF'), findsNWidgets(2));
    expect(find.text('0 RWF'), findsOneWidget);
    expect(find.text('3,000 RWF'), findsOneWidget);
    expect(find.text('480,000 RWF'), findsOneWidget);
    expect(find.text('= 80,000 × 300,000 ÷ 400,000'), findsOneWidget);
    expect(find.text('= 80,000 × 100,000 ÷ 400,000'), findsOneWidget);
    // Under the products, and again with the results.
    expect(find.text('Total paid for all products'), findsNWidgets(2));
    expect(find.text('400,000 RWF'), findsNWidgets(2));

    // Removing the first of each leaves the second with its own figures.
    await tester.tap(find.byTooltip('Remove expense').first);
    await tester.tap(find.byTooltip('Remove product').first);
    await tester.pumpAndSettle();
    expect(find.text('Real unit price'), findsOneWidget);
    // (100,000 + 30,000) / 40
    expect(find.text('3,250 RWF'), findsOneWidget);
    expect(find.text('= 130,000 ÷ 40'), findsOneWidget);

    // The last expense can go too, and another be added after.
    await tester.tap(find.byTooltip('Remove expense'));
    await tester.pumpAndSettle();
    expect(field('Amount'), findsNothing);
    expect(find.text('2,500 RWF'), findsOneWidget);
    await tester.tap(find.text('Add expense'));
    await tester.pump();
    await tester.enterText(field('Amount'), '20000');
    await tester.pump();
    expect(find.text('3,000 RWF'), findsOneWidget);
  });

  testWidgets('leaving asks before losing what was typed', (tester) async {
    await open(tester);
    await fill(tester, 0, 'pine', '10', '100', '10');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Real unit price'), findsOneWidget);

    await tester.tap(find.byTooltip('Start over'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Real unit price'), findsNothing);

    // Blank again, so it closes without asking.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/ui/widgets/repayment_dialog.dart';

/// Drives the repayment dialog shared by receivables and payables.
void main() {
  Future<Future<Repayment?>> show(WidgetTester tester) async {
    late Future<Repayment?> result;
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => CashAccountProvider(),
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = showRepaymentDialog(
              context,
              balanceLabel: 'Balance',
              balance: 30000,
              accountsTitle: 'Paid from an account',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('defaults to cash from the accounts', (tester) async {
    final result = await show(tester);

    await tester.enterText(field('Amount Repaid *'), '20000');
    await tester.enterText(field('MoMo'), '5000');
    await tester.pump();
    expect(find.text('15,000 RWF'), findsOneWidget);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();

    final r = (await result)!;
    expect((r.amount, r.useAccounts, r.momoAmount, r.bankAmount),
        (20000.0, true, 5000.0, 0.0));
  });

  testWidgets('can record with no account', (tester) async {
    final result = await show(tester);

    await tester.enterText(field('Amount Repaid *'), '20000');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(field('MoMo'), findsNothing);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();

    final r = (await result)!;
    expect((r.amount, r.useAccounts, r.momoAmount), (20000.0, false, 0.0));
  });

  testWidgets('refuses more than the balance', (tester) async {
    await show(tester);

    await tester.enterText(field('Amount Repaid *'), '30001');
    await tester.tap(find.text('Record'));
    await tester.pump();

    expect(find.text('Cannot exceed the balance 30,000 RWF'), findsOneWidget);
    expect(find.text('Record Payment'), findsOneWidget);
  });
}

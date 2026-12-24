import 'package:flutter_test/flutter_test.dart';

import 'package:timberb_management/core/models/receivable.dart';
import 'package:timberb_management/ui/widgets/stock_payment_section.dart';

/// Covers how a stock purchase splits between a supplier advance and the
/// accounts, as the restock and add product screens type it in.
void main() {
  final advance = Receivable(
    id: 1,
    debtorName: 'Kigali Timber Ltd',
    originalAmount: 50000,
    amountPaid: 0,
    balance: 50000,
    status: 'open',
    date: DateTime(2026),
    category: 'advance_supplier',
  );

  late StockPayment payment;
  setUp(() => payment = StockPayment()..advanceId = 1);
  tearDown(() => payment.dispose());

  test('takes all the advance can cover until an amount is typed', () {
    expect(payment.fromAdvance(advance, 30000), 30000);
    expect(payment.cash(advance, 30000), 0);
    expect(payment.fromAdvance(advance, 80000), 50000);
    expect(payment.cash(advance, 80000), 30000);
  });

  test('a typed amount leaves the rest to the accounts', () {
    payment.advanceCtrl.text = '10000';
    payment.momoCtrl.text = '5000';

    expect(payment.typedAdvance, 10000);
    expect(payment.cash(advance, 30000), 15000);
    expect(payment.advanceError(advance, 30000), isNull);
  });

  test('more than the advance or the cost is an error', () {
    payment.advanceCtrl.text = '30001';
    expect(payment.advanceError(advance, 30000),
        'At most 30,000 RWF from this advance');

    payment.advanceCtrl.text = '50001';
    expect(payment.advanceError(advance, 80000),
        'At most 50,000 RWF from this advance');
  });

  test('no advance picked takes nothing from it', () {
    payment.advanceCtrl.text = '10000';
    expect(payment.fromAdvance(null, 30000), 0);
    expect(payment.cash(null, 30000), 30000);
  });
}

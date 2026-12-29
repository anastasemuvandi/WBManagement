import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/models/payable.dart';
import 'package:timberb_management/core/models/receivable.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';

/// Covers recording a payment against a receivable or payable, including the
/// case the detail screens used to fail on: the record exists in the database
/// but was never loaded into the provider's in-memory list.
void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // A fresh folder of our own, so the database is built by the current
    // schema and the app's own database is never touched: on desktop the
    // default folder is where the app keeps its data.
    dir = await Directory.systemTemp.createTemp('wb_payment_recording_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await DatabaseHelper().close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    final db = await DatabaseHelper().database;
    await db.delete('receivable_payments');
    await db.delete('receivables');
    await db.delete('payable_payments');
    await db.delete('payables');
  });

  /// Writes straight to the database, the way a debt sale does, so the
  /// provider's cache never sees it.
  Future<int> insertReceivable({double amount = 100000}) =>
      DatabaseHelper().insertReceivable(Receivable(
        debtorName: 'Jean Uwimana',
        originalAmount: amount,
        amountPaid: 0,
        balance: amount,
        status: 'open',
        date: DateTime.now(),
      ));

  Future<int> insertPayable({double amount = 80000}) =>
      DatabaseHelper().insertPayable(Payable(
        creditorName: 'Kigali Timber Ltd',
        originalAmount: amount,
        amountPaid: 0,
        balance: amount,
        status: 'open',
        dateIncurred: DateTime.now(),
      ));

  group('receivables', () {
    test('a fresh-schema database accepts a manually created receivable',
        () async {
      final provider = ReceivableProvider();

      final ok = await provider.createManual(
        debtorName: 'Alice',
        amount: 5000,
        category: 'loan',
        date: DateTime.now(),
      );

      expect(ok, isTrue, reason: provider.error);
      expect(provider.receivables.single.category, 'loan');
    });

    test('investments stay out of the receivables totals', () async {
      final provider = ReceivableProvider();
      await provider.createManual(
        debtorName: 'Alice',
        amount: 5000,
        category: 'loan',
        date: DateTime.now(),
      );
      await provider.createManual(
        debtorName: 'Sawmill co-op',
        amount: 12000,
        category: 'investment',
        date: DateTime.now(),
      );

      expect(provider.totalGiven, 5000);
      expect(provider.totalDebts, 0);
      expect(provider.totalInvestments, 12000);
      expect(provider.openDebtReceivables, isEmpty);
      expect(await DatabaseHelper().getTotalReceivablesBalance(), 5000);
    });

    test('getById resolves a receivable the cache never loaded', () async {
      final id = await insertReceivable();
      final provider = ReceivableProvider();
      expect(provider.receivableById(id), isNull);

      final resolved = await provider.getById(id);

      expect(resolved, isNotNull);
      expect(resolved!.debtorName, 'JEAN UWIMANA');
      // Caching it is what lets the detail screen keep live-updating.
      expect(provider.receivableById(id), isNotNull);
    });

    test('getById returns null for an id that is not in the database',
        () async {
      expect(await ReceivableProvider().getById(4242), isNull);
    });

    test('recordPayment works on a receivable the cache never loaded',
        () async {
      final id = await insertReceivable(amount: 40000);
      final provider = ReceivableProvider();
      expect(provider.receivableById(id), isNull);

      final ok = await provider.recordPayment(receivableId: id, amount: 15000);

      expect(ok, isTrue);
      final stored = await DatabaseHelper().getReceivable(id);
      expect(stored!.amountPaid, 15000);
      expect(stored.balance, 25000);
      expect(stored.status, 'partial');
      expect(provider.receivableById(id)!.balance, 25000);
    });

    test('recordPayment persists a payment row with its date', () async {
      final id = await insertReceivable();
      final date = DateTime(2026, 3, 14);

      await ReceivableProvider()
          .recordPayment(receivableId: id, amount: 30000, date: date);

      final payments = await DatabaseHelper().getReceivablePayments(id);
      expect(payments, hasLength(1));
      expect(payments.single.amount, 30000);
      expect(payments.single.date, date);
    });

    test('successive payments accumulate and settle the receivable', () async {
      final id = await insertReceivable(amount: 50000);
      final provider = ReceivableProvider();

      await provider.recordPayment(receivableId: id, amount: 20000);
      await provider.recordPayment(receivableId: id, amount: 30000);

      final stored = await DatabaseHelper().getReceivable(id);
      expect(stored!.amountPaid, 50000);
      expect(stored.balance, 0);
      expect(stored.status, 'paid');
      expect(stored.isPaid, isTrue);
      expect(await DatabaseHelper().getReceivablePayments(id), hasLength(2));
    });

    test('recordPayment reports failure for an unknown receivable', () async {
      expect(
        await ReceivableProvider().recordPayment(receivableId: 4242, amount: 1),
        isFalse,
      );
    });
  });

  group('payables', () {
    test('creditors lists each name once with what is still owed', () async {
      await insertPayable(amount: 80000);
      await DatabaseHelper().insertPayable(Payable(
        creditorName: ' kigali timber ltd',
        originalAmount: 20000,
        amountPaid: 5000,
        balance: 15000,
        status: 'partial',
        dateIncurred: DateTime.now(),
      ));
      await DatabaseHelper().insertPayable(Payable(
        creditorName: 'Amahoro Hardware',
        originalAmount: 10000,
        amountPaid: 10000,
        balance: 0,
        status: 'paid',
        dateIncurred: DateTime.now(),
      ));
      final provider = PayableProvider();
      await provider.load();

      expect(provider.creditors, [
        (name: 'AMAHORO HARDWARE', owed: 0.0),
        // One entry however the name was typed.
        (name: 'KIGALI TIMBER LTD', owed: 95000.0),
      ]);
    });

    test('getById resolves a payable the cache never loaded', () async {
      final id = await insertPayable();
      final provider = PayableProvider();
      expect(provider.payableById(id), isNull);

      final resolved = await provider.getById(id);

      expect(resolved, isNotNull);
      expect(resolved!.creditorName, 'KIGALI TIMBER LTD');
      expect(provider.payableById(id), isNotNull);
    });

    test('getById returns null for an id that is not in the database',
        () async {
      expect(await PayableProvider().getById(4242), isNull);
    });

    test('recordPayment works on a payable the cache never loaded', () async {
      final id = await insertPayable(amount: 40000);
      final provider = PayableProvider();
      expect(provider.payableById(id), isNull);

      final ok = await provider.recordPayment(payableId: id, amount: 15000);

      expect(ok, isTrue);
      final stored = await DatabaseHelper().getPayable(id);
      expect(stored!.amountPaid, 15000);
      expect(stored.balance, 25000);
      expect(stored.status, 'partial');
      expect(provider.payableById(id)!.balance, 25000);
    });

    test('successive payments accumulate and settle the payable', () async {
      final id = await insertPayable(amount: 80000);
      final provider = PayableProvider();

      await provider.recordPayment(payableId: id, amount: 20000);
      await provider.recordPayment(payableId: id, amount: 60000);

      final stored = await DatabaseHelper().getPayable(id);
      expect(stored!.balance, 0);
      expect(stored.status, 'paid');
      expect(await DatabaseHelper().getPayablePayments(id), hasLength(2));
    });

    test('a deleted payable is gone from both the cache and the database',
        () async {
      final id = await insertPayable();
      final provider = PayableProvider();
      await provider.getById(id);
      expect(provider.payableById(id), isNotNull);

      await provider.deletePayable(id);

      expect(provider.payableById(id), isNull);
      expect(await DatabaseHelper().getPayable(id), isNull);
    });

    test('recordPayment reports failure for an unknown payable', () async {
      expect(
        await PayableProvider().recordPayment(payableId: 4242, amount: 1),
        isFalse,
      );
    });
  });
}

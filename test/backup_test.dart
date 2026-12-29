import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/security/app_lock.dart';
import 'package:timberb_management/core/providers/reserve_provider.dart';
import 'package:timberb_management/core/backup/backup_service.dart';
import 'package:timberb_management/core/constants.dart';
import 'package:timberb_management/core/database/database_helper.dart';
import 'package:timberb_management/core/family/family_provider.dart';
import 'package:timberb_management/core/models/product.dart';
import 'package:timberb_management/core/providers/asset_provider.dart';
import 'package:timberb_management/core/providers/cash_account_provider.dart';
import 'package:timberb_management/core/providers/dashboard_provider.dart';
import 'package:timberb_management/core/providers/expense_provider.dart';
import 'package:timberb_management/core/providers/payable_provider.dart';
import 'package:timberb_management/core/providers/product_provider.dart';
import 'package:timberb_management/core/providers/receivable_provider.dart';
import 'package:timberb_management/core/providers/sale_provider.dart';
import 'package:timberb_management/ui/screens/settings/backup_section.dart';

void main() {
  late Directory dir;
  late Directory out;
  final db = DatabaseHelper();
  final service = BackupService();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('wb_backup_test');
    out = await Directory('${dir.path}/out').create();
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<void> only(String product) async {
    await db.clearAllData();
    await ProductProvider().addProduct(Product(
        name: product,
        defaultPurchasePrice: 10,
        defaultSellingPrice: 20,
        quantityInPieces: 5));
  }

  Future<List<String>> names() async =>
      [for (final p in await db.getProducts()) p.name];

  Future<void> Function(String) from(File file) =>
      (path) => file.copy(path);

  test('restores what was backed up, and can go back', () async {
    await only('Old');
    final backup = await service.create(out);
    await only('New');

    final found = await service.prepare(from(backup));
    expect(found.products, 1);
    expect(await names(), ['NEW'], reason: 'nothing is replaced yet');
    await service.restorePrepared();
    expect(await names(), ['OLD']);
    expect((await db.getStockBatches()).single.quantity, 5);

    expect(await service.canUndo(), isTrue);
    await service.prepareUndo();
    await service.restorePrepared();
    expect(await names(), ['NEW']);
    expect(await backup.exists(), isTrue);
  });

  test('work asked for during a backup waits for it', () async {
    await only('Busy');
    final backup = service.create(out);
    final during = names();
    await backup;
    expect(await during, ['BUSY']);
  });

  test('refuses files it cannot restore, changing nothing', () async {
    await only('Kept');
    final good = await service.create(out);

    final text = File('${out.path}/notes.txt')..writeAsStringSync('hello');
    final empty = File('${out.path}/empty.db')..writeAsStringSync('');
    final other = '${out.path}/other.db';
    final otherDb = await openDatabase(other,
        version: 1, onCreate: (d, _) => d.execute('CREATE TABLE a (b)'));
    await otherDb.close();
    final bytes = good.readAsBytesSync();
    final cut = File('${out.path}/cut.db')
      ..writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
    final newer = await good.copy('${out.path}/newer.db');
    final newerDb = await openDatabase(newer.path, singleInstance: false);
    await newerDb.setVersion(kDbVersion + 1);
    await newerDb.close();

    for (final (file, reason) in [
      (text, 'not a TimberB'),
      (empty, 'not a TimberB'),
      (File(other), 'not a TimberB'),
      (cut, 'damaged'),
      (newer, 'newer version'),
    ]) {
      await expectLater(
          service.prepare(from(file)),
          throwsA(isA<BackupException>()
              .having((e) => e.message, 'message', contains(reason))),
          reason: file.path);
    }
    expect(await names(), ['KEPT']);
    expect(await File('${dir.path}/restore_candidate.db').exists(), isFalse);
  });

  test('brings a backup of an older version up to date', () async {
    await only('Older');
    final backup = await service.create(out);
    final old = await openDatabase(backup.path, singleInstance: false);
    for (final table in ['cash_transactions', 'expenses']) {
      await old.execute('ALTER TABLE $table DROP COLUMN transfer_id');
    }
    for (final table in ['receivables', 'payables']) {
      await old.execute('ALTER TABLE $table DROP COLUMN due_date');
    }
    await old.setVersion(19);
    await old.close();
    await only('Current');

    await service.prepare(from(backup));
    await service.restorePrepared();
    expect(await names(), ['OLDER']);
    final raw = await db.database;
    expect(await raw.getVersion(), kDbVersion);
    await raw.query('expenses', columns: ['transfer_id']);
  });

  test('the dashboard reminds until a backup is made', () async {
    await only('Any');
    final dashboard = DashboardProvider();
    await dashboard.load();
    expect(dashboard.backupDue, isTrue);
    await service.markBackedUp();
    await dashboard.load();
    expect(dashboard.backupDue, isFalse);
  });

  testWidgets('asks before replacing anything', (tester) async {
    final products = ProductProvider();
    await tester.runAsync(() async {
      await only('Before');
      final backup = await service.create(out);
      await service.prepare(from(backup));
      await service.restorePrepared();
      await only('After');
      await products.load();
    });
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: products),
        ChangeNotifierProvider(create: (_) => SaleProvider()),
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
        ChangeNotifierProvider(create: (_) => ReceivableProvider()),
        ChangeNotifierProvider(create: (_) => PayableProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => FamilyProvider()),
        ChangeNotifierProvider(create: (_) => ReserveProvider()),
        ChangeNotifierProvider(create: (_) => AppLock()),
      ],
      child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: BackupSection()))),
    ));
    await settle();
    await tester.tap(find.text('Undo Last Restore'));
    await settle();
    expect(find.textContaining('It replaces everything in the app now: '
        '1 products, 0 sales'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle();
    expect(products.products.single.name, 'AFTER');

    await tester.tap(find.text('Undo Last Restore'));
    await settle();
    await tester.tap(find.text('Replace Everything'));
    await settle();
    expect(products.products.single.name, 'BEFORE');
    expect(find.text('Records restored'), findsOneWidget);
  });
}

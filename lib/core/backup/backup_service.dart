import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../constants.dart';
import '../database/database_helper.dart';

/// Why a file cannot be restored, in words for the user.
class BackupException implements Exception {
  final String message;

  const BackupException(this.message);

  @override
  String toString() => message;
}

/// What a set of records holds, to recognise it by.
class RecordsSummary {
  final int products;
  final int sales;
  final int expenses;
  final DateTime? lastSale;

  const RecordsSummary({
    required this.products,
    required this.sales,
    required this.expenses,
    required this.lastSale,
  });
}

/// Copies all records to a file and brings them back from one. A backup is
/// the database file itself, so it holds everything the app records.
class BackupService {
  static const remindAfter = Duration(days: 7);

  static const _candidateName = 'restore_candidate.db';
  static const _previousName = 'before_restore.db';
  static const _stampName = 'last_backup.txt';

  final _db = DatabaseHelper();

  Future<String> _pathOf(String name) async =>
      join(await getDatabasesPath(), name);

  /// Writes a checked copy of all records into [directory].
  Future<File> create(Directory directory) async {
    final stamp = DateFormat('yyyy-MM-dd_HHmmss').format(DateTime.now());
    final target = join(directory.path, 'timberb_backup_$stamp.db');
    final file = await _db.withClosedFile((path) => File(path).copy(target));
    try {
      await _check(file.path);
    } catch (_) {
      await file.delete();
      rethrow;
    }
    return file;
  }

  /// Notes that a backup was handed over just now.
  Future<void> markBackedUp() async => File(await _pathOf(_stampName))
      .writeAsString(DateTime.now().toIso8601String(), flush: true);

  Future<DateTime?> lastBackup() async {
    try {
      return DateTime.tryParse(
          await File(await _pathOf(_stampName)).readAsString());
    } on FileSystemException {
      return null;
    }
  }

  Future<RecordsSummary> currentSummary() async =>
      _summary(await _db.database);

  /// Copies the file [copyTo] writes, checks it and brings it up to this
  /// version of the app, all without touching the records in use. Throws a
  /// [BackupException] when it cannot be restored.
  Future<RecordsSummary> prepare(
      Future<void> Function(String path) copyTo) async {
    final path = await _pathOf(_candidateName);
    await _deleteDatabase(path);
    try {
      await copyTo(path);
      await _check(path);
      await _db.upgradeFile(path);
      final db = await openDatabase(path, singleInstance: false);
      try {
        return await _summary(db);
      } finally {
        await db.close();
      }
    } catch (e) {
      await _deleteDatabase(path);
      if (e is BackupException) rethrow;
      throw const BackupException('This backup could not be read.');
    }
  }

  /// Forgets the file taken by [prepare].
  Future<void> cancel() async => _deleteDatabase(await _pathOf(_candidateName));

  /// Replaces all records with those taken by [prepare], keeping the ones
  /// replaced for [prepareUndo].
  Future<void> restorePrepared() async {
    final candidate = await _pathOf(_candidateName);
    final previous = await _pathOf(_previousName);
    await _db.withClosedFile((path) async {
      // Copied in full before it takes the place of an earlier one.
      final copy = await File(path).copy('$previous.new');
      await copy.rename(previous);
      for (final suffix in ['-wal', '-shm', '-journal']) {
        final file = File('$path$suffix');
        if (await file.exists()) await file.delete();
      }
      await File(candidate).rename(path);
    });
  }

  /// Whether there are records replaced by a restore to go back to.
  Future<bool> canUndo() async => File(await _pathOf(_previousName)).exists();

  /// Takes the records the last restore replaced, as [prepare] does.
  Future<RecordsSummary> prepareUndo() async {
    final previous = await _pathOf(_previousName);
    return prepare((path) => File(previous).copy(path));
  }

  Future<void> _deleteDatabase(String path) async {
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    }
  }

  /// Throws unless the file at [path] is a whole database of this app, no
  /// newer than this version of it.
  Future<void> _check(String path) async {
    const notABackup =
        BackupException('This file is not a TimberB Management backup.');
    const header = 'SQLite format 3';
    final start = await File(path)
        .openRead(0, header.length)
        .fold<List<int>>([], (all, part) => all..addAll(part));
    if (latin1.decode(start) != header) throw notABackup;

    final Database db;
    try {
      db = await openDatabase(path, singleInstance: false);
    } on DatabaseException {
      throw notABackup;
    }
    try {
      final whole = await db.rawQuery('PRAGMA integrity_check');
      if (whole.length != 1 || whole.single.values.single != 'ok') {
        throw const BackupException('This backup is damaged.');
      }
      final tables = {
        for (final row in await db.query('sqlite_master',
            columns: ['name'], where: "type = 'table'"))
          row['name'],
      };
      final version = await db.getVersion();
      if (version < 1 ||
          !tables.containsAll(['products', 'sales', 'stock_entries'])) {
        throw notABackup;
      }
      if (version > kDbVersion) {
        throw const BackupException(
            'This backup was made by a newer version of the app. Update the '
            'app, then restore it.');
      }
    } on DatabaseException {
      throw const BackupException('This backup is damaged.');
    } finally {
      await db.close();
    }
  }

  static Future<RecordsSummary> _summary(DatabaseExecutor db) async {
    final row = (await db.rawQuery('''
      SELECT (SELECT COUNT(*) FROM products) AS products,
        (SELECT COUNT(*) FROM sales) AS sales,
        (SELECT COUNT(*) FROM expenses)
          + (SELECT COUNT(*) FROM family_expenses) AS expenses,
        (SELECT MAX(date) FROM sales) AS last_sale
    '''))
        .single;
    return RecordsSummary(
      products: row['products'] as int,
      sales: row['sales'] as int,
      expenses: row['expenses'] as int,
      lastSale: DateTime.tryParse(row['last_sale'] as String? ?? ''),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;
import '../database/database_helper.dart';
import '../models/asset.dart';

class AssetProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Asset> _assets = [];
  bool _loading = false;
  String? _error;

  List<Asset> get assets => _assets;
  bool get loading => _loading;
  String? get error => _error;

  List<Asset> get activeAssets =>
      _assets.where((a) => a.isActive).toList();

  /// What the active assets are worth today, depreciated where they have a
  /// rate.
  double get totalCurrentValue =>
      activeAssets.fold(0, (sum, a) => sum + a.value);

  double get totalPurchaseCost =>
      activeAssets.fold(0, (sum, a) => sum + a.purchaseCost);

  Map<String, double> get valueByCategory {
    final map = <String, double>{};
    for (final a in activeAssets) {
      map[a.category] = (map[a.category] ?? 0) + a.value;
    }
    return map;
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _assets = await _db.getAssets();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  /// Registers [asset], taking its cash, MoMo and bank parts out of the
  /// accounts ([accountIds] picks one per method, else the first of it). An
  /// asset with no parts, such as one the business already had, touches no
  /// account.
  Future<bool> addAsset(
    Asset asset, {
    Map<String, int> accountIds = const {},
  }) async {
    try {
      _checkParts(asset);
      final dbRaw = await _db.database;
      final id = await dbRaw.transaction((txn) async {
        final id = await txn.insert('assets', asset.toMap());
        await _payFromAccounts(txn, asset.copyWith(id: id), accountIds);
        return id;
      });
      _assets.insert(0, asset.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Updates [asset], replacing what its purchase took out of the accounts
  /// with its new parts. Money from selling it stays where it went.
  Future<bool> updateAsset(
    Asset asset, {
    Map<String, int> accountIds = const {},
  }) async {
    try {
      _checkParts(asset);
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await DatabaseHelper.reverseAssetPayments(txn, asset.id!,
            purchaseOnly: true);
        await txn.update('assets', asset.toMap(),
            where: 'id = ?', whereArgs: [asset.id]);
        await _payFromAccounts(txn, asset, accountIds);
      });
      _replace(asset);
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Deletes the asset, putting its purchase money back into the accounts
  /// and taking out any money its sale brought in.
  Future<bool> deleteAsset(int id) async {
    try {
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await DatabaseHelper.reverseAssetPayments(txn, id);
        await txn.delete('assets', where: 'id = ?', whereArgs: [id]);
      });
      _assets.removeWhere((a) => a.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Marks the asset sold for [saleAmount], depositing the [cash], [momo]
  /// and [bank] parts received into the accounts. With no parts, the money
  /// went to no account.
  Future<bool> markSold(
    int id,
    double saleAmount, {
    double cash = 0,
    double momo = 0,
    double bank = 0,
    Map<String, int> accountIds = const {},
    DateTime? date,
  }) async {
    final idx = _assets.indexWhere((a) => a.id == id);
    if (idx == -1) return false;
    final sold = _assets[idx].copyWith(status: 'sold', currentValue: saleAmount);
    try {
      if (cash < 0 ||
          momo < 0 ||
          bank < 0 ||
          cash + momo + bank > saleAmount + 0.005) {
        throw ArgumentError('Received more than the sale amount');
      }
      final dbRaw = await _db.database;
      await dbRaw.transaction((txn) async {
        await txn.update('assets', sold.toMap(),
            where: 'id = ?', whereArgs: [id]);
        for (final (type, part) in [
          ('cash', cash),
          ('momo', momo),
          ('bank', bank),
        ]) {
          if (part <= 0) continue;
          await DatabaseHelper.depositPayment(
            txn,
            type: type,
            accountId: accountIds[type],
            amount: part,
            date: date ?? DateTime.now(),
            note: 'Asset sold: ${sold.name}',
            assetId: id,
          );
        }
      });
      _replace(sold);
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> markDisposed(int id) async {
    final idx = _assets.indexWhere((a) => a.id == id);
    if (idx == -1) return false;
    final disposed =
        _assets[idx].copyWith(status: 'disposed', currentValue: 0);
    try {
      await _db.updateAsset(disposed);
      _replace(disposed);
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  void _replace(Asset asset) {
    final idx = _assets.indexWhere((a) => a.id == asset.id);
    if (idx != -1) _assets[idx] = asset;
    notifyListeners();
  }

  static void _checkParts(Asset a) {
    if (a.cashAmount < 0 ||
        a.momoAmount < 0 ||
        a.bankAmount < 0 ||
        a.cashAmount + a.momoAmount + a.bankAmount > a.purchaseCost + 0.005) {
      throw ArgumentError('Paid more than the purchase cost');
    }
  }

  static Future<void> _payFromAccounts(
      DatabaseExecutor txn, Asset a, Map<String, int> accountIds) async {
    for (final (type, part) in [
      ('cash', a.cashAmount),
      ('momo', a.momoAmount),
      ('bank', a.bankAmount),
    ]) {
      if (part <= 0) continue;
      await DatabaseHelper.depositPayment(
        txn,
        type: type,
        accountId: accountIds[type],
        amount: part,
        date: a.purchaseDate,
        note: 'Asset bought: ${a.name}',
        withdraw: true,
        assetId: a.id,
      );
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

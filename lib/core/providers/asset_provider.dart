import 'package:flutter/foundation.dart';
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

  double get totalCurrentValue =>
      activeAssets.fold(0, (sum, a) => sum + a.currentValue);

  double get totalPurchaseCost =>
      activeAssets.fold(0, (sum, a) => sum + a.purchaseCost);

  Map<String, double> get valueByCategory {
    final map = <String, double>{};
    for (final a in activeAssets) {
      map[a.category] = (map[a.category] ?? 0) + a.currentValue;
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

  Future<bool> addAsset(Asset asset) async {
    try {
      final id = await _db.insertAsset(asset);
      _assets.insert(0, asset.copyWith(id: id));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateAsset(Asset asset) async {
    try {
      await _db.updateAsset(asset);
      final idx = _assets.indexWhere((a) => a.id == asset.id);
      if (idx != -1) _assets[idx] = asset;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteAsset(int id) async {
    try {
      await _db.deleteAsset(id);
      _assets.removeWhere((a) => a.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> markSold(int id, double saleAmount) async {
    final idx = _assets.indexWhere((a) => a.id == id);
    if (idx == -1) return false;
    return updateAsset(
      _assets[idx].copyWith(status: 'sold', currentValue: saleAmount),
    );
  }

  Future<bool> markDisposed(int id) async {
    final idx = _assets.indexWhere((a) => a.id == id);
    if (idx == -1) return false;
    return updateAsset(
      _assets[idx].copyWith(status: 'disposed', currentValue: 0),
    );
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

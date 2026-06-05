import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/product.dart';
import '../models/stock_entry.dart';

class ProductProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  List<Product> _products = [];
  bool _loading = false;
  String? _error;

  List<Product> get products => _products;
  bool get loading => _loading;
  String? get error => _error;

  List<Product> get activeProducts =>
      _products.where((p) => p.isActive).toList();

  List<Product> get lowStockProducts =>
      _products.where((p) => p.isActive && p.isLowStock).toList();

  double get totalStockValue =>
      _products.fold(0, (sum, p) => sum + p.stockValue);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _products = await _db.getProducts();
    } catch (e) {
      _error = e.toString();
    }
    _loading = false;
    notifyListeners();
  }

  Future<bool> addProduct(Product product) async {
    try {
      final id = await _db.insertProduct(product);
      _products.add(product.copyWith(id: id));
      _products.sort((a, b) => a.name.compareTo(b.name));
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateProduct(Product product) async {
    try {
      await _db.updateProduct(product);
      final idx = _products.indexWhere((p) => p.id == product.id);
      if (idx != -1) _products[idx] = product;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> toggleStatus(Product product) async {
    final updated = product.copyWith(
      status: product.isActive ? 'inactive' : 'active',
    );
    return updateProduct(updated);
  }

  Future<bool> restock({
    required int productId,
    required int quantity,
    required double purchasePrice,
    DateTime? date,
  }) async {
    try {
      final product = _products.firstWhere((p) => p.id == productId);
      final entry = StockEntry(
        productId: productId,
        productName: product.name,
        date: date ?? DateTime.now(),
        quantity: quantity,
        purchasePrice: purchasePrice,
        totalCost: quantity * purchasePrice,
      );
      await _db.insertStockEntry(entry);
      await _db.adjustProductStock(productId, quantity);
      final idx = _products.indexWhere((p) => p.id == productId);
      if (idx != -1) {
        _products[idx] = _products[idx].copyWith(
          quantityInPieces: _products[idx].quantityInPieces + quantity,
        );
      }
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteProduct(int id) async {
    try {
      await _db.deleteProduct(id);
      _products.removeWhere((p) => p.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<List<StockEntry>> getStockHistory(int productId) async {
    return _db.getStockEntries(productId: productId);
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

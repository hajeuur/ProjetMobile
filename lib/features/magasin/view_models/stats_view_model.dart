import 'package:flutter/foundation.dart';

import '../data/dao/store_price_dao.dart';
import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../ports/product_reader.dart';
import '../services/store_service.dart';

/// Price history series for a single store and selected product.
class StorePriceSeries {
  const StorePriceSeries({required this.store, required this.points});

  final Store store;
  final List<PricePoint> points;
}

/// ViewModel for [StatsScreen].
class StatsViewModel extends ChangeNotifier {
  StatsViewModel({required this._storeService, this.userId = 1});

  final StoreService _storeService;
  final int userId;

  List<Store> _allStores = const [];
  List<Store> _mostVisitedStores = const [];
  List<ProductSummary> _products = const [];
  int? _selectedProductId;
  List<StorePriceSeries> _priceSeries = const [];
  bool _isLoading = false;
  String? _errorMessage;

  List<Store> get mostVisitedStores => _mostVisitedStores;
  List<ProductSummary> get products => _products;
  int? get selectedProductId => _selectedProductId;
  List<StorePriceSeries> get priceSeries => _priceSeries;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> loadStats() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final stores = await _storeService.getStores(userId);
      _allStores = stores;

      final visited = stores.where((s) => s.visitCount > 0).toList()
        ..sort((a, b) {
          final cmp = b.visitCount.compareTo(a.visitCount);
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      _mostVisitedStores = visited.take(6).toList();

      _products = await _storeService.searchProducts('');
      if (_products.isNotEmpty) {
        final hasSelected = _products.any((p) => p.id == _selectedProductId);
        if (!hasSelected) {
          _selectedProductId = _products.first.id;
        }
        await _loadPriceSeriesForSelectedProduct();
      } else {
        _selectedProductId = null;
        _priceSeries = const [];
      }
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> selectProduct(int productId) async {
    if (_selectedProductId == productId) return;
    _selectedProductId = productId;
    _isLoading = true;
    notifyListeners();
    try {
      await _loadPriceSeriesForSelectedProduct();
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadPriceSeriesForSelectedProduct() async {
    final productId = _selectedProductId;
    if (productId == null) {
      _priceSeries = const [];
      return;
    }

    final series = <StorePriceSeries>[];
    for (final store in _allStores) {
      final storeId = store.id;
      if (storeId == null) continue;
      final history = await _storeService.getPriceHistory(storeId, productId);
      if (history.isEmpty) continue;
      final sorted = List<PricePoint>.from(history)
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      series.add(StorePriceSeries(store: store, points: sorted));
    }
    _priceSeries = series;
  }
}

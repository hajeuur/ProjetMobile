import 'package:flutter/foundation.dart';

import '../l10n/magasin_strings.dart';
import '../models/store_price.dart';
import '../ports/product_reader.dart';
import '../services/store_service.dart';

/// ViewModel for [PriceRecordsScreen].
class PriceRecordsViewModel extends ChangeNotifier {
  PriceRecordsViewModel({required this._storeService, required this.storeId});

  final StoreService _storeService;
  final int storeId;

  List<StorePrice> _prices = const [];
  Map<int, ProductSummary> _productsById = const {};
  bool _isLoading = false;
  String? _errorMessage;

  List<StorePrice> get prices => _prices;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  String productNameFor(int productId) =>
      _productsById[productId]?.name ?? 'Produit #$productId';

  ProductSummary? productFor(int productId) => _productsById[productId];

  Future<void> loadPrices() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _prices = await _storeService.getStorePrices(storeId);
      final ids = _prices.map((p) => p.productId).toSet().toList();
      if (ids.isNotEmpty) {
        final summaries = await _storeService.getProductsByIds(ids);
        _productsById = {for (final p in summaries) p.id: p};
      } else {
        _productsById = const {};
      }
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<List<ProductSummary>> searchProducts(String query) =>
      _storeService.searchProducts(query);

  Future<bool> recordPrice({
    required int productId,
    required double price,
  }) async {
    try {
      await _storeService.recordPrice(
        StorePrice(
          storeId: storeId,
          productId: productId,
          price: price,
          recordedAt: DateTime.now().toIso8601String(),
        ),
      );
      await loadPrices();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool> updatePrice(StorePrice existing, double newPrice) async {
    try {
      await _storeService.updatePrice(
        existing.copyWith(
          price: newPrice,
          recordedAt: DateTime.now().toIso8601String(),
        ),
      );
      await loadPrices();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deletePrice(int priceId) async {
    try {
      await _storeService.deletePrice(priceId);
      await loadPrices();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }
}

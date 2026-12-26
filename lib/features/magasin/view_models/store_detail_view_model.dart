import 'package:flutter/foundation.dart';

import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../services/store_service.dart';

/// ViewModel for [StoreDetailScreen].
class StoreDetailViewModel extends ChangeNotifier {
  StoreDetailViewModel({
    required this._storeService,
    required this.storeId,
    this.userId = 1,
  });

  final StoreService _storeService;
  final int storeId;
  final int userId;

  Store? _store;
  int _aisleCount = 0;
  int _priceCount = 0;
  bool _isLoading = false;
  String? _errorMessage;

  Store? get store => _store;
  int get aisleCount => _aisleCount;
  int get priceCount => _priceCount;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> load() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _store = await _storeService.getStoreById(storeId, userId);
      if (_store != null) {
        final aisles = await _storeService.getAisleOrder(storeId);
        final prices = await _storeService.getStorePrices(storeId);
        _aisleCount = aisles.length;
        _priceCount = prices.length;
      }
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateStore(Store updated) async {
    try {
      await _storeService.updateStore(updated);
      await load();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool?> toggleFavorite() async {
    try {
      final isFav = await _storeService.toggleFavorite(storeId, userId);
      await load();
      return isFav;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return null;
    }
  }

  Future<bool> deleteStore() async {
    try {
      await _storeService.deleteStore(storeId, userId);
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }
}

import 'package:flutter/foundation.dart';

import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../services/store_service.dart';

/// ViewModel for [StoreMapScreen].
class StoreMapViewModel extends ChangeNotifier {
  StoreMapViewModel({required this._storeService, this.userId = 1});

  final StoreService _storeService;
  final int userId;

  List<Store> _stores = const [];
  Store? _selectedStore;
  bool _isLoading = false;
  String? _errorMessage;

  List<Store> get stores => _stores;
  Store? get selectedStore => _selectedStore;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> loadStores() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _stores = await _storeService.getStores(userId);
      if (_selectedStore != null) {
        _selectedStore = _stores
            .where((s) => s.id == _selectedStore!.id)
            .firstOrNull;
      }
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void selectStore(Store? store) {
    _selectedStore = store;
    notifyListeners();
  }

  Future<bool> createStoreFromMap(Store store) async {
    try {
      final created = await _storeService.createStore(store);
      await loadStores();
      _selectedStore = created;
      notifyListeners();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }
}

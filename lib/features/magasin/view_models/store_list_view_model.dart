import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../services/store_service.dart';
import '../utils/basket_ranker.dart';
import '../utils/geo_math.dart';

/// Sort modes for [StoreListViewModel].
enum StoreSortOption { name, distance, averageBasket }

/// ViewModel for [StoreListScreen].
class StoreListViewModel extends ChangeNotifier {
  StoreListViewModel({
    required this._storeService,
    int userId = 1,
    int Function()? currentUserId,
    Future<GeoPoint?> Function()? positionProvider,
  }) : _currentUserId = currentUserId ?? (() => userId),
       _positionProvider = positionProvider ?? _defaultPositionProvider;

  final StoreService _storeService;
  final int Function() _currentUserId;

  /// Logged-in user, read on every call so an account switch is followed.
  int get userId => _currentUserId();
  final Future<GeoPoint?> Function() _positionProvider;

  List<Store> _stores = const [];
  String _query = '';
  StoreType? _selectedType;
  StoreSortOption _sortOption = StoreSortOption.name;
  GeoPoint? _userPosition;
  Map<int, double> _distanceMetersByStoreId = const {};
  Map<int, double> _basketCostByStoreId = const {};
  bool _isLoading = false;
  String? _errorMessage;

  List<Store> get stores => _stores;
  String get query => _query;
  StoreType? get selectedType => _selectedType;
  StoreSortOption get sortOption => _sortOption;
  GeoPoint? get userPosition => _userPosition;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  double? distanceMetersFor(int? storeId) =>
      storeId == null ? null : _distanceMetersByStoreId[storeId];

  double? basketCostFor(int? storeId) =>
      storeId == null ? null : _basketCostByStoreId[storeId];

  static Future<GeoPoint?> _defaultPositionProvider() async {
    try {
      final pos = await Geolocator.getLastKnownPosition();
      if (pos != null) {
        return GeoPoint(latitude: pos.latitude, longitude: pos.longitude);
      }
    } catch (_) {
      // Ignore permission/platform errors — distance stays unknown.
    }
    return null;
  }

  Future<void> loadStores() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final loaded = await _storeService.getStores(
        userId,
        query: _query.trim().isEmpty ? null : _query.trim(),
        type: _selectedType,
      );
      _stores = List<Store>.from(loaded);
      await _applySort();
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> setSortOption(StoreSortOption option) async {
    if (_sortOption == option) return;
    _sortOption = option;
    _isLoading = true;
    notifyListeners();
    try {
      await _applySort();
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _applySort() async {
    switch (_sortOption) {
      case StoreSortOption.name:
        _stores.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case StoreSortOption.distance:
        _userPosition ??= await _positionProvider();
        if (_userPosition == null) {
          _distanceMetersByStoreId = const {};
          _stores.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
          return;
        }
        final pos = _userPosition!;
        final distances = <int, double>{};
        for (final s in _stores) {
          if (s.id != null) {
            distances[s.id!] = GeoMath.haversineDistanceMeters(
              pos.latitude,
              pos.longitude,
              s.latitude,
              s.longitude,
            );
          }
        }
        _distanceMetersByStoreId = distances;
        _stores.sort((a, b) {
          final da = a.id != null ? distances[a.id!] : null;
          final db = b.id != null ? distances[b.id!] : null;
          if (da == null && db == null) {
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
          if (da == null) return 1;
          if (db == null) return -1;
          final cmp = da.compareTo(db);
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      case StoreSortOption.averageBasket:
        final rankings = await _storeService.rankStoresForBasket(
          userId,
          userPosition: _userPosition,
        );
        final costs = <int, double>{};
        for (final r in rankings) {
          final hasExactPrice = r.pricedItems.any(
            (p) => p.status == BasketPriceStatus.exact,
          );
          if (r.store.id != null && hasExactPrice) {
            costs[r.store.id!] = r.itemsCost;
          }
        }
        _basketCostByStoreId = costs;
        _stores.sort((a, b) {
          final ca = a.id != null ? costs[a.id!] : null;
          final cb = b.id != null ? costs[b.id!] : null;
          if (ca == null && cb == null) {
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
          if (ca == null) return 1;
          if (cb == null) return -1;
          final cmp = ca.compareTo(cb);
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    }
  }

  Future<void> setQuery(String value) async {
    if (_query == value) return;
    _query = value;
    await loadStores();
  }

  Future<void> setTypeFilter(StoreType? type) async {
    if (_selectedType == type) return;
    _selectedType = type;
    await loadStores();
  }

  Future<bool> createStore(Store store) async {
    try {
      await _storeService.createStore(store);
      await loadStores();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateStore(Store store) async {
    try {
      await _storeService.updateStore(store);
      await loadStores();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteStore(int storeId) async {
    try {
      await _storeService.deleteStore(storeId, userId);
      await loadStores();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool?> toggleFavorite(int storeId) async {
    try {
      final isFav = await _storeService.toggleFavorite(storeId, userId);
      await loadStores();
      return isFav;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return null;
    }
  }
}

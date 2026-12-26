import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../l10n/magasin_strings.dart';
import '../services/store_service.dart';
import '../utils/basket_ranker.dart';

/// Optional GPS provider for [BasketComparatorViewModel], injectable in tests.
typedef CurrentPositionProvider = Future<GeoPoint?> Function();

/// ViewModel for Screen 6 (Basket Comparator).
class BasketComparatorViewModel extends ChangeNotifier {
  BasketComparatorViewModel({
    required this._storeService,
    required this.userId,
    CurrentPositionProvider? positionProvider,
    double initialTravelCoefficient =
        BasketRanker.defaultTravelCoefficientDtPerKm,
  }) : _positionProvider = positionProvider ?? _defaultPositionProvider,
       _travelCoefficientDtPerKm = initialTravelCoefficient;

  final StoreService _storeService;
  final int userId;
  final CurrentPositionProvider _positionProvider;

  double _travelCoefficientDtPerKm;
  GeoPoint? _userPosition;
  List<RankedStore> _rankedStores = const [];
  int _basketItemCount = 0;
  bool _isLoading = false;
  String? _errorMessage;
  bool _disposed = false;

  // ── Getters ────────────────────────────────────────────────────────────────

  double get travelCoefficientDtPerKm => _travelCoefficientDtPerKm;
  GeoPoint? get userPosition => _userPosition;
  bool get hasGps => _userPosition != null;
  List<RankedStore> get rankedStores => _rankedStores;
  RankedStore? get winner => _rankedStores.isEmpty ? null : _rankedStores.first;
  int get basketItemCount => _basketItemCount;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  // ── Actions ────────────────────────────────────────────────────────────────

  Future<void> load({bool refreshGps = true}) async {
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      if (refreshGps) {
        _userPosition = await _positionProvider();
      }
      final items = await _storeService.getActiveShoppingList(userId);
      _basketItemCount = items.where((i) => !i.isChecked).length;
      _rankedStores = await _storeService.rankStoresForBasket(
        userId,
        userPosition: _userPosition,
        travelCoefficientDtPerKm: _travelCoefficientDtPerKm,
      );
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> setTravelCoefficient(double value) async {
    if (value < 0) return;
    _travelCoefficientDtPerKm = value;
    await load(refreshGps: false);
  }

  static Future<GeoPoint?> _defaultPositionProvider() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return null;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final pos = await Geolocator.getLastKnownPosition();
      if (pos != null) {
        return GeoPoint(latitude: pos.latitude, longitude: pos.longitude);
      }
      final current = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 5),
        ),
      );
      return GeoPoint(latitude: current.latitude, longitude: current.longitude);
    } catch (_) {
      return null;
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

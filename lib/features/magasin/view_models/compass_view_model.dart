import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../models/store.dart';
import '../services/store_service.dart';
import '../utils/geo_math.dart';

/// Target selection mode for the store compass.
enum CompassTargetMode { nearest, mostProfitable, specific }

/// Optional hook for P8 (optimal store algorithm) to resolve the most
/// profitable store for the current shopping list.
typedef MostProfitableStoreResolver = Future<Store?> Function(
  List<Store> stores,
);

/// ViewModel for Screen 7 (Compass).
///
/// Subscribes to GPS and magnetometer streams only while [startListening] is
/// active (screen visible) and cancels all subscriptions in [stopListening]
/// and [dispose].
class CompassViewModel extends ChangeNotifier {
  CompassViewModel({
    required StoreService storeService,
    required this.userId,
    int? initialStoreId,
    MostProfitableStoreResolver? mostProfitableResolver,
  }) : _storeService = storeService,
       _mostProfitableResolver = mostProfitableResolver {
    if (initialStoreId != null) {
      _targetMode = CompassTargetMode.specific;
      _selectedStoreId = initialStoreId;
    }
  }

  final StoreService _storeService;
  final int userId;
  final MostProfitableStoreResolver? _mostProfitableResolver;

  List<Store> _stores = const [];
  CompassTargetMode _targetMode = CompassTargetMode.nearest;
  int? _selectedStoreId;
  Store? _mostProfitableStore;

  double? _userLat;
  double? _userLon;
  double? _filteredHeadingDeg;
  bool _isMagneticUnstable = false;
  bool _magnetometerUnavailable = false;

  bool _isLoading = false;
  bool _isListening = false;
  bool _locationServiceDisabled = false;
  LocationPermission _permission = LocationPermission.denied;
  String? _errorMessage;
  bool _disposed = false;

  StreamSubscription<Position>? _positionSub;
  StreamSubscription<MagnetometerEvent>? _magnetometerSub;

  // ── Getters ───────────────────────────────────────────────────────────────

  List<Store> get stores => _stores;
  CompassTargetMode get targetMode => _targetMode;
  int? get selectedStoreId => _selectedStoreId;
  bool get isLoading => _isLoading;
  bool get isListening => _isListening;
  bool get isMagneticUnstable => _isMagneticUnstable;
  bool get magnetometerUnavailable => _magnetometerUnavailable;
  bool get locationServiceDisabled => _locationServiceDisabled;
  LocationPermission get permission => _permission;
  String? get errorMessage => _errorMessage;
  bool get hasPosition => _userLat != null && _userLon != null;
  bool get usesMostProfitableFallback =>
      _targetMode == CompassTargetMode.mostProfitable &&
      _mostProfitableResolver == null;

  bool get isPermissionGranted =>
      _permission == LocationPermission.whileInUse ||
      _permission == LocationPermission.always;

  bool get isPermanentlyDenied =>
      _permission == LocationPermission.deniedForever;

  /// Currently targeted store according to [_targetMode].
  Store? get targetStore {
    if (_stores.isEmpty) return null;
    switch (_targetMode) {
      case CompassTargetMode.nearest:
        if (_userLat == null || _userLon == null) {
          return _stores.first;
        }
        Store best = _stores.first;
        double bestDist = double.infinity;
        for (final store in _stores) {
          final d = GeoMath.haversineDistanceMeters(
            _userLat!,
            _userLon!,
            store.latitude,
            store.longitude,
          );
          if (d < bestDist) {
            bestDist = d;
            best = store;
          }
        }
        return best;

      case CompassTargetMode.mostProfitable:
        if (_mostProfitableStore != null) return _mostProfitableStore;
        for (final store in _stores) {
          if (store.isFavorite) return store;
        }
        return _stores.first;

      case CompassTargetMode.specific:
        if (_selectedStoreId != null) {
          for (final store in _stores) {
            if (store.id == _selectedStoreId) return store;
          }
        }
        return _stores.first;
    }
  }

  /// Distance in meters to [targetStore], or `null` if GPS/store unavailable.
  double? get distanceMeters {
    final target = targetStore;
    if (target == null || _userLat == null || _userLon == null) return null;
    return GeoMath.haversineDistanceMeters(
      _userLat!,
      _userLon!,
      target.latitude,
      target.longitude,
    );
  }

  String? get formattedDistance {
    final d = distanceMeters;
    return d == null ? null : GeoMath.formatDistance(d);
  }

  /// True bearing from user to [targetStore] in `[0, 360)`.
  double? get bearingDegrees {
    final target = targetStore;
    if (target == null || _userLat == null || _userLon == null) return null;
    return GeoMath.bearingDegrees(
      _userLat!,
      _userLon!,
      target.latitude,
      target.longitude,
    );
  }

  double? get headingDegrees => _filteredHeadingDeg;

  /// Arrow rotation in radians relative to device heading.
  double get arrowAngleRadians {
    final bearing = bearingDegrees;
    if (bearing == null) return 0.0;
    return GeoMath.relativeArrowAngleRadians(
      bearing,
      _filteredHeadingDeg ?? 0.0,
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> loadStores() async {
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      _stores = await _storeService.getStores(userId);
      if (_selectedStoreId == null && _stores.isNotEmpty) {
        _selectedStoreId = _stores.first.id;
      }
      if (_targetMode == CompassTargetMode.mostProfitable &&
          _mostProfitableResolver != null) {
        _mostProfitableStore = await _mostProfitableResolver(_stores);
      }
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> setTargetMode(CompassTargetMode mode) async {
    if (_targetMode == mode) return;
    _targetMode = mode;
    if (mode == CompassTargetMode.mostProfitable &&
        _mostProfitableResolver != null &&
        _stores.isNotEmpty) {
      _mostProfitableStore = await _mostProfitableResolver(_stores);
    }
    _safeNotify();
  }

  void selectStore(int storeId) {
    _selectedStoreId = storeId;
    _targetMode = CompassTargetMode.specific;
    _safeNotify();
  }

  /// Requests location permission (if needed) and starts GPS + magnetometer
  /// streams. Safe to call repeatedly; no-op if already listening.
  Future<void> startListening({bool requestIfDenied = false}) async {
    if (_disposed || _isListening) return;

    _locationServiceDisabled = !await Geolocator.isLocationServiceEnabled();
    if (_locationServiceDisabled) {
      _safeNotify();
      return;
    }

    _permission = await Geolocator.checkPermission();
    if (_permission == LocationPermission.denied && requestIfDenied) {
      _permission = await Geolocator.requestPermission();
    }

    if (!isPermissionGranted) {
      _safeNotify();
      return;
    }

    _isListening = true;
    _magnetometerUnavailable = false;
    _safeNotify();

    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && !_disposed) {
        _userLat = lastKnown.latitude;
        _userLon = lastKnown.longitude;
        _safeNotify();
      }
    } catch (_) {
      // Ignore if last-known position is unavailable.
    }

    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
          ),
        ).listen(
          (pos) {
            if (_disposed) return;
            _userLat = pos.latitude;
            _userLon = pos.longitude;
            _safeNotify();
          },
          onError: (_) {
            // Keep last known position; do not crash UI.
          },
        );

    try {
      _magnetometerSub =
          magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval)
              .listen(
                (event) {
                  if (_disposed) return;
                  final rawHeading = GeoMath.magnetometerHeadingDegrees(
                    event.x,
                    event.y,
                  );
                  _filteredHeadingDeg = GeoMath.lowPassFilterAngleDegrees(
                    _filteredHeadingDeg,
                    rawHeading,
                    alpha: 0.2,
                  );
                  _isMagneticUnstable = GeoMath.isMagneticSignalUnstable(
                    event.x,
                    event.y,
                    event.z,
                  );
                  _safeNotify();
                },
                onError: (_) {
                  if (_disposed) return;
                  _magnetometerUnavailable = true;
                  _safeNotify();
                },
              );
    } catch (_) {
      _magnetometerUnavailable = true;
      _safeNotify();
    }
  }

  /// Stops GPS and magnetometer streams immediately.
  Future<void> stopListening() async {
    _isListening = false;
    await _positionSub?.cancel();
    _positionSub = null;
    await _magnetometerSub?.cancel();
    _magnetometerSub = null;
  }

  Future<void> openAppSettings() => Geolocator.openAppSettings();
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _positionSub?.cancel();
    _magnetometerSub?.cancel();
    super.dispose();
  }
}

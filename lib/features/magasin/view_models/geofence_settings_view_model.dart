import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/geofence_manager.dart';
import '../services/store_service.dart';

/// Permission state exposed to the UI.
enum GeofencePermissionState {
  /// Not yet requested.
  unknown,

  /// Foreground location granted; waiting for background grant (Android 10+).
  foregroundOnly,

  /// Both foreground + background granted (or Android < 10).
  granted,

  /// User permanently denied a required permission.
  permanentlyDenied,

  /// User denied the permission (can ask again).
  denied,
}

const _kPrefKey = 'magasin_geofence_enabled';

/// ViewModel for the geofence settings screen.
///
/// Responsibilities:
/// - Persist the user's enabled/disabled preference.
/// - Drive the permission request flow.
/// - Start / stop [GeofenceManager] accordingly.
class GeofenceSettingsViewModel extends ChangeNotifier {
  GeofenceSettingsViewModel({
    required StoreService storeService,
    int userId = 1,
    int Function()? currentUserId,
    required GeofenceManager geofenceManager,
    SharedPreferences? prefs,
  }) : _storeService = storeService,
       _currentUserId = currentUserId ?? (() => userId),
       _geofenceManager = geofenceManager,
       _prefs = prefs;

  final StoreService _storeService;
  final int Function() _currentUserId;
  int get _userId => _currentUserId();
  final GeofenceManager _geofenceManager;
  SharedPreferences? _prefs;

  bool _enabled = false;
  GeofencePermissionState _permissionState = GeofencePermissionState.unknown;
  bool _loading = false;
  String? _error;

  bool get enabled => _enabled;
  GeofencePermissionState get permissionState => _permissionState;
  bool get loading => _loading;
  String? get error => _error;
  bool get isRunning => _geofenceManager.isRunning;

  /// Load persisted preference and start the service if previously enabled.
  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    _enabled = _prefs!.getBool(_kPrefKey) ?? false;
    notifyListeners();

    if (_enabled) {
      await _checkPermissionsAndStart(requestIfMissing: false);
    }
  }

  /// Toggle geofencing on/off. Requests permissions when enabling.
  Future<void> syncUser() async {
    // An account has just logged in: drop the previous account's geofences
    // and, if alerts are enabled, register this account's stores.
    await _geofenceManager.stop();
    await init();
  }

  /// Logged out: no alert may fire for the previous account.
  Future<void> suspend() => _geofenceManager.stop();

  Future<void> setEnabled(bool value) async {
    if (value == _enabled) return;
    _enabled = value;
    await _prefs?.setBool(_kPrefKey, value);
    notifyListeners();

    if (value) {
      await _checkPermissionsAndStart(requestIfMissing: true);
    } else {
      await _geofenceManager.stop();
      notifyListeners();
    }
  }

  /// Call this when the store list has changed (e.g. after CRUD).
  Future<void> refreshGeofences() async {
    if (!_enabled || !_geofenceManager.isRunning) return;
    final stores = await _storeService.getStores(_userId);
    await _geofenceManager.updateStores(stores);
  }

  // ── Permissions ──────────────────────────────────────────────────────────

  Future<void> _checkPermissionsAndStart({
    required bool requestIfMissing,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final granted = await _ensureLocationPermissions(
        requestIfMissing: requestIfMissing,
      );

      if (!granted) {
        _loading = false;
        notifyListeners();
        return;
      }

      final userId = _userId;
      final stores = await _storeService.getStores(userId);
      _geofenceManager.setUser(userId);
      await _geofenceManager.start(stores);
    } catch (e) {
      _error = e.toString();
      _enabled = false;
      await _prefs?.setBool(_kPrefKey, false);
    }

    _loading = false;
    notifyListeners();
  }

  /// Returns `true` if we have all required location permissions.
  Future<bool> _ensureLocationPermissions({
    required bool requestIfMissing,
  }) async {
    // 1. Check if location service is enabled.
    if (!await Geolocator.isLocationServiceEnabled()) {
      _permissionState = GeofencePermissionState.denied;
      _error = 'location_service_disabled';
      notifyListeners();
      return false;
    }

    // 2. Foreground permission.
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      if (!requestIfMissing) {
        _permissionState = GeofencePermissionState.denied;
        notifyListeners();
        return false;
      }
      perm = await Geolocator.requestPermission();
    }

    if (perm == LocationPermission.deniedForever) {
      _permissionState = GeofencePermissionState.permanentlyDenied;
      notifyListeners();
      return false;
    }

    if (perm == LocationPermission.denied) {
      _permissionState = GeofencePermissionState.denied;
      notifyListeners();
      return false;
    }

    // 3. Background permission (Android 10+).
    if (perm != LocationPermission.always) {
      if (!requestIfMissing) {
        _permissionState = GeofencePermissionState.foregroundOnly;
        notifyListeners();
        return false;
      }
      perm = await Geolocator.requestPermission();
      if (perm != LocationPermission.always) {
        _permissionState = GeofencePermissionState.foregroundOnly;
        // Foreground-only: geofencing unreliable in background, but let user decide.
        notifyListeners();
        // Allow start with foreground-only (service may not fire when app killed).
        _error = 'background_location_foreground_only';
      }
    }

    _permissionState = perm == LocationPermission.always
        ? GeofencePermissionState.granted
        : GeofencePermissionState.foregroundOnly;
    notifyListeners();
    return true;
  }
}

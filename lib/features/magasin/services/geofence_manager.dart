import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geofence_service/geofence_service.dart';

import '../models/store.dart';
import '../ports/shopping_list_reader.dart';

/// Notification channel used for all geofence alerts.
const _kChannelId = 'magasin_geofence';
const _kChannelName = 'Alertes magasins';
const _kChannelDesc =
    'Notification lorsque vous passez à proximité d\'un magasin.';

/// One notification per store per [_kDebounceDuration].
const _kDebounceDuration = Duration(hours: 1);

/// Top-level geofence callback required by [GeofenceService]
/// (must not be a closure — the service runs it in a separate isolate context).
///
/// We dispatch the actual work through the singleton [GeofenceManager].
@pragma('vm:entry-point')
Future<void> _onGeofenceStatusChanged(
  Geofence geofence,
  GeofenceRadius geofenceRadius,
  GeofenceStatus status,
  Location location,
) async {
  if (status == GeofenceStatus.ENTER) {
    await GeofenceManager.instance._onEnter(geofence.id);
  }
}

/// Manages passive geofencing for Gestion 4 — Magasins.
///
/// Responsibilities:
/// - Initialize [FlutterLocalNotificationsPlugin] once.
/// - Start / stop the [GeofenceService] when enabled by the user.
/// - Register one [Geofence] per store using [Store.notificationRadiusM].
/// - On ENTER: query [ShoppingListReader] for the unchecked item count,
///   then fire a local notification.
/// - Debounce: one notification per store per [_kDebounceDuration].
/// - Re-register geofences whenever the store list changes.
class GeofenceManager {
  GeofenceManager._();

  /// The process-level singleton accessed by the top-level callback.
  static final GeofenceManager instance = GeofenceManager._();

  // ── Dependencies (injected via [init]) ────────────────────────────────────

  ShoppingListReader? _shoppingListReader;
  Future<void> Function(int storeId, int userId)? _onStoreVisit;
  int _userId = 1;

  // ── Internals ─────────────────────────────────────────────────────────────

  final _notifications = FlutterLocalNotificationsPlugin();
  bool _notificationsReady = false;

  final _geofenceService = GeofenceService.instance.setup(
    interval: 30000,
    accuracy: 100,
    loiteringDelayMs: 60000,
    statusChangeDelayMs: 10000,
    useActivityRecognition: false,
    allowMockLocations: true, // allow emulator mock locations for testing
    printDevLog: false,
    geofenceRadiusSortType: GeofenceRadiusSortType.DESC,
  );

  bool _running = false;

  /// Tracks the last notification time per geofence key (`store_<id>`).
  final Map<String, DateTime> _lastNotified = {};

  /// Maps geofenceId (`store_<id>`) to database store.id for visit tracking.
  final Map<String, int> _geofenceStoreIds = {};

  /// Maps geofenceId (`store_<id>`) to human-readable store name for notifications.
  final Map<String, String> _geofenceStoreNames = {};

  // ── Public API ────────────────────────────────────────────────────────────

  /// Call once at app startup (before any start/stop calls).
  Future<void> init({
    required ShoppingListReader shoppingListReader,
    required int userId,
    Future<void> Function(int storeId, int userId)? onStoreVisit,
  }) async {
    _shoppingListReader = shoppingListReader;
    _userId = userId;
    _onStoreVisit = onStoreVisit;
    await _initNotifications();
  }

  /// Account that visits and item counts belong to. Switching account also
  /// forgets the debounce history of the previous one.
  void setUser(int userId) {
    if (userId == _userId) return;
    _userId = userId;
    _lastNotified.clear();
  }

  /// Start the geofence service and register [stores].
  Future<void> start(List<Store> stores) async {
    if (_running) await stop();
    if (stores.isEmpty) return;

    final geofences = _buildGeofences(stores);
    if (geofences.isEmpty) return;

    _geofenceService.addGeofenceStatusChangeListener(_onGeofenceStatusChanged);
    await _geofenceService.start(geofences);
    _running = true;
  }

  /// Stop the geofence service and clear all listeners.
  Future<void> stop() async {
    if (!_running) return;
    _geofenceService.removeGeofenceStatusChangeListener(
      _onGeofenceStatusChanged,
    );
    await _geofenceService.stop();
    _running = false;
  }

  /// Re-register geofences with the new [stores] list while running.
  Future<void> updateStores(List<Store> stores) async {
    if (!_running) return;
    await stop();
    await start(stores);
  }

  bool get isRunning => _running;

  // ── Internal helpers ──────────────────────────────────────────────────────

  Future<void> _onEnter(String geofenceId) async {
    // Debounce: skip if already notified/counted within the debounce window.
    final now = DateTime.now();
    final last = _lastNotified[geofenceId];
    if (last != null && now.difference(last) < _kDebounceDuration) return;
    _lastNotified[geofenceId] = now;

    final storeId = _geofenceStoreIds[geofenceId];
    if (storeId != null && _onStoreVisit != null) {
      await _onStoreVisit!(storeId, _userId);
    }

    final reader = _shoppingListReader;
    if (reader == null) return;

    final count = await reader.getUncheckedItemCount(_userId);
    if (count <= 0) return;

    final storeName = _geofenceStoreNames[geofenceId] ?? geofenceId;
    await _showNotification(storeName, count, notificationId: storeId);
  }

  /// Exposed for unit testing ENTER visit counting & debounce without hardware.
  @visibleForTesting
  Future<void> handleEnterForTest(String geofenceId) => _onEnter(geofenceId);

  /// Exposed for unit testing store-to-geofence mapping without starting GPS.
  @visibleForTesting
  void registerStoresForTest(List<Store> stores) {
    _buildGeofences(stores);
  }

  /// Exposed for unit testing visit callback without platform notifications.
  @visibleForTesting
  void setVisitCallbackForTest(
    Future<void> Function(int storeId, int userId)? callback, {
    int userId = 1,
  }) {
    _onStoreVisit = callback;
    _userId = userId;
  }

  Future<void> _showNotification(
    String storeName,
    int itemCount, {
    int? notificationId,
  }) async {
    if (!_notificationsReady) return;

    const androidDetails = AndroidNotificationDetails(
      _kChannelId,
      _kChannelName,
      channelDescription: _kChannelDesc,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      icon: '@mipmap/ic_launcher',
    );
    const details = NotificationDetails(android: androidDetails);

    // Own id range: Gestion 5 uses the same notification plugin.
    final id =
        400000000 + (notificationId ?? storeName.hashCode.abs() % 100000);
    final body = '$itemCount article${itemCount > 1 ? 's' : ''} dans ta liste';

    await _notifications.show(
      id: id,
      title: storeName,
      body: body,
      notificationDetails: details,
    );
  }

  Future<void> _initNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _notifications.initialize(settings: initSettings);

    // Create the notification channel (Android 8+).
    final androidPlugin = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _kChannelId,
        _kChannelName,
        description: _kChannelDesc,
        importance: Importance.defaultImportance,
      ),
    );

    _notificationsReady = true;
  }

  /// Builds a [Geofence] for every store that has valid coordinates.
  List<Geofence> _buildGeofences(List<Store> stores) {
    _geofenceStoreIds.clear();
    _geofenceStoreNames.clear();
    final result = <Geofence>[];
    for (final s in stores) {
      if (s.id == null) continue;
      final key = 'store_${s.id}';
      _geofenceStoreIds[key] = s.id!;
      _geofenceStoreNames[key] = s.name;
      result.add(
        Geofence(
          id: key,
          latitude: s.latitude,
          longitude: s.longitude,
          radius: [
            GeofenceRadius(
              id: 'r_${s.id}',
              length: s.notificationRadiusM.toDouble(),
            ),
          ],
        ),
      );
    }
    return result;
  }
}

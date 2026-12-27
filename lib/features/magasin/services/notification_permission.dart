import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Access to the system permission to show notifications (Android 13+).
/// Behind an interface so tests run without a device.
abstract interface class NotificationPermission {
  Future<bool> isGranted();

  /// Asks the user. Android no longer shows the dialog after two refusals: the
  /// result is then `false` and only the app settings can change it.
  Future<bool> request();
}

class DeviceNotificationPermission implements NotificationPermission {
  AndroidFlutterLocalNotificationsPlugin? get _android =>
      FlutterLocalNotificationsPlugin().resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> isGranted() async =>
      await _android?.areNotificationsEnabled() ?? true;

  @override
  Future<bool> request() async =>
      await _android?.requestNotificationsPermission() ?? true;
}

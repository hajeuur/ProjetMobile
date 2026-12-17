import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logic/sensor_detectors.dart';
import '../services/user_sensor_settings.dart';
import '../services/user_sensors.dart';

/// Écoute les capteurs tant que l'écran de session est ouvert, et s'arrête
/// quand il se ferme.
class UserSensorViewModel extends ChangeNotifier {
  UserSensorViewModel({
    required this.store,
    required this.accelerometer,
    required this.gyroscope,
    required this.faces,
  });

  final UserSensorSettingsStore store;
  final MotionSource accelerometer;
  final MotionSource gyroscope;
  final FaceVisibilityChecker faces;

  /// Appelé après une secousse reconnue. L'écran de session verrouille alors.
  void Function()? onSessionLock;

  UserSensorSettings settings = const UserSensorSettings();
  bool personalInfoHidden = false;
  bool listening = false;
  bool accelerometerAvailable = false;
  bool gyroscopeAvailable = false;
  String? feedback;

  bool get concealPersonalInfo =>
      settings.gyroscopeEnabled && personalInfoHidden;

  StreamSubscription<MotionSample>? _accelSub;
  StreamSubscription<MotionSample>? _gyroSub;
  int _generation = 0;
  bool _active = false;
  bool _disposed = false;

  Future<void> start() async {
    final generation = ++_generation;
    _active = true;
    UserSensorSettings loaded;
    try {
      loaded = await store.load();
    } catch (_) {
      loaded = const UserSensorSettings();
    }
    if (generation != _generation || !_active) return;
    settings = loaded;
    accelerometerAvailable = await _probe(accelerometer);
    gyroscopeAvailable = await _probe(gyroscope);
    if (generation != _generation || !_active) return;
    await _bind();
    _markListening();
    _notify();
  }

  Future<void> stop() async {
    _active = false;
    _generation++;
    await _unbind();
    listening = false;
    _notify();
  }

  Future<void> updateSettings(UserSensorSettings next) async {
    settings = next;
    if (!next.gyroscopeEnabled) personalInfoHidden = false;
    try {
      await store.save(next);
    } catch (_) {}
    if (_active) await _bind();
    _markListening();
    _notify();
  }

  Future<FaceCheckResult> checkFace(String imagePath) {
    if (!settings.faceCheckEnabled) {
      return Future<FaceCheckResult>.value(FaceCheckResult.unavailable);
    }
    return faces.check(imagePath);
  }

  Future<void> _bind() async {
    await _unbind();
    if (!_active) return;

    if (settings.accelerometerEnabled && accelerometerAvailable) {
      final detector = ShakeDetector(onShake: _handleShake);
      _accelSub = accelerometer.events.listen(
        detector.add,
        onError: (_) {
          accelerometerAvailable = false;
          _accelSub?.cancel();
          _accelSub = null;
          _markListening();
          _notify();
        },
      );
    }

    if (settings.gyroscopeEnabled && gyroscopeAvailable) {
      final detector = WristRotationDetector(onFlip: _handleFlip);
      _gyroSub = gyroscope.events.listen(
        detector.add,
        onError: (_) {
          gyroscopeAvailable = false;
          _gyroSub?.cancel();
          _gyroSub = null;
          _markListening();
          _notify();
        },
      );
    }
  }

  Future<void> _unbind() async {
    await _accelSub?.cancel();
    await _gyroSub?.cancel();
    _accelSub = null;
    _gyroSub = null;
  }

  void _markListening() {
    listening = _accelSub != null || _gyroSub != null;
  }

  void _handleShake() {
    feedback = 'Session verrouillée';
    _notify();
    onSessionLock?.call();
  }

  void _handleFlip() {
    personalInfoHidden = !personalInfoHidden;
    feedback = personalInfoHidden
        ? 'Informations personnelles masquées'
        : 'Informations personnelles affichées';
    _notify();
  }

  Future<bool> _probe(MotionSource source) async {
    try {
      return await source.isAvailable();
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _active = false;
    _disposed = true;
    _generation++;
    _accelSub?.cancel();
    _gyroSub?.cancel();
    super.dispose();
  }

  /// Évite d'appeler [notifyListeners] après disposition (course avec `stop()`,
  /// lui-même déclenché à la fermeture de l'écran de session).
  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }
}

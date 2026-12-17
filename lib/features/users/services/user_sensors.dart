import 'dart:async';

import '../logic/sensor_detectors.dart';

/// Résultat du contrôle « un visage est-il visible ? ».
/// [unavailable] laisse passer la photo : le contrôle est optionnel.
enum FaceCheckResult { visible, notVisible, unavailable }

/// Flux d'échantillons accéléromètre ou gyroscope.
abstract interface class MotionSource {
  Future<bool> isAvailable();
  Stream<MotionSample> get events;
}

/// Détection de visage sur un fichier image, sans identifier la personne.
abstract interface class FaceVisibilityChecker {
  Future<FaceCheckResult> check(String imagePath);
}

class FakeMotionSource implements MotionSource {
  FakeMotionSource({this.available = true});

  bool available;
  final StreamController<MotionSample> _controller =
      StreamController<MotionSample>.broadcast();

  @override
  Future<bool> isAvailable() async => available;

  @override
  Stream<MotionSample> get events => _controller.stream;

  void emit(MotionSample sample) {
    if (!_controller.isClosed) _controller.add(sample);
  }
}

class FakeFaceVisibilityChecker implements FaceVisibilityChecker {
  FakeFaceVisibilityChecker({this.next = FaceCheckResult.visible});

  FaceCheckResult next;
  final List<String> checkedPaths = [];

  @override
  Future<FaceCheckResult> check(String imagePath) async {
    checkedPaths.add(imagePath);
    return next;
  }
}

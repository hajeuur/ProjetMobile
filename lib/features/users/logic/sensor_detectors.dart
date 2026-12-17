import 'dart:math' as math;

/// Échantillon d'un capteur de mouvement (accélération en m/s² ou vitesse
/// angulaire en rad/s), horodaté pour que la détection reste du Dart pur.
class MotionSample {
  const MotionSample({
    required this.x,
    required this.y,
    required this.z,
    required this.at,
  });

  final double x;
  final double y;
  final double z;
  final DateTime at;

  double get magnitude => math.sqrt(x * x + y * y + z * z);
}

/// Secousse : au moins [minPeaks] pics d'accélération (gravité déjà retirée)
/// au-dessus de [threshold] dans [window]. Un pic isolé (poser le téléphone)
/// ne verrouille pas. [cooldown] évite les doubles déclenchements.
class ShakeDetector {
  ShakeDetector({
    required this.onShake,
    this.threshold = 12,
    this.minPeaks = 2,
    this.window = const Duration(milliseconds: 500),
    this.minPeakGap = const Duration(milliseconds: 80),
    this.cooldown = const Duration(milliseconds: 1500),
  });

  final void Function() onShake;

  /// m/s² sur l'accélération linéaire (sans gravité).
  final double threshold;
  final int minPeaks;
  final Duration window;
  final Duration minPeakGap;
  final Duration cooldown;

  final List<DateTime> _peaks = [];
  DateTime? _lastShake;

  void add(MotionSample sample) {
    if (_lastShake != null && sample.at.difference(_lastShake!) < cooldown) {
      return;
    }
    if (sample.magnitude < threshold) return;
    if (_peaks.isNotEmpty && sample.at.difference(_peaks.last) < minPeakGap) {
      return;
    }
    _peaks.add(sample.at);
    _peaks.removeWhere((t) => sample.at.difference(t) > window);
    if (_peaks.length >= minPeaks) {
      _peaks.clear();
      _lastShake = sample.at;
      onShake();
    }
  }
}

/// Rotation rapide du poignet : un burst de vitesse angulaire dont l'angle
/// intégré dépasse [minAngle] en moins de [maxBurst]. Une inclinaison lente
/// ou une rotation qui dure trop longtemps est ignorée.
class WristRotationDetector {
  WristRotationDetector({
    required this.onFlip,
    this.startSpeed = 2.2,
    this.minAngle = 1.0,
    this.maxAngle = 4.0,
    this.maxBurst = const Duration(milliseconds: 450),
    this.settle = const Duration(milliseconds: 80),
    this.cooldown = const Duration(milliseconds: 700),
  });

  final void Function() onFlip;

  /// rad/s à partir duquel un geste commence.
  final double startSpeed;

  /// radians accumulés pour compter une rotation.
  final double minAngle;
  final double maxAngle;
  final Duration maxBurst;
  final Duration settle;
  final Duration cooldown;

  int? _axis;
  double _angle = 0;
  DateTime? _burstStart;
  DateTime? _lastFast;
  DateTime? _lastSampleAt;
  DateTime? _lastFlip;

  void add(MotionSample sample) {
    final previous = _lastSampleAt;
    _lastSampleAt = sample.at;
    var dt = previous == null ? Duration.zero : sample.at.difference(previous);
    if (dt.isNegative || dt > const Duration(milliseconds: 200)) {
      _resetBurst();
      dt = Duration.zero;
    }

    final axes = [sample.x, sample.y, sample.z];
    var dominant = 0;
    for (var i = 1; i < axes.length; i++) {
      if (axes[i].abs() > axes[dominant].abs()) dominant = i;
    }
    final speed = axes[dominant].abs();

    if (_axis == null) {
      if (_lastFlip != null && sample.at.difference(_lastFlip!) < cooldown) {
        return;
      }
      if (speed < startSpeed) return;
      _axis = dominant;
      _burstStart = sample.at;
      _lastFast = sample.at;
      _angle = 0;
      return;
    }

    if (dominant != _axis && speed >= startSpeed) {
      _resetBurst();
      return;
    }

    final seconds = dt.inMicroseconds / 1000000;
    _angle += axes[_axis!] * seconds;

    if (speed >= startSpeed) {
      _lastFast = sample.at;
      final start = _burstStart;
      if (start != null && sample.at.difference(start) > maxBurst) {
        _resetBurst();
      }
      return;
    }

    final lastFast = _lastFast;
    if (lastFast != null && sample.at.difference(lastFast) >= settle) {
      _finish(sample.at);
    }
  }

  void _finish(DateTime at) {
    final start = _burstStart;
    final angle = _angle.abs();
    _resetBurst();
    if (start == null) return;
    if (at.difference(start) > maxBurst) return;
    if (angle < minAngle || angle > maxAngle) return;
    if (_lastFlip != null && at.difference(_lastFlip!) < cooldown) return;
    _lastFlip = at;
    onFlip();
  }

  void _resetBurst() {
    _axis = null;
    _angle = 0;
    _burstStart = null;
    _lastFast = null;
  }
}

/// Visage détecté dans une photo (détection seulement, pas d'identification).
class DetectedFace {
  const DetectedFace({
    required this.width,
    required this.height,
    this.eulerX,
    this.eulerY,
  });

  /// Taille du cadre en pixels.
  final double width;
  final double height;

  /// Inclinaison haut/bas et gauche/droite, en degrés, si le détecteur les fournit.
  final double? eulerX;
  final double? eulerY;
}

/// Un visage est visible s'il est assez grand et pas trop tourné.
bool faceIsVisible(
  Iterable<DetectedFace> faces, {
  double minSide = 48,
  double maxAbsPitch = 45,
  double maxAbsYaw = 55,
}) {
  return faces.any((face) {
    if (face.width < minSide || face.height < minSide) return false;
    final pitch = face.eulerX;
    if (pitch != null && pitch.abs() > maxAbsPitch) return false;
    final yaw = face.eulerY;
    if (yaw != null && yaw.abs() > maxAbsYaw) return false;
    return true;
  });
}

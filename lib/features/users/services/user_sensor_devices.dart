import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../logic/sensor_detectors.dart';
import 'user_sensors.dart';

/// Accéléromètre, gyroscope et contrôle de visage réels.
/// Les tests n'ouvrent pas ces flux : [motionSensorsOnThisDevice] est faux
/// sous `flutter test`.
class UserSensorDevices {
  const UserSensorDevices({
    required this.accelerometer,
    required this.gyroscope,
    required this.faces,
  });

  factory UserSensorDevices.device() => UserSensorDevices(
        accelerometer: DeviceAccelerometerSource(),
        gyroscope: DeviceGyroscopeSource(),
        faces: DeviceFaceVisibilityChecker(),
      );

  final MotionSource accelerometer;
  final MotionSource gyroscope;
  final FaceVisibilityChecker faces;
}

bool motionSensorsOnThisDevice() {
  if (kIsWeb) return false;
  if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

class DeviceAccelerometerSource implements MotionSource {
  @override
  Future<bool> isAvailable() async => motionSensorsOnThisDevice();

  @override
  Stream<MotionSample> get events => userAccelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).map(
        (event) => MotionSample(
          x: event.x,
          y: event.y,
          z: event.z,
          at: DateTime.now(),
        ),
      );
}

class DeviceGyroscopeSource implements MotionSource {
  @override
  Future<bool> isAvailable() async => motionSensorsOnThisDevice();

  @override
  Stream<MotionSample> get events => gyroscopeEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).map(
        (event) => MotionSample(
          x: event.x,
          y: event.y,
          z: event.z,
          at: DateTime.now(),
        ),
      );
}

/// Détection ML Kit : présence d'un visage, sans identité ni point caractéristique.
class DeviceFaceVisibilityChecker implements FaceVisibilityChecker {
  @override
  Future<FaceCheckResult> check(String imagePath) async {
    if (!motionSensorsOnThisDevice()) return FaceCheckResult.unavailable;
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.fast,
        enableLandmarks: false,
        enableContours: false,
        enableClassification: false,
        enableTracking: false,
        minFaceSize: 0.1,
      ),
    );
    try {
      final image = InputImage.fromFilePath(imagePath);
      final faces = await detector.processImage(image);
      final visible = faceIsVisible(
        faces.map(
          (face) => DetectedFace(
            width: face.boundingBox.width,
            height: face.boundingBox.height,
            eulerX: face.headEulerAngleX,
            eulerY: face.headEulerAngleY,
          ),
        ),
      );
      return visible ? FaceCheckResult.visible : FaceCheckResult.notVisible;
    } catch (_) {
      return FaceCheckResult.unavailable;
    } finally {
      await detector.close();
    }
  }
}

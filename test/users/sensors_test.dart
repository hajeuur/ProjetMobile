import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/users/data/user_repository.dart';
import 'package:panier_malin/features/users/logic/sensor_detectors.dart';
import 'package:panier_malin/features/users/services/user_sensor_settings.dart';
import 'package:panier_malin/features/users/services/user_sensors.dart';
import 'package:panier_malin/features/users/viewmodels/user_sensor_view_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final DateTime _t0 = DateTime(2026, 1, 1, 12);

MotionSample _linear(double magnitude, Duration offset) =>
    MotionSample(x: magnitude, y: 0, z: 0, at: _t0.add(offset));

MotionSample _angularY(double speed, Duration offset) =>
    MotionSample(x: 0, y: speed, z: 0, at: _t0.add(offset));

void main() {
  sqfliteFfiInit();

  group('ShakeDetector (accéléromètre)', () {
    test('un pic isolé ne verrouille pas la session', () {
      var shakes = 0;
      final detector = ShakeDetector(onShake: () => shakes++);

      detector.add(_linear(25, Duration.zero));

      expect(shakes, 0);
    });

    test('deux pics assez espacés dans la fenêtre déclenchent une secousse', () {
      var shakes = 0;
      final detector = ShakeDetector(onShake: () => shakes++);

      detector.add(_linear(18, Duration.zero));
      detector.add(_linear(20, const Duration(milliseconds: 120)));

      expect(shakes, 1);
    });

    test('deux pics trop rapprochés comptent pour un seul', () {
      var shakes = 0;
      final detector = ShakeDetector(onShake: () => shakes++);

      detector.add(_linear(20, Duration.zero));
      detector.add(_linear(20, const Duration(milliseconds: 40)));
      expect(shakes, 0);

      detector.add(_linear(20, const Duration(milliseconds: 120)));
      expect(shakes, 1);
    });

    test('les échantillons sous le seuil sont ignorés', () {
      var shakes = 0;
      final detector = ShakeDetector(onShake: () => shakes++);

      detector.add(_linear(3, Duration.zero));
      detector.add(_linear(5, const Duration(milliseconds: 100)));

      expect(shakes, 0);
    });

    test('un temps de refroidissement évite les doubles déclenchements', () {
      var shakes = 0;
      final detector = ShakeDetector(onShake: () => shakes++);

      detector.add(_linear(20, Duration.zero));
      detector.add(_linear(20, const Duration(milliseconds: 100)));
      expect(shakes, 1);

      detector.add(_linear(20, const Duration(milliseconds: 200)));
      detector.add(_linear(20, const Duration(milliseconds: 300)));
      expect(shakes, 1);

      detector.add(_linear(20, const Duration(milliseconds: 1800)));
      detector.add(_linear(20, const Duration(milliseconds: 1900)));
      expect(shakes, 2);
    });
  });

  group('WristRotationDetector (gyroscope)', () {
    test('une rotation rapide du poignet déclenche un basculement', () {
      var flips = 0;
      final detector = WristRotationDetector(onFlip: () => flips++);

      detector.add(_angularY(12, Duration.zero));
      detector.add(_angularY(12, const Duration(milliseconds: 50)));
      detector.add(_angularY(12, const Duration(milliseconds: 100)));
      detector.add(_angularY(0, const Duration(milliseconds: 180)));

      expect(flips, 1);
    });

    test('une inclinaison lente est ignorée', () {
      var flips = 0;
      final detector = WristRotationDetector(onFlip: () => flips++);

      for (var i = 0; i < 6; i++) {
        detector.add(_angularY(1, Duration(milliseconds: i * 50)));
      }
      detector.add(_angularY(0, const Duration(milliseconds: 400)));

      expect(flips, 0);
    });

    test('une rotation trop ample est ignorée', () {
      var flips = 0;
      final detector = WristRotationDetector(onFlip: () => flips++);

      detector.add(_angularY(12, Duration.zero));
      detector.add(_angularY(12, const Duration(milliseconds: 50)));
      detector.add(_angularY(12, const Duration(milliseconds: 100)));
      detector.add(_angularY(12, const Duration(milliseconds: 150)));
      detector.add(_angularY(12, const Duration(milliseconds: 200)));
      detector.add(_angularY(12, const Duration(milliseconds: 250)));
      detector.add(_angularY(12, const Duration(milliseconds: 300)));
      detector.add(_angularY(12, const Duration(milliseconds: 350)));
      detector.add(_angularY(0, const Duration(milliseconds: 430)));

      expect(flips, 0);
    });

    test('le temps de refroidissement bloque un second geste immédiat', () {
      var flips = 0;
      final detector = WristRotationDetector(onFlip: () => flips++);

      void gesture(Duration start) {
        detector.add(_angularY(12, start));
        detector.add(_angularY(12, start + const Duration(milliseconds: 50)));
        detector.add(_angularY(12, start + const Duration(milliseconds: 100)));
        detector.add(_angularY(0, start + const Duration(milliseconds: 180)));
      }

      gesture(Duration.zero);
      expect(flips, 1);

      gesture(const Duration(milliseconds: 300));
      expect(flips, 1);

      gesture(const Duration(milliseconds: 1200));
      expect(flips, 2);
    });
  });

  group('faceIsVisible (caméra avant)', () {
    test('aucun visage détecté', () {
      expect(faceIsVisible(const <DetectedFace>[]), isFalse);
    });

    test('un visage trop petit est ignoré', () {
      expect(
        faceIsVisible(const [DetectedFace(width: 30, height: 30)]),
        isFalse,
      );
    });

    test('un visage bien cadré est retenu', () {
      expect(
        faceIsVisible(const [DetectedFace(width: 120, height: 140)]),
        isTrue,
      );
    });

    test('un visage trop tourné (pitch ou yaw) est rejeté', () {
      expect(
        faceIsVisible(
          const [DetectedFace(width: 120, height: 140, eulerX: 60)],
        ),
        isFalse,
      );
      expect(
        faceIsVisible(
          const [DetectedFace(width: 120, height: 140, eulerY: 70)],
        ),
        isFalse,
      );
    });

    test('un seul visage valide suffit', () {
      expect(
        faceIsVisible(const [
          DetectedFace(width: 20, height: 20),
          DetectedFace(width: 100, height: 100, eulerY: 10),
        ]),
        isTrue,
      );
    });
  });

  group('UserSensorViewModel avec des faux capteurs', () {
    late MemoryUserSensorSettingsStore store;
    late FakeMotionSource accelerometer;
    late FakeMotionSource gyroscope;
    late FakeFaceVisibilityChecker faces;
    late UserSensorViewModel vm;

    UserSensorViewModel build({
      UserSensorSettings settings = const UserSensorSettings(),
      bool accelAvailable = true,
      bool gyroAvailable = true,
    }) {
      store = MemoryUserSensorSettingsStore(settings);
      accelerometer = FakeMotionSource(available: accelAvailable);
      gyroscope = FakeMotionSource(available: gyroAvailable);
      faces = FakeFaceVisibilityChecker();
      return UserSensorViewModel(
        store: store,
        accelerometer: accelerometer,
        gyroscope: gyroscope,
        faces: faces,
      );
    }

    void emitShake(FakeMotionSource source) {
      source.emit(_linear(20, Duration.zero));
      source.emit(_linear(20, const Duration(milliseconds: 120)));
    }

    void emitFlip(FakeMotionSource source, [Duration start = Duration.zero]) {
      source.emit(_angularY(12, start));
      source.emit(_angularY(12, start + const Duration(milliseconds: 50)));
      source.emit(_angularY(12, start + const Duration(milliseconds: 100)));
      source.emit(_angularY(0, start + const Duration(milliseconds: 180)));
    }

    test('démarrage : charge les réglages et s\'abonne aux capteurs présents', () async {
      vm = build();

      await vm.start();

      expect(vm.accelerometerAvailable, isTrue);
      expect(vm.gyroscopeAvailable, isTrue);
      expect(vm.listening, isTrue);
      expect(vm.settings.accelerometerEnabled, isTrue);
    });

    test('une secousse appelle onSessionLock', () async {
      vm = build();
      var locked = 0;
      vm.onSessionLock = () => locked++;

      await vm.start();
      emitShake(accelerometer);
      await pumpEventQueue();

      expect(locked, 1);
      expect(vm.feedback, 'Session verrouillée');
    });

    test('une rotation du poignet masque puis affiche les informations', () async {
      vm = build();

      await vm.start();
      expect(vm.concealPersonalInfo, isFalse);

      emitFlip(gyroscope);
      await pumpEventQueue();
      expect(vm.personalInfoHidden, isTrue);
      expect(vm.concealPersonalInfo, isTrue);

      emitFlip(gyroscope, const Duration(milliseconds: 1200));
      await pumpEventQueue();
      expect(vm.personalInfoHidden, isFalse);
      expect(vm.concealPersonalInfo, isFalse);
    });

    test('capteurs coupés : aucun abonnement et aucune réaction', () async {
      vm = build(
        settings: const UserSensorSettings(
          accelerometerEnabled: false,
          gyroscopeEnabled: false,
        ),
      );
      var locked = 0;
      vm.onSessionLock = () => locked++;

      await vm.start();
      expect(vm.listening, isFalse);

      emitShake(accelerometer);
      emitFlip(gyroscope);
      await pumpEventQueue();

      expect(locked, 0);
      expect(vm.personalInfoHidden, isFalse);
    });

    test('stop() libère les abonnements', () async {
      vm = build();
      var locked = 0;
      vm.onSessionLock = () => locked++;

      await vm.start();
      expect(vm.listening, isTrue);

      await vm.stop();
      expect(vm.listening, isFalse);

      emitShake(accelerometer);
      await pumpEventQueue();
      expect(locked, 0);
    });

    test('couper le gyroscope réaffiche les informations masquées', () async {
      vm = build();

      await vm.start();
      emitFlip(gyroscope);
      await pumpEventQueue();
      expect(vm.personalInfoHidden, isTrue);

      await vm.updateSettings(
        vm.settings.copyWith(gyroscopeEnabled: false),
      );

      expect(vm.personalInfoHidden, isFalse);
      expect(vm.concealPersonalInfo, isFalse);
      expect(vm.settings.gyroscopeEnabled, isFalse);
      expect(store.current.gyroscopeEnabled, isFalse);
    });

    test('le contrôle du visage est optionnel', () async {
      vm = build();

      await vm.start();
      faces.next = FaceCheckResult.notVisible;
      expect(await vm.checkFace('/tmp/a.jpg'), FaceCheckResult.notVisible);
      expect(faces.checkedPaths, ['/tmp/a.jpg']);

      await vm.updateSettings(vm.settings.copyWith(faceCheckEnabled: false));
      expect(await vm.checkFace('/tmp/b.jpg'), FaceCheckResult.unavailable);
      expect(faces.checkedPaths, ['/tmp/a.jpg']);
    });
  });

  group('SqliteUserSensorSettingsStore', () {
    late Database db;
    late SqliteUserSensorSettingsStore store;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      store = SqliteUserSensorSettingsStore(UserRepository(db));
    });

    tearDown(() => db.close());

    test('réglages par défaut puis persistance', () async {
      final defaults = await store.load();
      expect(defaults.accelerometerEnabled, isTrue);
      expect(defaults.gyroscopeEnabled, isTrue);
      expect(defaults.faceCheckEnabled, isTrue);

      await store.save(
        const UserSensorSettings(
          accelerometerEnabled: false,
          gyroscopeEnabled: true,
          faceCheckEnabled: false,
        ),
      );

      final reloaded = await store.load();
      expect(reloaded.accelerometerEnabled, isFalse);
      expect(reloaded.gyroscopeEnabled, isTrue);
      expect(reloaded.faceCheckEnabled, isFalse);
    });
  });
}

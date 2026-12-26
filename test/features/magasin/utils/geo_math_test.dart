import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/magasin/utils/geo_math.dart';

void main() {
  group('GeoMath.haversineDistanceMeters', () {
    test('returns 0 for identical coordinates', () {
      expect(
        GeoMath.haversineDistanceMeters(36.8065, 10.1815, 36.8065, 10.1815),
        closeTo(0.0, 0.01),
      );
    });

    test(
      'computes approximate distance between Tunis and Ariana (~6-7 km)',
      () {
        final d = GeoMath.haversineDistanceMeters(
          36.8065,
          10.1815,
          36.8665,
          10.1647,
        );
        expect(d, greaterThan(6000));
        expect(d, lessThan(7500));
      },
    );
  });

  group('GeoMath.bearingDegrees', () {
    test('due north is ~0 degrees', () {
      final b = GeoMath.bearingDegrees(36.80, 10.18, 36.90, 10.18);
      expect(b, closeTo(0.0, 0.1));
    });

    test('due east is ~90 degrees', () {
      final b = GeoMath.bearingDegrees(36.80, 10.18, 36.80, 10.28);
      expect(b, closeTo(90.0, 0.5));
    });

    test('due south is ~180 degrees', () {
      final b = GeoMath.bearingDegrees(36.90, 10.18, 36.80, 10.18);
      expect(b, closeTo(180.0, 0.1));
    });

    test('due west is ~270 degrees', () {
      final b = GeoMath.bearingDegrees(36.80, 10.28, 36.80, 10.18);
      expect(b, closeTo(270.0, 0.5));
    });
  });

  group('GeoMath.lowPassFilterAngleDegrees', () {
    test('returns normalized raw angle when previous is null', () {
      expect(
        GeoMath.lowPassFilterAngleDegrees(null, -10.0),
        closeTo(350.0, 0.01),
      );
    });

    test('wraps smoothly across 359 -> 1 degrees', () {
      final filtered = GeoMath.lowPassFilterAngleDegrees(
        359.0,
        1.0,
        alpha: 0.5,
      );
      expect(filtered, closeTo(0.0, 0.01));
    });

    test('wraps smoothly across 1 -> 359 degrees', () {
      final filtered = GeoMath.lowPassFilterAngleDegrees(
        1.0,
        359.0,
        alpha: 0.5,
      );
      expect(filtered, closeTo(0.0, 0.01));
    });
  });

  group('GeoMath.relativeArrowAngleRadians', () {
    test('same bearing and heading points straight up (0 rad)', () {
      expect(GeoMath.relativeArrowAngleRadians(90.0, 90.0), closeTo(0.0, 1e-6));
    });

    test('target 90 deg right of heading is +pi/2', () {
      expect(
        GeoMath.relativeArrowAngleRadians(10.0, 280.0),
        closeTo(math.pi / 2.0, 1e-6),
      );
    });
  });

  group('GeoMath.isMagneticSignalUnstable', () {
    test('normal Earth field (~45 uT) is stable', () {
      expect(GeoMath.isMagneticSignalUnstable(25.0, 25.0, 28.0), isFalse);
    });

    test('very weak field is unstable', () {
      expect(GeoMath.isMagneticSignalUnstable(1.0, 1.0, 1.0), isTrue);
    });

    test('strong magnetic interference (>75 uT) is unstable', () {
      expect(GeoMath.isMagneticSignalUnstable(80.0, 40.0, 20.0), isTrue);
    });
  });

  group('GeoMath.formatDistance', () {
    test('formats meters below 1000 m', () {
      expect(GeoMath.formatDistance(249.6), '250 m');
      expect(GeoMath.formatDistance(0.0), '0 m');
    });

    test('formats kilometers at or above 1000 m', () {
      expect(GeoMath.formatDistance(1000.0), '1.0 km');
      expect(GeoMath.formatDistance(1460.0), '1.5 km');
    });
  });

  group('GeoMath — additional edge cases', () {
    test('normalizeDegrees wraps negative and >= 360 angles into [0, 360)', () {
      expect(GeoMath.normalizeDegrees(-90.0), closeTo(270.0, 1e-6));
      expect(GeoMath.normalizeDegrees(-360.0), closeTo(0.0, 1e-6));
      expect(GeoMath.normalizeDegrees(360.0), closeTo(0.0, 1e-6));
      expect(GeoMath.normalizeDegrees(725.0), closeTo(5.0, 1e-6));
    });

    test('magnetometerHeadingDegrees maps cardinal axes correctly', () {
      expect(GeoMath.magnetometerHeadingDegrees(0.0, 1.0), closeTo(0.0, 1e-6));
      expect(
        GeoMath.magnetometerHeadingDegrees(-1.0, 0.0),
        closeTo(90.0, 1e-6),
      );
      expect(
        GeoMath.magnetometerHeadingDegrees(0.0, -1.0),
        closeTo(180.0, 1e-6),
      );
      expect(
        GeoMath.magnetometerHeadingDegrees(1.0, 0.0),
        closeTo(270.0, 1e-6),
      );
    });

    test('lowPassFilterAngleDegrees respects alpha=0 and alpha=1', () {
      expect(
        GeoMath.lowPassFilterAngleDegrees(45.0, 120.0, alpha: 0.0),
        closeTo(45.0, 1e-6),
      );
      expect(
        GeoMath.lowPassFilterAngleDegrees(45.0, 120.0, alpha: 1.0),
        closeTo(120.0, 1e-6),
      );
    });

    test('relativeArrowAngleRadians handles target 90 deg left', () {
      expect(
        GeoMath.relativeArrowAngleRadians(280.0, 10.0),
        closeTo(-math.pi / 2.0, 1e-6),
      );
    });

    test('isMagneticSignalUnstable checks exact 20 and 75 uT boundaries', () {
      expect(GeoMath.isMagneticSignalUnstable(20.0, 0.0, 0.0), isFalse);
      expect(GeoMath.isMagneticSignalUnstable(75.0, 0.0, 0.0), isFalse);
      expect(GeoMath.isMagneticSignalUnstable(19.9, 0.0, 0.0), isTrue);
      expect(GeoMath.isMagneticSignalUnstable(75.1, 0.0, 0.0), isTrue);
    });
  });
}

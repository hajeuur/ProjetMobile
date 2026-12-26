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
    });

    test('formats kilometers at or above 1000 m', () {
      expect(GeoMath.formatDistance(1460.0), '1.5 km');
    });
  });
}

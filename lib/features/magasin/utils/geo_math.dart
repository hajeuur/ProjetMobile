import 'dart:math' as math;

/// Pure-Dart geographic and compass math helpers.
///
/// Contains no Flutter imports so it can be unit-tested directly.
class GeoMath {
  GeoMath._();

  static const double _earthRadiusMeters = 6371000.0;

  static double _degToRad(double deg) => deg * (math.pi / 180.0);
  static double _radToDeg(double rad) => rad * (180.0 / math.pi);

  /// Normalizes any angle in degrees into `[0, 360)`.
  static double normalizeDegrees(double degrees) {
    final mod = degrees % 360.0;
    return mod < 0 ? mod + 360.0 : mod;
  }

  /// Great-circle Haversine distance in meters between two WGS-84 coordinates.
  static double haversineDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);

    final sinHalfLat = math.sin(dLat / 2.0);
    final sinHalfLon = math.sin(dLon / 2.0);
    final a =
        sinHalfLat * sinHalfLat +
        math.cos(rLat1) * math.cos(rLat2) * sinHalfLon * sinHalfLon;
    final c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
    return _earthRadiusMeters * c;
  }

  /// Initial forward bearing in `[0, 360)` degrees clockwise from true north.
  static double bearingDegrees(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);
    final dLon = _degToRad(lon2 - lon1);

    final y = math.sin(dLon) * math.cos(rLat2);
    final x =
        math.cos(rLat1) * math.sin(rLat2) -
        math.sin(rLat1) * math.cos(rLat2) * math.cos(dLon);
    return normalizeDegrees(_radToDeg(math.atan2(y, x)));
  }

  /// Converts raw magnetometer `(x, y)` in µT (device held flat) to a heading
  /// in `[0, 360)` degrees clockwise from magnetic north.
  static double magnetometerHeadingDegrees(double x, double y) {
    // Standard Android/iOS sensor frame: +Y points toward top of device,
    // +X points right. Azimuth clockwise from north is atan2(-x, y) or
    // atan2(y, x) depending on axis; atan2(-x, y) aligns +Y with 0° (North).
    return normalizeDegrees(_radToDeg(math.atan2(-x, y)));
  }

  /// Circular low-pass filter for compass headings in degrees `[0, 360)`.
  ///
  /// Uses the shortest angular delta so transitions across 359° ↔ 1° do not
  /// wrap the long way around.
  static double lowPassFilterAngleDegrees(
    double? previousDeg,
    double rawDeg, {
    double alpha = 0.2,
  }) {
    final normalizedRaw = normalizeDegrees(rawDeg);
    if (previousDeg == null) return normalizedRaw;
    final normalizedPrev = normalizeDegrees(previousDeg);
    final delta = ((normalizedRaw - normalizedPrev + 540.0) % 360.0) - 180.0;
    return normalizeDegrees(normalizedPrev + alpha * delta);
  }

  /// Relative clockwise rotation angle in radians `[-pi, pi]` for an arrow
  /// pointing to [bearingDeg] when the device faces [headingDeg].
  static double relativeArrowAngleRadians(
    double bearingDeg,
    double headingDeg,
  ) {
    final diffDeg = ((bearingDeg - headingDeg + 540.0) % 360.0) - 180.0;
    return _degToRad(diffDeg);
  }

  /// Returns `true` when the total magnetic flux density `sqrt(x²+y²+z²)` falls
  /// outside Earth's typical surface range (~20–75 µT), indicating interference
  /// or an uncalibrated magnetometer.
  static bool isMagneticSignalUnstable(
    double x,
    double y,
    double z, {
    double minMagnitudeUt = 20.0,
    double maxMagnitudeUt = 75.0,
  }) {
    final magnitude = math.sqrt(x * x + y * y + z * z);
    return magnitude < minMagnitudeUt || magnitude > maxMagnitudeUt;
  }

  /// Formats a distance in meters as `"<N> m"` (< 1000 m) or `"<X.Y> km"`.
  static String formatDistance(double meters) {
    if (meters < 1000.0) {
      return '${meters.round()} m';
    }
    return '${(meters / 1000.0).toStringAsFixed(1)} km';
  }
}

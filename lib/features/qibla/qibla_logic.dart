import 'dart:math' as math;

import 'package:adhan_dart/adhan_dart.dart';

/// Pure Qibla maths, kept apart from the compass sensor and the UI
/// so every number the screen shows is unit-testable.
///
/// The bearing is the initial great-circle direction to the Kaaba,
/// clockwise from **true** north — the same definition official
/// Qibla tables use. It comes from adhan_dart's [Qibla] (already a
/// dependency for prayer times), not a re-implementation.
class QiblaLogic {
  QiblaLogic._();

  /// Kaaba coordinates (adhan_dart's Makkah reference point).
  static const double kaabaLat = 21.4225241;
  static const double kaabaLng = 39.8261818;

  /// Within this many degrees of the bearing the phone counts as
  /// facing the Qibla. A phone magnetometer cannot honestly promise
  /// better than a few degrees, so the aligned state uses 3°.
  static const double alignedToleranceDegrees = 3;

  /// Qibla bearing in degrees clockwise from true north, [0, 360).
  static double bearing(double latitude, double longitude) =>
      normalize(Qibla.qibla(Coordinates(latitude, longitude)));

  /// Great-circle distance to the Kaaba in kilometres.
  static double distanceKm(double latitude, double longitude) {
    const earthRadiusKm = 6371.0;
    final dLat = _rad(kaabaLat - latitude);
    final dLng = _rad(kaabaLng - longitude);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(latitude)) *
            math.cos(_rad(kaabaLat)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.asin(math.min(1, math.sqrt(a)));
  }

  /// Wraps any angle into [0, 360).
  static double normalize(double degrees) {
    final wrapped = degrees % 360;
    return wrapped >= 360 ? 0 : wrapped;
  }

  /// Whole degrees for display, [0, 359]: 359.6° rounds to 0°,
  /// never the impossible "360°".
  static int displayDegrees(double degrees) => normalize(degrees).round() % 360;

  /// Shortest signed turn from [heading] to [target], in (-180, 180].
  /// Positive means turn clockwise (to the right).
  static double signedDelta(double heading, double target) {
    var delta = normalize(target - heading);
    if (delta > 180) delta -= 360;
    return delta;
  }

  static bool isAligned(double heading, double qiblaBearing) =>
      signedDelta(heading, qiblaBearing).abs() <= alignedToleranceDegrees;

  /// Converts a magnetic heading to true north. Android compass
  /// headings are magnetic; the declination (east positive, from
  /// Android's GeomagneticField / WMM) must be added or the needle
  /// is off by that many degrees — about 3–5° across the Gulf and
  /// Egypt, far more elsewhere. iOS already reports true heading
  /// when location permission is granted, so callers apply this
  /// only where the heading is known magnetic.
  static double magneticToTrue(double magneticHeading, double declination) =>
      normalize(magneticHeading + declination);

  /// 8-wind cardinal index for a bearing: 0=N, 1=NE, … 7=NW.
  static int cardinalIndex(double bearing) =>
      ((normalize(bearing) + 22.5) ~/ 45) % 8;

  static double _rad(double degrees) => degrees * math.pi / 180;
}

/// Circular low-pass filter for compass headings. A plain average
/// breaks at the 359°→0° wrap (it would swing through 180°), so the
/// smoothing steps along the shortest arc instead.
class HeadingSmoother {
  HeadingSmoother({this.alpha = 0.25});

  /// Weight of each new reading, 0–1. Lower is steadier, laggier.
  final double alpha;
  double? _value;

  double? get value => _value;

  double add(double heading) {
    final current = _value;
    if (current == null) {
      _value = QiblaLogic.normalize(heading);
    } else {
      final delta = QiblaLogic.signedDelta(current, heading);
      _value = QiblaLogic.normalize(current + delta * alpha);
    }
    return _value!;
  }

  void reset() => _value = null;
}

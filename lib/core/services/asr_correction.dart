import 'dart:math' as math;

/// Exact shadow-Asr solver (Meeus, *Astronomical Algorithms* ch. 25).
///
/// Why this exists: adhan_dart 2.0.2 `SolarTime.afternoon()` computes
/// the Asr shadow angle from the solar declination at 00:00 UTC,
/// while the hour-angle part interpolates declination to the event.
/// Where transit is far from 00 UTC and the noon sun is low (high
/// latitude, winter), that stale declination moves Asr by minutes:
/// Reykjavik 2026-01-15 local Asr was +4.7 min late, 2026-11-15
/// −4.2 min early (see docs/prayer-accuracy.md). The shadow
/// definition itself is exact and simple —
///
///   cot(alt(Asr)) = cot(alt(transit)) + k,  k = 1 Shafi, 2 Hanafi
///
/// — so we evaluate the solar position at the instant and bisect.
/// adhan_dart does not export its solar coordinates, hence this
/// small self-contained solver. It only ever replaces Asr; every
/// other prayer keeps the adhan_dart value.
///
/// Returns null when there is no real shadow Asr to solve for:
/// polar day/night (the sun never crosses the sunrise/sunset
/// altitude that day), a non-positive noon altitude, or the sun
/// never descending to the Asr altitude after transit. Callers
/// then keep the adhan_dart (AqrabBalad-estimated) Asr, subject to
/// the polar degeneracy fallback in AdhanPrayerService.
DateTime? exactAsrUtc({
  required double latitude,
  required double longitude,
  required DateTime approxTransitUtc,
  required int shadowFactor,
}) {
  if (!latitude.isFinite || !longitude.isFinite) return null;
  if (latitude.abs() > 90 || longitude.abs() > 180) return null;

  double altitudeAt(DateTime t) => _solarAltitudeDeg(t, latitude, longitude);

  // Transit = maximum altitude near the approximation (adhan_dart's
  // Dhuhr before adjustments is already within seconds; ±2 h is a
  // generous, still-unimodal window).
  var lo = approxTransitUtc.subtract(const Duration(hours: 2));
  var hi = approxTransitUtc.add(const Duration(hours: 2));
  for (var i = 0; i < 80; i++) {
    final spanUs = hi.difference(lo).inMicroseconds;
    final m1 = lo.add(Duration(microseconds: spanUs ~/ 3));
    final m2 = hi.subtract(Duration(microseconds: spanUs ~/ 3));
    if (altitudeAt(m1) < altitudeAt(m2)) {
      lo = m1;
    } else {
      hi = m2;
    }
  }
  final transit = lo.add(
    Duration(microseconds: hi.difference(lo).inMicroseconds ~/ 2),
  );
  final maxAltitude = altitudeAt(transit);
  if (maxAltitude <= 0) return null; // polar night: no shadow at all

  // Polar day: if the sun never drops to the sunrise/sunset
  // altitude (−0.833° incl. refraction/semidiameter) in the 24 h
  // around transit, today has no real sunset and the AqrabBalad
  // estimate stands — do not override it with a shadow time from
  // a sun that never sets.
  var minAltitude = double.infinity;
  for (var h = -12; h <= 12; h++) {
    final alt = altitudeAt(transit.add(Duration(hours: h)));
    if (alt < minAltitude) minAltitude = alt;
  }
  if (minAltitude > -0.833) return null;

  final targetAltitude = _deg(
    math.atan(1 / (shadowFactor + 1 / math.tan(_rad(maxAltitude)))),
  );
  if (targetAltitude >= maxAltitude) return null;

  // Bisect altitude(t) = target on (transit, transit+12h]; altitude
  // decreases monotonically through the afternoon at any latitude
  // where a sunset exists.
  var a = transit;
  var b = transit.add(const Duration(hours: 12));
  if (altitudeAt(b) > targetAltitude) return null;
  for (var i = 0; i < 80; i++) {
    final mid = a.add(
      Duration(microseconds: b.difference(a).inMicroseconds ~/ 2),
    );
    if (altitudeAt(mid) > targetAltitude) {
      a = mid;
    } else {
      b = mid;
    }
  }
  return a.add(Duration(microseconds: b.difference(a).inMicroseconds ~/ 2));
}

double _rad(double deg) => deg * math.pi / 180;
double _deg(double rad) => rad * 180 / math.pi;
double _unwind(double deg) => deg % 360;

/// Apparent solar altitude in degrees at instant [tUtc] (Meeus
/// low-precision solar position, ~0.01° — worth seconds of Asr
/// except within a degree of the horizon, where the caller guards
/// the result into (Dhuhr, Maghrib) anyway).
double _solarAltitudeDeg(DateTime tUtc, double latitude, double longitude) {
  final jd = tUtc.millisecondsSinceEpoch / 86400000 + 2440587.5;
  final t = (jd - 2451545) / 36525;
  final meanLongitude = _unwind(
    280.4664567 + 36000.76983 * t + 0.0003032 * t * t,
  );
  final meanAnomaly = _unwind(357.52911 + 35999.05029 * t - 0.0001537 * t * t);
  final centre =
      (1.914602 - 0.004817 * t - 0.000014 * t * t) *
          math.sin(_rad(meanAnomaly)) +
      (0.019993 - 0.000101 * t) * math.sin(_rad(2 * meanAnomaly)) +
      0.000289 * math.sin(_rad(3 * meanAnomaly));
  final omega = 125.04 - 1934.136 * t;
  final apparentLongitude = _unwind(
    meanLongitude + centre - 0.00569 - 0.00478 * math.sin(_rad(omega)),
  );
  final meanObliquity =
      23.439291 -
      0.013004167 * t -
      0.0000001639 * t * t +
      0.0000005036 * t * t * t;
  final obliquity = meanObliquity + 0.00256 * math.cos(_rad(omega));
  final declination = _deg(
    math.asin(math.sin(_rad(obliquity)) * math.sin(_rad(apparentLongitude))),
  );
  final rightAscension = _unwind(
    _deg(
      math.atan2(
        math.cos(_rad(obliquity)) * math.sin(_rad(apparentLongitude)),
        math.cos(_rad(apparentLongitude)),
      ),
    ),
  );
  final gmst = _unwind(
    280.46061837 +
        360.98564736629 * (jd - 2451545) +
        0.000387933 * t * t -
        t * t * t / 38710000,
  );
  var hourAngle = (gmst + longitude - rightAscension + 180) % 360 - 180;
  if (hourAngle < -180) hourAngle += 360;
  return _deg(
    math.asin(
      math.sin(_rad(latitude)) * math.sin(_rad(declination)) +
          math.cos(_rad(latitude)) *
              math.cos(_rad(declination)) *
              math.cos(_rad(hourAngle)),
    ),
  );
}

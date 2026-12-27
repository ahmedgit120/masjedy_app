import 'dart:async';
import 'dart:math' as math;

import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone_finder/timezone_finder.dart' as finder;

import '../services/app_logger.dart';
import '../services/timezone_service.dart';

/// Why a resolution fell back instead of resolving from coordinates.
enum TimezoneFallbackReason {
  ocean,
  invalidCoordinates,
  tzDataError,
  unknownZone,
}

/// Where the returned zone came from.
enum TimezoneResolutionSource {
  retainedOverride,
  finder,
  previousCached,
  device,
  manual,
  utc,
}

/// Typed timezone resolution: a real coordinate resolution is
/// distinguishable from a fallback. Fallbacks must never be persisted
/// as `cached_iana_timezone`, invalidate the prayer cache, or replace
/// the notification horizon (callers enforce this; see
/// docs/timezone-finder-adoption.md).
class TimezoneResolution {
  const TimezoneResolution.resolved(this.zone, this.source) : reason = null;
  const TimezoneResolution.fallback(this.zone, this.source, this.reason);

  final String zone;
  final TimezoneResolutionSource source;
  final TimezoneFallbackReason? reason;
  bool get isFallback => reason != null;
  bool get isResolved => reason == null;
}

/// Timezone resolution for prayer locations.
///
/// Primary source: `timezone_finder` 1.0.2 (Timezone Boundary Builder
/// 2026f polygons derived from OpenStreetMap; code MIT, boundary data
/// ODbL — attribution on the licenses surface). This file is the ONLY
/// importer of that package. The web-only entrypoint is never imported
/// and its `boundaries.bin` is never declared as an asset.
///
/// Overrides retained, checked before the finder:
/// - the 9 West Bank settlement carve-out boxes (places observing
///   Asia/Jerusalem clock/DST rules that the boundary dataset
///   assigns to Asia/Hebron);
/// - the West Bank armistice-line polygon and the Benzu (Ceuta) box,
///   retained because the existing pinned tests proved the finder
///   alone is NOT redundant there: it assigns Bardala, Baqa
///   ash-Sharqiyya, Deir Ballut, Budrus, Husan, Anata and Kharbatha
///   to Asia/Jerusalem instead of Asia/Hebron, and Benzu to
///   Africa/Casablanca instead of Africa/Ceuta. Removing them would
///   remove working, tested behaviour. Ahmed's preliminary decision
///   (2026-12-22) is to RETAIN the polygon + Benzu box as a justified
///   deviation over the dataset boundary there; the boundary
///   transects in test/timezone_retained_boundaries_test.dart pin
///   the tested points/segments of each retained override at
///   epsilon distance (0.001-0.002°) on both sides. They do NOT
///   pin every point of every boundary: between transects the
///   polygon is a ~35-vertex interpolation and remains an
///   approximation within roughly 1-3 km of the line.
/// All other former stopgap overrides (Algiers coast, Spain south
/// coast, Ceuta/Melilla/Gibraltar boxes, Chatham, Faroe) were
/// removed after the finder test matrix proved each redundant
/// (test/timezone_finder_test.dart).
class TimezoneResolver {
  TimezoneResolver._();

  static const ianaTimezonePrefsKey = 'cached_iana_timezone';

  /// Boundary dataset version of the pinned finder package.
  /// Pinned by test so a silent data swap fails loudly.
  static String get boundaryDataVersion => finder.boundaryDataVersion;

  /// Initialise the tz database if nobody has yet. Persistence
  /// entry points (cacheLastLocation) call this so an
  /// uninitialised database is not mistaken for an unresolvable
  /// place; [resolve] itself stays honest and reports
  /// tzDataError fallback when the database is empty.
  static void ensureTzDataInitialized() {
    if (!tz.timeZoneDatabase.isInitialized) {
      tz_data.initializeTimeZones();
    }
  }

  static Future<void>? _warmUpFuture;
  static bool _isWarmedUp = false;

  /// Whether [warmUp] has finished decoding the finder index in
  /// this isolate.
  static bool get isWarmedUp => _isWarmedUp;

  /// Decode the finder boundary index ahead of the first real
  /// lookup, so that lookup does not pay the one-time decode
  /// (measured ~19 ms median AOT on a desktop VM, 2026-12-23;
  /// expect more on a phone) on whatever user-facing path happens
  /// to resolve first. Idempotent and never throws: concurrent
  /// and repeat calls share the first call's future.
  ///
  /// The decode is synchronous CPU work on THIS isolate — the
  /// package index is a per-isolate static, so warming a
  /// background isolate would not warm this one, and
  /// `finder.ensurePreloaded()` runs its body synchronously
  /// despite returning a Future. The zero-delay yield below is
  /// therefore load-bearing: it lets the caller's current frame /
  /// event-loop turn finish before the decode blocks. Callers
  /// should still schedule this after the first frame (main.dart
  /// does), never before runApp. If a real [resolve] races ahead
  /// of the warmup it decodes synchronously exactly as before —
  /// no behaviour change, just no benefit for that one lookup.
  static Future<void> warmUp() => _warmUpFuture ??= _warmUp();

  static Future<void> _warmUp() async {
    try {
      await Future<void>.delayed(Duration.zero);
      await finder.ensurePreloaded();
      _isWarmedUp = true;
    } catch (_) {
      // Category only — never log the raw error. A failed warmup
      // is not fatal: resolve() falls back as before.
      AppLogger.log('tz_warmup_failed');
    }
  }

  /// Canonical zone name: timezone 0.11 renamed the default `UTC`
  /// location to `Etc/UTC`; stored strings from older builds may say
  /// `UTC`. Normalize so comparisons/cache keys/horizons do not split.
  static String canonicalZoneName(String name) =>
      name == 'UTC' ? 'Etc/UTC' : name;

  /// Validated canonical name, or null if unknown/uninitialised.
  static String? validatedZoneName(String? name) {
    if (name == null || name.isEmpty) return null;
    final canonical = canonicalZoneName(name);
    try {
      tz.getLocation(canonical);
      return canonical;
    } catch (_) {
      return null;
    }
  }

  /// Named-parameter wrapper: the finder takes (longitude, latitude)
  /// GeoJSON order, opposite of this app's convention. Named params
  /// make a swap compile-visible.
  static String? _findZoneName({
    required double latitude,
    required double longitude,
  }) {
    final location = finder.findLocation(longitude, latitude);
    return location?.name;
  }

  /// Resolve [latitude]/[longitude] to a typed result. Never throws.
  ///
  /// Chain: retained override -> finder (validated via
  /// `tz.getLocation` against latest_all) -> [previousCachedZone] ->
  /// device zone -> [manualZone] -> UTC. For a manually picked city
  /// ([isManual]) the device zone is skipped entirely: a manual city
  /// is never silently paired with the phone's zone. Callers must
  /// only pass a [previousCachedZone] anchored to that same city
  /// (see [anchoredPreviousCachedZone]); an unanchored global zone
  /// must never be paired with a manual city name. A manual fallback
  /// with no anchored zone is an error for callers to surface, not
  /// UTC times under the city's name. Ocean (finder null) is a
  /// normal fallback, not an error.
  static TimezoneResolution resolve({
    required double latitude,
    required double longitude,
    String? previousCachedZone,
    bool isManual = false,
    String? manualZone,
  }) {
    TimezoneFallbackReason? failure;
    if (!tz.timeZoneDatabase.isInitialized) {
      // No tzdata: no zone name can be validated, so even a finder
      // hit must not be trusted/persisted. Flagged fallback only.
      failure = TimezoneFallbackReason.tzDataError;
    } else if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        (latitude == 0 && longitude == 0)) {
      // 0,0 is the classic no-fix sentinel, not a prayer location.
      failure = TimezoneFallbackReason.invalidCoordinates;
    } else {
      final carveOut = _retainedOverride(latitude, longitude);
      if (carveOut != null) {
        final valid = validatedZoneName(carveOut);
        if (valid != null) {
          return TimezoneResolution.resolved(
            valid,
            TimezoneResolutionSource.retainedOverride,
          );
        }
        failure = TimezoneFallbackReason.tzDataError;
      } else {
        try {
          final name = _findZoneName(latitude: latitude, longitude: longitude);
          if (name == null) {
            failure = TimezoneFallbackReason.ocean;
          } else {
            final valid = validatedZoneName(name);
            if (valid != null) {
              return TimezoneResolution.resolved(
                valid,
                TimezoneResolutionSource.finder,
              );
            }
            failure = TimezoneFallbackReason.unknownZone;
          }
        } on ArgumentError {
          // Never log the raw error: it embeds the coordinate.
          failure = TimezoneFallbackReason.invalidCoordinates;
        } on StateError {
          // Uninitialised tzdata / missing link zone. Never log raw:
          // it embeds the zone identifier.
          failure = TimezoneFallbackReason.tzDataError;
        } catch (_) {
          // Includes the package's unexported index-format error.
          failure = TimezoneFallbackReason.tzDataError;
        }
      }
    }

    final reason = failure;
    // Fixed category only — no coordinates, no zone names, no raw error.
    AppLogger.log('tz_fallback_${reason.name}');

    final previous = validatedZoneName(previousCachedZone);
    if (previous != null) {
      return TimezoneResolution.fallback(
        previous,
        TimezoneResolutionSource.previousCached,
        reason,
      );
    }
    if (!isManual) {
      final device = validatedZoneName(TimezoneService.deviceTimezone);
      if (device != null) {
        return TimezoneResolution.fallback(
          device,
          TimezoneResolutionSource.device,
          reason,
        );
      }
    }
    final manual = validatedZoneName(manualZone);
    if (manual != null) {
      return TimezoneResolution.fallback(
        manual,
        TimezoneResolutionSource.manual,
        reason,
      );
    }
    return TimezoneResolution.fallback(
      'Etc/UTC',
      TimezoneResolutionSource.utc,
      reason,
    );
  }

  /// The only [previousCachedZone] a caller may pass to [resolve].
  ///
  /// GPS/ocean fallback may reuse the last known zone (flagged,
  /// display-only). For a manually picked city the stored zone is
  /// returned ONLY when it is anchored to that same city: the
  /// stored location is itself manual and within 1 km of the
  /// requested coordinates (the exact-place radius home uses).
  /// Otherwise null — a city picked after travelling (or after a
  /// GPS fix elsewhere) must never inherit an unrelated zone.
  static String? anchoredPreviousCachedZone({
    required String? storedZone,
    required double? storedLatitude,
    required double? storedLongitude,
    required bool storedIsManual,
    required double latitude,
    required double longitude,
    required bool isManual,
  }) {
    if (!isManual) return storedZone;
    if (!storedIsManual ||
        storedLatitude == null ||
        storedLongitude == null ||
        !storedLatitude.isFinite ||
        !storedLongitude.isFinite) {
      return null;
    }
    const earthKm = 6371.0;
    double rad(double deg) => deg * math.pi / 180;
    final dLat = rad(latitude - storedLatitude);
    final dLng = rad(longitude - storedLongitude);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(storedLatitude)) *
            math.cos(rad(latitude)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final distanceKm = 2 * earthKm * math.asin(math.sqrt(a));
    return distanceKm <= 1 ? storedZone : null;
  }

  /// Zone-name convenience for display-only callers. Persistence,
  /// cache invalidation and scheduling callers must use [resolve]
  /// and honour [TimezoneResolution.isFallback].
  static String fromCoordinates(double latitude, double longitude) =>
      resolve(latitude: latitude, longitude: longitude).zone;

  /// Retained overrides, checked before the finder: the Benzu box,
  /// the 9 settlement carve-out boxes, and the West Bank polygon
  /// (retained per Ahmed's preliminary decision — see class doc).
  ///
  /// Honest box geometry: these are rectangles, not place-shaped
  /// boundaries, and they deliberately SWALLOW their whole
  /// rectangle — corners and edges included — assigning the
  /// override zone to every point inside, including ground that
  /// is not the named place (for Benzu: sea to the north-west and
  /// Moroccan-side ground toward the north-east/south-east
  /// corners; for a settlement box: neighbouring ground inside
  /// the rectangle). That swallowing is the accepted cost of a
  /// simple, testable override; it is bounded by the box size
  /// (Benzu ~3.3 x 3.6 km; settlement boxes ~1.5-3 km per side)
  /// and the tests pin the corners/edges inside and epsilon
  /// points outside every side and diagonal, so the swallowed
  /// area can neither grow nor shrink silently. What is NOT
  /// claimed: that a box "hugs" its place, or that every
  /// neighbouring town keeps the surrounding zone — only the
  /// tested outside points and named towns are pinned. Zone
  /// names are clock settings (observed DST behaviour), never
  /// sovereignty labels, and are never shown in UI.
  static String? _retainedOverride(double lat, double lng) {
    // Benzu, Ceuta's western coastal village (35.9167, -5.4375):
    // finder assigns Africa/Casablanca (see class doc). The box
    // is a deliberate rectangular swallow around the village
    // (see above), not a village-shaped boundary: its corners
    // resolve Africa/Ceuta even where they fall outside the
    // village, and 0.001° outside every side/diagonal the finder
    // assigns Africa/Casablanca (pinned in tests). Fnideq and
    // Tetouan, well outside the box, stay Africa/Casablanca and
    // Ceuta city resolves Africa/Ceuta via the finder itself.
    if (_inBox(lat, lng, 35.905, 35.935, -5.455, -5.415)) {
      return 'Africa/Ceuta';
    }
    if (_inBox(lat, lng, 32.095, 32.112, 35.160, 35.190) || // Ariel
        _inBox(lat, lng, 32.163, 32.180, 34.955, 34.982) || // Alfei Menashe
        _inBox(lat, lng, 31.518, 31.535, 35.108, 35.123) || // Kiryat Arba
        _inBox(lat, lng, 31.862, 31.878, 35.155, 35.178) || // Givat Zeev
        _inBox(lat, lng, 31.935, 31.950, 35.212, 35.233) || // Beit El
        _inBox(lat, lng, 31.765, 31.790, 35.285, 35.315) || // Ma'ale Adumim
        _inBox(lat, lng, 31.688, 31.706, 35.105, 35.130) || // Beitar Illit
        _inBox(lat, lng, 31.922, 31.942, 35.032, 35.055) || // Modi'in Illit
        _inBox(lat, lng, 31.642, 31.664, 35.140, 35.165)) {
      // Efrat
      return 'Asia/Jerusalem';
    }
    if (_inPolygon(lat, lng, _westBank)) return 'Asia/Hebron';
    return null;
  }

  /// Ray-casting point-in-polygon; vertices are (lng, lat) pairs
  /// tracing the land border/coast, kept deliberately tight.
  static bool _inPolygon(
    double lat,
    double lng,
    List<(double, double)> polygon,
  ) {
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final (xi, yi) = polygon[i];
      final (xj, yj) = polygon[j];
      final crosses =
          (yi > lat) != (yj > lat) &&
          lng < (xj - xi) * (lat - yi) / (yj - yi) + xi;
      if (crosses) inside = !inside;
    }
    return inside;
  }

  /// West Bank, approximated by the 1949 armistice line (Green
  /// Line): northern border, Jordan River / Dead Sea western shore
  /// in the east, southern border, then the western line northward
  /// with the Jerusalem notch (Jerusalem/Modi'in/Beit Shemesh stay
  /// Asia/Jerusalem; al-Eizariya/Abu Dis east of the notch and
  /// Battir/Husan south of it are Asia/Hebron). Vertices are
  /// (lng, lat), traced so every named town in the round-3 tests
  /// lands inside and every named Israeli/Jordanian neighbour
  /// outside, incl. Baqa ash-Sharqiyya (in) vs Baqa al-Gharbiyya
  /// (out) and Beit She'an (out, north of the Jordan-valley line).
  ///
  /// Honest remaining approximation: this is a ~30-vertex trace,
  /// not the surveyed line. Within roughly 1-3 km of the line a
  /// village can still land on the wrong side; East Jerusalem
  /// neighbourhoods follow whichever side of the notch they fall
  /// (the library's own boundary there is no better); and
  /// settlements other than the nine carved out above (smaller
  /// Jordan-valley / hilltop settlements) resolve to Asia/Hebron
  /// although they observe Asia/Jerusalem. timezone_finder/OSM
  /// polygons are now adopted, but this polygon is retained over
  /// the dataset boundary there per Ahmed's preliminary decision
  /// (see class doc): a justified, pinned deviation, revisited if
  /// a later boundary dataset fixes these towns.
  static const _westBank = <(double, double)>[
    (35.044, 32.415), // NW: Baqa ash-Sharqiyya east of the line
    (35.06, 32.44),
    (35.18, 32.50), // north of Ya'bad / Silat al-Harithiya
    (35.30, 32.54), // north of Jenin
    (35.42, 32.48),
    (35.52, 32.44), // Bardala in, Beit She'an out
    (35.57, 32.30), // Jordan River
    (35.56, 32.10),
    (35.55, 31.95),
    (35.54, 31.80), // Dead Sea north shore
    (35.50, 31.65), // Dead Sea western shore
    (35.43, 31.50),
    (35.40, 31.35), // southern tip
    (35.20, 31.34), // south of as-Samu'
    (35.05, 31.36),
    (34.95, 31.40), // south-west of adh-Dhahiriya
    (34.93, 31.52), // west of Idhna
    (34.99, 31.63),
    (35.05, 31.73), // Jerusalem notch: Battir/Husan south of it
    (35.16, 31.745),
    (35.22, 31.755), // south of Jerusalem
    (35.235, 31.77), // east of Jerusalem, west of al-Eizariya
    (35.235, 31.80),
    (35.20, 31.83), // north of Jerusalem
    (35.10, 31.85),
    (35.05, 31.88),
    (35.04, 31.90), // east of Modi'in
    (34.96, 31.95), // west of Budrus / Ni'lin
    (34.94, 32.03),
    (34.95, 32.10), // west of Deir Ballut / Bidya
    (34.94, 32.16),
    (34.945, 32.22), // west of Qalqilya, east of Kfar Saba
    (34.99, 32.28),
    (35.00, 32.35), // west of Tulkarm
    (35.02, 32.38),
  ];

  static bool _inBox(
    double lat,
    double lng,
    double latMin,
    double latMax,
    double lngMin,
    double lngMax,
  ) => lat >= latMin && lat <= latMax && lng >= lngMin && lng <= lngMax;

  static DateTime utcToLocationLocal(DateTime utcTime, String ianaTimezone) {
    final location = tz.getLocation(canonicalZoneName(ianaTimezone));
    return tz.TZDateTime.from(utcTime, location);
  }

  static tz.TZDateTime nowAt(String ianaTimezone) {
    final location = tz.getLocation(canonicalZoneName(ianaTimezone));
    return tz.TZDateTime.now(location);
  }

  /// "Today" in the prayer location's timezone, as a UTC-midnight
  /// [DateTime] suitable for adhan_dart's PrayerTimes constructor.
  static DateTime todayAt(String ianaTimezone) {
    final locationNow = nowAt(ianaTimezone);
    return DateTime.utc(locationNow.year, locationNow.month, locationNow.day);
  }

  static bool isSameCalendarDay(DateTime date, String ianaTimezone) {
    final now = nowAt(ianaTimezone);
    return date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  /// Formats a UTC [DateTime] as HH:mm in [ianaTimezone], rounding UP to
  /// the next minute whenever there are leftover seconds, so a displayed
  /// or notified time never precedes the calculated instant.
  ///
  /// With [floor] the time is rounded DOWN instead. That is the safe
  /// direction for Sunrise only: sunrise is the END of Fajr, so
  /// showing/notifying it up to 59 s late (the ceil) would tell the
  /// user Fajr is still in time after the sun has risen. Every
  /// prayer start keeps the ceil.
  static String formatHhMm(
    DateTime? utcTime,
    String ianaTimezone, {
    bool floor = false,
  }) {
    if (utcTime == null) return '00:00';
    var local = utcToLocationLocal(utcTime, ianaTimezone);
    if (!floor &&
        (local.second > 0 || local.millisecond > 0 || local.microsecond > 0)) {
      local = local.add(
        Duration(
          seconds: 60 - local.second,
          milliseconds: -local.millisecond,
          microseconds: -local.microsecond,
        ),
      );
    }
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}

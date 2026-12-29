import 'dart:math';

import 'package:geocoding/geocoding.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/data_epoch.dart';

/// Country resolution for choosing the official calculation method.
///
/// Rules (local-first, no silent wrong answers):
/// - Reverse geocoding is the only source of a country code.
/// - The old hand-drawn bounding boxes were removed: they classified
///   Dubai/Doha/Manama as Saudi Arabia and Amman/Jerusalem as Egypt, and
///   ran BEFORE geocoding, so the wrong answer was cached permanently.
/// - Unknown country is '' (empty), never a silent 'US'. Callers treat
///   '' as "use the global default method (MWL)".
/// - A cached country is *displayable* only within 50 km of where it
///   was resolved (its anchor); travelling further drops it.
/// - Unified anchor policy (home, calendar, background): a fresh GPS
///   fix re-geocodes whenever it is more than [samePlaceKm] from the
///   anchor, so crossing a border <50 km away still re-resolves
///   instead of pinning the previous country's method. Moving more
///   than [countryReResolveDistanceKm] clears the old country BEFORE
///   the new coordinates are saved. A failed geocode after such a
///   move yields '' (retried later, negative-cached for an hour),
///   never the previous place's country and never a pinned ''.
class LocationUtils {
  static const countryCodePrefsKey = 'cached_country_code';

  static const _countryKey = countryCodePrefsKey;
  static const anchorLatPrefsKey = 'loc_utils_lat';
  static const anchorLngPrefsKey = 'loc_utils_lng';
  static const _latKey = anchorLatPrefsKey;
  static const _lngKey = anchorLngPrefsKey;
  static const double cacheRadiusKm = 50;
  static const double _cacheRadiusKm = cacheRadiusKm;

  /// The cached country ONLY if it was resolved within
  /// [cacheRadiusKm] of ([lat], [lng]) — its anchor. A country with
  /// no anchor, or anchored to a place the user has left, yields ''
  /// (unknown -> global default method), never another country's
  /// method. Pure read of already-loaded [prefs] so callers
  /// can take a coherent snapshot.
  static String verifiedCachedCountry(
    SharedPreferences prefs,
    double lat,
    double lng,
  ) {
    final cached = prefs.getString(_countryKey);
    final anchorLat = prefs.getDouble(_latKey);
    final anchorLng = prefs.getDouble(_lngKey);
    if (cached == null ||
        cached.isEmpty ||
        anchorLat == null ||
        anchorLng == null ||
        !anchorLat.isFinite ||
        !anchorLng.isFinite) {
      return '';
    }
    if (distanceKm(anchorLat, anchorLng, lat, lng) > _cacheRadiusKm) {
      return '';
    }
    return cached.toUpperCase();
  }

  static double distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_deg2rad(lat1)) *
            cos(_deg2rad(lat2)) *
            sin(dLon / 2) *
            sin(dLon / 2);
    // Clamp: floating point can push `a` past 1 near antipodal points,
    // which would make sqrt(1 - a) NaN.
    final clamped = a.clamp(0.0, 1.0);
    return r * 2 * atan2(sqrt(clamped), sqrt(1 - clamped));
  }

  static double _deg2rad(double deg) => deg * (pi / 180);

  /// Anchor precision: 4 decimal places (~11 m), the same policy
  /// as BackgroundRescheduleService.roundCoordinate for
  /// last_known_lat/lng. The anchor only feeds 1 km / 50 km
  /// distance checks, so a raw GPS fix (metre-level, many
  /// decimals) must never be persisted here — it was the one
  /// stored location that kept full precision indefinitely.
  static double roundAnchorCoordinate(double value) =>
      (value * 10000).roundToDouble() / 10000;

  /// Rewrites a legacy full-precision anchor at rounded
  /// precision. Epoch/gate checked before each write, like
  /// every other prefs write in this class.
  static Future<void> _migrateAnchorPrecision(
    SharedPreferences prefs,
    int epoch,
    bool requireOnboardingDone,
  ) async {
    for (final key in const [_latKey, _lngKey]) {
      final value = prefs.getDouble(key);
      if (value == null || !value.isFinite) continue;
      final rounded = roundAnchorCoordinate(value);
      if (rounded == value) continue;
      if (!await _writeAllowed(prefs, epoch, requireOnboardingDone)) {
        return;
      }
      await prefs.setDouble(key, rounded);
    }
  }

  /// Moving further than this from the saved place means the cached
  /// country can no longer be trusted and is cleared pre-save.
  static const double countryReResolveDistanceKm = 10;

  /// A fix this close to the country anchor is the same place: the
  /// verified country is reused without a geocode round-trip.
  static const double samePlaceKm = 1;

  static const Duration geocodeNegativeCacheTtl = Duration(hours: 1);

  /// Negative geocode cache, keyed by rounded coordinates AND the
  /// geocoder identity (tests inject different geocoders; production
  /// always uses the same default). Cleared by delete-my-data.
  static final Map<String, DateTime> _negativeCache = {};

  static void resetCaches() => _negativeCache.clear();

  /// Drops the cached country and its anchor. Epoch-checked before
  /// every write: a clear started before delete-my-data must not
  /// land after it (and, with [requireOnboardingDone], a background
  /// isolate re-reads the gate after reload before writing).
  static Future<void> clearCachedCountry([
    SharedPreferences? prefs,
    int? epoch,
    bool requireOnboardingDone = false,
  ]) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final p = prefs ?? await SharedPreferences.getInstance();
    for (final key in const [_countryKey, _latKey, _lngKey]) {
      if (!await _writeAllowed(p, startEpoch, requireOnboardingDone)) return;
      await p.remove(key);
    }
  }

  /// Shared write gate for every prefs write in this class:
  /// foreground = data epoch still current; background isolate
  /// (which cannot see the foreground epoch) additionally re-reads
  /// onboarding after [SharedPreferences.reload], so a task running
  /// during delete-my-data stops writing once the wipe lands.
  static Future<bool> _writeAllowed(
    SharedPreferences prefs,
    int epoch,
    bool requireOnboardingDone,
  ) async {
    if (!DataEpoch.isCurrent(epoch)) return false;
    if (requireOnboardingDone) {
      await prefs.reload();
      if (!(prefs.getBool('onboarding_done') ?? false)) return false;
      if (!DataEpoch.isCurrent(epoch)) return false;
    }
    return true;
  }

  /// Call BEFORE saving a fresh GPS fix's coordinates: if the fix is
  /// far from the saved place (or from the country anchor), the old
  /// country is dropped first, so a process death between writes
  /// leaves "new place, unknown country" (re-geocoded next time),
  /// never "new place, previous country's method".
  static Future<void> prepareForGpsFix(
    double lat,
    double lng, {
    int? epoch,
    bool requireOnboardingDone = false,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final savedLat = prefs.getDouble('last_known_lat');
    final savedLng = prefs.getDouble('last_known_lng');
    final anchorLat = prefs.getDouble(_latKey);
    final anchorLng = prefs.getDouble(_lngKey);
    final movedFromSaved =
        savedLat != null &&
        savedLng != null &&
        distanceKm(savedLat, savedLng, lat, lng) > countryReResolveDistanceKm;
    final anchorFar =
        anchorLat != null &&
        anchorLng != null &&
        distanceKm(anchorLat, anchorLng, lat, lng) > _cacheRadiusKm;
    if (movedFromSaved || anchorFar) {
      await clearCachedCountry(prefs, startEpoch, requireOnboardingDone);
    }
  }

  /// Resolves (and caches, with anchor = this fix) the country for a
  /// GPS fix under the unified anchor policy. [geocoder] is
  /// injectable for tests; the wait is bounded by [timeout] so a
  /// slow platform geocoder never holds up prayer times.
  static Future<String> resolveCountryForFix(
    double lat,
    double lng, {
    Future<String> Function(double lat, double lng)? geocoder,
    Duration timeout = const Duration(seconds: 2),
    DateTime Function()? clock,
    int? epoch,
    bool requireOnboardingDone = false,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final now = (clock ?? DateTime.now)();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await _migrateAnchorPrecision(prefs, startEpoch, requireOnboardingDone);
    final verified = verifiedCachedCountry(prefs, lat, lng);
    final anchorLat = prefs.getDouble(_latKey);
    final anchorLng = prefs.getDouble(_lngKey);
    final anchorDist = (anchorLat == null || anchorLng == null)
        ? null
        : distanceKm(anchorLat, anchorLng, lat, lng);
    if (verified.isNotEmpty &&
        anchorDist != null &&
        anchorDist <= samePlaceKm) {
      return verified;
    }
    final effectiveGeocoder =
        geocoder ??
        ((la, ln) => getCountryCode(
          la,
          ln,
          forceRefresh: true,
          epoch: startEpoch,
          requireOnboardingDone: requireOnboardingDone,
        ));
    final key =
        '${lat.toStringAsFixed(2)},${lng.toStringAsFixed(2)}'
        '|${geocoder == null ? 'default' : identityHashCode(geocoder)}';
    final retryAfter = _negativeCache[key];
    if (retryAfter != null && now.isBefore(retryAfter)) {
      // Recently failed here: keep a still-plausible verified country
      // (same area), otherwise stay unknown until the TTL expires —
      // '' is retried, never pinned forever.
      return (verified.isNotEmpty &&
              anchorDist != null &&
              anchorDist <= countryReResolveDistanceKm)
          ? verified
          : '';
    }
    try {
      final code = await effectiveGeocoder(lat, lng).timeout(timeout);
      if (code.isNotEmpty) {
        final upper = code.toUpperCase();
        // Epoch/gate checked before EACH write: delete landing
        // mid-save must not leave a resurrected country+anchor.
        if (!await _writeAllowed(prefs, startEpoch, requireOnboardingDone)) {
          return '';
        }
        await prefs.setString(_countryKey, upper);
        if (!await _writeAllowed(prefs, startEpoch, requireOnboardingDone)) {
          return '';
        }
        await prefs.setDouble(_latKey, roundAnchorCoordinate(lat));
        if (!await _writeAllowed(prefs, startEpoch, requireOnboardingDone)) {
          return '';
        }
        await prefs.setDouble(_lngKey, roundAnchorCoordinate(lng));
        _negativeCache.remove(key);
        return upper;
      }
      throw StateError('empty geocode');
    } catch (_) {
      _negativeCache[key] = now.add(geocodeNegativeCacheTtl);
      if (verified.isNotEmpty &&
          anchorDist != null &&
          anchorDist <= countryReResolveDistanceKm) {
        return verified;
      }
      // Travelled (or anchor unusable) and geocode failed: unknown,
      // and make sure no stale country remains to be read back.
      await clearCachedCountry(prefs, startEpoch, requireOnboardingDone);
      return '';
    }
  }

  /// Records a country the user picked manually (city picker), so the
  /// method matches their choice even without geocoding.
  static Future<void> saveManualCountry(
    String countryCode,
    double lat,
    double lng, {
    int? epoch,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final prefs = await SharedPreferences.getInstance();
    if (!await _writeAllowed(prefs, startEpoch, false)) return;
    await prefs.setString(_countryKey, countryCode.toUpperCase());
    if (!await _writeAllowed(prefs, startEpoch, false)) return;
    await prefs.setDouble(_latKey, roundAnchorCoordinate(lat));
    if (!await _writeAllowed(prefs, startEpoch, false)) return;
    await prefs.setDouble(_lngKey, roundAnchorCoordinate(lng));
  }

  /// Returns the ISO country code, or '' when it cannot be determined.
  static Future<String> getCountryCode(
    double lat,
    double lng, {
    bool forceRefresh = false,
    int? epoch,
    bool requireOnboardingDone = false,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final prefs = await SharedPreferences.getInstance();

    if (!forceRefresh) {
      final cached = prefs.getString(_countryKey);
      final oldLat = prefs.getDouble(_latKey);
      final oldLng = prefs.getDouble(_lngKey);
      // Unified anchor policy: reuse without geocoding only at the
      // same place (<=1 km from the anchor). A 50 km reuse radius
      // pinned the previous country's method across nearby borders.
      if (cached != null &&
          cached.isNotEmpty &&
          oldLat != null &&
          oldLng != null &&
          distanceKm(oldLat, oldLng, lat, lng) <= samePlaceKm) {
        return cached.toUpperCase();
      }
    }

    try {
      final placemarks = await placemarkFromCoordinates(
        lat,
        lng,
      ).timeout(const Duration(seconds: 5), onTimeout: () => <Placemark>[]);
      for (final p in placemarks) {
        final code = p.isoCountryCode;
        if (code != null && code.isNotEmpty) {
          final upper = code.toUpperCase();
          if (!await _writeAllowed(prefs, startEpoch, requireOnboardingDone)) {
            return '';
          }
          await prefs.setString(_countryKey, upper);
          if (!await _writeAllowed(prefs, startEpoch, requireOnboardingDone)) {
            return '';
          }
          await prefs.setDouble(_latKey, roundAnchorCoordinate(lat));
          if (!await _writeAllowed(prefs, startEpoch, requireOnboardingDone)) {
            return '';
          }
          await prefs.setDouble(_lngKey, roundAnchorCoordinate(lng));
          return upper;
        }
      }
    } catch (_) {
      // Offline / no geocoder: unknown country, caller uses MWL default.
    }
    return '';
  }
}

import 'dart:math';

import 'package:geocoding/geocoding.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Country resolution for choosing the official calculation method.
///
/// Rules (local-first, no silent wrong answers):
/// - Reverse geocoding is the only source of a country code.
/// - The old hand-drawn bounding boxes were removed: they classified
///   Dubai/Doha/Manama as Saudi Arabia and Amman/Jerusalem as Egypt, and
///   ran BEFORE geocoding, so the wrong answer was cached permanently.
/// - Unknown country is '' (empty), never a silent 'US'. Callers treat
///   '' as "use the global default method (MWL)".
/// - A cached country is reused only within 50 km of where it was
///   resolved; travelling further forces a fresh geocode.
class LocationUtils {
  static const countryCodePrefsKey = 'cached_country_code';

  static const _countryKey = countryCodePrefsKey;
  static const _latKey = 'loc_utils_lat';
  static const _lngKey = 'loc_utils_lng';
  static const double _cacheRadiusKm = 50;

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
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  static double _deg2rad(double deg) => deg * (pi / 180);

  static Future<void> updateCoordinateCache(double lat, double lng) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_latKey, lat);
    await prefs.setDouble(_lngKey, lng);
  }

  /// Records a country the user picked manually (city picker), so the
  /// method matches their choice even without geocoding.
  static Future<void> saveManualCountry(
    String countryCode,
    double lat,
    double lng,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_countryKey, countryCode.toUpperCase());
    await prefs.setDouble(_latKey, lat);
    await prefs.setDouble(_lngKey, lng);
  }

  /// Returns the ISO country code, or '' when it cannot be determined.
  static Future<String> getCountryCode(
    double lat,
    double lng, {
    bool forceRefresh = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    if (!forceRefresh) {
      final cached = prefs.getString(_countryKey);
      final oldLat = prefs.getDouble(_latKey);
      final oldLng = prefs.getDouble(_lngKey);
      if (cached != null &&
          cached.isNotEmpty &&
          oldLat != null &&
          oldLng != null &&
          distanceKm(oldLat, oldLng, lat, lng) <= _cacheRadiusKm) {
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
          await prefs.setString(_countryKey, upper);
          await prefs.setDouble(_latKey, lat);
          await prefs.setDouble(_lngKey, lng);
          return upper;
        }
      }
    } catch (_) {
      // Offline / no geocoder: unknown country, caller uses MWL default.
    }
    return '';
  }
}

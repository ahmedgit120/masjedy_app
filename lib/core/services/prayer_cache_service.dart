import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:mosques_app/features/home/model/home_model.dart';
import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'background_reschedule_service.dart';
import 'data_epoch.dart';

/// Prayer-times cache with a complete validation key.
///
/// A cached entry is valid only when ALL of these match the CURRENT
/// request (not stale preference values, which was the old bug):
/// calendar day in the location timezone, coordinates within 5 km,
/// timezone, method id, and the full settings fragment
/// (method override + madhab + high-latitude rule + adjustments).
/// Corrupt entries are deleted and ignored — never crash, never 00:00.
class PrayerCacheService {
  PrayerCacheService._();

  static const String cacheKey = 'cached_prayer_times_json';
  static const String savedAtKey = 'cached_prayer_times_saved_at';
  static const String _cacheKey = cacheKey;
  static const String _savedAtKey = savedAtKey;

  /// 5 km, not 25: at 25 km a GPS fix in a neighbouring town
  /// (or across a method/timezone boundary the other key fields
  /// do not catch) silently reused the old place's times, which
  /// can be minutes off. 5 km still absorbs GPS jitter and
  /// same-neighbourhood movement; anything further recalculates
  /// locally in milliseconds, so the tighter radius costs nothing.
  static const double locationThresholdKm = 5;
  static const double _locationThresholdKm = locationThresholdKm;

  static Future<void> savePrayerTimes(
    AladhanPrayerTimesModel prayerTimes, {
    required bool manual,
    int? epoch,
  }) async {
    // Fallback zone: never persist, never invalidate existing cache.
    if (prayerTimes.timezoneIsFallback) return;
    final startEpoch = epoch ?? DataEpoch.current;
    final prefs = await SharedPreferences.getInstance();
    // Delete-my-data bumped the epoch while we waited: a pre-delete
    // result must not resurrect cache/location after the wipe.
    // Epoch checked before EVERY write, and passed through to
    // cacheLastLocation (it used to be dropped there).
    if (!DataEpoch.isCurrent(startEpoch)) return;
    await prefs.setString(_cacheKey, jsonEncode(prayerTimes.toJson()));
    if (!DataEpoch.isCurrent(startEpoch)) return;
    await prefs.setInt(_savedAtKey, DateTime.now().millisecondsSinceEpoch);
    if (prayerTimes.countryCode.isNotEmpty) {
      if (!DataEpoch.isCurrent(startEpoch)) return;
      await prefs.setString(
        LocationUtils.countryCodePrefsKey,
        prayerTimes.countryCode,
      );
    }
    if (!DataEpoch.isCurrent(startEpoch)) return;
    await prefs.setString(
      TimezoneResolver.ianaTimezonePrefsKey,
      prayerTimes.ianaTimezone,
    );
    await BackgroundRescheduleService.cacheLastLocation(
      prayerTimes.latitude,
      prayerTimes.longitude,
      manual: manual,
      epoch: startEpoch,
    );
  }

  /// Raw load without validation. Prefer [loadValidCachedPrayerTimes];
  /// this exists for diagnostics and legacy callers.
  static Future<AladhanPrayerTimesModel?> loadCachedPrayerTimes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) throw const FormatException('map');
      return AladhanPrayerTimesModel.fromJson(map);
    } catch (_) {
      await prefs.remove(_cacheKey);
      await prefs.remove(_savedAtKey);
      return null;
    }
  }

  /// Validated load against the current location/day/settings.
  /// Returns null (and lets the caller calculate locally) on any mismatch.
  static Future<AladhanPrayerTimesModel?> loadValidCachedPrayerTimes({
    required double latitude,
    required double longitude,
    required String ianaTimezone,
    required String methodId,
    required String settingsKey,
    DateTime? date,
  }) async {
    final cached = await loadCachedPrayerTimes();
    if (cached == null) return null;
    return isValidFor(
          cached,
          latitude: latitude,
          longitude: longitude,
          ianaTimezone: ianaTimezone,
          methodId: methodId,
          settingsKey: settingsKey,
          date: date,
        )
        ? cached
        : null;
  }

  /// Pure validation logic, unit-tested directly.
  static bool isValidFor(
    AladhanPrayerTimesModel cached, {
    required double latitude,
    required double longitude,
    required String ianaTimezone,
    required String methodId,
    required String settingsKey,
    DateTime? date,
  }) {
    final expectedDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
    if (cached.date.year != expectedDate.year ||
        cached.date.month != expectedDate.month ||
        cached.date.day != expectedDate.day) {
      return false;
    }
    if (TimezoneResolver.canonicalZoneName(cached.ianaTimezone) !=
        TimezoneResolver.canonicalZoneName(ianaTimezone)) {
      return false;
    }
    if (cached.methodId != methodId) return false;
    if (cached.settingsKey != settingsKey) return false;
    final dist = LocationUtils.distanceKm(
      latitude,
      longitude,
      cached.latitude,
      cached.longitude,
    );
    return dist <= _locationThresholdKm;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cacheKey);
    await prefs.remove(_savedAtKey);
  }
}

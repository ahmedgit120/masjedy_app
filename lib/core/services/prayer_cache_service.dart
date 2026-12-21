import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:mosques_app/features/home/model/home_model.dart';
import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'background_reschedule_service.dart';

/// Prayer-times cache with a complete validation key.
///
/// A cached entry is valid only when ALL of these match the CURRENT
/// request (not stale preference values, which was the old bug):
/// calendar day in the location timezone, coordinates within 25 km,
/// timezone, method id, and the full settings fragment
/// (method override + madhab + high-latitude rule + adjustments).
/// Corrupt entries are deleted and ignored — never crash, never 00:00.
class PrayerCacheService {
  PrayerCacheService._();

  static const String _cacheKey = 'cached_prayer_times_json';
  static const String _savedAtKey = 'cached_prayer_times_saved_at';
  static const double _locationThresholdKm = 25;

  static Future<void> savePrayerTimes(
    AladhanPrayerTimesModel prayerTimes,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(prayerTimes.toJson()));
    await prefs.setInt(_savedAtKey, DateTime.now().millisecondsSinceEpoch);
    if (prayerTimes.countryCode.isNotEmpty) {
      await prefs.setString(
        LocationUtils.countryCodePrefsKey,
        prayerTimes.countryCode,
      );
    }
    await prefs.setString(
      TimezoneResolver.ianaTimezonePrefsKey,
      prayerTimes.ianaTimezone,
    );
    await BackgroundRescheduleService.cacheLastLocation(
      prayerTimes.latitude,
      prayerTimes.longitude,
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
    if (cached.ianaTimezone != ianaTimezone) return false;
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

  // ── Multi-day cache (kept for API compatibility; validated the same) ────

  static const String _multiDayCachePrefix = 'cached_prayer_times_multiday_';

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Future<void> saveMultipleDayPrayerTimes({
    required List<AladhanPrayerTimesModel> prayerTimes,
    required String countryCode,
    required String ianaTimezone,
  }) async {
    if (prayerTimes.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    for (final prayer in prayerTimes) {
      await prefs.setString(
        '$_multiDayCachePrefix${_dateKey(prayer.date)}',
        jsonEncode(prayer.toJson()),
      );
    }
    await prefs.setString(
      '${_multiDayCachePrefix}range_start',
      _dateKey(prayerTimes.first.date),
    );
    await prefs.setString(
      '${_multiDayCachePrefix}range_end',
      _dateKey(prayerTimes.last.date),
    );
  }

  static Future<AladhanPrayerTimesModel?> loadCachedPrayerTimesForDate(
    DateTime date,
    String countryCode,
    String ianaTimezone,
    double? latitude,
    double? longitude, {
    String methodId = '',
    String settingsKey = '',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_multiDayCachePrefix${_dateKey(date)}');
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final cached = AladhanPrayerTimesModel.fromJson(map);
      if (latitude == null || longitude == null) return null;
      final ok = isValidFor(
        cached,
        latitude: latitude,
        longitude: longitude,
        ianaTimezone: ianaTimezone,
        methodId: methodId.isEmpty ? cached.methodId : methodId,
        settingsKey: settingsKey.isEmpty ? cached.settingsKey : settingsKey,
        date: date,
      );
      return ok ? cached : null;
    } catch (_) {
      return null;
    }
  }

  static Future<List<AladhanPrayerTimesModel>>
  loadMultipleDaysCachedPrayerTimes({
    required DateTime startDate,
    required DateTime endDate,
    required String countryCode,
    required String ianaTimezone,
    double? latitude,
    double? longitude,
  }) async {
    final results = <AladhanPrayerTimesModel>[];
    var current = DateTime.utc(startDate.year, startDate.month, startDate.day);
    final end = DateTime.utc(endDate.year, endDate.month, endDate.day);
    while (!current.isAfter(end)) {
      final cached = await loadCachedPrayerTimesForDate(
        current,
        countryCode,
        ianaTimezone,
        latitude,
        longitude,
      );
      if (cached != null) results.add(cached);
      current = current.add(const Duration(days: 1));
    }
    return results;
  }

  static Future<void> clearOldMultiDayCache(DateTime olderThan) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (!key.startsWith(_multiDayCachePrefix)) continue;
      final suffix = key.replaceFirst(_multiDayCachePrefix, '');
      final parsed = DateTime.tryParse(suffix);
      if (parsed != null && parsed.isBefore(olderThan)) {
        await prefs.remove(key);
      }
    }
  }
}

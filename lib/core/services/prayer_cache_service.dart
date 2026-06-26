import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mosques_app/features/home/model/home_model.dart';

class PrayerCacheService {
  PrayerCacheService._();

  static const String _cacheKey = 'cached_prayer_times_json';
  static const double _locationThresholdMeters = 50000;

  static Future<void> savePrayerTimes(
    AladhanPrayerTimesModel prayerTimes,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(prayerTimes.toJson()));
    await prefs.setString(
      LocationUtils.countryCodePrefsKey,
      prayerTimes.countryCode,
    );
    await prefs.setString(
      TimezoneResolver.ianaTimezonePrefsKey,
      prayerTimes.ianaTimezone,
    );
    await prefs.setDouble(
      BackgroundRescheduleService.prefsLat,
      prayerTimes.latitude,
    );
    await prefs.setDouble(
      BackgroundRescheduleService.prefsLng,
      prayerTimes.longitude,
    );
  }

  static Future<AladhanPrayerTimesModel?> loadCachedPrayerTimes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return null;

    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AladhanPrayerTimesModel.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  static Future<AladhanPrayerTimesModel?> loadValidCachedPrayerTimes() async {
    final cached = await loadCachedPrayerTimes();
    if (cached == null) return null;

    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
    final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
    final countryCode = prefs.getString(LocationUtils.countryCodePrefsKey);
    final ianaTimezone = prefs.getString(TimezoneResolver.ianaTimezonePrefsKey);

    if (lat == null ||
        lng == null ||
        countryCode == null ||
        ianaTimezone == null) {
      return null;
    }

    if (!_isSameDay(cached.date, ianaTimezone)) {
      return null;
    }
    if (cached.countryCode.toUpperCase() != countryCode.toUpperCase()) {
      return null;
    }
    if (cached.ianaTimezone != ianaTimezone) {
      return null;
    }
    if (!_isSameMethod(cached.methodName, countryCode)) {
      return null;
    }
    if (!_isSameLocation(lat, lng, cached.latitude, cached.longitude)) {
      return null;
    }

    return cached;
  }

  static bool _isSameDay(DateTime cachedDate, String ianaTimezone) {
    final now = TimezoneResolver.nowAt(ianaTimezone);
    return cachedDate.year == now.year &&
        cachedDate.month == now.month &&
        cachedDate.day == now.day;
  }

  static bool _isSameLocation(
    double oldLat,
    double oldLng,
    double newLat,
    double newLng,
  ) {
    final distance = Geolocator.distanceBetween(oldLat, oldLng, newLat, newLng);
    return distance <= _locationThresholdMeters;
  }

  static bool _isSameMethod(String cachedMethod, String countryCode) {
    return cachedMethod == PrayerMethodMapper.methodNameForCountry(countryCode);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Multi-day cache support for prefetching and offline notifications
  // ─────────────────────────────────────────────────────────────────────────

  /// Cache key prefix for multi-day stored prayer times (JSON list)
  static const String _multiDayCachePrefix = 'cached_prayer_times_multiday_';

  /// Save multiple days of prayer times to cache (for prefetching strategy).
  ///
  /// Stores prayer times as a JSON list by date range identifier.
  /// Useful when prefetching 7-30 days for offline notification scheduling.
  static Future<void> saveMultipleDayPrayerTimes({
    required List<AladhanPrayerTimesModel> prayerTimes,
    required String countryCode,
    required String ianaTimezone,
  }) async {
    if (prayerTimes.isEmpty) return;

    try {
      final prefs = await SharedPreferences.getInstance();

      // Save location metadata for validation
      await prefs.setString(LocationUtils.countryCodePrefsKey, countryCode);
      await prefs.setString(
        TimezoneResolver.ianaTimezonePrefsKey,
        ianaTimezone,
      );

      // Store each day with its date as key for easy retrieval
      for (final prayer in prayerTimes) {
        final dateKey =
            '${_multiDayCachePrefix}${prayer.date.toString().split(' ')[0]}';
        await prefs.setString(dateKey, jsonEncode(prayer.toJson()));
      }

      // Store metadata: range start and end for validation
      final firstDate = prayerTimes.first.date.toString().split(' ')[0];
      final lastDate = prayerTimes.last.date.toString().split(' ')[0];
      await prefs.setString('${_multiDayCachePrefix}range_start', firstDate);
      await prefs.setString('${_multiDayCachePrefix}range_end', lastDate);
    } catch (e) {
      // Log but don't throw — cache is not critical
      print('[PrayerCacheService] Error saving multi-day cache: $e');
    }
  }

  /// Load prayer times for a specific date from multi-day cache.
  ///
  /// Returns cached prayer times for the given date if available.
  /// Validates that the cache matches current location and method.
  static Future<AladhanPrayerTimesModel?> loadCachedPrayerTimesForDate(
    DateTime date,
    String countryCode,
    String ianaTimezone,
    double? latitude,
    double? longitude,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dateStr = date.toString().split(' ')[0]; // YYYY-MM-DD
      final key = '${_multiDayCachePrefix}$dateStr';

      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return null;

      final map = jsonDecode(raw) as Map<String, dynamic>;
      final cached = AladhanPrayerTimesModel.fromJson(map);

      // Validate location hasn't changed significantly
      if (latitude != null && longitude != null) {
        if (!_isSameLocation(
          latitude,
          longitude,
          cached.latitude,
          cached.longitude,
        )) {
          return null; // Location changed
        }
      }

      // Validate country and method still match
      if (cached.countryCode.toUpperCase() != countryCode.toUpperCase()) {
        return null;
      }
      if (!_isSameMethod(cached.methodName, countryCode)) {
        return null;
      }
      if (cached.ianaTimezone != ianaTimezone) {
        return null;
      }

      return cached;
    } catch (e) {
      return null; // Silently fail
    }
  }

  /// Load multiple days of prayer times from cache.
  ///
  /// Returns a list of cached prayer times for the date range.
  /// Skips any dates that don't have cached data.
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
    var currentDate = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);

    while (!currentDate.isAfter(end)) {
      final cached = await loadCachedPrayerTimesForDate(
        currentDate,
        countryCode,
        ianaTimezone,
        latitude,
        longitude,
      );

      if (cached != null) {
        results.add(cached);
      }

      currentDate = currentDate.add(const Duration(days: 1));
    }

    return results;
  }

  /// Clear old multi-day cache entries (useful for storage management).
  ///
  /// Removes cached entries older than the specified date.
  static Future<void> clearOldMultiDayCache(DateTime olderThan) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys();

      final keysToRemove = <String>[];
      for (final key in keys) {
        if (key.startsWith(_multiDayCachePrefix) &&
            !key.endsWith('_range_start') &&
            !key.endsWith('_range_end')) {
          // Extract date from key: cached_prayer_times_multiday_YYYY-MM-DD
          try {
            final dateStr = key.replaceFirst(_multiDayCachePrefix, '');
            if (dateStr.length >= 10) {
              final date = DateTime.parse(dateStr.substring(0, 10));
              if (date.isBefore(olderThan)) {
                keysToRemove.add(key);
              }
            }
          } catch (e) {
            // Skip malformed keys
          }
        }
      }

      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
    } catch (e) {
      print('[PrayerCacheService] Error clearing old cache: $e');
    }
  }
}

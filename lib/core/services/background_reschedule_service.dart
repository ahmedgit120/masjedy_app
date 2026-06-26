import 'dart:developer' as dev;

import 'timezone_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'adhan_prayer_service.dart';
import 'notification_service.dart';
import 'app_logger.dart';
import 'prayer_api_service.dart';
import 'prayer_cache_service.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'initialization_guard.dart';

const _uniqueName = 'prayerNotificationReschedule';
const _uniqueNamePeriodic = 'prayerNotificationDailySync';

@pragma('vm:entry-point')
void rescheduleCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    final startTime = DateTime.now();
    try {
      AppLogger.bgTaskStart('BackgroundReschedule', details: taskName);
      await BackgroundRescheduleService._rescheduleAll();
      final elapsed = DateTime.now().difference(startTime);
      AppLogger.bgTaskComplete(
        'BackgroundReschedule',
        durationMs: elapsed.inMilliseconds,
      );
      return true;
    } catch (e, st) {
      AppLogger.bgTaskFailure(
        'BackgroundReschedule',
        error: e.toString(),
        stackTrace: st,
      );
      dev.log('[BackgroundReschedule] FAILED: $e', error: e, stackTrace: st);
      return false;
    }
  });
}

class BackgroundRescheduleService {
  BackgroundRescheduleService._();

  static const prefsLat = 'last_known_lat';
  static const prefsLng = 'last_known_lng';
  static const _prefsAzanKey = 'azan_enabled';

  static Future<void> registerTasks() async {
    if (!InitializationGuard.tryInit('BackgroundRescheduleService')) {
      return;
    }

    AppLogger.bgTaskStart('RegisterBackgroundTasks');
    try {
      await Workmanager().registerOneOffTask(
        _uniqueName,
        _uniqueName,
        initialDelay: const Duration(minutes: 1),
        existingWorkPolicy: ExistingWorkPolicy.replace,
        constraints: Constraints(networkType: NetworkType.notRequired),
      );
      await Workmanager().registerPeriodicTask(
        _uniqueNamePeriodic,
        _uniqueNamePeriodic,
        frequency: const Duration(hours: 6),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.notRequired),
      );
      AppLogger.bgTaskComplete('RegisterBackgroundTasks', durationMs: 0);
      InitializationGuard.markReady('BackgroundRescheduleService');
    } catch (e, st) {
      AppLogger.bgTaskFailure(
        'RegisterBackgroundTasks',
        error: e.toString(),
        stackTrace: st,
      );
      InitializationGuard.markFailed(
        'BackgroundRescheduleService',
        reason: e.toString(),
      );
      rethrow;
    }
  }

  static Future<void> cacheLastLocation(double lat, double lng) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefsLat, lat);
      await prefs.setDouble(prefsLng, lng);
      AppLogger.locationCache(hit: true, ageSecs: 0);
    } catch (e) {
      AppLogger.exception('cacheLastLocation', e);
    }
  }

  // ── Core background work ──────────────────────────────────────────────────

  /// Reschedules prayer notifications in the background.
  ///
  /// CRITICAL: Uses the foreground NotificationService singleton (already initialized
  /// in main.dart), NOT a new plugin instance. This prevents duplicate channel
  /// creation and initialization race conditions.
  static Future<bool> _rescheduleAll() async {
    try {
      // Timezone should already be initialized from main.dart
      // Ensure it's still available (safe re-call, idempotent)
      await TimezoneService.ensureInitialized();

      final prefs = await SharedPreferences.getInstance();

      // Get location (cached or fresh GPS)
      final lat = prefs.getDouble(prefsLat);
      final lng = prefs.getDouble(prefsLng);

      double latitude, longitude;
      if (lat != null && lng != null) {
        latitude = lat;
        longitude = lng;
        AppLogger.locationCache(hit: true, ageSecs: 0);
      } else {
        try {
          AppLogger.bgTaskStart('FetchGPS-Background');
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 10),
            ),
          );
          latitude = pos.latitude;
          longitude = pos.longitude;
          await cacheLastLocation(latitude, longitude);
          AppLogger.bgTaskComplete('FetchGPS-Background', durationMs: 0);
        } catch (e) {
          AppLogger.locationCache(hit: false, ageSecs: 0);
          dev.log('[BackgroundReschedule] No location — cannot reschedule: $e');
          return false;
        }
      }

      // Get cached country code + timezone
      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? 'US';
      final ianaTimezone =
          prefs.getString(TimezoneResolver.ianaTimezonePrefsKey) ??
          TimezoneResolver.fromCountryCode(countryCode);
      final azanEnabled = prefs.getBool(_prefsAzanKey) ?? false;

      // Calculate prayer times using sync method (no network)
      final location = tz.getLocation(ianaTimezone);
      final todayCalcDate = TimezoneResolver.todayAt(ianaTimezone);
      final tomorrowCalcDate = todayCalcDate.add(const Duration(days: 1));

      Map<String, tz.TZDateTime> buildDayMap(DateTime calcDate) {
        final result = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: latitude,
          longitude: longitude,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: calcDate,
        );

        String fmt(DateTime? utc) =>
            TimezoneResolver.formatHhMm(utc, ianaTimezone);
        tz.TZDateTime toScheduleDateTime(String hhmm) {
          final parts = hhmm.split(':');
          final h = int.tryParse(parts[0]) ?? 0;
          final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
          final localNow = tz.TZDateTime.now(location);
          return tz.TZDateTime(
            location,
            localNow.year,
            localNow.month,
            localNow.day,
            h,
            m,
          );
        }

        return {
          'Fajr': toScheduleDateTime(fmt(result.prayerTimes.fajr)),
          'Dhuhr': toScheduleDateTime(fmt(result.prayerTimes.dhuhr)),
          'Asr': toScheduleDateTime(fmt(result.prayerTimes.asr)),
          'Maghrib': toScheduleDateTime(fmt(result.prayerTimes.maghrib)),
          'Isha': toScheduleDateTime(fmt(result.prayerTimes.isha)),
        };
      }

      final todayMap = buildDayMap(todayCalcDate);

      final tomorrowLocal = tz.TZDateTime.now(
        location,
      ).add(const Duration(days: 1));
      Map<String, tz.TZDateTime> buildTomorrowMap() {
        final result = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: latitude,
          longitude: longitude,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: tomorrowCalcDate,
        );

        String fmt(DateTime? utc) =>
            TimezoneResolver.formatHhMm(utc, ianaTimezone);
        tz.TZDateTime toScheduleDateTime(String hhmm) {
          final parts = hhmm.split(':');
          final h = int.tryParse(parts[0]) ?? 0;
          final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
          return tz.TZDateTime(
            location,
            tomorrowLocal.year,
            tomorrowLocal.month,
            tomorrowLocal.day,
            h,
            m,
          );
        }

        return {
          'Fajr': toScheduleDateTime(fmt(result.prayerTimes.fajr)),
          'Dhuhr': toScheduleDateTime(fmt(result.prayerTimes.dhuhr)),
          'Asr': toScheduleDateTime(fmt(result.prayerTimes.asr)),
          'Maghrib': toScheduleDateTime(fmt(result.prayerTimes.maghrib)),
          'Isha': toScheduleDateTime(fmt(result.prayerTimes.isha)),
        };
      }

      final prayerDays = [todayMap, buildTomorrowMap()];

      // Use the foreground NotificationService singleton to schedule notifications
      // This reuses the already-initialized plugin and channels
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
      );

      AppLogger.notifSchedule(
        'AllPrayers',
        count: prayerDays.length * 5,
        timezone: ianaTimezone,
      );
      dev.log(
        '[BackgroundReschedule] Done — scheduled prayers, azan=${azanEnabled ? "on" : "off"}, tz=$ianaTimezone',
      );
      return true;
    } catch (e, st) {
      dev.log('[BackgroundReschedule] Exception: $e', error: e, stackTrace: st);
      return false;
    }
  }

  /// Prefetches prayer times for multiple days and caches them for offline support.
  ///
  /// BACKGROUND SYNC: Runs periodically (e.g., every 6 hours) to ensure future
  /// prayer times are cached and available for offline notification scheduling.
  /// Uses API-first strategy with fallback to local calculation.
  ///
  /// This enables the app to schedule notifications for 7-30 days in advance,
  /// even if the user never opens the app again.
  ///
  /// Parameters:
  /// - [daysToPreload] — how many days to prefetch (default 7, configurable up to 30)
  /// - [networkRequired] — if true, skips prefetch when no network (only local calc)
  ///
  /// Returns true if prefetch succeeded, false otherwise (not a hard failure).
  static Future<bool> prefetchMultipleDaysPrayers({
    int daysToPreload = 7,
    bool networkRequired = false,
  }) async {
    try {
      AppLogger.bgTaskStart(
        'PrefetchMultipleDays',
        details: 'days=$daysToPreload',
      );

      // Timezone should be initialized from main.dart
      await TimezoneService.ensureInitialized();

      final prefs = await SharedPreferences.getInstance();

      // Get cached location
      final lat = prefs.getDouble(prefsLat);
      final lng = prefs.getDouble(prefsLng);

      if (lat == null || lng == null) {
        AppLogger.bgTaskFailure(
          'PrefetchMultipleDays',
          error: 'No cached location available',
        );
        return false; // Can't prefetch without location
      }

      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? 'US';
      final ianaTimezone =
          prefs.getString(TimezoneResolver.ianaTimezonePrefsKey) ??
          TimezoneResolver.fromCountryCode(countryCode);

      // Limit daysToPreload to reasonable range
      final safeDaysToPreload = daysToPreload.clamp(1, 30);

      // Try to fetch from API (multiple days)
      final startDate = TimezoneResolver.todayAt(ianaTimezone);

      final results = <AladhanPrayerTimesModel>[];
      final startTime = DateTime.now();

      for (int i = 0; i < safeDaysToPreload; i++) {
        final date = startDate.add(Duration(days: i));

        try {
          // Try API first for this date
          final apiResult = await PrayerApiService.fetchPrayerTimes(
            latitude: lat,
            longitude: lng,
            altitude: 0,
            countryCode: countryCode,
            ianaTimezone: ianaTimezone,
            date: date,
          );
          results.add(apiResult);
          AppLogger.apiSuccess('AlAdhan-API', statusCode: 200, durationMs: 0);
        } catch (e) {
          if (networkRequired) {
            AppLogger.bgTaskFailure(
              'PrefetchMultipleDays',
              error: 'Network required but API fetch failed for $date: $e',
            );
            return false;
          }

          // Fall back to local calculation for this date
          try {
            final calcResult = AdhanPrayerService.calculatePrayerTimesSync(
              latitude: lat,
              longitude: lng,
              countryCode: countryCode,
              ianaTimezone: ianaTimezone,
              date: date,
            );

            final fallbackPrayer =
                AladhanPrayerTimesModel.fromPrayerCalculationResult(
                  result: calcResult,
                  latitude: lat,
                  longitude: lng,
                  countryCode: countryCode,
                  date: date,
                );
            results.add(fallbackPrayer);
          } catch (calcE) {
            AppLogger.bgTaskFailure(
              'PrefetchMultipleDays',
              error: 'Failed for date ${date.toString().split(' ')[0]}: $calcE',
            );
            // Continue with other dates — partial success is acceptable
          }
        }
      }

      if (results.isEmpty) {
        AppLogger.bgTaskFailure(
          'PrefetchMultipleDays',
          error: 'No prayer times obtained for any date',
        );
        return false;
      }

      // Cache all fetched/calculated prayer times
      await PrayerCacheService.saveMultipleDayPrayerTimes(
        prayerTimes: results,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
      );

      // Optionally clear cache older than 30 days
      final thirtyDaysAgo = DateTime.now().subtract(const Duration(days: 30));
      await PrayerCacheService.clearOldMultiDayCache(thirtyDaysAgo);

      final elapsed = DateTime.now().difference(startTime).inMilliseconds;
      AppLogger.bgTaskComplete('PrefetchMultipleDays', durationMs: elapsed);

      dev.log(
        '[BackgroundReschedule] Prefetched $safeDaysToPreload days, cached ${results.length} days',
      );
      return true;
    } catch (e, st) {
      AppLogger.bgTaskFailure(
        'PrefetchMultipleDays',
        error: e.toString(),
        stackTrace: st,
      );
      dev.log(
        '[BackgroundReschedule] Prefetch exception: $e',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// Reschedules notifications for multiple days (more than just today + tomorrow).
  ///
  /// Uses local calculation (sync method) for offline reliability.
  /// Call this after prefetching to ensure future notifications are scheduled.
  ///
  /// Parameters:
  /// - [daysToSchedule] — how many days to schedule notifications (default 7)
  static Future<bool> rescheduleMultipleDaysNotifications({
    int daysToSchedule = 7,
  }) async {
    try {
      AppLogger.bgTaskStart(
        'RescheduleMultipleDays',
        details: 'days=$daysToSchedule',
      );

      await TimezoneService.ensureInitialized();

      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble(prefsLat);
      final lng = prefs.getDouble(prefsLng);

      if (lat == null || lng == null) {
        return false;
      }

      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? 'US';
      final ianaTimezone =
          prefs.getString(TimezoneResolver.ianaTimezonePrefsKey) ??
          TimezoneResolver.fromCountryCode(countryCode);
      final azanEnabled = prefs.getBool(_prefsAzanKey) ?? false;

      final location = tz.getLocation(ianaTimezone);
      final safeDaysToSchedule = daysToSchedule.clamp(1, 2);
      // NotificationService currently supports canceling and rescheduling up to
      // two days worth of prayer notifications reliably.

      // Build prayer maps for each day
      final prayerDays = <Map<String, tz.TZDateTime>>[];

      for (int dayIdx = 0; dayIdx < safeDaysToSchedule; dayIdx++) {
        final calcDate = TimezoneResolver.todayAt(
          ianaTimezone,
        ).add(Duration(days: dayIdx));

        final result = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: lat,
          longitude: lng,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: calcDate,
        );

        String fmt(DateTime? utc) =>
            TimezoneResolver.formatHhMm(utc, ianaTimezone);

        tz.TZDateTime toScheduleDateTime(String hhmm, int dayOffset) {
          final parts = hhmm.split(':');
          final h = int.tryParse(parts[0]) ?? 0;
          final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
          final baseDay = tz.TZDateTime.now(location);
          return tz.TZDateTime(
            location,
            baseDay.year,
            baseDay.month,
            baseDay.day + dayOffset,
            h,
            m,
          );
        }

        prayerDays.add({
          'Fajr': toScheduleDateTime(fmt(result.prayerTimes.fajr), dayIdx),
          'Dhuhr': toScheduleDateTime(fmt(result.prayerTimes.dhuhr), dayIdx),
          'Asr': toScheduleDateTime(fmt(result.prayerTimes.asr), dayIdx),
          'Maghrib': toScheduleDateTime(
            fmt(result.prayerTimes.maghrib),
            dayIdx,
          ),
          'Isha': toScheduleDateTime(fmt(result.prayerTimes.isha), dayIdx),
        });
      }

      // Schedule all notifications
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
      );

      AppLogger.notifSchedule(
        'MultiDayPrayers',
        count: prayerDays.length * 5,
        timezone: ianaTimezone,
      );

      AppLogger.bgTaskComplete('RescheduleMultipleDays', durationMs: 0);
      return true;
    } catch (e, st) {
      AppLogger.bgTaskFailure(
        'RescheduleMultipleDays',
        error: e.toString(),
        stackTrace: st,
      );
      return false;
    }
  }
}

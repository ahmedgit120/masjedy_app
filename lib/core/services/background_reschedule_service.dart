import 'dart:developer' as dev;

import 'timezone_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'adhan_prayer_service.dart';
import 'notification_service.dart';
import 'app_logger.dart';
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
}

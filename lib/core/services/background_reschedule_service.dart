import 'dart:developer' as dev;

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'package:mosques_app/features/home/model/home_model.dart';
import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'adhan_prayer_service.dart';
import 'app_logger.dart';
import 'initialization_guard.dart';
import 'notification_service.dart';
import 'prayer_cache_service.dart';
import 'prayer_notification_config.dart';
import 'prayer_settings_service.dart';
import 'timezone_service.dart';

const _uniqueName = 'prayerNotificationReschedule';
const _uniqueNamePeriodic = 'prayerNotificationDailySync';

@pragma('vm:entry-point')
void rescheduleCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    final startTime = DateTime.now();
    try {
      AppLogger.bgTaskStart('BackgroundReschedule', details: taskName);
      final ok = await BackgroundRescheduleService._rescheduleAll();
      AppLogger.bgTaskComplete(
        'BackgroundReschedule',
        durationMs: DateTime.now().difference(startTime).inMilliseconds,
      );
      return ok;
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

/// Background notification rescheduling (local-first).
///
/// The dispatcher runs in a SEPARATE isolate: nothing initialized in
/// main() exists here. This service therefore initializes the timezone
/// database and the notification plugin itself before scheduling —
/// previously it assumed the foreground singleton was ready, so the
/// 6-hour cycle silently scheduled nothing.
class BackgroundRescheduleService {
  BackgroundRescheduleService._();

  static const prefsLat = 'last_known_lat';
  static const prefsLng = 'last_known_lng';
  static const prefsLocationSavedAt = 'last_known_location_saved_at';
  static const prefsLocationManual = 'last_known_location_manual';
  static const prefsLocationStale = 'prayer_location_stale';
  static const _prefsAzanKey = 'azan_enabled';

  /// A GPS-derived cached location older than this is not trusted for
  /// background adhan: we try a fresh fix, and if that fails we stop
  /// scheduling for a possibly-wrong city and flag it for the UI.
  /// Manually picked cities never expire.
  static const Duration maxLocationAge = Duration(days: 7);

  static Future<void> registerTasks() async {
    if (!InitializationGuard.tryInit('BackgroundRescheduleService')) {
      return;
    }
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

  static Future<void> cacheLastLocation(
    double lat,
    double lng, {
    bool manual = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefsLat, lat);
      await prefs.setDouble(prefsLng, lng);
      await prefs.setInt(
        prefsLocationSavedAt,
        DateTime.now().millisecondsSinceEpoch,
      );
      await prefs.setBool(prefsLocationManual, manual);
      await prefs.setBool(prefsLocationStale, false);
    } catch (e) {
      AppLogger.exception('cacheLastLocation', e);
    }
  }

  /// Public entry used after settings/location changes in the foreground.
  static Future<bool> rescheduleNow() => _rescheduleAll();

  static Future<bool> _rescheduleAll() async {
    try {
      // Background isolate: initialize everything ourselves.
      await TimezoneService.ensureInitialized();
      await NotificationService.instance.init();

      final prefs = await SharedPreferences.getInstance();
      var lat = prefs.getDouble(prefsLat);
      var lng = prefs.getDouble(prefsLng);
      final manual = prefs.getBool(prefsLocationManual) ?? false;
      final savedAt = prefs.getInt(prefsLocationSavedAt);
      final age = savedAt == null
          ? null
          : DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(savedAt),
            );
      final stale =
          !manual && (age == null || age > maxLocationAge) && lat != null;

      if (lat == null || lng == null || stale) {
        try {
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 10),
            ),
          );
          lat = pos.latitude;
          lng = pos.longitude;
          await cacheLastLocation(lat, lng);
          // Fresh position may be a new country: drop the cached one so
          // the method is re-resolved on next foreground load; until
          // then '' (MWL) is safer than a wrong official method.
          await prefs.remove(LocationUtils.countryCodePrefsKey);
        } catch (e) {
          if (lat == null || lng == null) {
            dev.log('[BackgroundReschedule] No location: $e');
            return false;
          }
          // Stale GPS location and no fresh fix: do not keep adhan-ing
          // for a city the user may have left. Flag for the UI instead.
          await prefs.setBool(prefsLocationStale, true);
          dev.log('[BackgroundReschedule] Location stale, skipping: $e');
          return false;
        }
      }

      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? '';
      final ianaTimezone = TimezoneResolver.fromCoordinates(lat, lng);
      final azanEnabled = prefs.getBool(_prefsAzanKey) ?? false;
      final settings = await PrayerSettingsService.load(forceReload: true);

      final prayerDays = buildPrayerDays(
        latitude: lat,
        longitude: lng,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
        days: kDaysToSchedule,
      );

      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
      );
      AppLogger.notifSchedule(
        'AllPrayers',
        count: prayerDays.length * kMaxPrayers,
        timezone: ianaTimezone,
      );
      return true;
    } catch (e, st) {
      dev.log('[BackgroundReschedule] Exception: $e', error: e, stackTrace: st);
      return false;
    }
  }

  /// Builds [days] of notification maps (incl. Sunrise) by local
  /// calculation. Shared by background, azan toggle and settings.
  static List<Map<String, tz.TZDateTime>> buildPrayerDays({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    required PrayerSettings settings,
    int days = kDaysToSchedule,
  }) {
    final location = tz.getLocation(ianaTimezone);
    final today = TimezoneResolver.todayAt(ianaTimezone);
    final result = <Map<String, tz.TZDateTime>>[];
    for (var i = 0; i < days; i++) {
      final calcDate = today.add(Duration(days: i));
      final calc = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: latitude,
        longitude: longitude,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        date: calcDate,
        settings: settings,
      );
      tz.TZDateTime at(DateTime utc) {
        // Keep the real instant (polar Maghrib/Isha can fall after
        // midnight on the next calendar day), rounded up to the minute
        // to match the displayed times.
        var local = tz.TZDateTime.from(utc, location);
        if (local.second > 0 || local.millisecond > 0) {
          local = local.add(
            Duration(
              seconds: 60 - local.second,
              milliseconds: -local.millisecond,
            ),
          );
        }
        return local;
      }

      result.add({
        'Fajr': at(calc.prayerTimes.fajr),
        'Sunrise': at(calc.prayerTimes.sunrise),
        'Dhuhr': at(calc.prayerTimes.dhuhr),
        'Asr': at(calc.prayerTimes.asr),
        'Maghrib': at(calc.prayerTimes.maghrib),
        'Isha': at(calc.prayerTimes.isha),
      });
    }
    return result;
  }

  /// Locally calculates and caches upcoming days (no network).
  /// Kept for API compatibility with earlier callers.
  static Future<bool> prefetchMultipleDaysPrayers({
    int daysToPreload = 7,
    bool networkRequired = false,
  }) async {
    try {
      await TimezoneService.ensureInitialized();
      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble(prefsLat);
      final lng = prefs.getDouble(prefsLng);
      if (lat == null || lng == null) return false;
      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? '';
      final ianaTimezone = TimezoneResolver.fromCoordinates(lat, lng);
      final settings = await PrayerSettingsService.load(forceReload: true);
      final safeDays = daysToPreload.clamp(1, 30);
      final startDate = TimezoneResolver.todayAt(ianaTimezone);
      final results = <AladhanPrayerTimesModel>[];
      for (var i = 0; i < safeDays; i++) {
        final date = startDate.add(Duration(days: i));
        final calc = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: lat,
          longitude: lng,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: date,
          settings: settings,
        );
        results.add(
          AladhanPrayerTimesModel.fromPrayerCalculationResult(
            result: calc,
            latitude: lat,
            longitude: lng,
            countryCode: countryCode,
            date: date,
            settingsKey: settings.cacheKeyFragment,
          ),
        );
      }
      await PrayerCacheService.saveMultipleDayPrayerTimes(
        prayerTimes: results,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
      );
      await PrayerCacheService.clearOldMultiDayCache(
        DateTime.now().subtract(const Duration(days: 30)),
      );
      return results.isNotEmpty;
    } catch (e, st) {
      AppLogger.bgTaskFailure(
        'PrefetchMultipleDays',
        error: e.toString(),
        stackTrace: st,
      );
      return false;
    }
  }

  static Future<bool> rescheduleMultipleDaysNotifications({
    int daysToSchedule = kDaysToSchedule,
  }) async {
    // The horizon is capped by the iOS pending-notification limit;
    // _rescheduleAll already schedules the full safe horizon.
    return _rescheduleAll();
  }
}

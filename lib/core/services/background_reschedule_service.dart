import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'adhan_prayer_service.dart';
import 'app_logger.dart';
import 'initialization_guard.dart';
import 'notification_service.dart';
import 'prayer_cache_service.dart';
import '../../features/home/model/prayer_method_mapper.dart';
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
      return false;
    }
  });
}

/// Background notification rescheduling (local-first).
///
/// Architecture decision (2026-12-21): hybrid, deliberately.
/// - Prayer-time delivery uses flutter_local_notifications
///   zonedSchedule with AndroidScheduleMode.alarmClock, i.e. Android
///   AlarmManager.setAlarmClock under the hood: exact to the minute,
///   survives Doze, shows the system alarm-clock affordance. On iOS
///   the same call is a UNCalendarNotificationTrigger (no
///   AlarmManager exists there).
/// - WorkManager is used ONLY for periodic maintenance (roll the
///   platform horizon forward, react to travel) every 6 hours. It must
///   never deliver prayer times itself: WorkManager is inexact by
///   design (Doze/OEM deferral, 15-minute minimum period), so an
///   adhan routed through it could arrive minutes late.
/// - android_alarm_manager_plus would duplicate what zonedSchedule
///   already does natively, for extra native surface and no gain.
///
/// Honest limits: Android force-stop cancels alarms and WorkManager
/// until the app is opened again (platform rule, no workaround);
/// aggressive OEM battery killers can defer maintenance, which is
/// why the pre-scheduled horizon, not maintenance, is the guarantee.
/// iOS BGTask timing is entirely at the system's discretion and does
/// not run after a user force-quit until the next open; the 8-day
/// pre-scheduled adhan horizon covers that gap.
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

  /// Moving further than this from the cached GPS location means the
  /// cached country (and therefore the official calculation method)
  /// can no longer be trusted: it is dropped and re-geocoded.
  static const double countryReResolveDistanceKm = 10;

  /// Pure country decision for background maintenance
  /// (unit-testable). Rules:
  /// - A manually picked city keeps its user-chosen country; GPS
  ///   geocoding must never override it.
  /// - A successful geocode wins.
  /// - After travelling, a failed geocode yields '' (unknown ->
  ///   global default method), NEVER the previous place's country:
  ///   pinning the old official method to a new country is a silent
  ///   wrong answer, while '' is retried on the next run.
  /// - Without travel, a failed geocode keeps the cached country,
  ///   which still describes the same place.
  static String resolveCountryForBackground({
    required String cachedCountry,
    required String geocodedCountry,
    required bool movedFar,
    required bool manual,
  }) {
    if (manual) return cachedCountry;
    if (geocodedCountry.isNotEmpty) return geocodedCountry;
    if (movedFar) return '';
    return cachedCountry;
  }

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

  /// Caches a location for background scheduling.
  ///
  /// [manual] is tri-state: pass true/false only for an explicit user
  /// choice (picked city vs GPS mode). Omitting it preserves the stored
  /// flag — previously every cache write reset it to false, so a
  /// manually picked city was silently overridden by GPS maintenance.
  /// Rounds a coordinate to 4 decimal places (~11 m). Prayer times
  /// do not change at that precision, and the stored location is
  /// not a precise GPS trace of the user's home.
  static double roundCoordinate(double value) =>
      (value * 10000).roundToDouble() / 10000;

  static Future<void> cacheLastLocation(
    double lat,
    double lng, {
    bool? manual,
  }) async {
    if (!isValidCoordinate(lat, lng)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(prefsLat, roundCoordinate(lat));
      await prefs.setDouble(prefsLng, roundCoordinate(lng));
      await prefs.setInt(
        prefsLocationSavedAt,
        DateTime.now().millisecondsSinceEpoch,
      );
      if (manual != null) {
        await prefs.setBool(prefsLocationManual, manual);
        if (!manual) {
          // Explicit GPS mode: drop any manually picked city/country
          // names (keys owned by OnboardingCubit; literals here to
          // avoid an import cycle) so they are never displayed or
          // shared as this GPS place's name.
          for (final key in const [
            'cached_city_name',
            'cached_city_name_ar',
            'cached_country_name',
            'cached_country_name_ar',
          ]) {
            await prefs.remove(key);
          }
        }
      }
      await prefs.setBool(prefsLocationStale, false);
    } catch (e) {
      AppLogger.exception('cacheLastLocation', e);
    }
  }

  static bool isValidCoordinate(double lat, double lng) =>
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;

  /// Public entry used after settings/location changes in the foreground.
  static Future<bool> rescheduleNow() => _rescheduleAll();

  static Future<bool> _rescheduleAll() async {
    try {
      // Background isolate: initialize everything ourselves.
      await TimezoneService.ensureInitialized();
      await NotificationService.instance.init();

      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      var lat = prefs.getDouble(prefsLat);
      var lng = prefs.getDouble(prefsLng);
      final manual = prefs.getBool(prefsLocationManual) ?? false;
      final savedAt = prefs.getInt(prefsLocationSavedAt);
      final age = savedAt == null
          ? null
          : DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(savedAt),
            );
      if (lat != null && lng != null && !isValidCoordinate(lat, lng)) {
        lat = null;
        lng = null;
      }
      // Negative age (device clock moved backwards) is not trustworthy.
      final stale =
          !manual &&
          (age == null || age.isNegative || age > maxLocationAge) &&
          lat != null;

      // Travel detection: a GPS-derived location is re-checked with a
      // fresh low-accuracy fix on every maintenance run, so flying to
      // another city without opening the app still re-aims the adhan
      // (new coordinates -> new timezone/method) at the next cycle.
      // A manually picked city is never overridden. If the fix fails
      // we keep the already-scheduled horizon untouched; we only stop
      // extending it once the cached GPS location is older than
      // [maxLocationAge], rather than adhan-ing for a city the user
      // may have left. Note the pre-scheduled horizon (30d Android /
      // 8d iOS) keeps firing regardless of this maintenance.
      var freshFix = false;
      var movedFar = false;
      if (!manual) {
        try {
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 8),
            ),
          );
          if (pos.accuracy > 5000 ||
              DateTime.now().difference(pos.timestamp) >
                  const Duration(hours: 1)) {
            throw Exception('Background fix too inaccurate or stale');
          }
          final movedKm = (lat == null || lng == null)
              ? double.infinity
              : _distanceKm(lat, lng, pos.latitude, pos.longitude);
          movedFar = movedKm > countryReResolveDistanceKm;
          if (movedFar) {
            // New place may be a new country. Drop the cached country
            // BEFORE caching the new coordinates: if the process dies
            // between the two writes, the next run must see "new
            // place, unknown country" (and re-geocode), not "new
            // place, previous country's official method" pinned
            // forever because the move then looks like ~0 km.
            await prefs.remove(LocationUtils.countryCodePrefsKey);
          }
          lat = pos.latitude;
          lng = pos.longitude;
          freshFix = true;
          await cacheLastLocation(lat, lng, manual: false);
        } catch (e) {
          if (lat == null || lng == null) {
            AppLogger.exception('BackgroundReschedule.noLocation', e);
            return false;
          }
          if (stale) {
            await prefs.setBool(prefsLocationStale, true);
            AppLogger.exception('BackgroundReschedule.staleLocation', e);
            return false;
          }
          AppLogger.exception('BackgroundReschedule.usingCachedLocation', e);
        }
      } else if (lat == null || lng == null) {
        AppLogger.exception(
          'BackgroundReschedule.manualLocationMissing',
          'manual mode with no cached coordinates',
        );
        return false;
      }

      var countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? '';
      if (!manual && freshFix && (movedFar || countryCode.isEmpty)) {
        // Re-resolve the country here in maintenance instead of
        // waiting for a foreground load that may not happen for
        // days. Also retries while the country is unknown, so a
        // failed geocode after travel does not pin ''/MWL forever —
        // and, via resolveCountryForBackground, never resurrects
        // the previous place's country/method either.
        var geocoded = '';
        try {
          geocoded = await LocationUtils.getCountryCode(
            lat,
            lng,
            forceRefresh: true,
          );
        } catch (e) {
          AppLogger.exception('BackgroundReschedule.geocode', e);
        }
        countryCode = resolveCountryForBackground(
          cachedCountry: countryCode,
          geocodedCountry: geocoded,
          movedFar: movedFar,
          manual: manual,
        );
        if (countryCode.isEmpty) {
          // Make sure no stale country remains cached to be read
          // back as if it described this place on the next run.
          await prefs.remove(LocationUtils.countryCodePrefsKey);
        }
        // On success LocationUtils has already cached the new
        // country with its anchor coordinates.
      }
      final ianaTimezone = TimezoneResolver.fromCoordinates(lat, lng);
      final azanEnabled = prefs.getBool(_prefsAzanKey) ?? false;
      final settings = await PrayerSettingsService.load(forceReload: true);

      final prayerDays = buildPrayerDays(
        latitude: lat,
        longitude: lng,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
      );

      // Preserve today's API-verified times: maintenance must not
      // overwrite the silently-swapped displayed times with the local
      // calculation, or adhan would disagree with the screen.
      await _mergeApiVerifiedToday(
        prayerDays,
        latitude: lat,
        longitude: lng,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
      );
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
        // Never request notification permission from a background
        // isolate: the dialog cannot show and would burn the one shot.
        requestPermission: false,
      );
      final report = NotificationService.instance.lastScheduleReport;
      AppLogger.notifSchedule(
        'AllPrayers',
        count: report?.desired ?? 0,
        timezone: ianaTimezone,
      );
      return report != null && report.failed == 0 && report.desired > 0;
    } catch (e, st) {
      AppLogger.bgTaskFailure(
        'BackgroundReschedule',
        error: e.toString(),
        stackTrace: st,
      );
      return false;
    }
  }

  static double _distanceKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
  }

  static Future<void> _mergeApiVerifiedToday(
    List<Map<String, tz.TZDateTime>> prayerDays, {
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    required PrayerSettings settings,
  }) async {
    if (prayerDays.isEmpty) return;
    try {
      final option = PrayerMethodMapper.resolve(countryCode, settings);
      final cached = await PrayerCacheService.loadValidCachedPrayerTimes(
        latitude: latitude,
        longitude: longitude,
        ianaTimezone: ianaTimezone,
        methodId: option.id,
        settingsKey: settings.cacheKeyFragment,
      );
      if (cached == null || cached.source != 'api-verification') return;
      final location = tz.getLocation(ianaTimezone);
      tz.TZDateTime at(String hhmm, {bool afterMaghrib = false}) {
        final parts = hhmm.split(':');
        var dt = tz.TZDateTime(
          location,
          cached.date.year,
          cached.date.month,
          cached.date.day,
          int.parse(parts[0]),
          int.parse(parts[1]),
        );
        if (afterMaghrib && !dt.isAfter(prayerDays.first['Maghrib']!)) {
          dt = dt.add(const Duration(days: 1));
        }
        return dt;
      }

      prayerDays[0] = {
        'Fajr': at(cached.fajr),
        'Sunrise': at(cached.sunrise),
        'Dhuhr': at(cached.dhuhr),
        'Asr': at(cached.asr),
        'Maghrib': at(cached.maghrib),
        'Isha': at(cached.isha, afterMaghrib: true),
      };
    } catch (e) {
      AppLogger.exception('BackgroundReschedule.mergeApiToday', e);
    }
  }

  /// Builds [days] of notification maps (incl. Sunrise) by local
  /// calculation. Defaults to the platform horizon (30 days Android,
  /// 8 days iOS). Shared by background, azan toggle and settings.
  static List<Map<String, tz.TZDateTime>> buildPrayerDays({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    required PrayerSettings settings,
    int? days,
  }) {
    final effectiveDays =
        days ??
        NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS).atTimeDays;
    final location = tz.getLocation(ianaTimezone);
    final today = TimezoneResolver.todayAt(ianaTimezone);
    final result = <Map<String, tz.TZDateTime>>[];
    for (var i = 0; i < effectiveDays; i++) {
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
}

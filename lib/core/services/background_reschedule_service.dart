import 'dart:io';

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../cubit/location_permission_cubit.dart';
import '../cubit/location_permission_state.dart';
import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'adhan_prayer_service.dart';
import 'data_epoch.dart';
import 'home_widget_service.dart';
import 'app_logger.dart';
import 'initialization_guard.dart';
import 'notification_service.dart';
import 'prayer_cache_service.dart';
import '../../features/app_lock/app_lock_service.dart';
import '../../features/home/model/home_model.dart';
import '../../features/home/model/prayer_method_mapper.dart';
import 'prayer_notification_config.dart';
import 'prayer_settings_service.dart';
import 'timezone_service.dart';

@pragma('vm:entry-point')
void rescheduleCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    final startTime = DateTime.now();
    // Tombstone capture at run start: every gated step of this
    // run (and the BGProcessing re-submit below) checks against
    // this value, so delete-my-data landing mid-run stops the
    // run and prevents it resurrecting tasks/notifications/lock.
    DeleteTombstoneCapture? capture;
    try {
      final prefs = await SharedPreferences.getInstance();
      capture = await DeleteTombstone.capture(prefs);
    } catch (_) {}
    try {
      AppLogger.bgTaskStart('BackgroundReschedule', details: taskName);
      final ok = await BackgroundRescheduleService._rescheduleAll(
        tombstoneCapture: capture,
      );
      // BGProcessing is one-shot per submission: without this
      // re-submit the chain dies after the first run until the
      // app is opened again. Re-submit (6h earliest begin; iOS
      // still decides actual timing) only while the delete gate
      // is still open for this run.
      await BackgroundRescheduleService.resubmitProcessingTask(
        tombstoneCapture: capture,
      );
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
/// - On Android, the app-owned TimeChangeReceiver
///   (android/app/src/main/java/com/masjedy/app/timechange/) listens for
///   TIME_SET / TIMEZONE_CHANGED — flutter_local_notifications 21's
///   boot receiver ignores both — and enqueues the SAME one-off
///   unique work [registerTasks] registers, so a clock/timezone
///   change with the app closed re-runs this exact reschedule path
///   instead of waiting for app open or the 6-hour cycle. The
///   receiver contains no scheduling logic of its own; the strings
///   below are the contract it hardcodes, pinned by
///   test/timezone_receiver_contract_test.dart. NOT yet verified on
///   a real device: see docs/timezone-receiver-device-test-plan.md.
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

  /// WorkManager contract shared with the native Android
  /// TimeChangeReceiver, which hardcodes these exact strings to
  /// enqueue the same one-off work from a TIME_SET /
  /// TIMEZONE_CHANGED broadcast. Renaming any of them without
  /// updating the receiver (and vice versa) silently splits the
  /// work into two unique names: the receiver's run would no
  /// longer coalesce with [registerTasks]'s, and [cancelTasks]
  /// (delete-my-data) would no longer cancel receiver-enqueued
  /// work. test/timezone_receiver_contract_test.dart pins both
  /// sides to these values.
  static const String oneOffUniqueName = 'prayerNotificationReschedule';
  static const String oneOffTaskName = 'prayerNotificationReschedule';
  static const String periodicUniqueName = 'prayerNotificationDailySync';
  static const String periodicTaskName = 'prayerNotificationDailySync';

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
  ///   pinning the old country's method to a new country is a silent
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

  /// [isIOS] injectable for tests. On iOS the one-off task is
  /// NOT registered: workmanager_apple ignores initialDelay and
  /// runs it immediately on every launch, racing the foreground
  /// isolate over notifications/widget/lock/GPS (audit High).
  /// iOS maintenance is the periodic BGAppRefresh task only;
  /// the foreground load already schedules the full horizon.
  /// Android keeps the 1-minute-delayed one-off (and the native
  /// TimeChangeReceiver enqueues the same unique name itself).
  static Future<void> registerTasks({bool? isIOS}) async {
    // Re-onboarding rotation MUST run before the registration
    // guard: on a fresh start after delete-my-data, main() calls
    // registerTasks() before onboarding (activation is a no-op
    // then, but the guard becomes complete), and onboarding
    // completion calls registerTasks() again in the same session.
    // If activation sat behind the guard, that second call would
    // be skipped and the tombstone would stay `deleted:` — every
    // background sync refused — until the next app restart.
    // activateIfOnboarded is idempotent (no-op unless onboarding
    // is done and no `active:` marker exists), so running it on
    // every call cannot rotate the marker under in-flight work.
    await DeleteTombstone.activateIfOnboarded();
    if (!InitializationGuard.tryInit('BackgroundRescheduleService')) {
      return;
    }
    try {
      if (isIOS ?? Platform.isIOS) {
        // BGProcessing via the plugin API (exists in pinned
        // workmanager 0.9.0+3): a real BGProcessingTaskRequest
        // with a 6-hour earliest begin, instead of the one-off
        // task workmanager_apple ran immediately on launch. The
        // dispatcher re-submits it after every run so the chain
        // survives without an app open. Timing remains iOS's
        // decision — best-effort, no 6-hour guarantee.
        await Workmanager().registerProcessingTask(
          oneOffUniqueName,
          oneOffTaskName,
          initialDelay: const Duration(hours: 6),
          constraints: Constraints(networkType: NetworkType.notRequired),
        );
      } else {
        await Workmanager().registerOneOffTask(
          oneOffUniqueName,
          oneOffTaskName,
          initialDelay: const Duration(minutes: 1),
          existingWorkPolicy: ExistingWorkPolicy.replace,
          constraints: Constraints(networkType: NetworkType.notRequired),
        );
      }
      await Workmanager().registerPeriodicTask(
        periodicUniqueName,
        periodicTaskName,
        frequency: const Duration(hours: 6),
        // First run after a full period, not immediately on
        // launch racing the foreground schedule.
        initialDelay: const Duration(hours: 6),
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

  /// Re-submits the iOS BGProcessing task after a background
  /// run (one-shot per submission; see dispatcher). No-op on
  /// Android and when the delete gate has closed for [capture]
  /// — a run racing delete-my-data must not resurrect the task
  /// the wipe just cancelled. Best-effort: failures are logged,
  /// never fail the maintenance run that just completed.
  static Future<void> resubmitProcessingTask({
    bool? isIOS,
    DeleteTombstoneCapture? tombstoneCapture,
    Future<void> Function()? registerOverride,
  }) async {
    if (!(isIOS ?? Platform.isIOS)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await DeleteTombstone.allows(prefs, capture: tombstoneCapture)) {
        return;
      }
      await (registerOverride ??
          () => Workmanager().registerProcessingTask(
            oneOffUniqueName,
            oneOffTaskName,
            initialDelay: const Duration(hours: 6),
            constraints: Constraints(networkType: NetworkType.notRequired),
          ))();
    } catch (e) {
      AppLogger.exception('BackgroundReschedule.resubmitProcessing', e);
    }
  }

  /// Cancels both the one-off and periodic maintenance tasks
  /// (delete-my-data). The registration guard is reset so completing
  /// onboarding again in the same session can re-register them.
  /// Returns false if either cancellation failed.
  static Future<bool> cancelTasks({
    Future<void> Function(String uniqueName)? cancelByUniqueName,
  }) async {
    var ok = true;
    // Cancelling oneOffUniqueName also cancels any work the
    // native TimeChangeReceiver enqueued under the same name.
    for (final name in const [oneOffUniqueName, periodicUniqueName]) {
      try {
        await (cancelByUniqueName ??
            ((n) => Workmanager().cancelByUniqueName(n)))(name);
      } catch (e) {
        ok = false;
        AppLogger.exception('BackgroundReschedule.cancelTasks', e);
      }
    }
    InitializationGuard.reset('BackgroundRescheduleService');
    return ok;
  }

  /// Caches a location for background scheduling.
  ///
  /// [manual] is REQUIRED and explicit at every call site: the
  /// source of the coordinates (picked city vs GPS fix) decides the
  /// mode. The old tri-state "omit to preserve" let a GPS result be
  /// saved as the manual city (and vice versa) with stale names.
  /// Rounds a coordinate to 4 decimal places (~11 m). Prayer times
  /// do not change at that precision, and the stored location is
  /// not a precise GPS trace of the user's home.
  static double roundCoordinate(double value) =>
      (value * 10000).roundToDouble() / 10000;

  static Future<void> cacheLastLocation(
    double lat,
    double lng, {
    required bool manual,
    int? epoch,
    bool requireOnboardingDone = false,
    DeleteTombstoneCapture? tombstoneCapture,
  }) async {
    if (!isValidCoordinate(lat, lng)) return;
    final startEpoch = epoch ?? DataEpoch.current;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Checked before EVERY write below, not just once up front:
      // delete-my-data landing between the multi-key writes must
      // stop the rest. Background callers also pass
      // [requireOnboardingDone]: that isolate cannot see the
      // foreground epoch, so it re-reads the gate after reload
      // before each write instead.
      Future<bool> allowed() async {
        if (!DataEpoch.isCurrent(startEpoch)) return false;
        if (requireOnboardingDone &&
            !await DeleteTombstone.allows(prefs, capture: tombstoneCapture)) {
          return false;
        }
        return DataEpoch.isCurrent(startEpoch);
      }

      if (!await allowed()) return;
      // A persistence entry point must not treat an uninitialised
      // tz database as an unresolvable place (main/background
      // normally initialise first; this covers direct callers).
      TimezoneResolver.ensureTzDataInitialized();
      // Timezone re-resolution invalidation: if the zone resolved
      // for these coordinates differs from the stored one (travel,
      // or an app update fixing the resolver — e.g. Algiers
      // Europe/Madrid -> Africa/Algiers), any prayer cache written
      // under the old zone is dropped and the stored zone updated.
      // Notification signatures carry the zone, so the next schedule
      // recreates the horizon in the new zone instead of keeping
      // alarms an hour off.
      final storedTimezone = prefs.getString(
        TimezoneResolver.ianaTimezonePrefsKey,
      );
      final resolution = TimezoneResolver.resolve(
        latitude: lat,
        longitude: lng,
        // Manual: only a zone anchored to this same city; never the
        // global stored zone from another place.
        previousCachedZone: TimezoneResolver.anchoredPreviousCachedZone(
          storedZone: storedTimezone,
          storedLatitude: prefs.getDouble(prefsLat),
          storedLongitude: prefs.getDouble(prefsLng),
          storedIsManual: prefs.getBool(prefsLocationManual) ?? false,
          latitude: lat,
          longitude: lng,
          isManual: manual,
        ),
        isManual: manual,
      );
      // Fallback writes NOTHING: no coordinates/savedAt/mode, no
      // clearing manual city names, no stale=false, no stored-zone
      // or prayer-cache change. The previous place (and its adhan
      // horizon) stays exactly as it was until a real resolution.
      // (Earlier code wrote the location and cleared names/stale
      // under fallback; the adoption report overclaimed this.)
      if (resolution.isFallback) return;
      final resolvedTimezone = resolution.zone;
      if (!await allowed()) return;
      await prefs.setDouble(prefsLat, roundCoordinate(lat));
      if (!await allowed()) return;
      await prefs.setDouble(prefsLng, roundCoordinate(lng));
      if (!await allowed()) return;
      await prefs.setInt(
        prefsLocationSavedAt,
        DateTime.now().millisecondsSinceEpoch,
      );
      if (!await allowed()) return;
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
          if (!await allowed()) return;
          await prefs.remove(key);
        }
      }
      if (!await allowed()) return;
      await prefs.setBool(prefsLocationStale, false);
      // Resolved zone changed: invalidate cache written under the
      // old zone. (Fallback returned above, writing nothing.)
      if (storedTimezone != null &&
          TimezoneResolver.canonicalZoneName(storedTimezone) !=
              resolvedTimezone) {
        if (!await allowed()) return;
        await prefs.remove(PrayerCacheService.cacheKey);
        if (!await allowed()) return;
        await prefs.remove(PrayerCacheService.savedAtKey);
      }
      if (!await allowed()) return;
      await prefs.setString(
        TimezoneResolver.ianaTimezonePrefsKey,
        resolvedTimezone,
      );
    } catch (e) {
      AppLogger.exception('cacheLastLocation', e);
    }
  }

  /// Background maintenance gate, re-read after [SharedPreferences.reload]:
  /// onboarding completed AND a valid saved location exists. Checked
  /// at task start AND again before every write/schedule, so a task
  /// already running when delete-my-data wipes prefs stops instead
  /// of resurrecting location, notifications or signatures. (The
  /// background isolate cannot see the foreground [DataEpoch]; this
  /// reloaded flag is its delete signal.)
  static Future<bool> backgroundGateAllows(
    SharedPreferences prefs, {
    DeleteTombstoneCapture? tombstoneCapture,
  }) async {
    // Durable delete tombstone + onboarding, re-read after
    // reload: a run that started before delete-my-data (capture
    // predates the `deleted:` marker) is refused here even
    // though onboarding_done is only wiped at the very end.
    if (!await DeleteTombstone.allows(prefs, capture: tombstoneCapture)) {
      return false;
    }
    final lat = prefs.getDouble(prefsLat);
    final lng = prefs.getDouble(prefsLng);
    return lat != null && lng != null && isValidCoordinate(lat, lng);
  }

  /// Country for background scheduling, manual and GPS alike: only
  /// the anchor-verified cached country (within 50 km of where it
  /// was resolved), exactly as home/calendar read it. A manual city
  /// whose country anchor no longer matches its coordinates yields
  /// '' (global default, re-resolved later), never a stale country
  /// pinned to a different place.
  static String countryForBackground(
    SharedPreferences prefs,
    double lat,
    double lng,
  ) => LocationUtils.verifiedCachedCountry(prefs, lat, lng);

  /// All-polar horizon: every day uncalculable means there is no
  /// valid adhan for this place at all, so the previous place's
  /// horizon must be cancelled EXPLICITLY. Scheduling the empty
  /// plan would hit NotificationService's empty-plan guard and
  /// deliberately keep the old horizon firing. Returns true when
  /// it cancelled. Shared by background maintenance and home.
  ///
  /// An EMPTY list carries no context (no horizon was even built)
  /// and must never cancel: only a non-empty horizon whose every
  /// day is uncalculable does. [shouldCancel] is re-checked
  /// immediately before the cancel is enqueued, so a stale cancel
  /// prepared before a newer schedule/mode change cannot land
  /// after it and wipe the new horizon.
  static Future<bool> cancelNotificationsIfHorizonEmpty(
    List<Map<String, tz.TZDateTime>> prayerDays, {
    Future<bool> Function()? cancelNotifications,
    bool Function()? shouldCancel,
  }) async {
    if (prayerDays.isEmpty || !prayerDays.every((d) => d.isEmpty)) {
      return false;
    }
    if (shouldCancel != null && !shouldCancel()) return false;
    await (cancelNotifications ??
        NotificationService.instance.cancelAllPrayerNotifications)();
    return true;
  }

  /// Monotonic run token: every reschedule run (background cycle,
  /// azan toggle, settings save) bumps it. A run that finds itself
  /// superseded after an await must neither schedule nor cancel —
  /// the newer run owns the horizon.
  static int _runGeneration = 0;

  /// Read-only permission state for background/foreground
  /// rescheduling; never requests (a dialog cannot show from a
  /// background isolate, and rescheduleNow must not pop one either).
  /// Returns null when the check itself fails transiently: that is
  /// NOT an explicit denial, so the caller may still try a fix and,
  /// failing that, use the fresh-enough cached location.
  static Future<LocationPermissionState?> checkPermissionState(
    LocationPermissionGateway gateway,
  ) async {
    try {
      if (!await gateway.isLocationServiceEnabled()) {
        return LocationServiceDisabled();
      }
      return switch (await gateway.checkPermission()) {
        LocationPermission.always ||
        LocationPermission.whileInUse => LocationPermissionGranted(),
        LocationPermission.deniedForever => LocationPermissionDeniedForever(),
        // denied / unableToDetermine: not granted, same as home.
        _ => LocationPermissionDenied(),
      };
    } catch (e) {
      AppLogger.exception('BackgroundReschedule.permissionCheck', e);
      return null;
    }
  }

  /// Explicit denial (incl. location services off) in GPS mode
  /// blocks ALL scheduling from cache and cancels the existing
  /// horizon — exactly as home/calendar treat it. Manual mode
  /// never needs permission. A transient check failure (null) or
  /// a transient fix failure does not block: the cached location
  /// may be used within [maxLocationAge].
  static bool permissionBlocksScheduling({
    required bool manual,
    required LocationPermissionState? permission,
  }) =>
      !manual && permission != null && permission is! LocationPermissionGranted;

  static bool isValidCoordinate(double lat, double lng) =>
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;

  /// Public entry used after settings/location changes in the
  /// foreground (azan toggle, prayer settings). Same permission
  /// gate as background maintenance: in GPS mode with permission
  /// explicitly denied it cancels the horizon instead of extending
  /// it from cache. The injectables exist for tests.
  static Future<bool> rescheduleNow({
    LocationPermissionGateway? permissionGateway,
    Future<Position> Function()? positionProvider,
    Future<bool> Function()? cancelNotifications,
    Future<void> Function(List<Map<String, tz.TZDateTime>> prayerDays)?
    scheduleNotifications,
  }) => _rescheduleAll(
    permissionGateway: permissionGateway,
    positionProvider: positionProvider,
    cancelNotifications: cancelNotifications,
    scheduleNotifications: scheduleNotifications,
  );

  static Future<bool> _rescheduleAll({
    DeleteTombstoneCapture? tombstoneCapture,
    LocationPermissionGateway? permissionGateway,
    Future<Position> Function()? positionProvider,
    Future<bool> Function()? cancelNotifications,
    Future<void> Function(List<Map<String, tz.TZDateTime>> prayerDays)?
    scheduleNotifications,
  }) async {
    final startEpoch = DataEpoch.current;
    final generation = ++_runGeneration;
    bool superseded() =>
        generation != _runGeneration || !DataEpoch.isCurrent(startEpoch);
    try {
      final prefs = await SharedPreferences.getInstance();
      // Capture the tombstone at run start when the dispatcher
      // did not (foreground rescheduleNow): all gate checks in
      // this run compare against this value.
      final capture = tombstoneCapture ?? await DeleteTombstone.capture(prefs);
      // Gate FIRST, before any plugin/timezone init: without
      // completed onboarding or a saved location (fresh install /
      // after delete-my-data) maintenance must not take a GPS fix,
      // write anything, or even initialize scheduling. Checking
      // here also means the gate itself — not an init failure —
      // is what refuses the run.
      if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
        AppLogger.bgTaskComplete('BackgroundReschedule', durationMs: 0);
        return false;
      }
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
      if (lat == null || lng == null) return false;
      // Negative age (device clock moved backwards) is not trustworthy.
      final stale =
          !manual && (age == null || age.isNegative || age > maxLocationAge);
      final startLat = lat;
      final startLng = lng;

      // True while the saved mode/place is still the one this run
      // started with. A mode switch (manual city picked / return
      // to GPS) during an await hands horizon ownership to that
      // path: this run must then neither cancel nor schedule.
      Future<bool> modeUnchanged() async {
        await prefs.reload();
        if ((prefs.getBool(prefsLocationManual) ?? false) != manual) {
          return false;
        }
        final curLat = prefs.getDouble(prefsLat);
        final curLng = prefs.getDouble(prefsLng);
        if (curLat == null || curLng == null) return false;
        // Compared against this run's current coords: the start
        // place, or its own fresh fix once cached (rounded to
        // 4dp, well within the tolerance).
        return (curLat - (lat ?? startLat)).abs() <= 0.001 &&
            (curLng - (lng ?? startLng)).abs() <= 0.001;
      }

      // Explicit permission denial in GPS mode: no scheduling from
      // cache, no horizon extension, and the existing horizon is
      // cancelled — the background must not resurrect what home/
      // calendar cancelled when permission was revoked. Checked
      // BEFORE any plugin init or fix attempt, on every run
      // (periodic maintenance and rescheduleNow alike).
      Future<bool> cancelForPermissionDenied() async {
        if (superseded()) return false;
        if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
          return false;
        }
        if (superseded() || !await modeUnchanged()) return false;
        await prefs.setBool(prefsLocationStale, true);
        // Re-check gate + mode AFTER the stale write, immediately
        // before cancelling: a mode switch (manual city picked /
        // return to GPS) or delete-my-data landing during that
        // write hands horizon ownership to the new path, and this
        // run must not cancel the horizon it just scheduled.
        if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
          return false;
        }
        if (superseded() || !await modeUnchanged()) return false;
        await (cancelNotifications ??
            NotificationService.instance.cancelAllPrayerNotifications)();
        // Same reasoning for the app lock: do not keep locking at
        // the cached place's times after permission revocation.
        await AppLockService.syncFromPrayerDays(
          const [],
          epoch: startEpoch,
          requireOnboardingGate: true,
          tombstoneCapture: capture,
        );
        return false;
      }

      if (!manual) {
        final permission = await checkPermissionState(
          permissionGateway ?? const GeolocatorPermissionGateway(),
        );
        if (permissionBlocksScheduling(
          manual: manual,
          permission: permission,
        )) {
          AppLogger.exception(
            'BackgroundReschedule.permissionDenied',
            'GPS mode without location permission: cancelling '
                'horizon, not scheduling from cache',
          );
          return cancelForPermissionDenied();
        }
        if (superseded()) return false;
      }

      // Background isolate: initialize everything ourselves.
      await TimezoneService.ensureInitialized();
      if (scheduleNotifications == null) {
        await NotificationService.instance.init();
      }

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
      if (!manual) {
        try {
          final pos =
              await (positionProvider ??
                  () => Geolocator.getCurrentPosition(
                    locationSettings: const LocationSettings(
                      accuracy: LocationAccuracy.low,
                      timeLimit: Duration(seconds: 8),
                    ),
                  ))();
          if (pos.accuracy > 5000 ||
              DateTime.now().difference(pos.timestamp) >
                  const Duration(hours: 1)) {
            throw Exception('Background fix too inaccurate or stale');
          }
          if (superseded() || !await modeUnchanged()) return false;
          // Travel distance vs countryReResolveDistanceKm is handled
          // inside prepareForGpsFix (unified anchor policy).
          // Unified anchor policy: a far fix drops the old country
          // BEFORE the new coordinates are cached (process-death
          // safe), exactly as home/calendar do.
          await LocationUtils.prepareForGpsFix(
            pos.latitude,
            pos.longitude,
            epoch: startEpoch,
            requireOnboardingDone: true,
          );
          // Delete may have landed while the fix was in flight (this
          // isolate cannot see the foreground epoch): re-check the
          // gate after reload before writing anything back. A mode
          // switch or a newer run during the fix also stops this
          // run from overwriting the new mode's place.
          if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
            return false;
          }
          if (superseded() || !await modeUnchanged()) return false;
          lat = pos.latitude;
          lng = pos.longitude;
          freshFix = true;
          await cacheLastLocation(
            lat,
            lng,
            manual: false,
            epoch: startEpoch,
            requireOnboardingDone: true,
            tombstoneCapture: capture,
          );
        } catch (e) {
          // Permission revoked between the pre-check and the fix
          // (or the pre-check itself failed transiently): the
          // platform's explicit denial wins over the cache.
          if (e is PermissionDeniedException ||
              e is LocationServiceDisabledException) {
            AppLogger.exception(
              'BackgroundReschedule.permissionDeniedAtFix',
              e,
            );
            return cancelForPermissionDenied();
          }
          // Transient GPS failure (timeout/inaccurate/no fix):
          // the cached location may be used within maxLocationAge.
          if (stale) {
            // Gate re-checked after reload before this write too.
            if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
              return false;
            }
            await prefs.setBool(prefsLocationStale, true);
            AppLogger.exception('BackgroundReschedule.staleLocation', e);
            return false;
          }
          AppLogger.exception('BackgroundReschedule.usingCachedLocation', e);
        }
      }
      final latF = lat;
      final lngF = lng;
      if (latF == null || lngF == null) return false;

      // Unified anchor policy (home/calendar/background): manual
      // keeps the user-chosen country; a fresh GPS fix re-resolves
      // whenever it moved from the anchor (border crossings <50 km
      // included), failure after travel yields '' and retries next
      // run — never the previous country's method, never pinned ''.
      await prefs.reload();
      // Manual mode verifies the country anchor exactly as home/
      // calendar do; it does not trust the raw cached code.
      var countryCode = countryForBackground(prefs, latF, lngF);
      if (!manual && freshFix) {
        countryCode = await LocationUtils.resolveCountryForFix(
          latF,
          lngF,
          timeout: const Duration(seconds: 5),
          epoch: startEpoch,
          requireOnboardingDone: true,
        );
        // (resolveCountryForBackground above is the pure decision
        // record for this policy; resolveCountryForFix implements it.)
      }
      if (superseded()) return false;
      final resolution = TimezoneResolver.resolve(
        latitude: latF,
        longitude: lngF,
        previousCachedZone: TimezoneResolver.anchoredPreviousCachedZone(
          storedZone: prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
          storedLatitude: prefs.getDouble(prefsLat),
          storedLongitude: prefs.getDouble(prefsLng),
          storedIsManual: prefs.getBool(prefsLocationManual) ?? false,
          latitude: latF,
          longitude: lngF,
          isManual: manual,
        ),
        isManual: manual,
      );
      // Fallback (ocean/invalid/tzdata): preserve existing horizon;
      // never reschedule or cancel under a fallback zone.
      if (resolution.isFallback) return false;
      final ianaTimezone = resolution.zone;
      final azanEnabled = prefs.getBool(_prefsAzanKey) ?? false;
      final settings = await PrayerSettingsService.load(forceReload: true);

      final built = buildPrayerDaysDetailed(
        latitude: latF,
        longitude: lngF,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
      );
      final prayerDays = built.days;
      if (built.skippedDays.isNotEmpty) {
        AppLogger.exception(
          'BackgroundReschedule.polarDaysSkipped',
          '${built.skippedDays.length} day(s) could not be calculated; '
              'the rest of the horizon is still scheduled',
        );
      }
      if (prayerDays.every((d) => d.isEmpty)) {
        AppLogger.exception(
          'BackgroundReschedule.noCalculableDays',
          'no day in the horizon could be calculated; cancelling '
              'the previous place horizon explicitly',
        );
        // Explicit cancel (empty-plan scheduling would be guarded
        // into keeping the old city's adhan for up to 30 days).
        // Generation + mode re-checked immediately before the
        // cancel lands: a newer run or a mode switch during the
        // awaits above owns the horizon now.
        if (superseded() || !await modeUnchanged()) return false;
        await cancelNotificationsIfHorizonEmpty(
          prayerDays,
          cancelNotifications: cancelNotifications,
          shouldCancel: () => !superseded(),
        );
        await AppLockService.syncFromPrayerDays(
          const [],
          epoch: startEpoch,
          requireOnboardingGate: true,
          tombstoneCapture: capture,
        );
        return false;
      }

      // Preserve today's API-verified times: maintenance must not
      // overwrite the silently-swapped displayed times with the local
      // calculation, or adhan would disagree with the screen.
      await _mergeApiVerifiedToday(
        prayerDays,
        latitude: latF,
        longitude: lngF,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
      );
      // Final gate re-check after reload, immediately before
      // scheduling (and NotificationService re-checks it again
      // after its own reload, before scheduling and before the
      // signature write): a task running during delete-my-data
      // must not reschedule or rewrite signatures after the wipe.
      if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
        return false;
      }
      if (superseded() || !await modeUnchanged()) return false;
      // App-lock re-arm (QA-C8): maintenance rolls the lock
      // horizon forward with the same computed days, so locking
      // does not die the day after the app was last opened.
      // Best-effort inside syncFromPrayerDays (never throws); on
      // Android's background isolate the app_lock channel is not
      // registered and this no-ops — the multi-day stored
      // horizon from the last foreground sync is the guarantee
      // there. Gate/mode re-checked after, before scheduling.
      // Lock horizon (60 days) is longer than the notification
      // horizon (8 iOS / 30 Android): build the lock set
      // separately so background renewal never SHRINKS the
      // stored 60-day set to the notification horizon. Today's
      // entry reuses the API-verified merged day above.
      final lockBuilt = buildPrayerDaysDetailed(
        latitude: latF,
        longitude: lngF,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
        days: AppLockService.horizonDays,
      );
      final lockDays = lockBuilt.days;
      if (lockDays.isNotEmpty && prayerDays.isNotEmpty) {
        lockDays[0] = prayerDays.first;
      }
      await AppLockService.syncFromPrayerDays(
        lockDays,
        epoch: startEpoch,
        requireOnboardingGate: true,
        tombstoneCapture: capture,
      );
      if (!await backgroundGateAllows(prefs, tombstoneCapture: capture)) {
        return false;
      }
      if (superseded() || !await modeUnchanged()) return false;
      if (scheduleNotifications != null) {
        await scheduleNotifications(prayerDays);
        return true;
      }
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
        // Never request notification permission from a background
        // isolate: the dialog cannot show and would burn the one shot.
        requestPermission: false,
        epoch: startEpoch,
        requireOnboardingGate: true,
        tombstoneCapture: capture,
      );
      final report = NotificationService.instance.lastScheduleReport;
      AppLogger.notifSchedule('AllPrayers', count: report?.desired ?? 0);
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

  /// Reconstructs one day's instants from HH:mm strings anchored on
  /// [date] in [ianaTimezone], unwrapping sequentially: each entry
  /// that is not after its predecessor belongs to the following
  /// night. This is THE unwrap used by the foreground merge, the
  /// background merge and the home transition timer — the paths
  /// previously disagreed, and the background one put a
  /// post-midnight Maghrib (Tromsø June: Maghrib 00:27, Isha
  /// 00:32) on the previous night, silently losing that adhan.
  static Map<String, tz.TZDateTime> unwrapDayTimes({
    required DateTime date,
    required String ianaTimezone,
    required String fajr,
    required String sunrise,
    required String dhuhr,
    required String asr,
    required String maghrib,
    required String isha,
  }) {
    final location = tz.getLocation(ianaTimezone);
    tz.TZDateTime at(String hhmm, tz.TZDateTime? after) {
      final parts = hhmm.split(':');
      var dt = tz.TZDateTime(
        location,
        date.year,
        date.month,
        date.day,
        int.parse(parts[0]),
        int.parse(parts[1]),
      );
      // A minute or two earlier is display rounding (floored
      // Sunrise vs ceiled Fajr), not next-day: clamp to the
      // predecessor. Strictly earlier by more unwraps; equal
      // minutes stay (polar days can display two prayers in the
      // same minute).
      if (after != null &&
          dt.isBefore(after) &&
          after.difference(dt) <= const Duration(minutes: 2)) {
        return after;
      }
      while (after != null && dt.isBefore(after)) {
        dt = dt.add(const Duration(days: 1));
      }
      return dt;
    }

    final fajrAt = at(fajr, null);
    final sunriseAt = at(sunrise, fajrAt);
    final dhuhrAt = at(dhuhr, sunriseAt);
    final asrAt = at(asr, dhuhrAt);
    final maghribAt = at(maghrib, asrAt);
    final ishaAt = at(isha, maghribAt);
    return {
      'Fajr': fajrAt,
      'Sunrise': sunriseAt,
      'Dhuhr': dhuhrAt,
      'Asr': asrAt,
      'Maghrib': maghribAt,
      'Isha': ishaAt,
    };
  }

  /// Today's notification instants when the displayed times came
  /// from the API swap: the API-verified HH:mm strings, unwrapped
  /// sequentially — except Asr, which always stays the LOCAL
  /// calculation (Aladhan's Asr is never swapped in; a stale cache
  /// written before that rule must not resurrect it either).
  static Map<String, tz.TZDateTime> mergeApiVerifiedDay({
    required AladhanPrayerTimesModel cached,
    required Map<String, tz.TZDateTime> localDay,
  }) {
    final merged = unwrapDayTimes(
      date: cached.date,
      ianaTimezone: cached.ianaTimezone,
      fajr: cached.fajr,
      sunrise: cached.sunrise,
      dhuhr: cached.dhuhr,
      asr: cached.asr,
      maghrib: cached.maghrib,
      isha: cached.isha,
    );
    final localAsr = localDay['Asr'];
    if (localAsr != null) merged['Asr'] = localAsr;
    return merged;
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
      prayerDays[0] = mergeApiVerifiedDay(
        cached: cached,
        localDay: prayerDays.first,
      );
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
    DateTime? startDate,
  }) => buildPrayerDaysDetailed(
    latitude: latitude,
    longitude: longitude,
    countryCode: countryCode,
    ianaTimezone: ianaTimezone,
    settings: settings,
    days: days,
    startDate: startDate,
  ).days;

  /// [buildPrayerDays] plus the dates that could not be calculated.
  ///
  /// A single polar/invalid day is isolated: it becomes an EMPTY map
  /// at its own index (never skipped, so notification IDs — derived
  /// from absolute epoch-day + index — do not shift for later days,
  /// and previously scheduled notifications for that day become
  /// stale and are cancelled by the diff), while the rest of the
  /// horizon still schedules. No estimated time is invented for the
  /// failed day.
  static ({List<Map<String, tz.TZDateTime>> days, List<DateTime> skippedDays})
  buildPrayerDaysDetailed({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    required PrayerSettings settings,
    int? days,
    DateTime? startDate,
  }) {
    final effectiveDays =
        days ??
        NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS).atTimeDays;
    final location = tz.getLocation(ianaTimezone);
    final today = startDate ?? TimezoneResolver.todayAt(ianaTimezone);
    final result = <Map<String, tz.TZDateTime>>[];
    final skipped = <DateTime>[];
    for (var i = 0; i < effectiveDays; i++) {
      final calcDate = DateTime.utc(today.year, today.month, today.day + i);
      try {
        final calc = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: latitude,
          longitude: longitude,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: calcDate,
          settings: settings,
        );
        tz.TZDateTime at(DateTime utc, {bool floor = false}) {
          // Keep the real instant (polar Maghrib/Isha can fall after
          // midnight on the next calendar day), rounded to the minute
          // exactly as displayed: ceil for prayer starts, floor for
          // Sunrise (the end of Fajr).
          var local = tz.TZDateTime.from(utc, location);
          if (!floor &&
              (local.second > 0 ||
                  local.millisecond > 0 ||
                  local.microsecond > 0)) {
            local = local.add(
              Duration(
                seconds: 60 - local.second,
                milliseconds: -local.millisecond,
                microseconds: -local.microsecond,
              ),
            );
          } else if (floor) {
            local = local.subtract(
              Duration(
                seconds: local.second,
                milliseconds: local.millisecond,
                microseconds: local.microsecond,
              ),
            );
          }
          return local;
        }

        final fajrAt = at(calc.prayerTimes.fajr);
        var sunriseAt = at(calc.prayerTimes.sunrise, floor: true);
        // Seconds-apart polar Fajr/Sunrise: the floored Sunrise
        // must not notify before the ceiled Fajr.
        if (sunriseAt.isBefore(fajrAt)) sunriseAt = fajrAt;
        result.add({
          'Fajr': fajrAt,
          'Sunrise': sunriseAt,
          'Dhuhr': at(calc.prayerTimes.dhuhr),
          'Asr': at(calc.prayerTimes.asr),
          'Maghrib': at(calc.prayerTimes.maghrib),
          'Isha': at(calc.prayerTimes.isha),
        });
      } catch (e) {
        // One invalid (polar) day must not sink the whole horizon.
        skipped.add(calcDate);
        result.add(const {});
        AppLogger.exception('buildPrayerDays.daySkipped', e);
      }
    }
    return (days: result, skippedDays: skipped);
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'adhan_sound_settings.dart';
import 'data_epoch.dart';
import 'home_widget_service.dart';
import 'prayer_notification_config.dart';
import 'timezone_service.dart';
import 'app_logger.dart';
import 'initialization_guard.dart';

/// One desired notification in a horizon plan.
class PlannedNotification {
  final int id;
  final String prayerName;

  /// Index into the caller's prayer-days list (0 = first day).
  final int dayIndex;

  /// Absolute calendar day (days since 1970-01-01, in the prayer
  /// location's timezone) this notification belongs to. The [id] is
  /// derived from it, so it is stable across horizon roll-forwards.
  final int epochDay;
  final bool isPreAlert;

  /// Phase 8 Fajr alarm entry (separate from the at-time Fajr
  /// notification; may fire minutes before Fajr).
  final bool isFajrAlarm;
  final DateTime time;

  const PlannedNotification({
    required this.id,
    required this.prayerName,
    required this.dayIndex,
    this.epochDay = 0,
    required this.isPreAlert,
    this.isFajrAlarm = false,
    required this.time,
  });
}

/// What the user can still do about a denied notification permission.
enum NotificationPermissionAction {
  /// Already enabled: nothing to do.
  none,

  /// Never asked (or askable again): show the system request.
  request,

  /// Asked before and still disabled: the system will not show the
  /// request again (iOS never, Android after repeated denial), so
  /// the only actionable route is the app's system settings page.
  openSettings,
}

/// Singleton service for scheduling local prayer notifications.
///
/// Each prayer has two Android channels (call-only / call+azan merged).
/// [schedulePrayerNotifications] picks the right channel based on
/// `azanEnabled`, so a single call is all callers need — no separate
/// azan scheduling.
///
/// Notifications are scheduled using the `ianaTimezone` argument (the
/// prayer location's timezone) so they fire at the correct wall-clock
/// time regardless of the device's timezone setting.

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  static const String _serviceName = 'NotificationService';

  // Cached path of the notification logo written to the temp dir on iOS.
  // Null until init() completes or if caching fails (notifications still fire).
  String? _iosImagePath;

  /// Auto-dismiss timer for the adhan preview notification.
  Timer? _previewDismissTimer;

  /// Preview race guard: every preview/cancel bumps the
  /// generation; an in-flight preview whose generation went stale
  /// (a newer preview or a cancel landed while it awaited init /
  /// permission / channel creation) aborts instead of showing
  /// late and stealing the newer preview's dismiss timer.
  int _previewGeneration = 0;
  Future<void> _previewQueue = Future<void>.value();

  // ── Public API ────────────────────────────────────────────────────────────

  /// Initialises timezone data, the plugin, all channels, and runtime
  /// permissions. Safe to call multiple times — only the first call acts.
  Future<void> init() async {
    if (_initialized) {
      AppLogger.notifInit(status: 'Already initialized, skipping');
      return;
    }

    if (!InitializationGuard.tryInit(_serviceName)) {
      // Another caller (possibly in this same isolate) is initializing:
      // wait for it instead of returning while still uninitialized.
      for (var i = 0; i < 50 && !_initialized; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      return;
    }

    try {
      await _initTimezone();

      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('notification_logo'),
          iOS: DarwinInitializationSettings(
            // Permission is requested on first schedule (in context,
            // after onboarding), not cold at app start.
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: _onTap,
      );

      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      if (android != null) {
        // Delete legacy channels from previous app versions
        for (final id in kLegacyChannelIds) {
          try {
            await android.deleteNotificationChannel(channelId: id);
          } catch (e) {
            AppLogger.exception('NotificationService.deleteChannel', e);
          }
        }

        // Create pre-alert channel
        await android.createNotificationChannel(
          const AndroidNotificationChannel(
            kPreAlertChannelId,
            kPreAlertChannelName,
            description: kPreAlertChannelDesc,
            importance: Importance.high,
            playSound: true,
            enableVibration: true,
            enableLights: true,
          ),
        );
        AppLogger.notifChannel(kPreAlertChannelId, kPreAlertChannelName);

        // Create prayer channels
        for (final config in kPrayerConfigs.values) {
          await android.createNotificationChannel(
            AndroidNotificationChannel(
              config.callChannelId,
              config.channelName,
              description: config.channelDescription,
              importance: Importance.max,
              playSound: true,
              sound: RawResourceAndroidNotificationSound(config.callSound),
              enableVibration: true,
              enableLights: true,
            ),
          );
          AppLogger.notifChannel(config.callChannelId, config.channelName);

          if (config.azanChannelId == config.callChannelId) continue;
          await android.createNotificationChannel(
            AndroidNotificationChannel(
              config.azanChannelId,
              '${config.channelName} + Azan',
              description: config.channelDescription,
              importance: Importance.max,
              playSound: true,
              sound: RawResourceAndroidNotificationSound(config.azanSound),
              enableVibration: true,
              enableLights: true,
            ),
          );
          AppLogger.notifChannel(
            config.azanChannelId,
            '${config.channelName} + Azan',
          );
        }
      }

      if (Platform.isIOS) await _cacheIosImage();

      _initialized = true;
      InitializationGuard.markReady(_serviceName);
      AppLogger.notifInit(status: 'Initialization complete');
    } catch (e, st) {
      InitializationGuard.markFailed(_serviceName, reason: e.toString());
      AppLogger.exception('NotificationService.init', e, stackTrace: st);
      rethrow;
    }
  }

  /// Copies the notification logo from Flutter assets into the system temp
  /// directory so iOS can attach it to delivered notifications.
  Future<void> _cacheIosImage() async {
    try {
      final file = File('${Directory.systemTemp.path}/notification_logo.png');
      if (!file.existsSync()) {
        final data = await rootBundle.load('assets/notification-logo.png');
        await file.writeAsBytes(data.buffer.asUint8List());
      }
      _iosImagePath = file.path;
    } catch (_) {
      _iosImagePath = null;
    }
  }

  Future<void> _scheduleQueue = Future<void>.value();
  static const _prefsScheduledSignatures =
      'scheduled_notification_signatures_v1';

  /// Schedules the platform horizon (see [NotificationHorizonPolicy]):
  /// Android 30 days of pre-alert + at-time, iOS 8 days at-time with
  /// pre-alerts for the nearest 2 days (60 pending, under the iOS 64
  /// cap). Calls are serialized through a queue so concurrent triggers
  /// (load, resume, azan toggle, background) never interleave.
  ///
  /// Safety/efficiency properties:
  /// - Initializes itself if needed (background isolate safe).
  /// - Diff-based: only missing or changed notifications are
  ///   (re)scheduled, so rolling a 360-alarm Android horizon forward
  ///   every few hours does not recreate every alarm.
  /// - New notifications are scheduled FIRST; only stale IDs are
  ///   cancelled afterwards. A partial failure never wipes the
  ///   previously working set, and failed IDs keep their old stored
  ///   signature so the next run retries exactly those.
  /// - At-time adhan entries are scheduled before pre-alerts, so if
  ///   anything is cut short the adhan wins.
  /// [nowOverride] / [policyOverride] are a test seam only
  /// (test/notification_schedule_fake_plugin_test.dart): both
  /// default to null, which preserves production behaviour
  /// literally — `DateTime.now()` and
  /// `NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS)`.
  /// No production caller passes them. Guarded: passing either in
  /// a release build trips an assert in debug/profile and throws
  /// in release, so the seam can never silently become a
  /// production behaviour switch; a policy override must also be
  /// within the supported horizon bounds (see
  /// [NotificationHorizonPolicy.isWithinSupportedBounds]).
  Future<void> schedulePrayerNotifications(
    List<Map<String, DateTime>> prayerDays, {
    required bool azanEnabled,
    String? ianaTimezone,
    bool requestPermission = true,
    int? epoch,
    bool requireOnboardingGate = false,
    DeleteTombstoneCapture? tombstoneCapture,
    DateTime? nowOverride,
    NotificationHorizonPolicy? policyOverride,
  }) {
    assert(
      (nowOverride == null && policyOverride == null) || kDebugMode,
      'nowOverride/policyOverride are a test seam only',
    );
    if (!kDebugMode && (nowOverride != null || policyOverride != null)) {
      throw StateError(
        'nowOverride/policyOverride are a test seam only and must '
        'never be passed in a release build',
      );
    }
    if (policyOverride != null && !policyOverride.isWithinSupportedBounds) {
      throw ArgumentError.value(
        policyOverride,
        'policyOverride',
        'horizon policy outside supported bounds '
            '(atTimeDays 1..$kMaxHorizonDays, '
            'preAlertDays 0..atTimeDays)',
      );
    }
    // Capture the epoch at ENQUEUE time: a schedule requested before
    // delete-my-data must not run after it, even if it sat in the
    // queue while the wipe (and its cancelAll) went through.
    final startEpoch = epoch ?? DataEpoch.current;
    final run = _scheduleQueue.then(
      (_) => _scheduleNow(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
        requestPermission: requestPermission,
        epoch: startEpoch,
        requireOnboardingGate: requireOnboardingGate,
        tombstoneCapture: tombstoneCapture,
        nowOverride: nowOverride,
        policyOverride: policyOverride,
      ),
    );
    // Keep the queue alive even if one run fails.
    _scheduleQueue = run.catchError((Object _) {});
    return run;
  }

  /// Cancels every scheduled prayer notification this service owns
  /// (current epoch-day IDs and all legacy schemes) and clears the
  /// stored signatures. For "delete my data": afterwards nothing
  /// prayer-related remains pending and the next schedule starts
  /// from a clean diff.
  ///
  /// Serialized through the same queue as scheduling, so a schedule
  /// already in flight finishes first instead of resurrecting
  /// notifications after the delete. A schedule requested *after*
  /// this call will of course schedule again — callers must stop
  /// triggering schedules (logout/delete flow) themselves.
  ///
  /// Returns true only when the pending list was readable and every
  /// cancellation succeeded, in which case signatures are removed.
  /// Otherwise returns false and keeps the signatures of IDs that
  /// could not be confirmed cancelled, so a retry still knows them.
  /// App-lock renewal reminder (Ahmed, 2027-01-02): one local
  /// notification 7 days before the stored 60-day lock horizon
  /// ends, asking the user to open Masjedy so coverage rolls
  /// forward. Reserved ID next to the preview ID, deliberately
  /// NOT a managed prayer ID: the prayer diff must never cancel
  /// it as stale, and it costs 1 of iOS's 64 pending slots
  /// (60 prayer + this = 61). Delete-my-data cancels it
  /// explicitly via [cancelAllPrayerNotifications]; disabling
  /// the lock cancels it via [cancelAppLockRenewalReminder].
  static const int appLockRenewalReminderId = 999002;

  Future<void> scheduleAppLockRenewalReminder({
    required DateTime at,
    required String language,
  }) {
    final epoch = DataEpoch.current;
    final run = _scheduleQueue.then((_) async {
      if (!DataEpoch.isCurrent(epoch)) return;
      if (!at.isAfter(DateTime.now())) return;
      if (!_initialized) {
        try {
          await init();
        } catch (_) {
          return;
        }
      }
      final arabic = language.startsWith('ar');
      try {
        await _zonedSchedule(
          appLockRenewalReminderId,
          arabic ? 'قفل التطبيقات في مسجدي' : 'Masjedy app lock',
          arabic
              ? 'افتح مسجدي مرة عشان تغطية قفل التطبيقات تتجدد وتفضل شغالة.'
              : 'Open Masjedy once so app-lock coverage renews and keeps working.',
          tz.TZDateTime.from(at, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              kPreAlertChannelId,
              kPreAlertChannelName,
              channelDescription: kPreAlertChannelDesc,
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentBadge: false,
              presentSound: true,
            ),
          ),
          mode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'app_lock_renewal',
        );
      } catch (e) {
        AppLogger.exception('NotificationService.appLockRenewal', e);
      }
    });
    _scheduleQueue = run.catchError((Object _) {});
    return run;
  }

  Future<void> cancelAppLockRenewalReminder() {
    final run = _scheduleQueue.then((_) async {
      try {
        await _plugin.cancel(id: appLockRenewalReminderId);
      } catch (_) {}
    });
    _scheduleQueue = run.catchError((Object _) {});
    return run;
  }

  Future<bool> cancelAllPrayerNotifications() {
    final run = _scheduleQueue.then((_) => _cancelAllNow());
    _scheduleQueue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<bool> _cancelAllNow() async {
    if (!_initialized && (Platform.isAndroid || Platform.isIOS)) {
      try {
        await init();
      } catch (e) {
        // Still try to cancel/clear below: delete-my-data must not
        // give up just because channel setup failed.
        AppLogger.exception('NotificationService.cancelAll.init', e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final storedSignatures = _readStoredSignatures(prefs);

    var pendingKnown = true;
    var pendingIds = <int>{};
    try {
      final pending = await _plugin.pendingNotificationRequests();
      pendingIds = {for (final r in pending) r.id};
    } catch (_) {
      pendingKnown = false;
    }

    // A sounding preview is shown, not pending, so it never
    // appears in pendingIds: cancel it explicitly (timer too) or
    // delete-my-data would leave it playing.
    _previewGeneration++;
    _previewDismissTimer?.cancel();
    _previewDismissTimer = null;
    final toCancel =
        managedIdsToCancel(
            pendingIds: pendingIds,
            storedIds: storedSignatures.keys.toSet(),
          )
          ..add(previewNotificationId)
          ..add(appLockRenewalReminderId);
    final cancelFailed = <int>{};
    await Future.wait([
      for (final id in toCancel)
        _plugin.cancel(id: id).catchError((Object _) {
          cancelFailed.add(id);
        }),
    ]);

    var complete = pendingKnown && cancelFailed.isEmpty;
    try {
      if (complete) {
        await prefs.remove(_prefsScheduledSignatures);
      } else {
        // Keep signatures for anything not confirmed cancelled (and,
        // when pending was unreadable, for everything stored) so a
        // retry can still find those IDs.
        final keep = <int, String>{
          for (final e in storedSignatures.entries)
            if (!pendingKnown || cancelFailed.contains(e.key)) e.key: e.value,
          // Resurrected-by-a-racing-background-run IDs may have no
          // stored signature (prefs were already cleared): keep a
          // retry marker for every ID not confirmed cancelled so
          // a later delete retry can still find and cancel it.
          for (final id in cancelFailed)
            if (!storedSignatures.containsKey(id)) id: 'cancel-retry',
        };
        if (keep.isEmpty) {
          await prefs.remove(_prefsScheduledSignatures);
        } else {
          await prefs.setString(
            _prefsScheduledSignatures,
            jsonEncode({for (final e in keep.entries) '${e.key}': e.value}),
          );
        }
      }
    } catch (e) {
      // Do NOT return yet: a failed signature write must not skip
      // the widget clear below — the widget would keep showing a
      // deleted place's times (incl. the iOS App Group copy).
      AppLogger.exception('NotificationService.cancelAll.prefs', e);
      complete = false;
    }
    // Phase 9: widgets must not keep showing a deleted place's
    // times (delete-my-data and explicit no-valid-place cancels
    // both land here). Also clears the iOS App Group copy.
    await HomeWidgetService.clear(prefsOverride: prefs);
    lastScheduleReport = null;
    AppLogger.notifInit(
      status:
          'cancelAll: ${toCancel.length - cancelFailed.length}/'
          '${toCancel.length} cancelled, complete=$complete',
    );
    return complete;
  }

  Map<int, String> _readStoredSignatures(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_prefsScheduledSignatures);
      if (raw == null) return {};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in decoded.entries)
          if (int.tryParse(e.key) != null && e.value is String)
            int.parse(e.key): e.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  /// Pure planning step (unit-testable): every desired notification
  /// for [prayerDays] as of [now] under [policy]. Past prayers and
  /// pre-alerts whose 15-minute window already passed are excluded.
  ///
  /// [prayerDays] must be consecutive calendar days in the prayer
  /// location's timezone (as built by
  /// `BackgroundRescheduleService.buildPrayerDays`). IDs are derived
  /// from each day's absolute epoch-day, NOT from its index relative
  /// to today: rolling the horizon forward one day keeps every
  /// overlapping prayer's ID (and signature) unchanged, so the diff
  /// only schedules the new tail day and cancels the elapsed one.
  /// At-time entries come first (adhan priority), then pre-alerts.
  /// Horizon actually used when the Fajr alarm adds one entry
  /// per at-time day: pre-alerts shrink first so the iOS
  /// 64-pending cap is never crossed (8d at-time 48 + 8 alarms
  /// + 1d pre-alerts 6 = 62). Android's 30/30 is unaffected in
  /// practice (no cap) but the same rule keeps one code path:
  /// its budget check uses the iOS-safe ceiling only when the
  /// policy itself is iOS-sized. Pure and unit-tested.
  static NotificationHorizonPolicy effectivePolicy(
    NotificationHorizonPolicy policy, {
    required bool fajrAlarmEnabled,
  }) {
    if (!fajrAlarmEnabled) return policy;
    var pre = policy.preAlertDays;
    // Only shrink when the total would cross the iOS cap; the
    // Android policy (360) is intentionally far above it.
    while (pre > 0 &&
        policy.maxPending <= 64 &&
        kMaxPrayers * (policy.atTimeDays + pre) + policy.atTimeDays > 62) {
      pre--;
    }
    return NotificationHorizonPolicy(
      atTimeDays: policy.atTimeDays,
      preAlertDays: pre,
    );
  }

  static List<PlannedNotification> planNotifications(
    List<Map<String, DateTime>> prayerDays,
    DateTime now, {
    NotificationHorizonPolicy? policy,
    AdhanSoundSettings soundSettings = const AdhanSoundSettings(),
  }) {
    final effective = effectivePolicy(
      policy ?? NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS),
      fajrAlarmEnabled: soundSettings.fajrAlarmEnabled,
    );
    final days = prayerDays.length > effective.atTimeDays
        ? prayerDays.sublist(0, effective.atTimeDays)
        : prayerDays;
    final anchorEpochDay = _anchorEpochDay(days, now);
    final atTime = <PlannedNotification>[];
    final preAlerts = <PlannedNotification>[];
    final fajrAlarms = <PlannedNotification>[];
    for (var dayIndex = 0; dayIndex < days.length; dayIndex++) {
      for (var i = 0; i < kPrayerOrder.length; i++) {
        final name = kPrayerOrder[i];
        final time = days[dayIndex][name];
        if (time == null) continue;
        final epochDay = anchorEpochDay + dayIndex;
        if (time.isAfter(now)) {
          atTime.add(
            PlannedNotification(
              id: notificationIdForEpochDay(
                epochDay: epochDay,
                prayerIndex: i,
                isPreAlert: false,
              ),
              prayerName: name,
              dayIndex: dayIndex,
              epochDay: epochDay,
              isPreAlert: false,
              time: time,
            ),
          );
        }
        if (soundSettings.preAlertMinutesBefore > 0 &&
            dayIndex < effective.preAlertDays &&
            time
                .subtract(
                  Duration(minutes: soundSettings.preAlertMinutesBefore),
                )
                .isAfter(now)) {
          preAlerts.add(
            PlannedNotification(
              id: notificationIdForEpochDay(
                epochDay: epochDay,
                prayerIndex: i,
                isPreAlert: true,
              ),
              prayerName: name,
              dayIndex: dayIndex,
              epochDay: epochDay,
              isPreAlert: true,
              time: time.subtract(
                Duration(minutes: soundSettings.preAlertMinutesBefore),
              ),
            ),
          );
        }
      }
    }
    if (soundSettings.fajrAlarmEnabled) {
      for (var dayIndex = 0; dayIndex < days.length; dayIndex++) {
        final fajr = days[dayIndex]['Fajr'];
        if (fajr == null) continue;
        final when = fajr.subtract(
          Duration(minutes: soundSettings.fajrAlarmMinutesBefore),
        );
        if (!when.isAfter(now)) continue;
        final epochDay = anchorEpochDay + dayIndex;
        fajrAlarms.add(
          PlannedNotification(
            id: fajrAlarmIdForEpochDay(epochDay),
            prayerName: 'Fajr',
            dayIndex: dayIndex,
            epochDay: epochDay,
            isPreAlert: false,
            isFajrAlarm: true,
            time: when,
          ),
        );
      }
    }
    // Coincident suppression (double-sound fix): when the Fajr
    // alarm fires at the same minute as another notification —
    // at Fajr itself (minutesBefore == 0) or at the pre-alert
    // (minutesBefore == preAlertMinutesBefore) — the ordinary entry is
    // dropped so two sounds never play over each other. The
    // alarm (alarm stream / full-screen) is the stronger entry
    // and always wins; the suppressed entry's ID simply leaves
    // the desired set, so the diff cancels any already-scheduled
    // copy. Comparison is by minute: notifications are minute-
    // granular, so seconds-level differences still coincide.
    if (fajrAlarms.isNotEmpty) {
      int minuteOf(DateTime t) => t.millisecondsSinceEpoch ~/ 60000;
      final alarmMinutes = {for (final a in fajrAlarms) minuteOf(a.time)};
      atTime.removeWhere((e) => alarmMinutes.contains(minuteOf(e.time)));
      preAlerts.removeWhere((e) => alarmMinutes.contains(minuteOf(e.time)));
    }
    // Fajr alarm first: if anything is cut short, the alarm the
    // user explicitly armed wins over ordinary notifications.
    return [...fajrAlarms, ...atTime, ...preAlerts];
  }

  /// Desired notification IDs, split by kind. See [planNotifications].
  static ({Set<int> preAlertIds, Set<int> atTimeIds}) planNotificationIds(
    List<Map<String, DateTime>> prayerDays,
    DateTime now, {
    NotificationHorizonPolicy? policy,
  }) {
    final plan = planNotifications(prayerDays, now, policy: policy);
    return (
      preAlertIds: {
        for (final e in plan)
          if (e.isPreAlert) e.id,
      },
      atTimeIds: {
        for (final e in plan)
          if (!e.isPreAlert) e.id,
      },
    );
  }

  /// Identity of a scheduled notification's content. Any change
  /// (time, timezone, azan on/off, exact/inexact mode) changes the
  /// signature and forces exactly that notification to be recreated.
  /// Pre-alerts ignore [azanEnabled] so toggling azan does not
  /// recreate them. The stored signature always records the mode
  /// actually achieved (see _zonedSchedule), never merely the
  /// desired mode, so an inexact downgrade is upgraded on the
  /// first run after exact-alarm permission is granted.
  /// Bump when notification title/body/sound/channel content changes,
  /// so already-scheduled notifications are recreated with new content
  /// instead of keeping the old one for up to 30 days.
  // v3: notification texts follow the user's app language.
  // v4 (Phase 8): selectable adhan sound, Fajr alarm entries,
  // iOS sound file names fixed (extension + bundled files).
  // v6: user-chosen pre-alert minutes (title carries the value).
  // v5: signature carries only the EFFECTIVE sound (no churn when
  // an irrelevant toggle changes) + coincident Fajr-alarm
  // suppression; one recreation of the horizon, then stable.
  static const int contentVersion = 6;

  static String signatureFor(
    PlannedNotification entry, {
    required bool azanEnabled,
    required String? ianaTimezone,
    required AndroidScheduleMode mode,
    String languageCode = 'en',
    AdhanSoundSettings soundSettings = const AdhanSoundSettings(),
  }) {
    final kind = entry.isFajrAlarm
        ? 'fajr-alarm'
        : (entry.isPreAlert ? 'pre' : 'at');
    // Only what actually determines THIS entry's sound goes into
    // the signature, so irrelevant changes never recreate it
    // (churn): pre-alerts ignore sound entirely; the Fajr alarm
    // ignores the at-time sound/azan toggle; Sunrise is always
    // call-only; a user-selected adhan is the sound for the five
    // prayers, and the default (no selection) is sound only —
    // each prayer's short call, never a full adhan (Ahmed
    // 2027-01-02). The azan toggle is the master switch: OFF
    // means sound only (short call) even when a voice is
    // selected; ON plays the selected voice, or the short call
    // when none is selected (the sound-only default).
    final String azanPart;
    if (entry.isPreAlert) {
      azanPart = '-';
    } else if (entry.isFajrAlarm) {
      azanPart = soundSettings.signaturePart;
    } else {
      final config = kPrayerConfigs[entry.prayerName] ?? kFallbackPrayerConfig;
      final effectiveSoundId = (config.alwaysCallOnly || !azanEnabled)
          ? config.callSound
          : (soundSettings.selectedSound?.id ?? config.callSound);
      azanPart = 'snd=$effectiveSoundId';
    }
    return 'v$contentVersion|$kind|'
        '${entry.time.millisecondsSinceEpoch}|$azanPart|'
        '${ianaTimezone ?? ''}|${mode.name}|$languageCode';
  }

  /// Fajr alarm title/body (pure, unit-testable). Wording never
  /// promises silent-mode bypass: it is an alarm-style
  /// notification, strongest the platform permits.
  static ({String title, String body}) fajrAlarmText({
    required int minutesBefore,
    required String fajrTimeLabel,
    required String languageCode,
  }) {
    if (languageCode == 'ar') {
      return (
        title: minutesBefore == 0
            ? '⏰ منبه الفجر — حان وقت صلاة الفجر'
            : '⏰ منبه الفجر — بعد $minutesBefore دقيقة',
        body: 'صلاة الفجر في $fajrTimeLabel. قم للصلاة، الصلاة خير من النوم.',
      );
    }
    return (
      title: minutesBefore == 0
          ? '⏰ Fajr alarm — Fajr prayer time'
          : '⏰ Fajr alarm — in $minutesBefore minutes',
      body: 'Fajr is at $fajrTimeLabel. Prayer is better than sleep.',
    );
  }

  /// Notification title/body in the user's app language (pure,
  /// unit-testable). Arabic when [languageCode] is 'ar', English
  /// otherwise. Sunrise is not a prayer, so it never gets
  /// "prayer time" wording in either language.
  static ({String title, String body}) notificationText({
    required String prayerName,
    required bool isPreAlert,
    required String timeLabel,
    required String languageCode,
    int preAlertMinutesBefore = 15,
  }) {
    final arabicName = kArabicNames[prayerName] ?? prayerName;
    if (languageCode == 'ar') {
      if (isPreAlert) {
        return (
          title: '🕌 $arabicName بعد $preAlertMinutesBefore دقيقة',
          body: prayerName == 'Sunrise'
              ? 'استعد — الشروق في $timeLabel.'
              : 'استعد — تبدأ صلاة $arabicName في $timeLabel.',
        );
      }
      return (
        title: prayerName == 'Sunrise'
            ? '🕌 حان وقت الشروق'
            : '🕌 حان وقت صلاة $arabicName',
        body: prayerName == 'Sunrise'
            ? 'الشروق الآن — $timeLabel.'
            : 'حان الآن وقت صلاة $arabicName — $timeLabel.',
      );
    }
    if (isPreAlert) {
      return (
        title: '🕌 $prayerName ($arabicName) in $preAlertMinutesBefore minutes',
        body: 'Get ready — $prayerName starts at $timeLabel.',
      );
    }
    return (
      title: prayerName == 'Sunrise'
          ? '🕌 Sunrise ($arabicName)'
          : '🕌 $prayerName ($arabicName) prayer time',
      body: prayerName == 'Sunrise'
          ? 'Sunrise is now — $timeLabel.'
          : "It's time for $prayerName prayer — $timeLabel.",
    );
  }

  /// Epoch-day of the first day in [days]. Anchored on a midday
  /// prayer (Dhuhr first) because Fajr/Isha can legitimately fall on
  /// the neighbouring calendar date at high latitudes, while Dhuhr
  /// is always on the calculation date; anchoring per-entry on its
  /// own clock date would let two consecutive days' Isha collide on
  /// one ID when it crosses midnight between them.
  static int _anchorEpochDay(List<Map<String, DateTime>> days, DateTime now) {
    // Scan for the first calculable day: a polar day is an empty map
    // at its own index, and anchoring on `now` (device date) instead
    // would shift every later day's notification ID.
    for (var i = 0; i < days.length; i++) {
      for (final name in const [
        'Dhuhr',
        'Asr',
        'Sunrise',
        'Maghrib',
        'Fajr',
        'Isha',
      ]) {
        final time = days[i][name];
        if (time != null) {
          return epochDayForDate(time.year, time.month, time.day) - i;
        }
      }
    }
    return epochDayForDate(now.year, now.month, now.day);
  }

  /// True for IDs this service owns: the current epoch-day scheme
  /// plus every legacy scheme (relative-day 1000s/2000s and the old
  /// 5-day 100/200/300 ranges), so migration and delete-my-data can
  /// cancel notifications scheduled by older app versions.
  static bool isManagedNotificationId(int id) =>
      id == previewNotificationId ||
      isFajrAlarmNotificationId(id) ||
      isEpochDayNotificationId(id) ||
      (id >= kPreAlertBaseId &&
          id < kPreAlertBaseId + kMaxPrayers * kMaxHorizonDays) ||
      (id >= kAtTimeBaseId &&
          id < kAtTimeBaseId + kMaxPrayers * kMaxHorizonDays) ||
      (id >= 100 && id < 130) ||
      (id >= 200 && id < 230) ||
      (id >= 300 && id < 306);

  /// IDs [cancelAllPrayerNotifications] must cancel: every managed
  /// pending ID, plus every ID with a stored signature (ours by
  /// construction, even if it is no longer pending). Foreign pending
  /// IDs are left alone.
  static Set<int> managedIdsToCancel({
    required Set<int> pendingIds,
    required Set<int> storedIds,
  }) => {
    for (final id in pendingIds)
      if (isManagedNotificationId(id)) id,
    ...storedIds,
  };

  /// Pure diff: which desired IDs must be (re)scheduled and which
  /// managed pending IDs are stale and should be cancelled.
  static ({Set<int> toSchedule, Set<int> stale}) diffPlan({
    required Map<int, String> desiredSignatures,
    required Map<int, String> storedSignatures,
    required Set<int> pendingIds,
  }) {
    final toSchedule = <int>{
      for (final e in desiredSignatures.entries)
        if (!pendingIds.contains(e.key) || storedSignatures[e.key] != e.value)
          e.key,
    };
    final stale = <int>{
      for (final id in pendingIds)
        if (isManagedNotificationId(id) && !desiredSignatures.containsKey(id))
          id,
      for (final id in storedSignatures.keys)
        if (!desiredSignatures.containsKey(id)) id,
    };
    return (toSchedule: toSchedule, stale: stale);
  }

  /// Signatures to persist after a run: successes and already-correct
  /// entries store the desired signature; a failed entry keeps its
  /// previous signature (or none) so the next run retries it while
  /// the old pending notification, if any, keeps firing meanwhile.
  static Map<int, String> mergeStoredSignatures({
    required Map<int, String> desiredSignatures,
    required Map<int, String> storedSignatures,
    required Set<int> succeededIds,
    required Set<int> alreadyCorrectIds,
  }) {
    final result = <int, String>{};
    for (final e in desiredSignatures.entries) {
      if (succeededIds.contains(e.key) || alreadyCorrectIds.contains(e.key)) {
        result[e.key] = e.value;
      } else if (storedSignatures.containsKey(e.key)) {
        result[e.key] = storedSignatures[e.key]!;
      }
    }
    return result;
  }

  /// Android schedule mode decision: exact alarm-clock when permitted,
  /// otherwise inexact (still fires, may drift a few minutes under
  /// Doze) rather than failing every notification outright.
  static AndroidScheduleMode scheduleModeFor({required bool canExact}) =>
      canExact
      ? AndroidScheduleMode.alarmClock
      : AndroidScheduleMode.inexactAllowWhileIdle;

  /// Diagnostics from the most recent schedule run.
  ({int scheduled, int failed, int desired})? lastScheduleReport;

  /// Delete-my-data: forget schedule diagnostics. (Signatures are
  /// only removed by a successful cancelAll — see there.)
  void resetDiagnostics() => lastScheduleReport = null;

  /// Test-only isolation for the singleton: forgets init/permission
  /// state so each fake-plugin test starts from a cold service
  /// (fresh initialize + channel setup through the mock channel).
  /// Call only between awaited schedule/cancel runs — the schedule
  /// queue itself is deliberately left untouched so serialization
  /// can never be broken by a reset. Production never calls this.
  @visibleForTesting
  void resetForTesting() {
    _initialized = false;
    _previewDismissTimer?.cancel();
    _previewDismissTimer = null;
    _previewGeneration++;
    _permissionRequested = false;
    _iosImagePath = null;
    lastScheduleReport = null;
    InitializationGuard.reset(_serviceName);
  }

  bool _permissionRequested = false;
  static const _prefsPermissionRequested = 'notif_permission_requested';

  /// Pure decision (unit-testable): what can still be done about the
  /// notification permission in its current state.
  static NotificationPermissionAction permissionActionFor({
    required bool enabled,
    required bool hasRequestedBefore,
  }) {
    if (enabled) return NotificationPermissionAction.none;
    return hasRequestedBefore
        ? NotificationPermissionAction.openSettings
        : NotificationPermissionAction.request;
  }

  Future<bool> _hasRequestedPermissionBefore() async {
    if (_permissionRequested) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsPermissionRequested) ?? false;
  }

  /// Shows the system permission request and records that it ran.
  /// Returns whether notifications are enabled afterwards.
  Future<bool> _requestPermissionFromSystem() async {
    _permissionRequested = true;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestNotificationsPermission();
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      await ios?.requestPermissions(alert: true, badge: false, sound: true);
      // Only burn the one-shot flag after the system request ran.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsPermissionRequested, true);
    } catch (e) {
      AppLogger.exception('NotificationService.requestPermission', e);
    }
    return areNotificationsEnabled();
  }

  /// Requests notification permission once, in context (first
  /// foreground schedule), instead of cold at app start. Never call
  /// from a background isolate: the dialog cannot show there and
  /// would burn the one shot (callers pass requestPermission: false).
  Future<void> _ensurePermissionRequested() async {
    if (await _hasRequestedPermissionBefore()) return;
    await _requestPermissionFromSystem();
  }

  /// Whether notifications are currently enabled for the app
  /// (Android 13+ runtime permission / iOS authorization). Unknown
  /// platform state reports false rather than claiming enabled.
  Future<bool> areNotificationsEnabled() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.areNotificationsEnabled() ?? false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final options = await ios?.checkPermissions();
      return options?.isEnabled ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Actionable permission state for UI: enabled, askable, or
  /// denied-and-only-settings-can-fix-it.
  Future<NotificationPermissionAction> notificationPermissionAction() async {
    return permissionActionFor(
      enabled: await areNotificationsEnabled(),
      hasRequestedBefore: await _hasRequestedPermissionBefore(),
    );
  }

  /// Explicit user action (e.g. enabling azan, tapping a "notifications
  /// are off" affordance): requests permission if the system will
  /// still show the dialog, otherwise opens the app's system settings
  /// page where the notification toggle lives. Returns whether
  /// notifications are enabled at the end; when settings were opened
  /// that is still false until the user returns and re-checks with
  /// [areNotificationsEnabled]. Never call this automatically on
  /// schedule/resume — yanking the user into Settings unprompted is
  /// worse than the denied state.
  Future<bool> requestNotificationPermissionOrOpenSettings() async {
    switch (await notificationPermissionAction()) {
      case NotificationPermissionAction.none:
        return true;
      case NotificationPermissionAction.request:
        return _requestPermissionFromSystem();
      case NotificationPermissionAction.openSettings:
        await openNotificationSettings();
        return areNotificationsEnabled();
    }
  }

  /// Opens the app's system settings page (notification toggle).
  Future<bool> openNotificationSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (e) {
      AppLogger.exception('NotificationService.openSettings', e);
      return false;
    }
  }

  /// zonedSchedule with a safety net: if exact alarms turn out to be
  /// revoked between the capability check and scheduling, retry once
  /// inexact instead of losing the notification entirely.
  ///
  /// Returns the mode the notification was ACTUALLY scheduled with,
  /// which may be inexact even when [mode] was alarmClock. The
  /// caller stores the signature for the actual mode, so a later
  /// run after exact-alarm permission is granted sees a signature
  /// mismatch and upgrades the entry instead of believing an
  /// inexact alarm is exact forever.
  Future<AndroidScheduleMode> _zonedSchedule(
    int id,
    String title,
    String body,
    tz.TZDateTime when,
    NotificationDetails details, {
    required AndroidScheduleMode mode,
    String? payload,
  }) async {
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: mode,
        payload: payload,
      );
      return mode;
    } on PlatformException catch (e) {
      if (e.code != 'exact_alarms_not_permitted' ||
          mode == AndroidScheduleMode.inexactAllowWhileIdle) {
        rethrow;
      }
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
      );
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
  }

  Future<void> _scheduleNow(
    List<Map<String, DateTime>> prayerDays, {
    required bool azanEnabled,
    String? ianaTimezone,
    bool requestPermission = true,
    required int epoch,
    bool requireOnboardingGate = false,
    DeleteTombstoneCapture? tombstoneCapture,
    DateTime? nowOverride,
    NotificationHorizonPolicy? policyOverride,
  }) async {
    if (!DataEpoch.isCurrent(epoch)) return; // deleted while queued
    // Cross-isolate delete tombstone capture for this run. The
    // background caller passes the capture from its run start;
    // otherwise capture now (still refuses a deleted marker).
    DeleteTombstoneCapture? capture = tombstoneCapture;
    Future<DeleteGateState> gateState(SharedPreferences prefs) async {
      if (!DataEpoch.isCurrent(epoch)) return DeleteGateState.deleted;
      if (!requireOnboardingGate) return DeleteGateState.allowed;
      return DeleteTombstone.check(prefs, capture: capture);
    }

    if (requireOnboardingGate) {
      // Gate before init as well as after the later reload: a
      // background run after delete must not even initialize
      // scheduling, let alone schedule/write signatures.
      final gatePrefs = await SharedPreferences.getInstance();
      capture ??= await DeleteTombstone.capture(gatePrefs);
      if (await gateState(gatePrefs) != DeleteGateState.allowed) {
        AppLogger.exception(
          'NotificationService.backgroundGate',
          'delete tombstone/onboarding gate closed; not scheduling',
        );
        return;
      }
    }
    if (!_initialized) {
      await init();
    }
    if (!_initialized) {
      AppLogger.exception('NotificationService.schedule', 'init failed');
      return;
    }

    tz.Location location = tz.local;
    if (ianaTimezone != null) {
      try {
        location = tz.getLocation(ianaTimezone);
      } catch (_) {
        // Keep the fallback to tz.local
      }
    }

    if (requestPermission) await _ensurePermissionRequested();
    final canExact = await canScheduleExactAlarms();
    final scheduleMode = scheduleModeFor(canExact: canExact);
    // Test seam (see schedulePrayerNotifications): null overrides
    // keep the exact production expressions below.
    final now = nowOverride ?? DateTime.now();
    final policy =
        policyOverride ??
        NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    // Background gate, re-checked HERE (after reload, immediately
    // before scheduling) and again before the signature write: a
    // maintenance task that was already running when delete-my-data
    // wiped onboarding must not reschedule or rewrite signatures.
    // The foreground epoch cannot be seen from that isolate; the
    // reloaded onboarding flag is its delete signal.
    if (await gateState(prefs) != DeleteGateState.allowed) {
      AppLogger.exception(
        'NotificationService.backgroundGate',
        'gate closed after reload; not scheduling',
      );
      return;
    }
    // App language as saved by easy_localization ('locale' pref,
    // e.g. 'ar' / 'en'). Read here, not from a BuildContext, so
    // background maintenance schedules in the same language. It is
    // part of the signature, so switching language re-creates the
    // horizon with texts in the new language.
    final languageCode = (prefs.getString('locale') ?? 'en').startsWith('ar')
        ? 'ar'
        : 'en';
    // Phase 8 settings are read here (not passed by callers) so
    // foreground, background maintenance and settings-screen
    // reschedules all honour the same saved sound/alarm choice.
    final soundSettings = AdhanSoundSettings.fromPrefs(prefs);
    await _ensureSoundChannels(soundSettings, azanEnabled: azanEnabled);
    final entries = planNotifications(
      prayerDays,
      now,
      policy: policy,
      soundSettings: soundSettings,
    );
    final desiredSignatures = <int, String>{
      for (final e in entries)
        e.id: signatureFor(
          e,
          azanEnabled: azanEnabled,
          ianaTimezone: ianaTimezone,
          mode: scheduleMode,
          languageCode: languageCode,
          soundSettings: soundSettings,
        ),
    };
    final storedSignatures = _readStoredSignatures(prefs);

    Set<int> pendingIds;
    var pendingKnown = true;
    try {
      final pending = await _plugin.pendingNotificationRequests();
      pendingIds = {for (final r in pending) r.id};
    } catch (_) {
      // Unknown pending state: reschedule everything desired (safe),
      // cancel only what stored signatures say is stale.
      pendingKnown = false;
      pendingIds = {};
    }

    if (entries.isEmpty) {
      // An empty plan (caller bug / all-past input) must NEVER
      // cancel a working horizon into total silence — including
      // when stored signatures are empty (fresh install, cleared
      // prefs, or a horizon scheduled by a build that stored
      // none) while managed notifications are still pending.
      // The guard therefore does not depend on storedSignatures
      // at all: an empty desired plan schedules nothing, cancels
      // nothing, and writes no signatures. Callers that MEAN "no
      // valid place any more" (permission denied after returning
      // to GPS, manual-city failure, all-polar horizon) and the
      // delete-my-data flow must call
      // cancelAllPrayerNotifications() explicitly — that explicit
      // path is unchanged and still clears every managed ID.
      lastScheduleReport = (scheduled: 0, failed: 1, desired: 0);
      final pendingManaged = pendingIds.where(isManagedNotificationId).length;
      AppLogger.exception(
        'NotificationService.emptyPlanGuard',
        'empty desired plan with ${storedSignatures.length} stored '
            'and $pendingManaged pending managed; keeping existing '
            'notifications',
      );
      return;
    }

    final diff = diffPlan(
      desiredSignatures: desiredSignatures,
      storedSignatures: storedSignatures,
      pendingIds: pendingIds,
    );
    final alreadyCorrect = desiredSignatures.keys.toSet()
      ..removeAll(diff.toSchedule);

    final succeeded = <int>{};
    // Self-cancel everything this run already scheduled when the
    // delete gate is lost mid-loop: the foreground delete's
    // cancelAll runs in another isolate/queue and may already
    // have finished before these entries landed, so waiting for
    // it would leave adhan ringing after delete-my-data. Only
    // on `deleted` — on `superseded` (re-onboarding) the new
    // setup owns the horizon and must not be cancelled.
    Future<void> selfCancelScheduled() async {
      final ids = succeeded.toList();
      succeeded.clear();
      await Future.wait([
        for (final id in ids) _plugin.cancel(id: id).catchError((Object _) {}),
      ]);
    }

    // Signatures actually achieved this run, per ID. Identical to
    // desiredSignatures except where _zonedSchedule downgraded an
    // exact alarm to inexact (permission revoked between the
    // capability check and scheduling): those entries store the
    // INEXACT signature, so the next run after exact permission
    // is granted diffs against alarmClock and upgrades them,
    // while a run that still cannot do exact diffs inexact vs
    // inexact and does not churn. No duplicate IDs either way —
    // the upgrade re-schedules the same ID, replacing in place.
    final achievedSignatures = Map<int, String>.of(desiredSignatures);
    var failed = 0;
    for (final entry in entries) {
      if (!diff.toSchedule.contains(entry.id)) continue;
      // Per-entry gate, re-read after reload before EVERY native
      // schedule: delete landing mid-loop stops the loop here
      // and self-cancels what this run already scheduled.
      final entryGate = await gateState(prefs);
      if (entryGate != DeleteGateState.allowed) {
        AppLogger.exception(
          'NotificationService.backgroundGate',
          'gate lost mid-schedule ($entryGate); '
              'self-cancelling ${succeeded.length} scheduled',
        );
        if (entryGate == DeleteGateState.deleted) {
          await selfCancelScheduled();
        }
        return;
      }
      final prayerTime = entry.isPreAlert
          ? entry.time.add(
              Duration(minutes: soundSettings.preAlertMinutesBefore),
            )
          : entry.isFajrAlarm
          ? entry.time.add(
              Duration(minutes: soundSettings.fajrAlarmMinutesBefore),
            )
          : entry.time;
      final text = entry.isFajrAlarm
          ? fajrAlarmText(
              minutesBefore: soundSettings.fajrAlarmMinutesBefore,
              fajrTimeLabel: _fmt(prayerTime),
              languageCode: languageCode,
            )
          : notificationText(
              prayerName: entry.prayerName,
              isPreAlert: entry.isPreAlert,
              timeLabel: _fmt(prayerTime),
              languageCode: languageCode,
              preAlertMinutesBefore: soundSettings.preAlertMinutesBefore,
            );
      try {
        final actualMode = await _zonedSchedule(
          entry.id,
          text.title,
          text.body,
          tz.TZDateTime.from(entry.time, location),
          entry.isFajrAlarm
              ? _fajrAlarmDetails(soundSettings, text: text)
              : entry.isPreAlert
              ? _preAlertDetails(text)
              : _atTimeDetails(
                  entry.prayerName,
                  azanEnabled: azanEnabled,
                  text: text,
                  soundSettings: soundSettings,
                ),
          mode: scheduleMode,
          payload: entry.isFajrAlarm
              ? 'fajr_alarm:Fajr'
              : '${entry.isPreAlert ? 'pre_alert' : 'at_time'}:${entry.prayerName}',
        );
        if (actualMode != scheduleMode) {
          achievedSignatures[entry.id] = signatureFor(
            entry,
            azanEnabled: azanEnabled,
            ianaTimezone: ianaTimezone,
            mode: actualMode,
            languageCode: languageCode,
            soundSettings: soundSettings,
          );
        }
        succeeded.add(entry.id);
        // Delete may have landed during the native call itself:
        // re-check before moving on so this entry is included in
        // the self-cancel set, not left ringing.
        final afterGate = await gateState(prefs);
        if (afterGate != DeleteGateState.allowed) {
          if (afterGate == DeleteGateState.deleted) {
            await selfCancelScheduled();
          }
          return;
        }
      } catch (e) {
        failed++;
        AppLogger.exception(
          'NotificationService.${entry.isPreAlert ? 'preAlert' : 'atTime'}.${entry.prayerName}',
          e,
        );
      }
    }

    // Cancel stale IDs only after new ones are in place. When the
    // pending list was readable this also cancels legacy-scheme IDs
    // (relative-day and older) left by previous app versions.
    final stale = pendingKnown
        ? diff.stale
        : {
            for (final id in storedSignatures.keys)
              if (!desiredSignatures.containsKey(id)) id,
          };
    final cancelFailed = <int>{};
    await Future.wait([
      for (final id in stale)
        _plugin.cancel(id: id).catchError((Object _) {
          cancelFailed.add(id);
        }),
    ]);

    // Persist achieved (not merely desired) signatures: see
    // achievedSignatures above. Already-correct entries keep the
    // desired signature, which equals what they already store.
    final merged = mergeStoredSignatures(
      desiredSignatures: achievedSignatures,
      storedSignatures: storedSignatures,
      succeededIds: succeeded,
      alreadyCorrectIds: alreadyCorrect,
    );
    // IDs whose cancel failed keep their stored signature so the next
    // run retries cancelling them instead of leaving a ghost adhan.
    for (final id in cancelFailed) {
      final sig = storedSignatures[id];
      if (sig != null) merged[id] = sig;
    }
    // Final gate before the signature write, after a fresh reload:
    // delete landing during scheduling must not leave signatures
    // (or a horizon) behind. Already-scheduled entries from this
    // run are cancelled by delete's queued cancelAll, which runs
    // after this queue slot.
    final finalGate = await gateState(prefs);
    if (finalGate != DeleteGateState.allowed) {
      AppLogger.exception(
        'NotificationService.backgroundGate',
        'gate lost before signature write ($finalGate); '
            'signatures not written',
      );
      if (finalGate == DeleteGateState.deleted) {
        await selfCancelScheduled();
      }
      return;
    }
    try {
      await prefs.setString(
        _prefsScheduledSignatures,
        jsonEncode({for (final e in merged.entries) '${e.key}': e.value}),
      );
    } catch (_) {}

    // Phase 9: refresh home-screen widgets from the exact days just
    // scheduled (foreground, settings and background-maintenance
    // reschedules all pass through here). Best-effort: publish()
    // never throws, so widgets cannot break adhan scheduling.
    await HomeWidgetService.publish(
      prayerDays,
      languageCode: languageCode,
      ianaTimezone: ianaTimezone,
      prefsOverride: prefs,
      epoch: epoch,
      requireOnboardingGate: requireOnboardingGate,
      tombstoneCapture: capture,
    );

    lastScheduleReport = (
      scheduled: succeeded.length + alreadyCorrect.length,
      failed: failed,
      desired: desiredSignatures.length,
    );
    AppLogger.notifSchedule(
      'horizon ${policy.atTimeDays}d/${policy.preAlertDays}d '
      'desired=${desiredSignatures.length} '
      'scheduled=${succeeded.length} kept=${alreadyCorrect.length} '
      'failed=$failed azan=${azanEnabled ? "on" : "off"}',
      count: desiredSignatures.length,
    );
  }

  /// Returns true if the app can schedule exact alarms (AlarmClock-mode).
  /// On Android < 12 always returns true. On 12+ requires user to grant
  /// SCHEDULE_EXACT_ALARM from system settings.
  Future<bool> canScheduleExactAlarms() async {
    if (!Platform.isAndroid) return true;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      // Fail closed: unknown means inexact scheduling (still fires),
      // never a false claim that exact alarms are permitted.
      return await android?.canScheduleExactNotifications() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system "Alarms & reminders" settings page where the user can
  /// grant SCHEDULE_EXACT_ALARM to this app.
  Future<void> openExactAlarmSettings() async {
    if (!Platform.isAndroid) return;
    await init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.requestExactAlarmsPermission();
  }

  static const _systemChannel = MethodChannel('com.masjedy.app/system');

  /// True when a full-screen intent will actually be honoured.
  /// Android 14+ restricts USE_FULL_SCREEN_INTENT to alarm/calling
  /// apps unless the user grants it manually; before 14 (and on
  /// iOS, where this does not apply) returns true. Unknown native
  /// state fails closed (false) so the settings screen can offer
  /// the grant path instead of silently promising full screen.
  Future<bool> canUseFullScreenIntent() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _systemChannel.invokeMethod<bool>(
            'canUseFullScreenIntent',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the Android 14+ per-app "full-screen notifications"
  /// grant page (Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT),
  /// falling back natively to the app-details page.
  Future<void> openFullScreenIntentSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _systemChannel.invokeMethod<void>('openFullScreenIntentSettings');
    } catch (_) {}
  }

  // ── Notification details ──────────────────────────────────────────────────

  NotificationDetails _preAlertDetails(({String title, String body}) text) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          kPreAlertChannelId,
          kPreAlertChannelName,
          channelDescription: kPreAlertChannelDesc,
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
          icon: 'notification_logo',
          color: const Color(0xFF84D5C5),
          colorized: true,
          styleInformation: BigTextStyleInformation(
            text.body,
            contentTitle: text.title,
          ),
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: false,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
          attachments: _iosImagePath != null
              ? [DarwinNotificationAttachment(_iosImagePath!)]
              : null,
        ),
      );

  /// Creates (idempotently) the Android channels Phase 8 needs:
  /// the selected-sound channel and the Fajr-alarm channel.
  /// Channel sound/attributes are immutable after creation,
  /// which is why both channel ids embed the sound id. The
  /// Fajr-alarm channel uses alarm audio attributes: it plays
  /// on the alarm stream (not silenced by the ringer switch)
  /// and alarm-category notifications are exempt from Do Not
  /// Disturb by default policy — the strongest behaviour
  /// Android permits a notification, still not a guarantee
  /// (alarm volume at zero, custom DND, OEM restrictions).
  Future<void> _ensureSoundChannels(
    AdhanSoundSettings settings, {
    bool azanEnabled = true,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return;
      final selected = azanEnabled ? settings.selectedSound : null;
      if (selected != null) {
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            selected.channelId,
            'Adhan sound',
            description: 'Prayer time with the selected adhan sound',
            importance: Importance.max,
            playSound: true,
            sound: RawResourceAndroidNotificationSound(selected.id),
            enableVibration: true,
            enableLights: true,
          ),
        );
      }
      if (settings.fajrAlarmEnabled) {
        final alarm = settings.fajrAlarmSound;
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            alarm.fajrAlarmChannelId,
            'Fajr alarm',
            description: 'Alarm-style Fajr wake-up notification',
            importance: Importance.max,
            playSound: true,
            sound: RawResourceAndroidNotificationSound(alarm.id),
            enableVibration: true,
            enableLights: true,
            audioAttributesUsage: AudioAttributesUsage.alarm,
          ),
        );
      }
    } catch (e) {
      AppLogger.exception('NotificationService.ensureSoundChannels', e);
    }
  }

  NotificationDetails _fajrAlarmDetails(
    AdhanSoundSettings settings, {
    required ({String title, String body}) text,
  }) {
    final alarm = settings.fajrAlarmSound;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        alarm.fajrAlarmChannelId,
        'Fajr alarm',
        channelDescription: 'Alarm-style Fajr wake-up notification',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        icon: 'notification_logo',
        color: const Color(0xFFE9C349),
        colorized: true,
        sound: RawResourceAndroidNotificationSound(alarm.id),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        // Honoured only when USE_FULL_SCREEN_INTENT is granted
        // (Android 14+ restricts it to alarm/calling apps or a
        // manual settings grant); otherwise heads-up only.
        fullScreenIntent: settings.fajrFullScreen,
        styleInformation: BigTextStyleInformation(
          text.body,
          contentTitle: text.title,
        ),
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: false,
        presentSound: true,
        sound: alarm.iosFileName,
        // Time Sensitive breaks through Focus when the
        // entitlement is provisioned; it does NOT break the
        // silent switch. Critical Alerts (which would) need
        // Apple approval and are not claimed — see
        // docs/phase8-fajr-alarm-limits.md.
        interruptionLevel: InterruptionLevel.timeSensitive,
        attachments: _iosImagePath != null
            ? [DarwinNotificationAttachment(_iosImagePath!)]
            : null,
      ),
    );
  }

  static const int previewNotificationId = 999001;

  /// How long the preview notification stays up: the sound's own
  /// duration plus a small buffer, then it dismisses itself
  /// instead of lingering in the shade (a full adhan preview
  /// previously stayed until manually swiped away).
  static Duration previewDismissAfter(AdhanSound sound, {bool? isIOS}) {
    // iOS bundles only the first 29s of a full adhan (30s
    // notification-sound limit): dismissing after the Android
    // full duration left a silent preview sitting in the shade
    // for minutes on iPhone.
    final seconds = (isIOS ?? Platform.isIOS) && sound.isFullAdhan
        ? (sound.durationSeconds < 29 ? sound.durationSeconds : 29)
        : sound.durationSeconds;
    return Duration(seconds: seconds + 2);
  }

  /// Human name for the preview notification body — never the
  /// raw sound id (`adhan_makkah`) the user used to see.
  static String previewDisplayName(AdhanSound sound, {bool arabic = false}) {
    if (arabic && sound.nameAr != null) return sound.nameAr!;
    if (sound.nameEn != null) return sound.nameEn!;
    if (sound.prayerName.isNotEmpty) {
      return sound.isFullAdhan
          ? '${sound.prayerName} adhan'
          : '${sound.prayerName} call';
    }
    return 'Adhan';
  }

  /// Immediate preview of [sound] through a real notification on
  /// its dedicated preview channel (alarm audio stream, see
  /// [AdhanSound.previewChannelId]): previewing from the settings
  /// screen must be audible even when the ringer is silenced.
  /// Alarm volume at zero / custom DND can still silence it; the
  /// UI states that. Auto-dismisses after [previewDismissAfter]
  /// (Android timeoutAfter + a Dart timer for iOS/foreground).
  /// No audio-player dependency and no duplicate asset copies.
  ///
  /// Returns false when notification permission is denied (after
  /// the explicit-tap request/settings route) so the UI can say
  /// so instead of the preview silently doing nothing. Calls are
  /// serialized and generation-guarded: rapid taps can never
  /// interleave shows or let an older dismiss timer cancel a
  /// newer preview.
  Future<bool> previewAdhanSound(AdhanSound sound, {String? displayName}) {
    final generation = ++_previewGeneration;
    final run = _previewQueue.then(
      (_) => _previewNow(sound, generation, displayName: displayName),
    );
    _previewQueue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<bool> _previewNow(
    AdhanSound sound,
    int generation, {
    String? displayName,
  }) async {
    if (!_initialized) await init();
    if (generation != _previewGeneration) return false;
    // Explicit user tap: if permission is denied the preview
    // would silently never appear — ask / route to settings
    // first, exactly like arming the Fajr alarm.
    if (!await areNotificationsEnabled()) {
      final enabled = await requestNotificationPermissionOrOpenSettings();
      if (!enabled || generation != _previewGeneration) return false;
    }
    await _ensurePreviewChannel(sound);
    if (generation != _previewGeneration) return false;
    final dismissAfter = previewDismissAfter(sound);
    await _plugin.show(
      id: previewNotificationId,
      title: 'Masjedy',
      body: displayName ?? previewDisplayName(sound),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          sound.previewChannelId,
          'Adhan preview',
          channelDescription: 'Preview of the selected adhan sound',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          icon: 'notification_logo',
          sound: RawResourceAndroidNotificationSound(sound.id),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          timeoutAfter: dismissAfter.inMilliseconds,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          sound: sound.iosFileName,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      payload: 'preview:${sound.id}',
    );
    if (generation != _previewGeneration) {
      // Cancelled/superseded while showing: do not leave it up.
      await _plugin.cancel(id: previewNotificationId);
      return false;
    }
    _previewDismissTimer?.cancel();
    _previewDismissTimer = Timer(dismissAfter, () {
      if (generation == _previewGeneration) {
        _plugin.cancel(id: previewNotificationId).ignore();
      }
    });
    return true;
  }

  /// Creates (idempotently) the dedicated preview channel for
  /// [sound]. Never creates a Fajr-alarm channel as a side effect
  /// of previewing.
  Future<void> _ensurePreviewChannel(AdhanSound sound) async {
    if (!Platform.isAndroid) return;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(
        AndroidNotificationChannel(
          sound.previewChannelId,
          'Adhan preview',
          description: 'Preview of the selected adhan sound',
          importance: Importance.max,
          playSound: true,
          sound: RawResourceAndroidNotificationSound(sound.id),
          enableVibration: true,
          enableLights: true,
          audioAttributesUsage: AudioAttributesUsage.alarm,
        ),
      );
    } catch (e) {
      AppLogger.exception('NotificationService.ensurePreviewChannel', e);
    }
  }

  /// Stops a sounding preview immediately (leaving the settings
  /// screen, tapping the playing sound again, delete-my-data).
  /// Invalidates any in-flight preview so it cannot show late.
  Future<void> cancelPreview() async {
    _previewGeneration++;
    _previewDismissTimer?.cancel();
    _previewDismissTimer = null;
    try {
      await _plugin.cancel(id: previewNotificationId);
    } catch (_) {}
  }

  NotificationDetails _atTimeDetails(
    String name, {
    required bool azanEnabled,
    required ({String title, String body}) text,
    AdhanSoundSettings soundSettings = const AdhanSoundSettings(),
  }) {
    final config = kPrayerConfigs[name] ?? kFallbackPrayerConfig;
    // A user-selected adhan is THE at-time sound for the five
    // prayers; the default (no selection) is sound only — each
    // prayer's short call, no full adhan (Ahmed 2027-01-02).
    // Sunrise (not a prayer) always keeps its short call, and
    // the azan toggle OFF forces sound only even with a voice
    // selected (the toggle must actually control the sound).
    final selected = (config.alwaysCallOnly || !azanEnabled)
        ? null
        : soundSettings.selectedSound;
    final effectiveSound =
        selected ?? adhanSoundById(config.callSound) ?? kAdhanSounds[0];
    return NotificationDetails(
      android: AndroidNotificationDetails(
        selected?.channelId ?? config.callChannelId,
        selected != null ? 'Adhan sound' : config.channelName,
        channelDescription: config.channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        icon: 'notification_logo',
        color: const Color(0xFFE9C349),
        colorized: true,
        sound: RawResourceAndroidNotificationSound(effectiveSound.id),
        styleInformation: BigTextStyleInformation(
          text.body,
          contentTitle: text.title,
        ),
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: false,
        presentSound: true,
        // Bundled file name with extension (29s trim for full
        // adhans); pre-Phase-8 this was extensionless and the
        // files were absent from the Xcode project.
        sound: effectiveSound.iosFileName,
        interruptionLevel: InterruptionLevel.timeSensitive,
        attachments: _iosImagePath != null
            ? [DarwinNotificationAttachment(_iosImagePath!)]
            : null,
      ),
    );
  }

  /// Initialises the timezone package database and sets [tz.local].
  /// Delegates to [TimezoneService] for centralized, single-init handling.
  static Future<void> _initTimezone() async {
    await TimezoneService.ensureInitialized();
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  static void _onTap(NotificationResponse response) {
    // Payload is our own 'at_time:Fajr'-style tag; still never log it
    // raw — AppLogger is debug-only and sanitizes, and the action id
    // is all diagnostics need.
    AppLogger.notifInit(status: 'tapped action=${response.actionId}');
  }

  String _fmt(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';
}

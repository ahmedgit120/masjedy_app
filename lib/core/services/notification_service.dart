import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'prayer_notification_config.dart';
import 'timezone_service.dart';
import 'app_logger.dart';
import 'initialization_guard.dart';

/// Singleton service for scheduling local prayer notifications.
///
/// Each prayer has two Android channels (call-only / call+azan merged).
/// [schedulePrayerNotifications] picks the right channel based on [azanEnabled],
/// so a single call is all callers need — no separate azan scheduling.
///
/// Notifications are scheduled using [ianaTimezone] (the prayer location's
/// timezone) so they fire at the correct wall-clock time regardless of the
/// device's timezone setting.
/// One desired notification in a horizon plan.
class PlannedNotification {
  final int id;
  final String prayerName;
  final int dayIndex;
  final bool isPreAlert;
  final DateTime time;

  const PlannedNotification({
    required this.id,
    required this.prayerName,
    required this.dayIndex,
    required this.isPreAlert,
    required this.time,
  });
}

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
        const InitializationSettings(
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
            await android.deleteNotificationChannel(id);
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
  Future<void> schedulePrayerNotifications(
    List<Map<String, DateTime>> prayerDays, {
    required bool azanEnabled,
    String? ianaTimezone,
  }) {
    final run = _scheduleQueue.then(
      (_) => _scheduleNow(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: ianaTimezone,
      ),
    );
    // Keep the queue alive even if one run fails.
    _scheduleQueue = run.catchError((Object _) {});
    return run;
  }

  /// Pure planning step (unit-testable): every desired notification
  /// for [prayerDays] as of [now] under [policy]. Past prayers and
  /// pre-alerts whose 15-minute window already passed are excluded;
  /// IDs are deterministic and collision-free across the horizon.
  /// At-time entries come first (adhan priority), then pre-alerts.
  static List<PlannedNotification> planNotifications(
    List<Map<String, DateTime>> prayerDays,
    DateTime now, {
    NotificationHorizonPolicy? policy,
  }) {
    final effective =
        policy ?? NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS);
    final days = prayerDays.length > effective.atTimeDays
        ? prayerDays.sublist(0, effective.atTimeDays)
        : prayerDays;
    final atTime = <PlannedNotification>[];
    final preAlerts = <PlannedNotification>[];
    for (var dayIndex = 0; dayIndex < days.length; dayIndex++) {
      for (var i = 0; i < kPrayerOrder.length; i++) {
        final name = kPrayerOrder[i];
        final time = days[dayIndex][name];
        if (time == null) continue;
        if (time.isAfter(now)) {
          atTime.add(
            PlannedNotification(
              id: kAtTimeBaseId + dayIndex * kMaxPrayers + i,
              prayerName: name,
              dayIndex: dayIndex,
              isPreAlert: false,
              time: time,
            ),
          );
        }
        if (dayIndex < effective.preAlertDays &&
            time.subtract(const Duration(minutes: 15)).isAfter(now)) {
          preAlerts.add(
            PlannedNotification(
              id: kPreAlertBaseId + dayIndex * kMaxPrayers + i,
              prayerName: name,
              dayIndex: dayIndex,
              isPreAlert: true,
              time: time.subtract(const Duration(minutes: 15)),
            ),
          );
        }
      }
    }
    return [...atTime, ...preAlerts];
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
  /// recreate them.
  static String signatureFor(
    PlannedNotification entry, {
    required bool azanEnabled,
    required String? ianaTimezone,
    required AndroidScheduleMode mode,
  }) {
    final azanPart = entry.isPreAlert ? '-' : (azanEnabled ? 'azan' : 'call');
    return '${entry.isPreAlert ? 'pre' : 'at'}|'
        '${entry.time.millisecondsSinceEpoch}|$azanPart|'
        '${ianaTimezone ?? ''}|${mode.name}';
  }

  /// True for IDs this service owns (current + legacy schemes).
  static bool isManagedNotificationId(int id) =>
      (id >= kPreAlertBaseId &&
          id < kPreAlertBaseId + kMaxPrayers * kMaxHorizonDays) ||
      (id >= kAtTimeBaseId &&
          id < kAtTimeBaseId + kMaxPrayers * kMaxHorizonDays) ||
      (id >= 100 && id < 130) ||
      (id >= 200 && id < 230) ||
      (id >= 300 && id < 306);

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

  bool _permissionRequested = false;

  /// Requests notification permission once, in context (first
  /// schedule), instead of cold at app start. Safe in the background
  /// isolate: failures are swallowed and scheduling continues.
  Future<void> _ensurePermissionRequested() async {
    if (_permissionRequested) return;
    _permissionRequested = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('notif_permission_requested') ?? false) return;
      await prefs.setBool('notif_permission_requested', true);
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
    } catch (e) {
      AppLogger.exception('NotificationService.requestPermission', e);
    }
  }

  /// Whether notifications are currently enabled for the app
  /// (Android 13+ runtime permission / iOS authorization).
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

  /// zonedSchedule with a safety net: if exact alarms turn out to be
  /// revoked between the capability check and scheduling, retry once
  /// inexact instead of losing the notification entirely.
  Future<void> _zonedSchedule(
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
        id,
        title,
        body,
        when,
        details,
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    } on PlatformException catch (e) {
      if (e.code != 'exact_alarms_not_permitted' ||
          mode == AndroidScheduleMode.inexactAllowWhileIdle) {
        rethrow;
      }
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        when,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    }
  }

  Future<void> _scheduleNow(
    List<Map<String, DateTime>> prayerDays, {
    required bool azanEnabled,
    String? ianaTimezone,
  }) async {
    if (!_initialized) {
      await init();
    }
    if (!_initialized) {
      debugPrint('[NotificationService] Init failed — cannot schedule');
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

    await _ensurePermissionRequested();
    final canExact = await canScheduleExactAlarms();
    final scheduleMode = scheduleModeFor(canExact: canExact);
    final now = DateTime.now();
    final policy = NotificationHorizonPolicy.forPlatform(isIOS: Platform.isIOS);
    final entries = planNotifications(prayerDays, now, policy: policy);
    final desiredSignatures = <int, String>{
      for (final e in entries)
        e.id: signatureFor(
          e,
          azanEnabled: azanEnabled,
          ianaTimezone: ianaTimezone,
          mode: scheduleMode,
        ),
    };

    final prefs = await SharedPreferences.getInstance();
    var storedSignatures = <int, String>{};
    try {
      final raw = prefs.getString(_prefsScheduledSignatures);
      if (raw != null) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        storedSignatures = {
          for (final e in decoded.entries)
            if (int.tryParse(e.key) != null && e.value is String)
              int.parse(e.key): e.value as String,
        };
      }
    } catch (_) {
      storedSignatures = {};
    }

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

    final diff = diffPlan(
      desiredSignatures: desiredSignatures,
      storedSignatures: storedSignatures,
      pendingIds: pendingIds,
    );
    final alreadyCorrect = desiredSignatures.keys.toSet()
      ..removeAll(diff.toSchedule);

    final succeeded = <int>{};
    var failed = 0;
    for (final entry in entries) {
      if (!diff.toSchedule.contains(entry.id)) continue;
      final prayerTime = entry.isPreAlert
          ? entry.time.add(const Duration(minutes: 15))
          : entry.time;
      try {
        await _zonedSchedule(
          entry.id,
          entry.isPreAlert
              ? '🕌 ${entry.prayerName} (${_arabic(entry.prayerName)}) in 15 minutes'
              : '🕌 ${entry.prayerName} (${_arabic(entry.prayerName)}) prayer time',
          entry.isPreAlert
              ? 'Get ready — ${entry.prayerName} starts at ${_fmt(prayerTime)}.'
              : "It's time for ${entry.prayerName} prayer — ${_fmt(prayerTime)}.",
          tz.TZDateTime.from(entry.time, location),
          entry.isPreAlert
              ? _preAlertDetails(entry.prayerName)
              : _atTimeDetails(entry.prayerName, azanEnabled: azanEnabled),
          mode: scheduleMode,
          payload:
              '${entry.isPreAlert ? 'pre_alert' : 'at_time'}:${entry.prayerName}',
        );
        succeeded.add(entry.id);
      } catch (e) {
        failed++;
        AppLogger.exception(
          'NotificationService.${entry.isPreAlert ? 'preAlert' : 'atTime'}.${entry.prayerName}',
          e,
        );
      }
    }

    // Cancel stale IDs only after new ones are in place. When the
    // pending list was readable this also migrates legacy-scheme IDs.
    final stale = pendingKnown
        ? diff.stale
        : {
            for (final id in storedSignatures.keys)
              if (!desiredSignatures.containsKey(id)) id,
          };
    await Future.wait([
      for (final id in stale) _plugin.cancel(id).catchError((Object _) {}),
    ]);

    final merged = mergeStoredSignatures(
      desiredSignatures: desiredSignatures,
      storedSignatures: storedSignatures,
      succeededIds: succeeded,
      alreadyCorrectIds: alreadyCorrect,
    );
    try {
      await prefs.setString(
        _prefsScheduledSignatures,
        jsonEncode({for (final e in merged.entries) '${e.key}': e.value}),
      );
    } catch (_) {}

    lastScheduleReport = (
      scheduled: succeeded.length + alreadyCorrect.length,
      failed: failed,
      desired: desiredSignatures.length,
    );
    debugPrint(
      '[NotificationService] Horizon ${policy.atTimeDays}d at-time / '
      '${policy.preAlertDays}d pre-alert: ${desiredSignatures.length} desired, '
      '${succeeded.length} (re)scheduled, ${alreadyCorrect.length} kept, '
      '$failed failed, azan=${azanEnabled ? "on" : "off"}, tz=$ianaTimezone',
    );
  }

  /// Returns true if the app can schedule exact alarms (AlarmClock-mode).
  /// On Android < 12 always returns true. On 12+ requires user to grant
  /// SCHEDULE_EXACT_ALARM from system settings.
  Future<bool> canScheduleExactAlarms() async {
    if (!Platform.isAndroid) return true;
    try {
      const ch = MethodChannel('com.example.mosques_app/system');
      return await ch.invokeMethod<bool>('canScheduleExactAlarms') ?? true;
    } catch (_) {
      return true;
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

  // ── Notification details ──────────────────────────────────────────────────

  NotificationDetails _preAlertDetails(String name) => NotificationDetails(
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
        'Get ready — $name prayer is in 15 minutes.',
        contentTitle: '🕌 $name (${_arabic(name)}) in 15 min',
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

  NotificationDetails _atTimeDetails(String name, {required bool azanEnabled}) {
    final config = kPrayerConfigs[name] ?? kFallbackPrayerConfig;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        config.channelId(azanEnabled: azanEnabled),
        config.channelDisplayName(azanEnabled: azanEnabled),
        channelDescription: config.channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        icon: 'notification_logo',
        color: const Color(0xFFE9C349),
        colorized: true,
        sound: RawResourceAndroidNotificationSound(
          config.sound(azanEnabled: azanEnabled),
        ),
        styleInformation: BigTextStyleInformation(
          "It's time for $name prayer.",
          contentTitle: '🕌 $name (${_arabic(name)})',
        ),
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: false,
        presentSound: true,
        sound: config.sound(azanEnabled: azanEnabled),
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
    debugPrint('[NotificationService] Tapped: ${response.payload}');
  }

  String _fmt(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';

  String _arabic(String name) => kArabicNames[name] ?? name;
}

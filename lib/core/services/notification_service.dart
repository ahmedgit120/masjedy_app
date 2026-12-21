import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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
            requestAlertPermission: true,
            requestBadgePermission: true,
            requestSoundPermission: true,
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

        await android.requestNotificationsPermission();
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

  /// Cancels all existing prayer notifications, then schedules:
  /// - a 15-min pre-alert for each upcoming prayer (default system sound)
  /// - an at-time notification for each upcoming prayer using either the
  ///   call-only or the merged call+azan audio file, based on [azanEnabled]
  ///
  /// [prayerDays] — ordered list of day maps (index 0 = today, 1 = tomorrow …).
  /// Each map: prayer name → scheduled TZDateTime in the prayer location's timezone.
  /// Supports up to [kDaysToSchedule] days.
  ///
  /// [ianaTimezone] — the IANA timezone name for the prayer location (e.g.
  /// 'Asia/Riyadh'). Used to resolve [tz.Location] for scheduling. The DateTime
  /// values in [prayerDays] should already be TZDateTime instances in this
  /// timezone. Falls back to [tz.local] if not provided (device timezone).
  Future<void> _scheduleQueue = Future<void>.value();

  /// Schedules pre-alert + at-time notifications for up to
  /// [kDaysToSchedule] days. Calls are serialized through a queue so
  /// concurrent triggers (load, resume, azan toggle, background) can
  /// never interleave cancel/schedule steps.
  ///
  /// Safety properties:
  /// - Initializes itself if needed (background isolate safe).
  /// - New notifications are scheduled FIRST; only IDs that are no
  ///   longer desired are cancelled afterwards. A failure while
  ///   scheduling one prayer never wipes the previously working set.
  /// - Each notification is attempted independently.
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

    final now = DateTime.now();
    final desiredIds = <int>{};
    var scheduled = 0;
    var failed = 0;

    final days = prayerDays.length > kDaysToSchedule
        ? prayerDays.sublist(0, kDaysToSchedule)
        : prayerDays;

    for (var dayIndex = 0; dayIndex < days.length; dayIndex++) {
      final prayers = days[dayIndex];
      for (var i = 0; i < kPrayerOrder.length; i++) {
        final name = kPrayerOrder[i];
        final time = prayers[name];
        if (time == null) continue;
        final preId = kPreAlertBaseId + dayIndex * kMaxPrayers + i;
        final atId = kAtTimeBaseId + dayIndex * kMaxPrayers + i;
        final tzTime = time is tz.TZDateTime
            ? time
            : tz.TZDateTime.from(time, location);

        final preTime = tzTime.subtract(const Duration(minutes: 15));
        if (preTime.isAfter(now)) {
          desiredIds.add(preId);
          try {
            await _plugin.zonedSchedule(
              preId,
              '🕌 $name (${_arabic(name)}) in 15 minutes',
              'Get ready — $name starts at ${_fmt(tzTime)}.',
              tz.TZDateTime.from(preTime, location),
              _preAlertDetails(name),
              androidScheduleMode: AndroidScheduleMode.alarmClock,
              uiLocalNotificationDateInterpretation:
                  UILocalNotificationDateInterpretation.absoluteTime,
              payload: 'pre_alert:$name',
            );
            scheduled++;
          } catch (e) {
            failed++;
            AppLogger.exception('NotificationService.preAlert.$name', e);
          }
        }

        if (tzTime.isAfter(now)) {
          desiredIds.add(atId);
          try {
            await _plugin.zonedSchedule(
              atId,
              '🕌 $name (${_arabic(name)}) prayer time',
              "It's time for $name prayer — ${_fmt(tzTime)}.",
              tz.TZDateTime.from(tzTime, location),
              _atTimeDetails(name, azanEnabled: azanEnabled),
              androidScheduleMode: AndroidScheduleMode.alarmClock,
              uiLocalNotificationDateInterpretation:
                  UILocalNotificationDateInterpretation.absoluteTime,
              payload: 'at_time:$name',
            );
            scheduled++;
          } catch (e) {
            failed++;
            AppLogger.exception('NotificationService.atTime.$name', e);
          }
        }
      }
    }

    // Cancel only stale IDs (past prayers, shrunk horizon, legacy azan).
    final stale = <int>[
      for (
        var i = kPreAlertBaseId;
        i < kPreAlertBaseId + kMaxPrayers * kDaysToSchedule;
        i++
      )
        if (!desiredIds.contains(i)) i,
      for (
        var i = kAtTimeBaseId;
        i < kAtTimeBaseId + kMaxPrayers * kDaysToSchedule;
        i++
      )
        if (!desiredIds.contains(i)) i,
      for (var i = 300; i < 306; i++) i,
    ];
    await Future.wait([
      for (final id in stale) _plugin.cancel(id).catchError((Object _) {}),
    ]);

    debugPrint(
      '[NotificationService] Scheduled $scheduled notifications '
      '($failed failed, azan=${azanEnabled ? "on" : "off"}, '
      'days=${days.length}, tz=$ianaTimezone)',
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

  /// Shows an immediate test notification.
  Future<void> showTestNotification({required bool azanEnabled}) async {
    await init();
    await _plugin.show(
      9999,
      '🕌 Test — ${azanEnabled ? "Call + Azan" : "Call only"}',
      azanEnabled
          ? 'Merged call + azan audio should play now.'
          : 'Prayer call audio should play now.',
      _atTimeDetails('Fajr', azanEnabled: azanEnabled),
    );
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
      presentBadge: true,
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
        category: AndroidNotificationCategory.reminder,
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
        presentBadge: true,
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

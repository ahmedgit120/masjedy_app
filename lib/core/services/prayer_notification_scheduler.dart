import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import '../models/prayer_notification_config.dart';
import 'prayer_notification_config.dart' as notification_channels;
import 'app_logger.dart';

/// Service for scheduling prayer notifications with multi-day strategy.
///
/// Responsibilities:
/// - Schedule notifications for multiple upcoming days (not just today)
/// - Prevent duplicate notifications
/// - Handle timezone correctly
/// - Persist which notifications have been scheduled
/// - Update schedules when prayer times change
/// - Handle device timezone changes and DST transitions
class PrayerNotificationScheduler {
  static const String _boxName = 'scheduled_notifications';
  static const String _serviceName = 'PrayerNotificationScheduler';

  final FlutterLocalNotificationsPlugin _notificationsPlugin;
  late Box<Map> _scheduledBox;
  bool _initialized = false;

  PrayerNotificationScheduler({
    required FlutterLocalNotificationsPlugin notificationsPlugin,
  }) : _notificationsPlugin = notificationsPlugin;

  /// Initialize the scheduler (must be called before use)
  Future<void> init() async {
    try {
      _scheduledBox = await Hive.openBox<Map>(_boxName);
      if (!_initialized) {
        await _notificationsPlugin.initialize(
          const InitializationSettings(
            android: AndroidInitializationSettings('notification_logo'),
            iOS: DarwinInitializationSettings(),
          ),
        );
        _initialized = true;
      }
      AppLogger.notifInit(status: 'PrayerNotificationScheduler initialized');
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
      rethrow;
    }
  }

  /// Schedule notifications for multiple days (multi-day strategy)
  ///
  /// This is the main public method called when:
  /// - User opens the app
  /// - Background sync runs
  /// - Internet connection is restored
  /// - User changes location or settings
  ///
  /// Parameters:
  /// - [prayerTimesList]: List of prayer times entities for upcoming days
  /// - [config]: Notification configuration (which prayers to notify for, etc.)
  /// - [locationKey]: Stable identifier for location (country_city)
  ///
  /// Strategy:
  /// 1. Cancel all old notifications for this location
  /// 2. Build schedule for all provided prayer times
  /// 3. Filter based on configuration (quiet hours, etc.)
  /// 4. Schedule new notifications
  /// 5. Persist metadata for recovery
  Future<void> scheduleMultipleDays({
    required List<AladhanPrayerTimesModel> prayerTimesList,
    required PrayerNotificationConfig config,
    required String locationKey,
  }) async {
    try {
      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details:
            'Starting multi-day scheduling for $locationKey (${prayerTimesList.length} days)',
      );

      // Step 1: Cancel old notifications for this location
      await _cancelNotificationsForLocation(locationKey);

      // Step 2: Build schedule items for all days
      final scheduleItems = <PrayerNotificationScheduleItem>[];

      for (final prayerTimes in prayerTimesList) {
        final dayItems = _buildScheduleItemsForDay(
          prayerTimes,
          config,
          locationKey,
        );
        scheduleItems.addAll(dayItems);
      }

      // Step 3: Filter based on configuration (quiet hours, already passed, etc.)
      final now = DateTime.now();
      final itemsToSchedule = scheduleItems.where((item) {
        // Don't schedule notifications for past times
        if (item.scheduledDateTime.isBefore(now)) {
          return false;
        }

        // Check quiet hours
        if (!_isOutsideQuietHours(item.scheduledDateTime, config)) {
          return false;
        }

        return true;
      }).toList();

      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Scheduling ${itemsToSchedule.length} notifications',
      );

      // Step 4: Schedule all notifications
      for (final item in itemsToSchedule) {
        await _scheduleNotification(item, config);
      }

      // Step 5: Persist metadata
      await _persistScheduleMetadata(itemsToSchedule, locationKey);

      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Scheduled ${itemsToSchedule.length} notifications',
      );
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  /// Schedule notifications for a single day
  /// (convenience method for simple cases)
  Future<void> scheduleForDay({
    required AladhanPrayerTimesModel prayerTimes,
    required PrayerNotificationConfig config,
    required String locationKey,
  }) async {
    return scheduleMultipleDays(
      prayerTimesList: [prayerTimes],
      config: config,
      locationKey: locationKey,
    );
  }

  /// Cancel all notifications for a specific location
  /// (called when location changes or user opts out)
  Future<void> cancelForLocation(String locationKey) async {
    try {
      await _cancelNotificationsForLocation(locationKey);
      await _scheduledBox.delete(locationKey);
      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Canceled all notifications for $locationKey',
      );
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  /// Cancel all notifications across all locations
  /// (called for complete reset)
  Future<void> cancelAllNotifications() async {
    try {
      await _notificationsPlugin.cancelAll();
      await _scheduledBox.clear();
      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Canceled all notifications globally',
      );
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Private helper methods
  // ─────────────────────────────────────────────────────────────────────────

  /// Build schedule items for a single day
  List<PrayerNotificationScheduleItem> _buildScheduleItemsForDay(
    AladhanPrayerTimesModel prayerTimes,
    PrayerNotificationConfig config,
    String locationKey,
  ) {
    final items = <PrayerNotificationScheduleItem>[];

    final location = tz.getLocation(prayerTimes.ianaTimezone);
    final localDate = tz.TZDateTime.from(prayerTimes.date, location);

    tz.TZDateTime toPrayerDateTime(String hhmm) {
      final parts = hhmm.split(':');
      final hour = int.tryParse(parts[0]) ?? 0;
      final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      return tz.TZDateTime(
        location,
        localDate.year,
        localDate.month,
        localDate.day,
        hour,
        minute,
      );
    }

    // Helper function to create schedule item if enabled
    void addIfEnabled(bool isEnabled, String prayerName, String prayerTimeStr) {
      if (!isEnabled) return;

      final prayerTime = toPrayerDateTime(prayerTimeStr);
      final scheduledTime = prayerTime.subtract(
        Duration(minutes: config.leadTimeMinutes),
      );

      final notificationId = ScheduledNotificationMetadata.generateId(
        prayerName,
        prayerTimes.date,
        locationKey,
      );

      items.add(
        PrayerNotificationScheduleItem(
          prayerName: prayerName,
          scheduledDateTime: scheduledTime,
          prayerTime: prayerTime,
          prayerTimes: prayerTimes,
          title: _generateTitle(prayerName),
          body: _generateBody(prayerName),
          notificationId: notificationId,
        ),
      );
    }

    addIfEnabled(config.notifyFajr, 'Fajr', prayerTimes.fajr);
    addIfEnabled(config.notifyDhuhr, 'Dhuhr', prayerTimes.dhuhr);
    addIfEnabled(config.notifyAsr, 'Asr', prayerTimes.asr);
    addIfEnabled(config.notifyMaghrib, 'Maghrib', prayerTimes.maghrib);
    addIfEnabled(config.notifyIsha, 'Isha', prayerTimes.isha);

    return items;
  }

  /// Check if a time is outside quiet hours
  bool _isOutsideQuietHours(
    DateTime dateTime,
    PrayerNotificationConfig config,
  ) {
    if (config.quietHourStart == null || config.quietHourEnd == null) {
      return true; // No quiet hours set
    }

    final notifTime = TimeOfDay.fromDateTime(dateTime);
    final start = config.quietHourStart!;
    final end = config.quietHourEnd!;

    // Simple case: quiet hours don't wrap midnight
    if (start.hour < end.hour ||
        (start.hour == end.hour && start.minute < end.minute)) {
      return notifTime.hour < start.hour || notifTime.hour >= end.hour;
    }

    // Quiet hours wrap midnight (e.g., 23:00 to 06:00)
    return notifTime.hour >= end.hour && notifTime.hour < start.hour;
  }

  /// Actually schedule a notification with the plugin
  Future<void> _scheduleNotification(
    PrayerNotificationScheduleItem item,
    PrayerNotificationConfig config,
  ) async {
    try {
      if (!_initialized) {
        await init();
      }

      final tzLocation = tz.getLocation(item.prayerTimes.ianaTimezone);
      final tzDateTime = tz.TZDateTime.from(item.scheduledDateTime, tzLocation);

      final channelConfig =
          notification_channels.kPrayerConfigs[item.prayerName] ??
          notification_channels.kFallbackPrayerConfig;
      final channelId = channelConfig.channelId(
        azanEnabled: config.useAzanAudio,
      );
      final channelName = channelConfig.channelDisplayName(
        azanEnabled: config.useAzanAudio,
      );
      final soundName = channelConfig.sound(azanEnabled: config.useAzanAudio);

      await _notificationsPlugin.zonedSchedule(
        item.notificationId,
        item.title,
        item.body,
        tzDateTime,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelConfig.channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            sound: RawResourceAndroidNotificationSound(soundName),
            enableLights: true,
            enableVibration: true,
            tag: item.prayerTimes.countryCode,
          ),
          iOS: DarwinNotificationDetails(
            sound: soundName,
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );

      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Scheduled ${item.prayerName} at ${item.scheduledDateTime}',
      );
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  /// Cancel all notifications for a location
  Future<void> _cancelNotificationsForLocation(String locationKey) async {
    try {
      final scheduled = _scheduledBox.get(locationKey);
      if (scheduled != null) {
        final metadata = scheduled.values
            .map(
              (e) => ScheduledNotificationMetadata.fromMap(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList();

        for (final meta in metadata) {
          await _notificationsPlugin.cancel(meta.notificationId);
        }
      }
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  /// Persist scheduled notification metadata
  Future<void> _persistScheduleMetadata(
    List<PrayerNotificationScheduleItem> items,
    String locationKey,
  ) async {
    try {
      final metadata = <String, Map<String, dynamic>>{};
      for (final item in items) {
        final meta = ScheduledNotificationMetadata(
          notificationId: item.notificationId,
          prayerName: item.prayerName,
          date: item.prayerTime,
          locationKey: locationKey,
          source: item.prayerTimes.source,
          scheduledAt: DateTime.now(),
          hasFired: false,
        );
        metadata['${item.notificationId}'] = meta.toMap();
      }

      await _scheduledBox.put(locationKey, metadata);
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  /// Generate notification title
  String _generateTitle(String prayerName) {
    return switch (prayerName) {
      'Fajr' => 'Fajr Prayer',
      'Dhuhr' => 'Dhuhr Prayer',
      'Asr' => 'Asr Prayer',
      'Maghrib' => 'Maghrib Prayer',
      'Isha' => 'Isha Prayer',
      _ => '$prayerName Prayer',
    };
  }

  /// Generate notification body
  String _generateBody(String prayerName) {
    return switch (prayerName) {
      'Fajr' => 'Time for Fajr prayer',
      'Dhuhr' => 'Time for Dhuhr prayer',
      'Asr' => 'Time for Asr prayer',
      'Maghrib' => 'Time for Maghrib prayer',
      'Isha' => 'Time for Isha prayer',
      _ => 'Time for $prayerName',
    };
  }
}

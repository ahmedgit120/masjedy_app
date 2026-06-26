import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/features/home/model/home_model.dart';

/// Configuration for prayer notifications
class PrayerNotificationConfig {
  /// Whether to notify for each prayer
  final bool notifyFajr;
  final bool notifyDhuhr;
  final bool notifyAsr;
  final bool notifyMaghrib;
  final bool notifyIsha;

  /// Notification lead time (how many minutes before prayer time to notify)
  final int leadTimeMinutes;

  /// Whether to use custom Islamic audio
  final bool useAzanAudio;

  /// Quiet hours (no notifications between these times)
  final TimeOfDay? quietHourStart;
  final TimeOfDay? quietHourEnd;

  const PrayerNotificationConfig({
    this.notifyFajr = true,
    this.notifyDhuhr = true,
    this.notifyAsr = true,
    this.notifyMaghrib = true,
    this.notifyIsha = true,
    this.leadTimeMinutes = 0,
    this.useAzanAudio = true,
    this.quietHourStart,
    this.quietHourEnd,
  });

  /// Get notification configuration as a map (for persistence)
  Map<String, dynamic> toMap() {
    return {
      'notifyFajr': notifyFajr,
      'notifyDhuhr': notifyDhuhr,
      'notifyAsr': notifyAsr,
      'notifyMaghrib': notifyMaghrib,
      'notifyIsha': notifyIsha,
      'leadTimeMinutes': leadTimeMinutes,
      'useAzanAudio': useAzanAudio,
      'quietHourStart': quietHourStart != null
          ? '${quietHourStart!.hour}:${quietHourStart!.minute}'
          : null,
      'quietHourEnd': quietHourEnd != null
          ? '${quietHourEnd!.hour}:${quietHourEnd!.minute}'
          : null,
    };
  }

  /// Create from map
  factory PrayerNotificationConfig.fromMap(Map<String, dynamic> map) {
    TimeOfDay? parseTime(String? timeStr) {
      if (timeStr == null) return null;
      final parts = timeStr.split(':');
      return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    }

    return PrayerNotificationConfig(
      notifyFajr: map['notifyFajr'] ?? true,
      notifyDhuhr: map['notifyDhuhr'] ?? true,
      notifyAsr: map['notifyAsr'] ?? true,
      notifyMaghrib: map['notifyMaghrib'] ?? true,
      notifyIsha: map['notifyIsha'] ?? true,
      leadTimeMinutes: map['leadTimeMinutes'] ?? 0,
      useAzanAudio: map['useAzanAudio'] ?? true,
      quietHourStart: parseTime(map['quietHourStart']),
      quietHourEnd: parseTime(map['quietHourEnd']),
    );
  }
}

/// Extended class to use in Hive persistence
@HiveType(typeId: 1)
class HivePrayerNotificationConfig extends HiveObject {
  @HiveField(0)
  late bool notifyFajr;

  @HiveField(1)
  late bool notifyDhuhr;

  @HiveField(2)
  late bool notifyAsr;

  @HiveField(3)
  late bool notifyMaghrib;

  @HiveField(4)
  late bool notifyIsha;

  @HiveField(5)
  late int leadTimeMinutes;

  @HiveField(6)
  late bool useAzanAudio;

  @HiveField(7)
  late String? quietHourStart;

  @HiveField(8)
  late String? quietHourEnd;

  HivePrayerNotificationConfig();

  HivePrayerNotificationConfig.from(PrayerNotificationConfig config) {
    notifyFajr = config.notifyFajr;
    notifyDhuhr = config.notifyDhuhr;
    notifyAsr = config.notifyAsr;
    notifyMaghrib = config.notifyMaghrib;
    notifyIsha = config.notifyIsha;
    leadTimeMinutes = config.leadTimeMinutes;
    useAzanAudio = config.useAzanAudio;
    quietHourStart = config.quietHourStart != null
        ? '${config.quietHourStart!.hour}:${config.quietHourStart!.minute}'
        : null;
    quietHourEnd = config.quietHourEnd != null
        ? '${config.quietHourEnd!.hour}:${config.quietHourEnd!.minute}'
        : null;
  }

  PrayerNotificationConfig toDomain() {
    TimeOfDay? parseTime(String? timeStr) {
      if (timeStr == null) return null;
      final parts = timeStr.split(':');
      return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    }

    return PrayerNotificationConfig(
      notifyFajr: notifyFajr,
      notifyDhuhr: notifyDhuhr,
      notifyAsr: notifyAsr,
      notifyMaghrib: notifyMaghrib,
      notifyIsha: notifyIsha,
      leadTimeMinutes: leadTimeMinutes,
      useAzanAudio: useAzanAudio,
      quietHourStart: parseTime(quietHourStart),
      quietHourEnd: parseTime(quietHourEnd),
    );
  }
}

/// Metadata for scheduled notification
class ScheduledNotificationMetadata {
  /// Unique notification ID (stable across app restarts)
  final int notificationId;

  /// Prayer name
  final String prayerName;

  /// Scheduled date
  final DateTime date;

  /// Country + city identifier
  final String locationKey;

  /// Source of prayer times used to schedule this
  final String source;

  /// When this notification was scheduled
  final DateTime scheduledAt;

  /// Whether this notification has already fired
  final bool hasFired;

  const ScheduledNotificationMetadata({
    required this.notificationId,
    required this.prayerName,
    required this.date,
    required this.locationKey,
    required this.source,
    required this.scheduledAt,
    required this.hasFired,
  });

  /// Generate stable notification ID based on prayer and date
  static int generateId(String prayerName, DateTime date, String locationKey) {
    // Hash the prayer name, date, and location into a stable integer
    final dateStr = date.toString().split(' ')[0]; // YYYY-MM-DD
    final input = '$prayerName:$dateStr:$locationKey';
    return input.hashCode & 0x7FFFFFFF; // Ensure positive 32-bit int
  }

  Map<String, dynamic> toMap() {
    return {
      'notificationId': notificationId,
      'prayerName': prayerName,
      'date': date.toIso8601String(),
      'locationKey': locationKey,
      'source': source,
      'scheduledAt': scheduledAt.toIso8601String(),
      'hasFired': hasFired,
    };
  }

  factory ScheduledNotificationMetadata.fromMap(Map<String, dynamic> map) {
    return ScheduledNotificationMetadata(
      notificationId: map['notificationId'] as int,
      prayerName: map['prayerName'] as String,
      date: DateTime.parse(map['date'] as String),
      locationKey: map['locationKey'] as String,
      source: map['source'] as String,
      scheduledAt: DateTime.parse(map['scheduledAt'] as String),
      hasFired: map['hasFired'] as bool? ?? false,
    );
  }
}

/// Represents a prayer notification to be scheduled
class PrayerNotificationScheduleItem {
  /// Prayer name ('Fajr', 'Dhuhr', etc.)
  final String prayerName;

  /// Scheduled time for the notification
  /// (may be earlier than actual prayer time if leadTimeMinutes > 0)
  final DateTime scheduledDateTime;

  /// Actual prayer time
  final DateTime prayerTime;

  /// The prayer times model that was used
  final AladhanPrayerTimesModel prayerTimes;

  /// Notification title
  final String title;

  /// Notification body
  final String body;

  /// Unique notification ID
  final int notificationId;

  const PrayerNotificationScheduleItem({
    required this.prayerName,
    required this.scheduledDateTime,
    required this.prayerTime,
    required this.prayerTimes,
    required this.title,
    required this.body,
    required this.notificationId,
  });
}

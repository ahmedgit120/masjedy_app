import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Selectable lock durations in minutes. Ahmed chose 15 as the
/// default; the user can change it.
const List<int> kAppLockDurations = [5, 10, 15, 20, 30, 45, 60];

/// Prayers a lock window can start at (sunrise is not a prayer).
const List<String> kAppLockPrayers = [
  'fajr',
  'dhuhr',
  'asr',
  'maghrib',
  'isha',
];

/// One lock window: [start] is the prayer instant, the lock lifts
/// at [end] (= start + chosen duration).
class AppLockWindow {
  const AppLockWindow({
    required this.prayer,
    required this.start,
    required this.end,
  });

  final String prayer;
  final DateTime start;
  final DateTime end;

  Map<String, Object?> toChannelMap() => {
    'prayer': prayer,
    'startMs': start.millisecondsSinceEpoch,
    'endMs': end.millisecondsSinceEpoch,
  };
}

/// Builds lock windows from prayer instants, keeping only the
/// prayers the user included, sorted by start. Pure and testable.
List<AppLockWindow> buildAppLockWindows({
  required Map<String, DateTime> prayerInstants,
  required Set<String> includedPrayers,
  required int durationMinutes,
}) {
  final duration = Duration(
    minutes: kAppLockDurations.contains(durationMinutes)
        ? durationMinutes
        : 15,
  );
  final windows = <AppLockWindow>[];
  for (final prayer in kAppLockPrayers) {
    if (!includedPrayers.contains(prayer)) continue;
    final start = prayerInstants[prayer];
    if (start == null) continue;
    windows.add(
      AppLockWindow(prayer: prayer, start: start, end: start.add(duration)),
    );
  }
  windows.sort((a, b) => a.start.compareTo(b.start));
  return windows;
}

/// Immutable app-lock settings, persisted on-device only.
/// Delete-my-data clears SharedPreferences wholesale, so this goes
/// with it. On iOS the chosen apps live as opaque Screen Time
/// tokens natively; [selectedPackages] is the Android selection.
class AppLockSettings {
  const AppLockSettings({
    this.enabled = false,
    this.durationMinutes = 15,
    this.includedPrayers = const {
      'fajr',
      'dhuhr',
      'asr',
      'maghrib',
      'isha',
    },
    this.selectedPackages = const {},
  });

  final bool enabled;
  final int durationMinutes;
  final Set<String> includedPrayers;

  /// Android package names the user chose to lock. Everything not
  /// in this set stays usable — the user decides what locks and
  /// what stays.
  final Set<String> selectedPackages;

  AppLockSettings copyWith({
    bool? enabled,
    int? durationMinutes,
    Set<String>? includedPrayers,
    Set<String>? selectedPackages,
  }) => AppLockSettings(
    enabled: enabled ?? this.enabled,
    durationMinutes: durationMinutes ?? this.durationMinutes,
    includedPrayers: includedPrayers ?? this.includedPrayers,
    selectedPackages: selectedPackages ?? this.selectedPackages,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'durationMinutes': durationMinutes,
    'includedPrayers': includedPrayers.toList(),
    'selectedPackages': selectedPackages.toList(),
  };

  static AppLockSettings fromJson(Map<String, dynamic> json) {
    final duration = json['durationMinutes'];
    Set<String> stringSet(Object? value, Set<String> fallback) {
      if (value is! List) return fallback;
      return value.whereType<String>().toSet();
    }

    return AppLockSettings(
      enabled: json['enabled'] == true,
      durationMinutes:
          duration is num && kAppLockDurations.contains(duration.toInt())
          ? duration.toInt()
          : 15,
      includedPrayers: stringSet(json['includedPrayers'], const {
        'fajr',
        'dhuhr',
        'asr',
        'maghrib',
        'isha',
      }).intersection(kAppLockPrayers.toSet()),
      selectedPackages: stringSet(json['selectedPackages'], const {}),
    );
  }
}

class AppLockStore {
  static const String prefsKey = 'app_lock_settings_v1';

  static Future<AppLockSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(prefsKey);
    if (raw == null) return const AppLockSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppLockSettings.fromJson(decoded);
      }
    } catch (_) {
      // Corrupt value: fall back to defaults rather than crash.
    }
    return const AppLockSettings();
  }

  static Future<void> save(AppLockSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, jsonEncode(settings.toJson()));
  }
}

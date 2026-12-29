import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/data_epoch.dart';

/// Selectable lock durations in minutes. Ahmed chose 15 as the
/// default; the user can change it.
const List<int> kAppLockDurations = [5, 10, 15, 20, 30, 45, 60];

/// Lock-screen designs the user can choose between. The ids are
/// persisted and sent to both native engines, so never rename one.
const List<String> kAppLockThemes = [
  'classic',
  'lines',
  'horizon',
  'dua',
  'tasbih',
  'today',
  'mihrab',
  'midnight',
  'andalus',
];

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
///
/// Overlapping windows are capped at the next window's start
/// (QA-C14): with a 60-minute duration Maghrib's window would
/// otherwise run into Isha's, and both native engines break on
/// overlap (iOS clears the shield at Maghrib's interval end while
/// Isha is still active; Android has one alarm slot). Capping
/// keeps per-prayer semantics: Maghrib locks until Isha, then
/// Isha's own window locks for the full duration, and a
/// prayed/emergency bypass for Maghrib does not silently carry
/// into Isha.
List<AppLockWindow> buildAppLockWindows({
  required Map<String, DateTime> prayerInstants,
  required Set<String> includedPrayers,
  required int durationMinutes,
}) {
  final duration = Duration(
    minutes: kAppLockDurations.contains(durationMinutes) ? durationMinutes : 15,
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
  return capAppLockWindows(windows);
}

/// Sorts [windows] by start and caps each window's end at the
/// next window's start, dropping windows that become empty
/// (same-minute prayers on polar days: the later prayer wins).
/// Applied again after combining several days so a post-midnight
/// Isha cannot overlap the next Fajr. Pure and testable.
List<AppLockWindow> capAppLockWindows(List<AppLockWindow> windows) {
  final sorted = [...windows]..sort((a, b) => a.start.compareTo(b.start));
  final capped = <AppLockWindow>[];
  for (var i = 0; i < sorted.length; i++) {
    final window = sorted[i];
    var end = window.end;
    if (i + 1 < sorted.length && end.isAfter(sorted[i + 1].start)) {
      end = sorted[i + 1].start;
    }
    if (!end.isAfter(window.start)) continue;
    capped.add(
      AppLockWindow(prayer: window.prayer, start: window.start, end: end),
    );
  }
  return capped;
}

/// Why enabling/testing the lock would silently do nothing
/// (QA-C17). The settings screen surfaces these instead of
/// letting the user believe they are protected.
enum AppLockConfigIssue { noAppsSelected, noPrayersIncluded, noPermission }

/// Pure readiness check shared by the enable toggle and the
/// test-lock button. [selectedCount] is the Android selection
/// size or the iOS token count; [platformReady] is
/// `AppLockStatus.ready`.
List<AppLockConfigIssue> appLockConfigIssues({
  required int selectedCount,
  required Set<String> includedPrayers,
  required bool platformReady,
}) => [
  if (selectedCount <= 0) AppLockConfigIssue.noAppsSelected,
  if (includedPrayers.isEmpty) AppLockConfigIssue.noPrayersIncluded,
  if (!platformReady) AppLockConfigIssue.noPermission,
];

/// Immutable app-lock settings, persisted on-device only.
/// Delete-my-data clears SharedPreferences wholesale, so this goes
/// with it. On iOS the chosen apps live as opaque Screen Time
/// tokens natively; [selectedPackages] is the Android selection.
class AppLockSettings {
  const AppLockSettings({
    this.enabled = false,
    this.durationMinutes = 15,
    this.includedPrayers = const {'fajr', 'dhuhr', 'asr', 'maghrib', 'isha'},
    this.selectedPackages = const {},
    this.theme = 'classic',
  });

  final bool enabled;
  final int durationMinutes;
  final Set<String> includedPrayers;

  /// Android package names the user chose to lock. Everything not
  /// in this set stays usable — the user decides what locks and
  /// what stays.
  final Set<String> selectedPackages;

  /// One of [kAppLockThemes].
  final String theme;

  AppLockSettings copyWith({
    bool? enabled,
    int? durationMinutes,
    Set<String>? includedPrayers,
    Set<String>? selectedPackages,
    String? theme,
  }) => AppLockSettings(
    enabled: enabled ?? this.enabled,
    durationMinutes: durationMinutes ?? this.durationMinutes,
    includedPrayers: includedPrayers ?? this.includedPrayers,
    selectedPackages: selectedPackages ?? this.selectedPackages,
    theme: theme ?? this.theme,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'durationMinutes': durationMinutes,
    'includedPrayers': includedPrayers.toList(),
    'selectedPackages': selectedPackages.toList(),
    'theme': theme,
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
      theme: kAppLockThemes.contains(json['theme'])
          ? json['theme'] as String
          : 'classic',
    );
  }
}

/// Monotonic version of the user's app-lock settings, claimed
/// SYNCHRONOUSLY in tap order by every user-initiated change.
///
/// Full syncs used to await prefs/cache work before enqueueing
/// the native call, so the native queue ordered enqueue time,
/// not tap time: rapid taps could land stale settings last, and
/// an authorization-grant / picker sync prepared before the user
/// disabled the lock could re-enable it natively while the UI
/// showed OFF. Now every settings sync carries the version it
/// was prepared for and is dropped at execution time if a newer
/// user change has been claimed since — last user setting wins.
/// Non-user syncs (prayer-time reload, background maintenance)
/// capture [current] without claiming, so they too are dropped
/// rather than overriding a newer user change.
class AppLockSettingsVersion {
  AppLockSettingsVersion._();

  static int _current = 0;

  static int get current => _current;

  /// Claims the next version. Call synchronously when the user
  /// makes the change, before any await.
  static int claim() => ++_current;

  static bool isCurrent(int version) => version == _current;
}

class AppLockStore {
  static const String prefsKey = 'app_lock_settings_v1';

  /// Serializes saves in claim order: fire-and-forget saves from
  /// rapid taps must not land in prefs out of order either.
  static Future<void> _saveQueue = Future<void>.value();

  static Future<AppLockSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    // Reload first: the background isolate's cached prefs can
    // predate a foreground settings change (or delete-my-data),
    // and acting on that stale copy re-arms a disabled/deleted
    // lock. Every load is a decision point, so it re-reads.
    await prefs.reload();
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

  static Future<void> save(
    AppLockSettings settings, {
    int? epoch,
    int? settingsVersion,
  }) {
    final startEpoch = epoch ?? DataEpoch.current;
    // Enqueue synchronously in call (tap) order; a save whose
    // settings version has been superseded by a newer tap is
    // dropped instead of overwriting the newer settings.
    final run = _saveQueue.then((_) async {
      if (settingsVersion != null &&
          !AppLockSettingsVersion.isCurrent(settingsVersion)) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      // A save started before delete-my-data must not resurrect
      // the settings key after the preferences wipe.
      if (!DataEpoch.isCurrent(startEpoch)) return;
      if (settingsVersion != null &&
          !AppLockSettingsVersion.isCurrent(settingsVersion)) {
        return;
      }
      await prefs.setString(prefsKey, jsonEncode(settings.toJson()));
      if (!DataEpoch.isCurrent(startEpoch)) {
        await prefs.remove(prefsKey);
      }
    });
    _saveQueue = run.then((_) {}, onError: (Object _) {});
    return run;
  }
}

/// "Remind me later" opens the chosen apps for this long, then
/// the lock comes back and the same lock screen repeats
/// (Ahmed, 2026-12-26: the flow was longer than it needs to be).
const int kAppLockRemindLaterMinutes = 5;

enum AppLockFlowAction { prayed, remindLater, emergency }

/// The whole simplified lock flow in one decision — no extra
/// "on time / late / success" steps:
///
/// - prayed: lock lifts for the rest of the window and Masjedy
///   opens; the user then opens whichever app they want
///   themselves (we never auto-open the locked app for them).
/// - remindLater: apps open for [kAppLockRemindLaterMinutes]
///   minutes, then the lock returns and the same screen repeats
///   (each remind-later earns another 5 minutes).
/// - emergency: lock lifts for the rest of the window, in place.
class AppLockFlowDecision {
  const AppLockFlowDecision({
    required this.unlockUntil,
    required this.opensMasjedy,
    required this.relocksAt,
  });

  /// Chosen apps stay usable until this instant.
  final DateTime unlockUntil;

  /// True only for prayed: land in Masjedy, not back inside the
  /// app that was locked.
  final bool opensMasjedy;

  /// When the lock screen comes back, or null when it does not
  /// (prayed / emergency / remind-later past the window end).
  final DateTime? relocksAt;
}

AppLockFlowDecision resolveAppLockFlow({
  required AppLockFlowAction action,
  required DateTime now,
  required DateTime windowEnd,
}) {
  switch (action) {
    case AppLockFlowAction.prayed:
      return AppLockFlowDecision(
        unlockUntil: windowEnd,
        opensMasjedy: true,
        relocksAt: null,
      );
    case AppLockFlowAction.emergency:
      return AppLockFlowDecision(
        unlockUntil: windowEnd,
        opensMasjedy: false,
        relocksAt: null,
      );
    case AppLockFlowAction.remindLater:
      final until = now.add(
        const Duration(minutes: kAppLockRemindLaterMinutes),
      );
      final capped = until.isBefore(windowEnd) ? until : windowEnd;
      return AppLockFlowDecision(
        unlockUntil: capped,
        opensMasjedy: false,
        relocksAt: capped.isBefore(windowEnd) ? capped : null,
      );
  }
}

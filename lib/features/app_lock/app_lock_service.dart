import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../home/model/home_model.dart';
import '../../core/services/background_reschedule_service.dart';
import '../../core/services/prayer_settings_service.dart';
import 'app_lock_state.dart';

/// One installed app the user can choose to lock (Android). On iOS
/// Apple never reveals app names/IDs to us; selection happens in
/// the system FamilyActivityPicker and only opaque tokens are kept.
class LockableApp {
  const LockableApp({
    required this.packageName,
    required this.label,
    required this.isSystem,
  });

  final String packageName;
  final String label;
  final bool isSystem;

  static LockableApp? fromChannel(Object? value) {
    if (value is! Map) return null;
    final packageName = value['packageName'];
    final label = value['label'];
    if (packageName is! String || packageName.isEmpty) return null;
    return LockableApp(
      packageName: packageName,
      label: label is String && label.isNotEmpty ? label : packageName,
      isSystem: value['isSystem'] == true,
    );
  }
}

/// Native permission/selection status, as reported by each platform.
class AppLockStatus {
  const AppLockStatus({
    this.platform = 'unsupported',
    this.usageAccess = false,
    this.overlay = false,
    this.screenTimeAuthorized = false,
    this.selectedCount = 0,
    this.lockActive = false,
    this.lastError,
  });

  /// 'android' | 'ios' | 'unsupported'
  final String platform;
  final bool usageAccess;
  final bool overlay;
  final bool screenTimeAuthorized;

  /// iOS: number of selected apps/categories (tokens). Android:
  /// mirrors the Dart-side selection size.
  final int selectedCount;
  final bool lockActive;

  /// Native scheduling error code (QA-C7), e.g.
  /// 'interval_too_short' / 'device_activity_failed' on iOS.
  /// Null when the last sync scheduled cleanly.
  final String? lastError;

  bool get isAndroid => platform == 'android';
  bool get isIos => platform == 'ios';

  /// Whether the native side can actually enforce a lock now.
  bool get ready => isAndroid
      ? usageAccess && overlay
      : isIos
      ? screenTimeAuthorized
      : false;

  static AppLockStatus fromChannel(Object? value) {
    if (value is! Map) return const AppLockStatus();
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    return AppLockStatus(
      platform: value['platform'] is String
          ? value['platform'] as String
          : 'unsupported',
      usageAccess: value['usageAccess'] == true,
      overlay: value['overlay'] == true,
      screenTimeAuthorized: value['screenTimeAuthorized'] == true,
      selectedCount: asInt(value['selectedCount']),
      lockActive: value['lockActive'] == true,
      lastError: value['lastError'] is String
          ? value['lastError'] as String
          : null,
    );
  }
}

/// Bridge to the native lock engines:
/// - Android: UsageStats foreground detection + overlay lock screen
///   + foreground service during the window only.
/// - iOS: FamilyControls authorization + FamilyActivityPicker +
///   ManagedSettings shield + DeviceActivity schedules.
///
/// Every call degrades gracefully (returns a safe default) when the
/// native side is absent, e.g. in tests or on desktop.
class AppLockService {
  AppLockService({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel('com.example.mosques_app/app_lock');

  final MethodChannel _channel;

  Future<AppLockStatus> status() async {
    try {
      final result = await _channel.invokeMethod<Object?>('status');
      return AppLockStatus.fromChannel(result);
    } on MissingPluginException {
      return AppLockStatus(
        platform: !kIsWeb && Platform.isAndroid
            ? 'android'
            : !kIsWeb && Platform.isIOS
            ? 'ios'
            : 'unsupported',
      );
    } on PlatformException {
      return const AppLockStatus();
    }
  }

  /// All launchable installed apps (Android). The user picks which
  /// ones lock; everything else stays usable.
  Future<List<LockableApp>> listApps() async {
    try {
      final result = await _channel.invokeMethod<Object?>('listApps');
      if (result is! List) return const [];
      final apps = result
          .map(LockableApp.fromChannel)
          .whereType<LockableApp>()
          .toList();
      apps.sort(
        (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      );
      return apps;
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<void> openUsageAccessSettings() => _invoke('openUsageAccessSettings');
  Future<void> openOverlaySettings() => _invoke('openOverlaySettings');

  /// iOS: request Screen Time (.individual) authorization.
  Future<bool> requestScreenTimeAuthorization() async {
    try {
      return await _channel.invokeMethod<bool>(
            'requestScreenTimeAuthorization',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// iOS: present the system FamilyActivityPicker (all apps and
  /// categories; the user chooses). Returns the selected count.
  Future<int> presentAppPicker() async {
    try {
      return await _channel.invokeMethod<int>('presentAppPicker') ?? 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }

  /// Hands the native side the current settings + upcoming windows.
  /// Native alarms/schedules then start and lift the lock even when
  /// Masjedy is closed.
  ///
  /// Sync contract (QA-C4/C6 — one contract, both platforms):
  /// - [windows] null = settings-only sync: native keeps its stored
  ///   windows but rebuilds them from the new duration/included
  ///   prayers and re-arms. It must never silently disarm (the old
  ///   iOS bug: windows=[] stopped all monitoring) nor keep stale
  ///   durations (the old Android bug).
  /// - [windows] non-null (even empty) = replace the stored set.
  ///   Empty therefore disarms schedules while keeping the enabled
  ///   flag and selection.
  /// - Windows are sent for ALL five prayers; native filters by
  ///   [AppLockSettings.includedPrayers], so re-including a prayer
  ///   in settings takes effect immediately without waiting for a
  ///   prayer-time reload.
  /// - Sync never clears an active prayed/remind/emergency bypass
  ///   for the window it belongs to (QA-C4).
  /// - enabled=false disarms everything (alarms, schedules, shield,
  ///   overlay service) but keeps selection/settings for re-enable.
  Future<void> syncSchedule({
    required AppLockSettings settings,
    required List<AppLockWindow>? windows,
    Map<String, String> prayerTimes = const {},
  }) => _invoke('syncSchedule', {
    'enabled': settings.enabled,
    'durationMinutes': settings.durationMinutes,
    'theme': settings.theme,
    'includedPrayers': settings.includedPrayers.toList(),
    'selectedPackages': settings.selectedPackages.toList(),
    'windowsProvided': windows != null,
    'windows': (windows ?? const <AppLockWindow>[])
        .map((w) => w.toChannelMap())
        .toList(),
    // Display strings for the "Today's Prayers" lock theme. Empty
    // on settings-only syncs; native keeps the last known times.
    'prayerTimes': prayerTimes,
  });

  /// Delete-my-data native clear (QA-C2): wipes the native lock
  /// stores wholesale — Android prefs + both alarms + overlay
  /// service; iOS App Group selection/windows/bypass + shield +
  /// DeviceActivity schedules. Returns false when the native side
  /// could not confirm, so the wipe can report a partial failure
  /// instead of claiming success. On unsupported platforms there
  /// is nothing native to clear, so it returns true.
  Future<bool> clearAll() async {
    try {
      return await _channel.invokeMethod<bool>('clearAll') ?? false;
    } on MissingPluginException {
      // No native engine registered (tests/desktop/background
      // isolate without the channel): only claim success when this
      // platform cannot have a native lock store at all.
      return kIsWeb || (!Platform.isAndroid && !Platform.isIOS);
    } on PlatformException {
      return false;
    }
  }

  /// Immediate test lock for [minutes] so the user can verify the
  /// lock screen/shield works before relying on it at prayer time.
  Future<void> startTestLock(int minutes) =>
      _invoke('startTestLock', {'minutes': minutes});

  Future<void> stopLock() => _invoke('stopLock');

  /// iOS: the shield's "Open Masjedy" button flags a pending
  /// in-app lock screen. Returns its prayer/theme/remaining
  /// seconds once, or null when nothing is pending (always null
  /// on Android, whose overlay carries the buttons itself).
  Future<Map<String, Object?>?> pendingLockScreen() async {
    try {
      final result = await _channel.invokeMethod<Object?>('pendingLockScreen');
      if (result is Map) {
        return result.map((k, v) => MapEntry(k.toString(), v));
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Simplified flow (Ahmed, 2026-12-26): prayed lifts the lock
  /// for the rest of the window and the user stays in / lands in
  /// Masjedy, then opens whichever app they want themselves.
  Future<void> prayed() => _invoke('prayed');

  /// Remind later: apps open for 5 minutes, then the lock
  /// returns and the same lock screen repeats.
  Future<void> remindLater() => _invoke('remindLater');

  /// Emergency open: lifts the lock for the rest of the window.
  Future<void> emergencyOpen() => _invoke('emergencyOpen');

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      // No native engine (tests/desktop): settings still persist.
    } on PlatformException {
      // Native side reported a failure; status() reflects reality.
    }
  }

  /// Days of lock windows handed to native on each prayer sync.
  /// Android stores all of them and re-arms window-to-window from
  /// its receiver, so the lock survives days without opening the
  /// app (QA-C8); iOS schedules at most the next 20 DeviceActivity
  /// intervals (Apple's cap) from the same stored set. Background
  /// maintenance re-syncs on its 6-hour cycle where the channel
  /// is registered (iOS); see docs/ios-app-locking.md.
  static const int horizonDays = 8;

  /// Recomputes lock windows from the same prayer times the app
  /// displays (no parallel calculation for today) plus the
  /// following days from the same local engine the notification
  /// horizon uses, and syncs them natively. Called whenever
  /// prayer times load/refresh.
  static Future<void> syncFromPrayerTimes(
    AladhanPrayerTimesModel prayerTimes, {
    AppLockService? service,
  }) async {
    try {
      final settings = await AppLockStore.load();
      final unwrapped = BackgroundRescheduleService.unwrapDayTimes(
        date: prayerTimes.date,
        ianaTimezone: prayerTimes.ianaTimezone,
        fajr: prayerTimes.fajr,
        sunrise: prayerTimes.sunrise,
        dhuhr: prayerTimes.dhuhr,
        asr: prayerTimes.asr,
        maghrib: prayerTimes.maghrib,
        isha: prayerTimes.isha,
      );
      // All five prayers are sent; native filters by the user's
      // included set (see syncSchedule contract).
      final windows = <AppLockWindow>[
        ...buildAppLockWindows(
          // unwrapDayTimes keys are capitalized prayer names.
          prayerInstants: {
            for (final entry in unwrapped.entries)
              entry.key.toLowerCase(): entry.value,
          },
          includedPrayers: kAppLockPrayers.toSet(),
          durationMinutes: settings.durationMinutes,
        ),
      ];
      if (settings.enabled) {
        // Tomorrow onward: same builder as the notification
        // horizon, so lock windows and adhan never disagree.
        // Today's entry is skipped — the displayed (possibly
        // API-verified) times above win for today.
        final prayerSettings = await PrayerSettingsService.load();
        final built = BackgroundRescheduleService.buildPrayerDaysDetailed(
          latitude: prayerTimes.latitude,
          longitude: prayerTimes.longitude,
          countryCode: prayerTimes.countryCode,
          ianaTimezone: prayerTimes.ianaTimezone,
          settings: prayerSettings,
          days: horizonDays,
          startDate: prayerTimes.date,
        );
        for (final day in built.days.skip(1)) {
          windows.addAll(
            buildAppLockWindows(
              prayerInstants: {
                for (final entry in day.entries)
                  entry.key.toLowerCase(): entry.value,
              },
              includedPrayers: kAppLockPrayers.toSet(),
              durationMinutes: settings.durationMinutes,
            ),
          );
        }
      }
      await (service ?? AppLockService()).syncSchedule(
        settings: settings,
        // Disabled: replace with empty so native disarms (QA-C5);
        // stored selection/settings survive for re-enable.
        windows: settings.enabled
            ? capAppLockWindows(windows)
            : const <AppLockWindow>[],
        prayerTimes: {
          'fajr': prayerTimes.fajr,
          'dhuhr': prayerTimes.dhuhr,
          'asr': prayerTimes.asr,
          'maghrib': prayerTimes.maghrib,
          'isha': prayerTimes.isha,
        },
      );
    } catch (_) {
      // Locking must never break prayer-time loading.
    }
  }

  /// Background-maintenance re-sync (QA-C8): [prayerDays] are the
  /// horizon days maintenance just computed (capitalized prayer
  /// names, today first). Re-arms the native lock for the coming
  /// days even if the app is never opened. No-op when the lock is
  /// disabled in Dart settings — except it still sends the
  /// disabled sync so a stale native arm cannot outlive the
  /// setting. Failures are swallowed: maintenance must not fail
  /// because locking could not sync (e.g. Android background
  /// isolate has no app_lock channel; the stored multi-day
  /// horizon is the guarantee there).
  static Future<void> syncFromPrayerDays(
    List<Map<String, DateTime>> prayerDays, {
    AppLockService? service,
  }) async {
    try {
      final settings = await AppLockStore.load();
      final windows = <AppLockWindow>[];
      if (settings.enabled) {
        for (final day in prayerDays.take(horizonDays)) {
          windows.addAll(
            buildAppLockWindows(
              prayerInstants: {
                for (final entry in day.entries)
                  entry.key.toLowerCase(): entry.value,
              },
              includedPrayers: kAppLockPrayers.toSet(),
              durationMinutes: settings.durationMinutes,
            ),
          );
        }
      }
      // Display strings for the "Today's Prayers" theme from
      // today's instants, local wall-clock HH:mm.
      String hhmm(DateTime? dt) => dt == null
          ? '--:--'
          : '${dt.hour.toString().padLeft(2, '0')}:'
                '${dt.minute.toString().padLeft(2, '0')}';
      final today = prayerDays.isEmpty
          ? const <String, DateTime>{}
          : prayerDays.first;
      await (service ?? AppLockService()).syncSchedule(
        settings: settings,
        windows: settings.enabled
            ? capAppLockWindows(windows)
            : const <AppLockWindow>[],
        prayerTimes: {
          for (final prayer in kAppLockPrayers)
            prayer: hhmm(today[prayer[0].toUpperCase() + prayer.substring(1)]),
        },
      );
    } catch (_) {
      // See doc: never fail maintenance over the lock.
    }
  }
}

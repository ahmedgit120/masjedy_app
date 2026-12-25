import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../home/model/home_model.dart';
import '../../core/services/background_reschedule_service.dart';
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

  Future<void> openUsageAccessSettings() =>
      _invoke('openUsageAccessSettings');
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
  Future<void> syncSchedule({
    required AppLockSettings settings,
    required List<AppLockWindow> windows,
  }) => _invoke('syncSchedule', {
    'enabled': settings.enabled,
    'durationMinutes': settings.durationMinutes,
    'selectedPackages': settings.selectedPackages.toList(),
    'windows': windows.map((w) => w.toChannelMap()).toList(),
  });

  /// Immediate test lock for [minutes] so the user can verify the
  /// lock screen/shield works before relying on it at prayer time.
  Future<void> startTestLock(int minutes) =>
      _invoke('startTestLock', {'minutes': minutes});

  Future<void> stopLock() => _invoke('stopLock');

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      // No native engine (tests/desktop): settings still persist.
    } on PlatformException {
      // Native side reported a failure; status() reflects reality.
    }
  }

  /// Recomputes today's windows from the same prayer times the app
  /// displays (no parallel calculation) and syncs them natively.
  /// Called whenever prayer times load/refresh.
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
      final windows = settings.enabled
          ? buildAppLockWindows(
              // unwrapDayTimes keys are capitalized prayer names.
              prayerInstants: {
                for (final entry in unwrapped.entries)
                  entry.key.toLowerCase(): entry.value,
              },
              includedPrayers: settings.includedPrayers,
              durationMinutes: settings.durationMinutes,
            )
          : const <AppLockWindow>[];
      await (service ?? AppLockService()).syncSchedule(
        settings: settings,
        windows: windows,
      );
    } catch (_) {
      // Locking must never break prayer-time loading.
    }
  }
}

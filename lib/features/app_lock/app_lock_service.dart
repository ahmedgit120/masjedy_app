import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../home/model/home_model.dart';
import '../home/model/prayer_method_mapper.dart';
import '../../core/services/background_reschedule_service.dart';
import '../../core/services/data_epoch.dart';
import '../../core/services/home_widget_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/prayer_cache_service.dart';
import '../../core/services/prayer_settings_service.dart';
import '../../core/utils/location_utils.dart';
import '../../core/utils/timezone_resolver.dart';
import 'app_lock_state.dart';

/// One installed app the user can choose to lock (Android). On iOS
/// Apple never reveals app names/IDs to us; selection happens in
/// the system FamilyActivityPicker and only opaque tokens are kept.
class LockableApp {
  const LockableApp({
    required this.packageName,
    required this.label,
    required this.isSystem,
    this.iconBytes,
  });

  final String packageName;
  final String label;
  final bool isSystem;

  /// PNG app icon from Android PackageManager (Phase 2 picker).
  final Uint8List? iconBytes;

  static LockableApp? fromChannel(Object? value) {
    if (value is! Map) return null;
    final packageName = value['packageName'];
    final label = value['label'];
    if (packageName is! String || packageName.isEmpty) return null;
    return LockableApp(
      packageName: packageName,
      label: label is String && label.isNotEmpty ? label : packageName,
      isSystem: value['isSystem'] == true,
      iconBytes: _iconBytes(value['icon']),
    );
  }

  /// Channel delivers Uint8List; accept a plain int list too
  /// (other senders/tests) and treat empty as no icon so the
  /// picker shows its fallback instead of a broken image.
  static Uint8List? _iconBytes(Object? raw) {
    if (raw is Uint8List) return raw.isEmpty ? null : raw;
    if (raw is List && raw.isNotEmpty && raw.every((e) => e is int)) {
      return Uint8List.fromList(raw.cast<int>());
    }
    return null;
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
    this.supported = true,
    this.exactAlarm = true,
    this.testActive = false,
    this.armedUntilEpoch = 0,
    this.storedUntilEpoch = 0,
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
  /// 'device_activity_failed' on iOS. Null when the last sync
  /// scheduled cleanly. Internal codes that are not the user's
  /// fault (legacy 'interval_too_short' padding, B8) are
  /// normalized away in [fromChannel], never shown.
  final String? lastError;

  /// False when the OS cannot run the lock at all (iOS < 16:
  /// FamilyControls/DeviceActivity need iOS 16). Native reports
  /// this explicitly so the UI shows the unsupported-OS copy
  /// instead of a permission row that can never be granted.
  final bool supported;

  /// Android: exact alarms permitted. False = start/stop alarms
  /// fall back to inexact (may fire late); surfaced, not silent.
  final bool exactAlarm;

  /// A user-started test lock is running (isolated from any real
  /// prayer window; see Android snapshot/restore). Canonical
  /// channel key is `testLockActive` (iOS); Android's legacy
  /// `testActive` is accepted defensively in [fromChannel].
  final bool testActive;

  /// Canonical alias matching the iOS channel key.
  bool get testLockActive => testActive;

  /// Epoch SECONDS until which native prayer activities are
  /// actually scheduled (iOS `armedUntilEpoch`; 0 = nothing
  /// armed / platform does not report it, e.g. Android). Apple
  /// caps DeviceActivity at 20 concurrent activities, so only
  /// the soonest 18 prayer windows are armed at once; the
  /// monitor tops up from the stored window set as they elapse.
  final double armedUntilEpoch;

  /// Epoch SECONDS of the last stored effective window end
  /// (iOS `storedUntilEpoch`): the full coverage the monitor
  /// will chain through even if the app is never opened.
  final double storedUntilEpoch;

  DateTime? get armedUntil => armedUntilEpoch > 0
      ? DateTime.fromMillisecondsSinceEpoch((armedUntilEpoch * 1000).round())
      : null;

  DateTime? get storedUntil => storedUntilEpoch > 0
      ? DateTime.fromMillisecondsSinceEpoch((storedUntilEpoch * 1000).round())
      : null;

  /// End of real lock coverage, honestly (B2/B3): the stored
  /// horizon only counts while the chain is alive — at least
  /// one activity actually armed for the monitor to top up
  /// from, and no native scheduling failure. Stored windows
  /// with nothing armed (authorization lost, registration
  /// failed) will never fire, so claiming coverage to the
  /// stored end would be false; only the armed end is real
  /// then (null when nothing is armed).
  DateTime? get coverageUntil {
    final stored = storedUntil;
    final armed = armedUntil;
    if (armed == null) return null;
    if (stored == null || lastError != null) return armed;
    return stored.isAfter(armed) ? stored : armed;
  }

  /// How much scheduled coverage remains from [now] (never
  /// negative). Null when native reports no horizon.
  Duration? coverageRemaining({DateTime? now}) {
    final until = coverageUntil;
    if (until == null) return null;
    final remaining = until.difference(now ?? DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  bool get isUnsupportedOs =>
      !supported ||
      lastError == 'unsupported_ios' ||
      lastError == 'unsupported_os';

  bool get isAndroid => platform == 'android';
  bool get isIos => platform == 'ios';

  /// Whether the native side can actually enforce a lock now.
  bool get ready => !supported
      ? false
      : isAndroid
      ? usageAccess && overlay
      : isIos
      ? screenTimeAuthorized
      : false;

  /// Canonical channel contract (both platforms):
  /// `supported` (bool), `testLockActive` (bool),
  /// `armedUntilEpoch` (epoch seconds), and error code
  /// `unsupported_ios` for an OS that cannot run the lock.
  /// Legacy spellings are accepted defensively: Android still
  /// sends `testActive`, older builds may send
  /// `unsupported_os`, and iOS does not send `supported` at all —
  /// there it is derived from `unsupported_ios` /
  /// `screenTimeAuthorization == 'unsupported'` so the
  /// unsupported-iOS card actually appears on iOS < 16.
  static AppLockStatus fromChannel(Object? value) {
    if (value is! Map) return const AppLockStatus();
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    final platform = value['platform'] is String
        ? value['platform'] as String
        : 'unsupported';
    var lastError = value['lastError'] is String
        ? value['lastError'] as String
        : null;
    // Normalize the legacy code to the canonical one so the UI
    // translation key (app_lock_error_unsupported_ios) resolves.
    if (lastError == 'unsupported_os') lastError = 'unsupported_ios';
    // B8: short-interval padding is internal; a user-chosen
    // 5/10-minute duration is valid, not an error to show.
    if (lastError == 'interval_too_short') lastError = null;
    final supported = value['supported'] is bool
        ? value['supported'] as bool
        : !(lastError == 'unsupported_ios' ||
              value['screenTimeAuthorization'] == 'unsupported');
    return AppLockStatus(
      platform: platform,
      usageAccess: value['usageAccess'] == true,
      overlay: value['overlay'] == true,
      screenTimeAuthorized: value['screenTimeAuthorized'] == true,
      selectedCount: asInt(value['selectedCount']),
      lockActive: value['lockActive'] == true,
      lastError: lastError,
      supported: supported,
      exactAlarm: value['exactAlarm'] != false,
      testActive:
          value['testLockActive'] == true || value['testActive'] == true,
      armedUntilEpoch: value['armedUntilEpoch'] is num
          ? (value['armedUntilEpoch'] as num).toDouble()
          : 0,
      storedUntilEpoch: value['storedUntilEpoch'] is num
          ? (value['storedUntilEpoch'] as num).toDouble()
          : 0,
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
    : _channel = channel ?? const MethodChannel('com.masjedy.app/app_lock');

  final MethodChannel _channel;

  /// Serializes every mutating native call across ALL service
  /// instances in this isolate, with a generation + data-epoch
  /// guard (delete-my-data resurrection): a sync/test/flow call
  /// queued before a delete is dropped instead of landing after
  /// the native clear and resurrecting packages/windows/alarms,
  /// and [clearAll] quiesces — it waits for the call already in
  /// flight, drops everything queued behind it from before the
  /// delete, then clears. Calls made after the delete capture
  /// the new generation/epoch and queue behind the clear.
  static Future<void> _queue = Future<void>.value();
  static int _generation = 0;
  static int _pending = 0;

  /// Waits for mutating calls already in flight to finish.
  static Future<void> quiesce() => _queue;

  Future<T?> _enqueue<T>(
    Future<T> Function() op, {
    int? epoch,
    int? generation,
    bool ignoreEpoch = false,
    int? settingsVersion,
    DeleteTombstoneCapture? tombstoneCapture,
  }) {
    final gen = generation ?? _generation;
    final ep = epoch ?? DataEpoch.current;
    Future<T?> guarded() async {
      if (gen != _generation) return null; // superseded by delete
      if (!ignoreEpoch && !DataEpoch.isCurrent(ep)) return null;
      // Last user setting wins: a sync prepared for an older
      // settings version (stale grant/picker/full-sync) is
      // dropped at execution time, never landing after the
      // newer user change that superseded it.
      if (settingsVersion != null &&
          !AppLockSettingsVersion.isCurrent(settingsVersion)) {
        return null;
      }
      // Cross-isolate delete tombstone, re-checked after reload
      // immediately before the native op: a background sync
      // racing delete-my-data must not re-arm the lock after
      // the native clear.
      if (tombstoneCapture != null) {
        final prefs = await SharedPreferences.getInstance();
        if (!await DeleteTombstone.allows(prefs, capture: tombstoneCapture)) {
          return null;
        }
        if (gen != _generation) return null;
        if (!ignoreEpoch && !DataEpoch.isCurrent(ep)) return null;
        if (settingsVersion != null &&
            !AppLockSettingsVersion.isCurrent(settingsVersion)) {
          return null;
        }
      }
      return op();
    }

    // Idle fast path: run now instead of chaining behind a
    // completed future (extra microtask hops delayed the lock
    // flow screen's emergency exit). Serialization is unchanged
    // whenever anything is queued or in flight.
    final idle = _pending == 0;
    _pending++;
    final run = idle ? guarded() : _queue.then<T?>((_) => guarded());
    _queue = run.then(
      (_) {
        _pending--;
      },
      onError: (Object _) {
        _pending--;
      },
    );
    return run;
  }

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
  static Future<List<LockableApp>>? _appsCache;
  static DateTime? _appsCacheAt;
  static MethodChannel? _appsCacheChannel;

  Future<List<LockableApp>> listApps() {
    final at = _appsCacheAt;
    // Cache is keyed by channel: a different channel (tests, a
    // rebuilt engine) must never be served another channel's
    // app list. Empty results are not cached (below), so a
    // transient native failure retries on the next open; a
    // successful list is reused for 5 minutes (icon rendering
    // for every installed app is the expensive part).
    if (_appsCache != null &&
        identical(_appsCacheChannel, _channel) &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5)) {
      return _appsCache!;
    }
    _appsCacheAt = DateTime.now();
    _appsCacheChannel = _channel;
    final future = _listAppsNow();
    _appsCache = future;
    future.then((apps) {
      if (apps.isEmpty && identical(_appsCache, future)) _appsCache = null;
    });
    return future;
  }

  Future<List<LockableApp>> _listAppsNow() async {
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
    } catch (_) {
      // Codec/shape surprises must degrade to the picker's
      // empty state, not an unhandled future that leaves the
      // sheet spinning (and a poisoned cache entry).
      return const [];
    }
  }

  Future<bool> openUsageAccessSettings() => _invoke('openUsageAccessSettings');
  Future<bool> openOverlaySettings() => _invoke('openOverlaySettings');
  Future<bool> openExactAlarmSettings() => _invoke('openExactAlarmSettings');
  Future<bool> openScreenTimeSettings() => _invoke('openScreenTimeSettings');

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
  /// Returns true only when native confirmed the sync (B2/B3);
  /// a dropped (superseded/delete-raced) or failed sync is
  /// false, never silently reported as success.
  Future<bool> syncSchedule({
    required AppLockSettings settings,
    required List<AppLockWindow>? windows,
    Map<String, String> prayerTimes = const {},
    int? epoch,
    int? settingsVersion,
    DeleteTombstoneCapture? tombstoneCapture,
  }) {
    // Enqueued synchronously in call order (see
    // AppLockSettingsVersion): the queue must order taps, not
    // whichever async preparation happened to finish first.
    return _enqueue<bool>(
      () => _syncScheduleNow(
        settings: settings,
        windows: windows,
        prayerTimes: prayerTimes,
      ),
      epoch: epoch,
      settingsVersion: settingsVersion,
      tombstoneCapture: tombstoneCapture,
    ).then((value) => value ?? false);
  }

  /// The native call itself, for callers already running inside
  /// the queue (full sync). Must never be called outside it.
  Future<bool> _syncScheduleNow({
    required AppLockSettings settings,
    required List<AppLockWindow>? windows,
    Map<String, String> prayerTimes = const {},
  }) async {
    // App language (easy_localization's saved 'locale', same read
    // as NotificationService) so the native shield speaks the
    // language the user picked in Masjedy, not the system locale
    // — shield and rich screen must not disagree AR/EN
    // (parity fix 2026-12-29). Language change reloads home,
    // which re-syncs, so this stays current.
    // Never let the language read break the sync itself
    // (background isolate / missing plugin): null tells native
    // to keep its previous value.
    String? language;
    try {
      final prefs = await SharedPreferences.getInstance();
      language = (prefs.getString('locale') ?? 'en').startsWith('ar')
          ? 'ar'
          : 'en';
    } catch (_) {
      language = null;
    }
    // Empty prayer selection = NO lock, on both platforms, even
    // on a settings-only sync: force a provided empty window set
    // so native disarms instead of treating "empty" as "absent"
    // and locking all/previous prayers (audit Critical). The
    // explicit provided-flags let native persist empty included
    // prayers / empty prayer times instead of keeping stale ones.
    final noPrayers = settings.includedPrayers.isEmpty;
    final effectiveWindows = noPrayers ? const <AppLockWindow>[] : windows;
    final nativeOk = await _invoke('syncSchedule', {
      'enabled': settings.enabled,
      'durationMinutes': settings.durationMinutes,
      'theme': settings.theme,
      'includedPrayers': settings.includedPrayers.toList(),
      'includedPrayersProvided': true,
      'selectedPackages': settings.selectedPackages.toList(),
      'windowsProvided': effectiveWindows != null,
      'windows': (effectiveWindows ?? const <AppLockWindow>[])
          .map((w) => w.toChannelMap())
          .toList(),
      // Display strings for the "Today's Prayers" lock theme.
      // Empty on settings-only syncs; the provided flag tells
      // native whether empty means "clear" or "keep last".
      'prayerTimes': prayerTimes,
      'prayerTimesProvided': prayerTimes.isNotEmpty,
      'language': language,
    });
    // Renewal reminder: only on native success (B2/B3) — a
    // failed sync left the old stored set in place, so its
    // reminder must stay exactly as it was. Only a provided
    // window set changes it.
    // Settings-only syncs (windows == null) keep the existing
    // reminder, matching the stored set native kept. Disabled /
    // no-prayers / empty provided set cancels it. Best-effort:
    // a reminder failure must never fail the lock sync.
    try {
      if (nativeOk && effectiveWindows != null) {
        final reminderAt = settings.enabled
            ? renewalReminderAt(effectiveWindows)
            : null;
        if (reminderAt != null) {
          await NotificationService.instance.scheduleAppLockRenewalReminder(
            at: reminderAt,
            language: language ?? 'en',
          );
        } else {
          await NotificationService.instance.cancelAppLockRenewalReminder();
        }
      }
    } catch (_) {}
    return nativeOk;
  }

  /// Delete-my-data native clear (QA-C2): wipes the native lock
  /// stores wholesale — Android prefs + both alarms + overlay
  /// service; iOS App Group selection/windows/bypass + shield +
  /// DeviceActivity schedules. Returns false when the native side
  /// could not confirm, so the wipe can report a partial failure
  /// instead of claiming success. On unsupported platforms there
  /// is nothing native to clear, so it returns true.
  Future<bool> clearAll() {
    // Bump the generation FIRST: every mutating call queued
    // before this delete is dropped when its turn comes; the
    // clear itself queues behind the one call that may already
    // be in flight (quiesce), so nothing lands after it.
    _generation++;
    final gen = _generation;
    return _enqueue<bool>(
      () async {
        try {
          return await _channel.invokeMethod<bool>('clearAll') ?? false;
        } on MissingPluginException {
          // No native engine registered (tests/desktop/background
          // isolate without the channel): only claim success when
          // this platform cannot have a native lock store at all.
          return kIsWeb || (!Platform.isAndroid && !Platform.isIOS);
        } on PlatformException {
          return false;
        }
      },
      generation: gen,
      ignoreEpoch: true,
    ).then((value) => value ?? false);
  }

  /// Immediate test lock for [minutes] so the user can verify the
  /// lock screen/shield works before relying on it at prayer time.
  /// Test locks are isolated: native snapshots any real active
  /// window + bypass, runs the test under a neutral label, and
  /// restores the real window when the test ends. A sync during
  /// the test updates the snapshot, never kills/strands it.
  /// True only when native confirmed the test actually
  /// started; the UI must not claim success on failure (B3).
  Future<bool> startTestLock(int minutes) => _enqueue<bool>(
    () => _invoke('startTestLock', {'minutes': minutes, 'isolated': true}),
  ).then((value) => value ?? false);

  Future<bool> stopLock() =>
      _enqueue<bool>(() => _invoke('stopLock')).then((v) => v ?? false);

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
  Future<bool> prayed() =>
      _enqueue<bool>(() => _invoke('prayed')).then((v) => v ?? false);

  /// Remind later: apps open for 5 minutes, then the lock
  /// returns and the same lock screen repeats.
  Future<bool> remindLater() =>
      _enqueue<bool>(() => _invoke('remindLater')).then((v) => v ?? false);

  /// Emergency open: lifts the lock for the rest of the window.
  Future<bool> emergencyOpen() =>
      _enqueue<bool>(() => _invoke('emergencyOpen')).then((v) => v ?? false);

  /// Android rich-screen handoff: after remind/emergency, send
  /// Masjedy to back so the previously locked app reappears.
  Future<bool> returnToPreviousApp() => _enqueue<bool>(
    () => _invoke('returnToPreviousApp'),
  ).then((v) => v ?? false);

  /// Native result, honestly (B2/B3): true only when native
  /// confirmed success. Both engines now return a Bool for
  /// every mutating call; a null result is the legacy
  /// success-with-no-value spelling and counts as success,
  /// while a missing engine or a PlatformException is a
  /// failure the caller must not paper over.
  Future<bool> _invoke(String method, [Object? arguments]) async {
    try {
      final result = await _channel.invokeMethod<Object?>(method, arguments);
      return result == null || result == true;
    } on MissingPluginException {
      // No native engine (tests/desktop): nothing was armed.
      return false;
    } on PlatformException {
      // Native side reported a failure; status() reflects reality.
      return false;
    }
  }

  /// Days of lock windows handed to native on each prayer sync.
  ///
  /// This is OUR horizon, not an Apple limit (Ahmed, 2027-01-02:
  /// the old 8 was inherited from the iOS notification horizon,
  /// where Apple's 64-pending-notification cap forces 8 days of
  /// adhan). DeviceActivity has no such day cap: Apple caps only
  /// CONCURRENT activities (20; we arm 18 prayer + relock +
  /// test), and the monitor extension tops up from the stored
  /// window set as intervals end, chaining through the whole
  /// stored set even if Masjedy is never opened and background
  /// renewal never runs. Android likewise re-arms window to
  /// window from its stored set. So the lock horizon is 60 days
  /// (300 windows, trivial storage), refreshed on every app
  /// open and every background maintenance run. Honest limit:
  /// after 60 days unopened (and no background renewal), or
  /// after travel to another place without opening the app,
  /// stored windows end / are for the old place until the next
  /// open. A renewal reminder notification fires 7 days before
  /// the stored horizon ends (see [renewalReminderAt]).
  static const int horizonDays = 60;

  /// When to remind the user to open Masjedy before stored lock
  /// coverage runs out: 7 days before the last window ends.
  /// Null when there is nothing to remind about (no windows, or
  /// the reminder instant is already past/imminent).
  static DateTime? renewalReminderAt(
    List<AppLockWindow> windows, {
    DateTime? now,
  }) {
    if (windows.isEmpty) return null;
    var lastEnd = windows.first.end;
    for (final w in windows) {
      if (w.end.isAfter(lastEnd)) lastEnd = w.end;
    }
    final at = lastEnd.subtract(const Duration(days: 7));
    final reference = now ?? DateTime.now();
    return at.isAfter(reference.add(const Duration(hours: 1))) ? at : null;
  }

  /// Recomputes lock windows from the same prayer times the app
  /// displays (no parallel calculation for today) plus the
  /// following days from the same local engine the notification
  /// horizon uses, and syncs them natively. Called whenever
  /// prayer times load/refresh.
  static Future<void> syncFromPrayerTimes(
    AladhanPrayerTimesModel prayerTimes, {
    AppLockService? service,
    int? epoch,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    // Capture (do not claim) the settings version: if the user
    // changes settings while this reload sync prepares, the
    // user's sync wins and this one is dropped at execution.
    final settingsVersion = AppLockSettingsVersion.current;
    try {
      final settings = await AppLockStore.load();
      if (!DataEpoch.isCurrent(startEpoch)) return;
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
      if (!DataEpoch.isCurrent(startEpoch)) return;
      await (service ?? AppLockService()).syncSchedule(
        settings: settings,
        // Disabled: settings-only sync. Native disarms (QA-C5)
        // but KEEPS its stored windows, so a later re-enable can
        // re-arm from them even before the next prayer reload;
        // wiping them here was half of the first-enable bug.
        windows: settings.enabled ? capAppLockWindows(windows) : null,
        epoch: startEpoch,
        settingsVersion: settingsVersion,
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
    int? epoch,
    bool requireOnboardingGate = false,
    DeleteTombstoneCapture? tombstoneCapture,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final settingsVersion = AppLockSettingsVersion.current;
    try {
      // Cross-isolate delete tombstone: the background isolate
      // cannot see the foreground epoch, so the durable marker
      // (captured at maintenance-run start, re-read after reload
      // here, after the settings load, and again inside the
      // queued native op) is what stops an in-flight run from
      // resurrecting native lock prefs after the clear. The old
      // gate checked onboarding once, then read cached prefs.
      DeleteTombstoneCapture? capture = tombstoneCapture;
      if (requireOnboardingGate) {
        final prefs = await SharedPreferences.getInstance();
        capture ??= await DeleteTombstone.capture(prefs);
        if (!await DeleteTombstone.allows(prefs, capture: capture)) {
          return;
        }
      }
      // AppLockStore.load reloads prefs first (no stale copy).
      final settings = await AppLockStore.load();
      if (!DataEpoch.isCurrent(startEpoch)) return;
      if (requireOnboardingGate) {
        final prefs = await SharedPreferences.getInstance();
        if (!await DeleteTombstone.allows(prefs, capture: capture)) {
          return;
        }
      }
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
      if (!DataEpoch.isCurrent(startEpoch)) return;
      await (service ?? AppLockService()).syncSchedule(
        settings: settings,
        // Disabled keeps stored windows (see syncFromPrayerTimes);
        // empty included prayers still force provided-empty in
        // syncSchedule, so deselect-all disarms everywhere.
        windows: settings.enabled ? capAppLockWindows(windows) : null,
        epoch: startEpoch,
        settingsVersion: settingsVersion,
        // Execution-time tombstone re-check inside the queue,
        // immediately before the native call.
        tombstoneCapture: requireOnboardingGate ? capture : null,
        prayerTimes: {
          for (final prayer in kAppLockPrayers)
            prayer: hhmm(today[prayer[0].toUpperCase() + prayer.substring(1)]),
        },
      );
    } catch (_) {
      // See doc: never fail maintenance over the lock.
    }
  }

  /// Full sync from the cached place (first enable / re-enable /
  /// picker save / authorization grant): rebuilds the whole
  /// [horizonDays] window set from the last known location and
  /// sends it provided, instead of a settings-only sync that
  /// native early-returns when it has no stored windows — the
  /// "enabled + picked + granted, but nothing locks today" bug.
  /// Falls back to a settings-only sync (native rebuilds from
  /// stored windows) when no usable place is cached yet.
  /// Returns true when a full window set was sent.
  ///
  /// Ordering: the whole prepare+send is enqueued SYNCHRONOUSLY
  /// at call time, in tap order, carrying [settingsVersion]
  /// (claimed by the user change; grant/picker paths pass the
  /// version captured before their awaits). A sync superseded by
  /// a newer user change — e.g. a grant sync prepared before the
  /// user disabled the lock — is dropped at execution and can
  /// never re-enable the lock over the newer setting. Callers
  /// that pass no version are treated as the newest user intent
  /// and claim one here, synchronously.
  ///
  /// Today uses the Aladhan-verified displayed times when a
  /// valid verified cache exists (same merge as background
  /// maintenance, Asr always local), never a fresh local
  /// calculation that could disagree with the screen/adhan by a
  /// minute. A stale GPS place (older than
  /// [BackgroundRescheduleService.maxLocationAge], unknown age,
  /// or clock-skewed) is not trusted after travel: settings-only
  /// fallback instead of locking at the old city's times.
  /// Manually picked cities never expire.
  static Future<bool> syncFullFromCache(
    AppLockSettings settings, {
    AppLockService? service,
    int? epoch,
    int? settingsVersion,
  }) {
    final startEpoch = epoch ?? DataEpoch.current;
    final version = settingsVersion ?? AppLockSettingsVersion.claim();
    final svc = service ?? AppLockService();
    final run = svc._enqueue<bool>(
      () => svc._syncFullFromCacheNow(settings, epoch: startEpoch),
      epoch: startEpoch,
      settingsVersion: version,
    );
    return run.then((value) => value ?? false);
  }

  /// Runs inside the native queue (see [syncFullFromCache]).
  Future<bool> _syncFullFromCacheNow(
    AppLockSettings settings, {
    required int epoch,
  }) async {
    try {
      if (!settings.enabled || settings.includedPrayers.isEmpty) {
        // Disabled keeps stored windows for re-enable; empty
        // selection forces provided-empty inside _syncScheduleNow.
        final ok = await _syncScheduleNow(
          settings: settings,
          windows: settings.enabled ? const <AppLockWindow>[] : null,
        );
        return ok && settings.enabled;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!DataEpoch.isCurrent(epoch)) return false;
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      final ianaTimezone = prefs.getString(
        TimezoneResolver.ianaTimezonePrefsKey,
      );
      final manual =
          prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
          false;
      final savedAt = prefs.getInt(
        BackgroundRescheduleService.prefsLocationSavedAt,
      );
      final age = savedAt == null
          ? null
          : DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(savedAt),
            );
      final stalePlace =
          !manual &&
          (age == null ||
              age.isNegative ||
              age > BackgroundRescheduleService.maxLocationAge);
      if (lat == null ||
          lng == null ||
          !BackgroundRescheduleService.isValidCoordinate(lat, lng) ||
          ianaTimezone == null ||
          ianaTimezone.isEmpty ||
          stalePlace) {
        await _syncScheduleNow(settings: settings, windows: null);
        return false;
      }
      TimezoneResolver.ensureTzDataInitialized();
      final prayerSettings = await PrayerSettingsService.load();
      if (!DataEpoch.isCurrent(epoch)) return false;
      final countryCode = LocationUtils.verifiedCachedCountry(prefs, lat, lng);
      final built = BackgroundRescheduleService.buildPrayerDaysDetailed(
        latitude: lat,
        longitude: lng,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: prayerSettings,
        days: horizonDays,
        startDate: TimezoneResolver.todayAt(ianaTimezone),
      );
      final prayerDays = built.days;
      // Preserve today's Aladhan-verified displayed times: a
      // settings change must not move today's lock windows off
      // the verified adhan the user sees (Asr stays local, as
      // everywhere). Validated cache only — place/day/method/
      // settings all checked by PrayerCacheService.
      if (prayerDays.isNotEmpty) {
        try {
          final option = PrayerMethodMapper.resolve(
            countryCode,
            prayerSettings,
          );
          final cached = await PrayerCacheService.loadValidCachedPrayerTimes(
            latitude: lat,
            longitude: lng,
            ianaTimezone: ianaTimezone,
            methodId: option.id,
            settingsKey: prayerSettings.cacheKeyFragment,
          );
          if (cached != null && cached.source == 'api-verification') {
            prayerDays[0] = BackgroundRescheduleService.mergeApiVerifiedDay(
              cached: cached,
              localDay: prayerDays.first,
            );
          }
        } catch (_) {
          // Verified merge is best-effort; local today stands.
        }
      }
      if (!DataEpoch.isCurrent(epoch)) return false;
      final windows = <AppLockWindow>[];
      for (final day in prayerDays) {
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
      String hhmm(DateTime? dt) => dt == null
          ? '--:--'
          : '${dt.hour.toString().padLeft(2, '0')}:'
                '${dt.minute.toString().padLeft(2, '0')}';
      final today = prayerDays.isEmpty
          ? const <String, DateTime>{}
          : prayerDays.first;
      if (!DataEpoch.isCurrent(epoch)) return false;
      // Full set sent AND native confirmed it (B2/B3).
      return await _syncScheduleNow(
        settings: settings,
        windows: capAppLockWindows(windows),
        prayerTimes: {
          for (final prayer in kAppLockPrayers)
            prayer: hhmm(today[prayer[0].toUpperCase() + prayer.substring(1)]),
        },
      );
    } catch (_) {
      // Never break the settings screen over a sync; fall back
      // to settings-only so native at least sees the new state.
      try {
        await _syncScheduleNow(settings: settings, windows: null);
      } catch (_) {}
      return false;
    }
  }
}

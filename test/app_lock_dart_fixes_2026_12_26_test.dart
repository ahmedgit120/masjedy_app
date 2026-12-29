import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/services/home_widget_service.dart';
import 'package:mosques_app/core/services/initialization_guard.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

/// Minimal Workmanager platform fake: records registrations and
/// cancellations, mirrors unique-name pending state.
class _FakeWorkmanagerPlatform extends WorkmanagerPlatform {
  final oneOffCalls = <String>[];
  final periodicCalls = <String>[];
  final cancelled = <String>[];
  final pendingUnique = <String>{};

  @override
  Future<void> registerOneOffTask(
    String uniqueName,
    String taskName, {
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    OutOfQuotaPolicy? outOfQuotaPolicy,
  }) async {
    oneOffCalls.add(uniqueName);
    pendingUnique.add(uniqueName);
  }

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
  }) async {
    periodicCalls.add(uniqueName);
    pendingUnique.add(uniqueName);
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    cancelled.add(uniqueName);
    pendingUnique.remove(uniqueName);
  }
}

/// Regressions for the 2026-12-26 final-review Dart fixes:
/// cross-isolate delete tombstone, full-sync ordering, canonical
/// status contract, BGProcessing re-submit, verified/stale
/// full-sync. Native Swift/Kotlin behaviour is out of scope here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  const channel = MethodChannel('test/app_lock_dart_fixes');
  final calls = <MethodCall>[];

  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return call.method == 'clearAll' ? true : null;
        });
  }

  setUp(() {
    calls.clear();
    mockChannel();
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Map argsOf(MethodCall call) => call.arguments as Map;

  Future<void> seedPlace({bool manual = true, int? savedAtMs}) async {
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      BackgroundRescheduleService.prefsLat: 30.0444,
      BackgroundRescheduleService.prefsLng: 31.2357,
      BackgroundRescheduleService.prefsLocationManual: manual,
      BackgroundRescheduleService.prefsLocationSavedAt: ?savedAtMs,
      TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
      LocationUtils.countryCodePrefsKey: 'EG',
      LocationUtils.anchorLatPrefsKey: 30.0444,
      LocationUtils.anchorLngPrefsKey: 31.2357,
    });
    PrayerSettingsService.invalidateCache();
  }

  group('delete tombstone gate', () {
    test('evaluate matrix: deleted/superseded/allowed', () {
      expect(
        DeleteTombstone.evaluate(
          captured: 'active:1',
          current: 'active:1',
          onboardingDone: true,
        ),
        DeleteGateState.allowed,
      );
      // Legacy install, no marker yet.
      expect(
        DeleteTombstone.evaluate(
          captured: null,
          current: null,
          onboardingDone: true,
        ),
        DeleteGateState.allowed,
      );
      // Delete landed mid-run.
      expect(
        DeleteTombstone.evaluate(
          captured: 'active:1',
          current: 'deleted:2',
          onboardingDone: true,
        ),
        DeleteGateState.deleted,
      );
      // Run started mid-delete captures the deleted marker.
      expect(
        DeleteTombstone.evaluate(
          captured: 'deleted:2',
          current: 'deleted:2',
          onboardingDone: true,
        ),
        DeleteGateState.deleted,
      );
      // Onboarding wiped.
      expect(
        DeleteTombstone.evaluate(
          captured: 'active:1',
          current: 'active:1',
          onboardingDone: false,
        ),
        DeleteGateState.deleted,
      );
      // Delete + re-onboard rotated the marker: old run refused
      // as superseded (must not self-cancel the new setup).
      expect(
        DeleteTombstone.evaluate(
          captured: 'active:1',
          current: 'active:3',
          onboardingDone: true,
        ),
        DeleteGateState.superseded,
      );
    });

    test('delete during background lock sync: no native call', () async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      await AppLockStore.save(const AppLockSettings(enabled: true));
      final prefs = await SharedPreferences.getInstance();
      // Background run starts and captures the gate...
      final capture = await DeleteTombstone.capture(prefs);
      // ...then delete-my-data writes the tombstone first.
      await DeleteTombstone.writeDeleted();
      await AppLockService.syncFromPrayerDays(
        [
          {'Fajr': DateTime(2026, 12, 26, 5, 16)},
        ],
        service: AppLockService(channel: channel),
        requireOnboardingGate: true,
        tombstoneCapture: capture,
      );
      expect(calls, isEmpty, reason: 'lock must not re-arm after delete');
    });

    test('delete during background widget publish: no payload', () async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      final prefs = await SharedPreferences.getInstance();
      final capture = await DeleteTombstone.capture(prefs);
      await DeleteTombstone.writeDeleted();
      final day = {
        'Fajr': DateTime(2026, 12, 26, 5, 16),
        'Sunrise': DateTime(2026, 12, 26, 6, 40),
        'Dhuhr': DateTime(2026, 12, 26, 11, 49),
        'Asr': DateTime(2026, 12, 26, 14, 39),
        'Maghrib': DateTime(2026, 12, 26, 16, 57),
        'Isha': DateTime(2026, 12, 26, 18, 20),
      };
      final ok = await HomeWidgetService.publish(
        [day],
        languageCode: 'en',
        ianaTimezone: 'Africa/Cairo',
        prefsOverride: prefs,
        requireOnboardingGate: true,
        tombstoneCapture: capture,
      );
      expect(ok, isFalse);
      await prefs.reload();
      expect(prefs.getString(HomeWidgetService.payloadKey), isNull);
    });

    test('delete writes tombstone first and runs a second '
        'cancel/clear pass after prefs.clear', () async {
      SharedPreferences.setMockInitialValues({
        'onboarding_done': true,
        'some_setting': 'x',
      });
      var backgroundCancels = 0;
      var notificationCancels = 0;
      var widgetClears = 0;
      var appLockClears = 0;
      String? tombstoneAtFirstCancel;
      final result = await DeleteMyDataService.deleteAll(
        cancelBackgroundTasks: () async {
          backgroundCancels++;
          final prefs = await SharedPreferences.getInstance();
          await prefs.reload();
          tombstoneAtFirstCancel ??= prefs.getString(DeleteTombstone.prefsKey);
          return true;
        },
        cancelNotifications: () async {
          notificationCancels++;
          return true;
        },
        clearImageCache: () async {},
        clearWidgetPayload: () async => widgetClears++,
        clearAppLock: () async {
          appLockClears++;
          return true;
        },
        shareTempRoot: Directory.systemTemp,
        shareCacheRoot: Directory.systemTemp,
      );
      // Tombstone was already durable before the first cancel.
      expect(tombstoneAtFirstCancel, startsWith('deleted:'));
      // Second pass after prefs.clear ran every cancel/clear again.
      expect(backgroundCancels, 2);
      expect(notificationCancels, 2);
      expect(widgetClears, 2);
      expect(appLockClears, 2);
      expect(result.tombstoneWritten, isTrue);
      expect(result.notificationsCancelled, isTrue);
      expect(result.appLockCleared, isTrue);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      // Tombstone survives prefs.clear; user data does not.
      expect(prefs.getString(DeleteTombstone.prefsKey), startsWith('deleted:'));
      expect(prefs.getBool('onboarding_done'), isNull);
      expect(prefs.getString('some_setting'), isNull);
    });
  });

  group('tombstone fresh start', () {
    test('Delete -> close -> fresh start -> onboarding -> background '
        'sync works in the same session, old run stays refused', () async {
      final originalPlatform = WorkmanagerPlatform.instance;
      final fake = _FakeWorkmanagerPlatform();
      WorkmanagerPlatform.instance = fake;
      addTearDown(() {
        WorkmanagerPlatform.instance = originalPlatform;
        InitializationGuard.resetAll();
      });
      InitializationGuard.resetAll();

      // Existing user, onboarded, with a saved manual place.
      await seedPlace();
      final prefs = await SharedPreferences.getInstance();
      // A background run that started before the delete.
      final preDeleteCapture = await DeleteTombstone.capture(prefs);

      // 1) Delete My Data (real service; platform legs injected,
      //    background cancel is the real cancelTasks).
      final result = await DeleteMyDataService.deleteAll(
        cancelBackgroundTasks: BackgroundRescheduleService.cancelTasks,
        cancelNotifications: () async => true,
        clearImageCache: () async {},
        clearWidgetPayload: () async {},
        clearAppLock: () async => true,
        shareTempRoot: Directory.systemTemp,
        shareCacheRoot: Directory.systemTemp,
      );
      expect(result.tombstoneWritten, isTrue);
      await prefs.reload();
      expect(prefs.getString(DeleteTombstone.prefsKey), startsWith('deleted:'));
      expect(prefs.getBool('onboarding_done'), isNull);

      // 2) App closed, then a FRESH process: in-memory guards are
      //    empty again, durable prefs (incl. tombstone) survive.
      InitializationGuard.resetAll();

      // 3) Fresh start: main() registers background tasks BEFORE
      //    onboarding. Activation must no-op (not onboarded) and
      //    the tombstone must stay deleted...
      await BackgroundRescheduleService.registerTasks(isIOS: false);
      await prefs.reload();
      expect(prefs.getString(DeleteTombstone.prefsKey), startsWith('deleted:'));
      expect(fake.oneOffCalls, hasLength(1));
      expect(fake.periodicCalls, hasLength(1));
      // ...and a background sync in this state is still refused.
      expect(
        await BackgroundRescheduleService.backgroundGateAllows(prefs),
        isFalse,
      );

      // 4) User completes onboarding again (new manual place),
      //    which calls registerTasks() in the SAME session. The
      //    registration guard is already complete from step 3;
      //    tombstone activation must not be blocked by it, and
      //    tasks must not be registered twice.
      await prefs.setBool('onboarding_done', true);
      await prefs.setDouble(BackgroundRescheduleService.prefsLat, 30.0444);
      await prefs.setDouble(BackgroundRescheduleService.prefsLng, 31.2357);
      await prefs.setBool(BackgroundRescheduleService.prefsLocationManual, true);
      await prefs.setInt(
        BackgroundRescheduleService.prefsLocationSavedAt,
        DateTime.now().millisecondsSinceEpoch,
      );
      await prefs.setString(LocationUtils.countryCodePrefsKey, 'EG');
      await prefs.setDouble(LocationUtils.anchorLatPrefsKey, 30.0444);
      await prefs.setDouble(LocationUtils.anchorLngPrefsKey, 31.2357);
      await prefs.setString(
        TimezoneResolver.ianaTimezonePrefsKey,
        'Africa/Cairo',
      );
      PrayerSettingsService.invalidateCache();
      await BackgroundRescheduleService.registerTasks(isIOS: false);
      await prefs.reload();
      expect(
        prefs.getString(DeleteTombstone.prefsKey),
        startsWith('active:'),
        reason: 'tombstone must rotate in the onboarding session, '
            'not only after another restart',
      );
      expect(fake.oneOffCalls, hasLength(1), reason: 'no duplicate one-off');
      expect(fake.periodicCalls, hasLength(1), reason: 'no duplicate periodic');

      // 5) Background sync in the same session is allowed and
      //    actually schedules (injectable leg of rescheduleNow,
      //    the same _rescheduleAll the background dispatcher runs).
      expect(
        await BackgroundRescheduleService.backgroundGateAllows(prefs),
        isTrue,
      );
      List<Map<String, tz.TZDateTime>>? scheduledDays;
      final ok = await BackgroundRescheduleService.rescheduleNow(
        scheduleNotifications: (days) async => scheduledDays = days,
      );
      expect(ok, isTrue);
      expect(scheduledDays, isNotNull);
      expect(scheduledDays!.first, isNotEmpty);

      // 6) The pre-delete run is still refused after rotation:
      //    superseded, so it cannot resurrect the old setup or
      //    cancel the new one.
      expect(
        await DeleteTombstone.check(prefs, capture: preDeleteCapture),
        DeleteGateState.superseded,
      );
    });
  });

  group('full-sync ordering: last user setting wins', () {
    test('stale grant sync after disable cannot re-enable', () async {
      await seedPlace();
      final service = AppLockService(channel: channel);
      // Grant check starts, captures version...
      final grantVersion = AppLockSettingsVersion.current;
      // ...user disables meanwhile (claims a newer version).
      final disableVersion = AppLockSettingsVersion.claim();
      await service.syncSchedule(
        settings: const AppLockSettings(enabled: false),
        windows: null,
        settingsVersion: disableVersion,
      );
      // Stale grant sync lands afterwards with enabled settings.
      final ok = await AppLockService.syncFullFromCache(
        const AppLockSettings(enabled: true),
        service: service,
        settingsVersion: grantVersion,
      );
      expect(ok, isFalse);
      expect(calls.length, 1);
      expect(argsOf(calls.single)['enabled'], isFalse);
    });

    test('sync enqueued before disable still ends disabled', () async {
      await seedPlace();
      final service = AppLockService(channel: channel);
      final enableVersion = AppLockSettingsVersion.claim();
      // Fire-and-forget full sync (prepare is async)...
      final full = AppLockService.syncFullFromCache(
        const AppLockSettings(enabled: true),
        service: service,
        settingsVersion: enableVersion,
      );
      // ...user disables immediately after, in tap order.
      final disableVersion = AppLockSettingsVersion.claim();
      final disable = service.syncSchedule(
        settings: const AppLockSettings(enabled: false),
        windows: null,
        settingsVersion: disableVersion,
      );
      await Future.wait([full, disable]);
      final syncs = calls.where((c) => c.method == 'syncSchedule').toList();
      expect(syncs, isNotEmpty);
      // Whatever landed first, the LAST native state is disabled.
      expect(argsOf(syncs.last)['enabled'], isFalse);
    });

    test('deselect-all full sync sends provided-empty windows', () async {
      await seedPlace();
      final ok = await AppLockService.syncFullFromCache(
        const AppLockSettings(enabled: true, includedPrayers: {}),
        service: AppLockService(channel: channel),
      );
      expect(ok, isTrue);
      final args = argsOf(calls.single);
      expect(args['windowsProvided'], isTrue);
      expect(args['windows'], isEmpty);
      expect(args['includedPrayers'], isEmpty);
      expect(args['includedPrayersProvided'], isTrue);
    });
  });

  group('canonical status contract', () {
    test('realistic iOS payload: testLockActive + armedUntil', () {
      final status = AppLockStatus.fromChannel({
        'platform': 'ios',
        'usageAccess': false,
        'overlay': false,
        'screenTimeAuthorized': true,
        'screenTimeAuthorization': 'approved',
        'selectedCount': 3,
        'lockActive': false,
        'testLockActive': true,
        'armedUntilEpoch': 1798765432.0,
        'timeZoneChanged': false,
        'lastError': null,
      });
      expect(status.testActive, isTrue);
      expect(status.testLockActive, isTrue);
      expect(status.supported, isTrue);
      expect(status.isUnsupportedOs, isFalse);
      expect(status.armedUntilEpoch, 1798765432.0);
      expect(status.armedUntil, isNotNull);
      expect(
        status.coverageRemaining(
          now: status.armedUntil!.subtract(const Duration(hours: 5)),
        ),
        const Duration(hours: 5),
      );
    });

    test('iOS <16 payload without supported derives unsupported', () {
      final status = AppLockStatus.fromChannel({
        'platform': 'ios',
        'screenTimeAuthorized': false,
        'screenTimeAuthorization': 'unsupported',
        'selectedCount': 0,
        'lockActive': false,
        'testLockActive': false,
        'armedUntilEpoch': 0,
        'lastError': 'unsupported_ios',
      });
      expect(status.supported, isFalse);
      expect(status.isUnsupportedOs, isTrue);
      expect(status.ready, isFalse);
      expect(status.lastError, 'unsupported_ios');
      expect(status.armedUntil, isNull);
      expect(status.coverageRemaining(), isNull);
    });

    test('legacy Android payload: testActive + unsupported_os', () {
      final status = AppLockStatus.fromChannel({
        'platform': 'android',
        'usageAccess': true,
        'overlay': true,
        'screenTimeAuthorized': false,
        'selectedCount': 2,
        'lockActive': false,
        'supported': true,
        'exactAlarm': false,
        'testActive': true,
        'lastError': 'unsupported_os',
      });
      expect(status.testLockActive, isTrue);
      // Normalized to the canonical error code for the UI key.
      expect(status.lastError, 'unsupported_ios');
      expect(status.isUnsupportedOs, isTrue);
    });
  });

  group('syncFullFromCache place guards', () {
    test('stale GPS place falls back to settings-only', () async {
      await seedPlace(
        manual: false,
        savedAtMs: DateTime.now()
            .subtract(const Duration(days: 8))
            .millisecondsSinceEpoch,
      );
      final ok = await AppLockService.syncFullFromCache(
        const AppLockSettings(enabled: true),
        service: AppLockService(channel: channel),
      );
      expect(ok, isFalse);
      expect(argsOf(calls.single)['windowsProvided'], isFalse);
    });

    test('today uses Aladhan-verified cache, Asr stays local', () async {
      await seedPlace();
      final prayerSettings = await PrayerSettingsService.load();
      final option = PrayerMethodMapper.resolve('EG', prayerSettings);
      final today = TimezoneResolver.todayAt('Africa/Cairo');
      final cached = AladhanPrayerTimesModel(
        fajr: '04:44',
        sunrise: '06:10',
        dhuhr: '11:50',
        asr: '14:00',
        maghrib: '17:00',
        isha: '18:30',
        latitude: 30.0444,
        longitude: 31.2357,
        date: today,
        countryCode: 'EG',
        methodName: option.name,
        methodId: option.id,
        settingsKey: prayerSettings.cacheKeyFragment,
        ianaTimezone: 'Africa/Cairo',
        source: 'api-verification',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        PrayerCacheService.cacheKey,
        jsonEncode(cached.toJson()),
      );
      final ok = await AppLockService.syncFullFromCache(
        const AppLockSettings(enabled: true),
        service: AppLockService(channel: channel),
      );
      expect(ok, isTrue);
      final prayerTimes = argsOf(calls.single)['prayerTimes'] as Map;
      // Verified Fajr wins over the local calculation...
      expect(prayerTimes['fajr'], '04:44');
      // ...but Asr is never taken from Aladhan.
      expect(prayerTimes['asr'], isNot('14:00'));
    });
  });

  group('BGProcessing re-submit', () {
    test('resubmits only while the delete gate is open', () async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      final prefs = await SharedPreferences.getInstance();
      final capture = await DeleteTombstone.capture(prefs);
      var submitted = 0;
      await BackgroundRescheduleService.resubmitProcessingTask(
        isIOS: true,
        tombstoneCapture: capture,
        registerOverride: () async => submitted++,
      );
      expect(submitted, 1);
      // Delete lands: the chain must not resurrect itself.
      await DeleteTombstone.writeDeleted();
      await BackgroundRescheduleService.resubmitProcessingTask(
        isIOS: true,
        tombstoneCapture: capture,
        registerOverride: () async => submitted++,
      );
      expect(submitted, 1);
      // Android never uses BGProcessing.
      await BackgroundRescheduleService.resubmitProcessingTask(
        isIOS: false,
        registerOverride: () async => submitted++,
      );
      expect(submitted, 1);
    });
  });

  group('notification loop delete race', () {
    test('delete mid-loop stops scheduling and self-cancels', () async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      final prefs = await SharedPreferences.getInstance();
      final capture = await DeleteTombstone.capture(prefs);

      final pending = <int>{};
      final scheduled = <int>[];
      final cancelled = <int>[];
      var deleteWritten = false;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      const notifChannel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(notifChannel, (call) async {
            switch (call.method) {
              case 'initialize':
              case 'requestNotificationsPermission':
              case 'areNotificationsEnabled':
              case 'canScheduleExactNotifications':
                return true;
              case 'pendingNotificationRequests':
                return [
                  for (final id in pending)
                    {'id': id, 'title': 't', 'body': 'b', 'payload': ''},
                ];
              case 'zonedSchedule':
                final id = (call.arguments as Map)['id'] as int;
                scheduled.add(id);
                pending.add(id);
                if (!deleteWritten) {
                  deleteWritten = true;
                  // Delete-my-data lands during the loop, after
                  // the first entry already scheduled.
                  await DeleteTombstone.writeDeleted();
                }
                return null;
              case 'cancel':
                final args = call.arguments;
                final id = args is Map ? args['id'] as int : args as int;
                cancelled.add(id);
                pending.remove(id);
                return null;
              default:
                return null;
            }
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(notifChannel, null);
      });

      final loc = tz.getLocation('Africa/Cairo');
      Map<String, DateTime> day(int d) => {
        'Fajr': tz.TZDateTime(loc, 2027, 1, d, 5, 0),
        'Sunrise': tz.TZDateTime(loc, 2027, 1, d, 6, 30),
        'Dhuhr': tz.TZDateTime(loc, 2027, 1, d, 12, 0),
        'Asr': tz.TZDateTime(loc, 2027, 1, d, 15, 30),
        'Maghrib': tz.TZDateTime(loc, 2027, 1, d, 18, 45),
        'Isha': tz.TZDateTime(loc, 2027, 1, d, 20, 15),
      };
      await NotificationService.instance.schedulePrayerNotifications(
        [day(10), day(11)],
        azanEnabled: true,
        ianaTimezone: 'Africa/Cairo',
        requestPermission: false,
        requireOnboardingGate: true,
        tombstoneCapture: capture,
        nowOverride: tz.TZDateTime(loc, 2027, 1, 10),
        policyOverride: const NotificationHorizonPolicy(
          atTimeDays: 2,
          preAlertDays: 2,
        ),
      );
      // Exactly one entry scheduled before the gate closed, and
      // it was self-cancelled: nothing left ringing after delete.
      expect(scheduled.length, 1);
      expect(cancelled, contains(scheduled.single));
      expect(pending, isEmpty);
      await prefs.reload();
      expect(prefs.getString('scheduled_notification_signatures_v1'), isNull);
    });
  });
}

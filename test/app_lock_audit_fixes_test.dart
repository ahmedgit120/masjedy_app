import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/data_epoch.dart';
import 'package:mosques_app/core/services/home_widget_service.dart';
import 'package:mosques_app/core/services/initialization_guard.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

/// Regression tests for the 2026-12-26 iOS pre-build audit,
/// Dart/Android Critical+High scope. Android native behavior
/// has no Kotlin unit harness in this repo, so those scenarios
/// are pinned as source contracts (same approach as
/// timezone_receiver_contract_test.dart); Dart behavior is
/// exercised for real through the method channel.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/app_lock_audit');
  final calls = <MethodCall>[];

  void mockChannel([Future<Object?> Function(MethodCall)? handler]) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (handler != null) return handler(call);
          return switch (call.method) {
            'clearAll' => true,
            'listApps' => [
              {
                'packageName': 'com.alpha.app',
                'label': 'Alpha',
                'isSystem': false,
              },
            ],
            'presentAppPicker' => 1,
            'requestScreenTimeAuthorization' => true,
            _ => null,
          };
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

  Future<void> seedPlace() async {
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      BackgroundRescheduleService.prefsLat: 30.0444,
      BackgroundRescheduleService.prefsLng: 31.2357,
      // Manually picked city: never stale for full sync.
      BackgroundRescheduleService.prefsLocationManual: true,
      TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
      LocationUtils.countryCodePrefsKey: 'EG',
      LocationUtils.anchorLatPrefsKey: 30.0444,
      LocationUtils.anchorLngPrefsKey: 31.2357,
    });
    PrayerSettingsService.invalidateCache();
  }

  group('empty prayer selection = no lock (Critical)', () {
    test('settings-only sync forces provided-empty windows', () async {
      final service = AppLockService(channel: channel);
      await service.syncSchedule(
        settings: const AppLockSettings(enabled: true, includedPrayers: {}),
        windows: null,
      );
      final args = argsOf(calls.single);
      expect(args['includedPrayers'], isEmpty);
      expect(args['includedPrayersProvided'], isTrue);
      expect(args['windowsProvided'], isTrue);
      expect(args['windows'], isEmpty);
      expect(args['enabled'], isTrue);
    });

    test('prayer-day sync with deselect-all sends no windows', () async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      await AppLockStore.save(
        const AppLockSettings(enabled: true, includedPrayers: {}),
      );
      Map<String, DateTime> day(int d) => {
        'Fajr': DateTime(2026, 12, d, 5, 16),
        'Dhuhr': DateTime(2026, 12, d, 11, 49),
        'Asr': DateTime(2026, 12, d, 14, 39),
        'Maghrib': DateTime(2026, 12, d, 16, 57),
        'Isha': DateTime(2026, 12, d, 18, 20),
      };
      await AppLockService.syncFromPrayerDays([
        day(26),
        day(27),
      ], service: AppLockService(channel: channel));
      final args = argsOf(calls.single);
      expect(args['windowsProvided'], isTrue);
      expect(args['windows'], isEmpty);
    });

    test('disabled sync keeps stored windows for re-enable', () async {
      SharedPreferences.setMockInitialValues({'onboarding_done': true});
      await AppLockStore.save(const AppLockSettings(enabled: false));
      await AppLockService.syncFromPrayerDays([
        {'Fajr': DateTime(2026, 12, 26, 5, 16)},
      ], service: AppLockService(channel: channel));
      final args = argsOf(calls.single);
      expect(args['enabled'], isFalse);
      // Settings-only: native disarms but does not wipe windows,
      // so re-enable can re-arm (first-enable bug, half 1).
      expect(args['windowsProvided'], isFalse);
    });
  });

  group('full sync on enable/picker/grant (High)', () {
    test('syncFullFromCache sends the full horizon provided', () async {
      await seedPlace();
      final ok = await AppLockService.syncFullFromCache(
        const AppLockSettings(
          enabled: true,
          selectedPackages: {'com.alpha.app'},
        ),
        service: AppLockService(channel: channel),
      );
      expect(ok, isTrue);
      final args = argsOf(calls.single);
      expect(args['windowsProvided'], isTrue);
      // 60-day lock horizon x 5 prayers (Ahmed 2027-01-02).
      expect((args['windows'] as List).length, 300);
      expect((args['prayerTimes'] as Map)['fajr'], isNot('--:--'));
      expect(args['prayerTimesProvided'], isTrue);
    });

    test('syncFullFromCache without a cached place falls back '
        'to settings-only', () async {
      SharedPreferences.setMockInitialValues({});
      PrayerSettingsService.invalidateCache();
      final ok = await AppLockService.syncFullFromCache(
        const AppLockSettings(enabled: true),
        service: AppLockService(channel: channel),
      );
      expect(ok, isFalse);
      expect(argsOf(calls.single)['windowsProvided'], isFalse);
    });

    test('screen wires full sync into enable, picker save, '
        'iOS picker and grant transition', () {
      final screen = File(
        'lib/features/app_lock/app_lock_screen.dart',
      ).readAsStringSync();
      // Enable/re-enable.
      expect(
        screen,
        contains(
          '_update(settings.copyWith(enabled: value), '
          'fullSync: value)',
        ),
      );
      // Android picker save + duration + prayer selection.
      expect(screen, contains('fullSync: true'));
      // iOS picker + authorization grant transition.
      expect(
        'syncFullFromCache'.allMatches(screen).length,
        greaterThanOrEqualTo(3),
      );
      expect(
        screen,
        contains('!wasReady || wasExactAlarm != status.exactAlarm'),
      );
    });
  });

  group('delete-my-data resurrection: epoch + quiesce (High)', () {
    test('stale-epoch sync never reaches the channel', () async {
      final service = AppLockService(channel: channel);
      final epoch = DataEpoch.current;
      DataEpoch.bump(); // delete landed
      await service.syncSchedule(
        settings: const AppLockSettings(enabled: true),
        windows: const [],
        epoch: epoch,
      );
      expect(calls, isEmpty);
    });

    test('clearAll quiesces in-flight sync and drops queued '
        'pre-delete sync', () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      var syncCount = 0;
      mockChannel((call) async {
        if (call.method == 'syncSchedule') {
          syncCount++;
          if (syncCount == 1) {
            entered.complete();
            await release.future;
          }
        }
        return call.method == 'clearAll' ? true : null;
      });
      final service = AppLockService(channel: channel);
      final first = service.syncSchedule(
        settings: const AppLockSettings(enabled: true),
        windows: const [],
      );
      await entered.future; // first sync in flight
      final queued = service.syncSchedule(
        settings: const AppLockSettings(enabled: true),
        windows: const [],
      );
      final clear = service.clearAll();
      release.complete();
      await Future.wait([first, queued]);
      expect(await clear, isTrue);
      // In-flight sync landed BEFORE the clear; the queued
      // pre-delete sync was dropped, not resurrected after it.
      expect(calls.map((c) => c.method), ['syncSchedule', 'clearAll']);
    });

    test('background sync is gated by the onboarding tombstone', () async {
      SharedPreferences.setMockInitialValues({}); // deleted
      await AppLockStore.save(const AppLockSettings(enabled: true));
      await AppLockService.syncFromPrayerDays(
        [
          {'Fajr': DateTime(2026, 12, 26, 5, 16)},
        ],
        service: AppLockService(channel: channel),
        requireOnboardingGate: true,
      );
      expect(calls, isEmpty);
    });

    test('widget publish respects epoch and onboarding gate', () async {
      final day = {
        'Fajr': DateTime(2026, 12, 26, 5, 16),
        'Sunrise': DateTime(2026, 12, 26, 6, 40),
        'Dhuhr': DateTime(2026, 12, 26, 11, 49),
        'Asr': DateTime(2026, 12, 26, 14, 39),
        'Maghrib': DateTime(2026, 12, 26, 16, 57),
        'Isha': DateTime(2026, 12, 26, 18, 20),
      };
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      // Cross-isolate tombstone: onboarding wiped by delete.
      expect(
        await HomeWidgetService.publish(
          [day],
          languageCode: 'en',
          ianaTimezone: 'Africa/Cairo',
          prefsOverride: prefs,
          requireOnboardingGate: true,
        ),
        isFalse,
      );
      expect(prefs.getString(HomeWidgetService.payloadKey), isNull);
      // Stale epoch (foreground delete race).
      final epoch = DataEpoch.current;
      DataEpoch.bump();
      expect(
        await HomeWidgetService.publish(
          [day],
          languageCode: 'en',
          ianaTimezone: 'Africa/Cairo',
          prefsOverride: prefs,
          epoch: epoch,
        ),
        isFalse,
      );
      expect(prefs.getString(HomeWidgetService.payloadKey), isNull);
    });
  });

  group('test lock isolation + status (High)', () {
    test('startTestLock asks native for an isolated test', () async {
      await AppLockService(channel: channel).startTestLock(1);
      final args = argsOf(calls.single);
      expect(calls.single.method, 'startTestLock');
      expect(args['isolated'], isTrue);
      expect(args['minutes'], 1);
    });

    test('status parses the real iOS payload (testLockActive, '
        'unsupported_ios, no supported key)', () async {
      mockChannel(
        (call) async => {
          'platform': 'ios',
          'usageAccess': false,
          'overlay': false,
          'screenTimeAuthorized': false,
          'screenTimeAuthorization': 'unsupported',
          'selectedCount': 0,
          'lockActive': false,
          'testLockActive': true,
          'armedUntilEpoch': 0,
          'lastError': 'unsupported_ios',
        },
      );
      final status = await AppLockService(channel: channel).status();
      expect(status.supported, isFalse);
      expect(status.isUnsupportedOs, isTrue);
      expect(status.ready, isFalse);
      expect(status.testActive, isTrue);
      expect(status.testLockActive, isTrue);
      expect(status.lastError, 'unsupported_ios');
    });
  });

  group('background scheduling Dart side (High)', () {
    late WorkmanagerPlatform original;
    late _FakeWorkmanager fake;
    setUp(() {
      original = WorkmanagerPlatform.instance;
      fake = _FakeWorkmanager();
      WorkmanagerPlatform.instance = fake;
      InitializationGuard.resetAll();
    });
    tearDown(() {
      WorkmanagerPlatform.instance = original;
      InitializationGuard.resetAll();
    });

    test('iOS registers BGProcessing (not immediate one-off); '
        'periodic delayed', () async {
      await BackgroundRescheduleService.registerTasks(isIOS: true);
      expect(fake.oneOff, isEmpty);
      expect(fake.processing.single['initialDelay'], const Duration(hours: 6));
      expect(fake.periodic.single['initialDelay'], const Duration(hours: 6));
    });

    test('Android keeps delayed one-off + delayed periodic', () async {
      await BackgroundRescheduleService.registerTasks(isIOS: false);
      expect(fake.oneOff.single['initialDelay'], const Duration(minutes: 1));
      expect(fake.processing, isEmpty);
      expect(fake.periodic.single['initialDelay'], const Duration(hours: 6));
    });
  });

  group('privacy + unsupported copy', () {
    test('both locales disclose app lock and iOS 16 requirement', () {
      for (final locale in ['en', 'ar']) {
        final data =
            jsonDecode(
                  File('assets/translations/$locale.json').readAsStringSync(),
                )
                as Map<String, dynamic>;
        expect(data['privacy_bullet_app_lock'], isNotNull, reason: locale);
        expect(
          data['privacy_bullet_app_lock_usage'],
          isNotNull,
          reason: locale,
        );
        expect(
          (data['app_lock_unsupported_ios'] as String),
          isNotEmpty,
          reason: locale,
        );
        for (final key in [
          'app_lock_error_exact_alarm_denied',
          'app_lock_error_fgs_start_failed',
          'app_lock_error_overlay_failed',
          'app_lock_error_unsupported_os',
        ]) {
          expect(data[key], isNotNull, reason: '$locale $key');
        }
      }
      final en =
          jsonDecode(File('assets/translations/en.json').readAsStringSync())
              as Map<String, dynamic>;
      expect(en['privacy_bullet_app_lock_usage'], contains('Usage Access'));
      expect(en['privacy_bullet_app_lock_usage'], contains('Screen Time'));
      final privacy = File(
        'lib/features/more/views/privacy_policy_screen.dart',
      ).readAsStringSync();
      expect(privacy, contains('privacy_bullet_app_lock'));
      expect(privacy, contains('privacy_bullet_app_lock_usage'));
    });
  });

  group('Android native contracts (source-pinned)', () {
    final kotlin = File(
      'android/app/src/main/kotlin/com/masjedy/app/'
      'applock/AppLock.kt',
    ).readAsStringSync();
    final main = File(
      'android/app/src/main/kotlin/com/masjedy/app/'
      'MainActivity.kt',
    ).readAsStringSync();

    test('empty included prayers persist; deselect-all disarms', () {
      expect(kotlin, contains('if (includedPrayersProvided)'));
      expect(kotlin, isNot(contains('if (includedPrayers.isNotEmpty())')));
      expect(kotlin, contains('isPrayerIncluded'));
      // Active real lock lifted when no current effective window.
      expect(kotlin, contains('deselect-all'));
    });

    test('test lock snapshots/restores and uses a neutral label', () {
      expect(kotlin, contains('KEY_SAVED_BYPASS_KIND'));
      expect(kotlin, contains('startLock(context, end, "test", now)'));
      expect(kotlin, isNot(contains('startLock(context, end, "asr"')));
      expect(kotlin, contains('Restore the real window'));
      expect(kotlin, contains('Test isolation: a sync during a test'));
    });

    test('duration extension extends prayed/emergency bypass; '
        'stale bypass cannot clear a new window', () {
      expect(kotlin, contains('KEY_BYPASS_KIND'));
      expect(kotlin, contains('bypassKind == "prayed"'));
      expect(kotlin, contains('activeWindowFresh'));
      expect(kotlin, contains('window == activeStartMs(context)'));
    });

    test('FGS/overlay/alarm failures caught and in status', () {
      expect(kotlin, contains('"fgs_start_failed"'));
      expect(kotlin, contains('"overlay_failed"'));
      expect(kotlin, contains('"exact_alarm_denied"'));
      expect(kotlin, contains('notifyLockFailure'));
      expect(main, contains('"lastError" to AppLockManager.lastError'));
      expect(main, contains('"exactAlarm"'));
      expect(main, contains('"testActive"'));
    });

    test('delayed/stale alarms verify effective windows', () {
      // Start-alarm extras are a hint only: handleStartAlarm must
      // verify against effectiveWindows() before locking, and a
      // late/duplicate alarm must preserve a prayed bypass.
      expect(kotlin, contains('fun handleStartAlarm'));
      expect(kotlin, contains('effectiveWindows(context)'));
      expect(kotlin, contains('Stale stop from before a duration'));
    });

    test('clearAll commits and reports the real result', () {
      expect(kotlin, contains('edit().clear().commit()'));
      expect(main, contains('result.success(AppLockManager.clearAll'));
    });
  });

  group('settings screen behavior', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();
    });

    testWidgets('enable sends full sync; picker save re-syncs full', (
      tester,
    ) async {
      await seedPlace();
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('ar')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('en'),
          child: Builder(
            builder: (context) => ScreenUtilInit(
              designSize: const Size(390, 911),
              builder: (context, _) => MaterialApp(
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                localizationsDelegates: context.localizationDelegates,
                home: AppLockScreen(
                  initialSettings: const AppLockSettings(
                    enabled: false,
                    selectedPackages: {'com.alpha.app'},
                  ),
                  initialStatus: const AppLockStatus(
                    platform: 'android',
                    usageAccess: true,
                    overlay: true,
                    selectedCount: 1,
                  ),
                  service: AppLockService(channel: channel),
                  onSave: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 25 && find.byType(Switch).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(Switch), findsOneWidget);
      // First enable: FULL sync (provided windows), not the
      // settings-only sync that armed nothing.
      await tester.tap(find.byType(Switch));
      for (var i = 0; i < 25 && calls.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      final enableSync = calls.lastWhere((c) => c.method == 'syncSchedule');
      expect(argsOf(enableSync)['enabled'], isTrue);
      expect(argsOf(enableSync)['windowsProvided'], isTrue);
      expect((argsOf(enableSync)['windows'] as List).length, 300);

      // Picker save: another full sync reaches native at once.
      calls.clear();
      final choose = find.text('Choose apps');
      await tester.scrollUntilVisible(
        choose,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(choose);
      await tester.pump(const Duration(milliseconds: 300));
      final chooseRect = tester.getRect(choose);
      expect(chooseRect.top, greaterThanOrEqualTo(0));
      expect(chooseRect.bottom, lessThanOrEqualTo(844));
      await tester.tap(choose);
      final save = find.text('Save selection');
      for (var i = 0; i < 25 && save.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(save, findsOneWidget);
      // Let the sheet finish sliding in before tapping Save.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(save);
      for (
        var i = 0;
        i < 25 && !calls.any((c) => c.method == 'syncSchedule');
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        calls.map((c) => c.method),
        contains('syncSchedule'),
        reason: 'calls: ${calls.map((c) => c.method).toList()}',
      );
      final pickerSync = calls.lastWhere((c) => c.method == 'syncSchedule');
      expect(argsOf(pickerSync)['windowsProvided'], isTrue);
      expect((argsOf(pickerSync)['windows'] as List).length, 300);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeWorkmanager extends WorkmanagerPlatform {
  final oneOff = <Map<String, Object?>>[];
  final periodic = <Map<String, Object?>>[];
  final processing = <Map<String, Object?>>[];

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
    oneOff.add({'uniqueName': uniqueName, 'initialDelay': initialDelay});
  }

  @override
  Future<void> registerProcessingTask(
    String uniqueName,
    String taskName, {
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
  }) async {
    processing.add({'uniqueName': uniqueName, 'initialDelay': initialDelay});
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
    periodic.add({
      'uniqueName': uniqueName,
      'frequency': frequency,
      'initialDelay': initialDelay,
    });
  }
}

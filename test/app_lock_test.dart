import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_flow_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppLockSettings', () {
    test('defaults: disabled, 15 minutes, all five prayers', () {
      const settings = AppLockSettings();
      expect(settings.enabled, isFalse);
      expect(settings.durationMinutes, 15);
      expect(settings.includedPrayers, kAppLockPrayers.toSet());
      expect(settings.selectedPackages, isEmpty);
      expect(settings.theme, 'classic');
    });

    test('round-trips through JSON', () {
      const settings = AppLockSettings(
        enabled: true,
        durationMinutes: 30,
        includedPrayers: {'fajr', 'isha'},
        selectedPackages: {'com.example.social', 'com.example.video'},
        theme: 'horizon',
      );
      final restored = AppLockSettings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>,
      );
      expect(restored.enabled, isTrue);
      expect(restored.durationMinutes, 30);
      expect(restored.includedPrayers, {'fajr', 'isha'});
      expect(restored.selectedPackages, {
        'com.example.social',
        'com.example.video',
      });
      expect(restored.theme, 'horizon');
    });

    test('invalid duration falls back to 15, unknown prayers dropped', () {
      final settings = AppLockSettings.fromJson({
        'enabled': true,
        'durationMinutes': 7,
        'includedPrayers': ['fajr', 'sunrise', 'nope'],
        'selectedPackages': ['a.b', 42],
        'theme': 'neon',
      });
      expect(settings.durationMinutes, 15);
      expect(settings.includedPrayers, {'fajr'});
      expect(settings.selectedPackages, {'a.b'});
      expect(settings.theme, 'classic');
    });

    test('store persists and reloads', () async {
      SharedPreferences.setMockInitialValues({});
      await AppLockStore.save(
        const AppLockSettings(
          enabled: true,
          durationMinutes: 45,
          selectedPackages: {'com.example.game'},
        ),
      );
      final loaded = await AppLockStore.load();
      expect(loaded.enabled, isTrue);
      expect(loaded.durationMinutes, 45);
      expect(loaded.selectedPackages, {'com.example.game'});
    });
  });

  group('buildAppLockWindows', () {
    final day = DateTime(2026, 12, 26);
    Map<String, DateTime> instants() => {
      'fajr': day.add(const Duration(hours: 5, minutes: 15)),
      'sunrise': day.add(const Duration(hours: 6, minutes: 40)),
      'dhuhr': day.add(const Duration(hours: 11, minutes: 48)),
      'asr': day.add(const Duration(hours: 14, minutes: 38)),
      'maghrib': day.add(const Duration(hours: 16, minutes: 56)),
      'isha': day.add(const Duration(hours: 18, minutes: 19)),
    };

    test('15-minute windows for included prayers only, sorted', () {
      final windows = buildAppLockWindows(
        prayerInstants: instants(),
        includedPrayers: {'isha', 'fajr', 'maghrib'},
        durationMinutes: 15,
      );
      expect(windows.map((w) => w.prayer), ['fajr', 'maghrib', 'isha']);
      for (final window in windows) {
        expect(
          window.end.difference(window.start),
          const Duration(minutes: 15),
        );
      }
      expect(windows.first.start, instants()['fajr']);
    });

    test('user-changed duration is honored; sunrise never locks', () {
      final windows = buildAppLockWindows(
        prayerInstants: instants(),
        includedPrayers: {...kAppLockPrayers, 'sunrise'},
        durationMinutes: 60,
      );
      expect(windows, hasLength(5));
      expect(windows.any((w) => w.prayer == 'sunrise'), isFalse);
      expect(
        windows.every(
          (w) => w.end.difference(w.start) == const Duration(minutes: 60),
        ),
        isTrue,
      );
    });

    test('missing instants are skipped, invalid duration -> 15', () {
      final windows = buildAppLockWindows(
        prayerInstants: {'fajr': instants()['fajr']!},
        includedPrayers: kAppLockPrayers.toSet(),
        durationMinutes: 999,
      );
      expect(windows, hasLength(1));
      expect(
        windows.single.end.difference(windows.single.start),
        const Duration(minutes: 15),
      );
    });
  });

  group('AppLockService channel', () {
    const channel = MethodChannel('test/app_lock');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            switch (call.method) {
              case 'status':
                return {
                  'platform': 'android',
                  'usageAccess': true,
                  'overlay': false,
                  'screenTimeAuthorized': false,
                  'selectedCount': 3,
                  'lockActive': false,
                };
              case 'listApps':
                return [
                  {
                    'packageName': 'com.zeta.app',
                    'label': 'Zeta',
                    'isSystem': false,
                  },
                  {
                    'packageName': 'com.alpha.app',
                    'label': 'Alpha',
                    'isSystem': true,
                  },
                  {'label': 'broken'},
                ];
              case 'presentAppPicker':
                return 4;
              case 'requestScreenTimeAuthorization':
                return true;
              case 'clearAll':
                return true;
              default:
                return null;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('status parses and readiness needs both Android grants', () async {
      final service = AppLockService(channel: channel);
      final status = await service.status();
      expect(status.isAndroid, isTrue);
      expect(status.usageAccess, isTrue);
      expect(status.ready, isFalse);
    });

    test('listApps sorts by label and drops malformed entries', () async {
      final service = AppLockService(channel: channel);
      final apps = await service.listApps();
      expect(apps.map((a) => a.label), ['Alpha', 'Zeta']);
      expect(apps.first.isSystem, isTrue);
    });

    test('flow actions hit the channel', () async {
      final service = AppLockService(channel: channel);
      await service.prayed();
      await service.remindLater();
      await service.emergencyOpen();
      expect(calls.map((c) => c.method), [
        'prayed',
        'remindLater',
        'emergencyOpen',
      ]);
    });

    test('syncSchedule sends settings and windows', () async {
      final service = AppLockService(channel: channel);
      final start = DateTime(2026, 12, 26, 16, 56);
      await service.syncSchedule(
        settings: const AppLockSettings(
          enabled: true,
          durationMinutes: 15,
          selectedPackages: {'com.alpha.app'},
          theme: 'tasbih',
        ),
        prayerTimes: const {'asr': '14:38', 'maghrib': '16:56'},
        windows: [
          AppLockWindow(
            prayer: 'maghrib',
            start: start,
            end: start.add(const Duration(minutes: 15)),
          ),
        ],
      );
      final call = calls.single;
      expect(call.method, 'syncSchedule');
      final args = call.arguments as Map;
      expect(args['enabled'], isTrue);
      expect(args['durationMinutes'], 15);
      expect(args['selectedPackages'], ['com.alpha.app']);
      expect(args['theme'], 'tasbih');
      expect(args['windowsProvided'], isTrue);
      expect(
        (args['includedPrayers'] as List).toSet(),
        kAppLockPrayers.toSet(),
      );
      expect((args['prayerTimes'] as Map)['asr'], '14:38');
      final windows = args['windows'] as List;
      expect((windows.single as Map)['prayer'], 'maghrib');
      expect(
        (windows.single as Map)['endMs'] - (windows.single as Map)['startMs'],
        15 * 60 * 1000,
      );
    });
  });

  group('simplified lock flow (Ahmed 2026-12-26)', () {
    final now = DateTime(2026, 12, 26, 14, 40);
    final end = DateTime(2026, 12, 26, 14, 53);

    test('prayed opens Masjedy, unlocks to window end, no relock', () {
      final d = resolveAppLockFlow(
        action: AppLockFlowAction.prayed,
        now: now,
        windowEnd: end,
      );
      expect(d.opensMasjedy, isTrue);
      expect(d.unlockUntil, end);
      expect(d.relocksAt, isNull);
    });

    test('remind later opens 5 minutes then relocks and repeats', () {
      final first = resolveAppLockFlow(
        action: AppLockFlowAction.remindLater,
        now: now,
        windowEnd: end,
      );
      expect(first.opensMasjedy, isFalse);
      expect(first.unlockUntil, now.add(const Duration(minutes: 5)));
      expect(first.relocksAt, first.unlockUntil);
      // Same screen again after relock: another 5 minutes.
      final second = resolveAppLockFlow(
        action: AppLockFlowAction.remindLater,
        now: first.relocksAt!,
        windowEnd: end,
      );
      expect(second.unlockUntil, now.add(const Duration(minutes: 10)));
      expect(second.relocksAt, second.unlockUntil);
    });

    test('remind later near window end is capped, no relock', () {
      final d = resolveAppLockFlow(
        action: AppLockFlowAction.remindLater,
        now: end.subtract(const Duration(minutes: 2)),
        windowEnd: end,
      );
      expect(d.unlockUntil, end);
      expect(d.relocksAt, isNull);
    });

    test('emergency unlocks in place to window end', () {
      final d = resolveAppLockFlow(
        action: AppLockFlowAction.emergency,
        now: now,
        windowEnd: end,
      );
      expect(d.opensMasjedy, isFalse);
      expect(d.unlockUntil, end);
      expect(d.relocksAt, isNull);
    });
  });

  group('QA-C14 overlapping windows', () {
    test('60-min Maghrib window caps at Isha, Isha keeps full hour', () {
      final day = DateTime(2026, 12, 26);
      final windows = buildAppLockWindows(
        prayerInstants: {
          'maghrib': day.add(const Duration(hours: 16, minutes: 56)),
          'isha': day.add(const Duration(hours: 17, minutes: 40)),
        },
        includedPrayers: {'maghrib', 'isha'},
        durationMinutes: 60,
      );
      expect(windows, hasLength(2));
      expect(windows[0].prayer, 'maghrib');
      expect(windows[0].end, windows[1].start);
      expect(
        windows[1].end.difference(windows[1].start),
        const Duration(minutes: 60),
      );
    });

    test('same-minute prayers: empty window dropped, later wins', () {
      final at = DateTime(2026, 6, 21, 0, 27);
      final windows = capAppLockWindows([
        AppLockWindow(
          prayer: 'maghrib',
          start: at,
          end: at.add(const Duration(minutes: 15)),
        ),
        AppLockWindow(
          prayer: 'isha',
          start: at,
          end: at.add(const Duration(minutes: 15)),
        ),
      ]);
      expect(windows, hasLength(1));
      expect(windows.single.prayer, 'isha');
    });
  });

  group('QA-C17 config issues', () {
    test('nothing configured reports every issue', () {
      expect(
        appLockConfigIssues(
          selectedCount: 0,
          includedPrayers: const {},
          platformReady: false,
        ),
        AppLockConfigIssue.values,
      );
    });

    test('fully configured reports none', () {
      expect(
        appLockConfigIssues(
          selectedCount: 3,
          includedPrayers: const {'fajr'},
          platformReady: true,
        ),
        isEmpty,
      );
    });
  });

  group('QA-C2/C6 sync contract + clear', () {
    const channel = MethodChannel('test/app_lock_qa');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'clearAll' ? true : null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('settings-only sync sends windowsProvided=false', () async {
      final service = AppLockService(channel: channel);
      await service.syncSchedule(
        settings: const AppLockSettings(
          enabled: true,
          durationMinutes: 30,
          includedPrayers: {'fajr', 'isha'},
        ),
        windows: null,
      );
      final args = calls.single.arguments as Map;
      expect(args['windowsProvided'], isFalse);
      expect(args['durationMinutes'], 30);
      expect((args['includedPrayers'] as List).toSet(), {'fajr', 'isha'});
    });

    test('replace-empty sync disarms but keeps enabled flag', () async {
      final service = AppLockService(channel: channel);
      await service.syncSchedule(
        settings: const AppLockSettings(enabled: true),
        windows: const [],
      );
      final args = calls.single.arguments as Map;
      expect(args['windowsProvided'], isTrue);
      expect(args['windows'], isEmpty);
      expect(args['enabled'], isTrue);
    });

    test('clearAll hits native and reports confirmation', () async {
      final service = AppLockService(channel: channel);
      expect(await service.clearAll(), isTrue);
      expect(calls.single.method, 'clearAll');
    });

    test('syncFromPrayerDays sends multi-day windows + real times', () async {
      SharedPreferences.setMockInitialValues({});
      await AppLockStore.save(
        const AppLockSettings(enabled: true, durationMinutes: 15),
      );
      final service = AppLockService(channel: channel);
      Map<String, DateTime> day(int d) => {
        'Fajr': DateTime(2026, 12, d, 5, 16),
        'Sunrise': DateTime(2026, 12, d, 6, 40),
        'Dhuhr': DateTime(2026, 12, d, 11, 49),
        'Asr': DateTime(2026, 12, d, 14, 39),
        'Maghrib': DateTime(2026, 12, d, 16, 57),
        'Isha': DateTime(2026, 12, d, 18, 20),
      };
      await AppLockService.syncFromPrayerDays([
        day(26),
        day(27),
        day(28),
      ], service: service);
      final args = calls.single.arguments as Map;
      expect(args['windowsProvided'], isTrue);
      // 3 days x 5 prayers, sunrise excluded.
      expect((args['windows'] as List), hasLength(15));
      expect((args['prayerTimes'] as Map)['fajr'], '05:16');
      expect((args['prayerTimes'] as Map)['isha'], '18:20');
    });

    test('delete-my-data reports app-lock clear failure (QA-C2)', () async {
      SharedPreferences.setMockInitialValues({});
      final result = await DeleteMyDataService.deleteAll(
        cancelNotifications: () async => true,
        cancelBackgroundTasks: () async => true,
        clearImageCache: () async {},
        clearWidgetPayload: () async {},
        clearAppLock: () async => false,
        shareTempRoot: null,
        shareCacheRoot: null,
      );
      expect(result.appLockCleared, isFalse);
      expect(result.isComplete, isFalse);
      expect(result.failedSteps, contains('appLock'));
    });
  });

  group('QA-C10/C11/C21 flow screen', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();
    });

    testWidgets('real times, live countdown, emergency reachable in '
        'landscape at 2x text scale', (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final start = DateTime(2026, 12, 26, 14, 39);
      var done = false;
      const flowChannel = MethodChannel('test/app_lock_flow');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(flowChannel, (call) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(flowChannel, null);
      });
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('ar')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('en'),
          child: Builder(
            builder: (context) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: AppLockFlowScreen(
                theme: 'today',
                prayer: 'asr',
                remaining: '99:99',
                prayerTimes: const {
                  'fajr': '05:16',
                  'dhuhr': '11:49',
                  'asr': '14:39',
                  'maghrib': '16:57',
                  'isha': '18:20',
                },
                windowStart: start,
                windowEnd: start.add(const Duration(minutes: 15)),
                now: () => start.add(const Duration(minutes: 3)),
                service: AppLockService(channel: flowChannel),
                onDone: () => done = true,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      // Real times, not the old hard-coded samples.
      expect(find.text('05:16'), findsWidgets);
      expect(find.text('05:15'), findsNothing);
      expect(find.text('18:19'), findsNothing);
      // Countdown computed from window end (15 - 3 = 12:00),
      // not the static placeholder.
      expect(find.textContaining('12:00'), findsWidgets);
      expect(find.textContaining('99:99'), findsNothing);
      // Emergency text is on-screen and tappable even in
      // landscape at 2x text scale.
      final emergency = find.byKey(const ValueKey('app-lock-emergency-text'));
      expect(emergency, findsOneWidget);
      final rect = tester.getRect(emergency);
      expect(rect.bottom, lessThanOrEqualTo(360));
      expect(rect.top, greaterThanOrEqualTo(0));
      await tester.tap(emergency);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(done, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}

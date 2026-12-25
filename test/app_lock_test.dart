import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
    });

    test('round-trips through JSON', () {
      const settings = AppLockSettings(
        enabled: true,
        durationMinutes: 30,
        includedPrayers: {'fajr', 'isha'},
        selectedPackages: {'com.example.social', 'com.example.video'},
      );
      final restored = AppLockSettings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>,
      );
      expect(restored.enabled, isTrue);
      expect(restored.durationMinutes, 30);
      expect(restored.includedPrayers, {'fajr', 'isha'});
      expect(
        restored.selectedPackages,
        {'com.example.social', 'com.example.video'},
      );
    });

    test('invalid duration falls back to 15, unknown prayers dropped', () {
      final settings = AppLockSettings.fromJson({
        'enabled': true,
        'durationMinutes': 7,
        'includedPrayers': ['fajr', 'sunrise', 'nope'],
        'selectedPackages': ['a.b', 42],
      });
      expect(settings.durationMinutes, 15);
      expect(settings.includedPrayers, {'fajr'});
      expect(settings.selectedPackages, {'a.b'});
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
        expect(window.end.difference(window.start),
            const Duration(minutes: 15));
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
      expect(windows.single.end.difference(windows.single.start),
          const Duration(minutes: 15));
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

    test('syncSchedule sends settings and windows', () async {
      final service = AppLockService(channel: channel);
      final start = DateTime(2026, 12, 26, 16, 56);
      await service.syncSchedule(
        settings: const AppLockSettings(
          enabled: true,
          durationMinutes: 15,
          selectedPackages: {'com.alpha.app'},
        ),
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
      final windows = args['windows'] as List;
      expect((windows.single as Map)['prayer'], 'maghrib');
      expect(
        (windows.single as Map)['endMs'] - (windows.single as Map)['startMs'],
        15 * 60 * 1000,
      );
    });
  });
}

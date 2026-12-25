import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/home_widget_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase 9 home widgets: payload contract shared by Dart, the
/// Android providers and the iOS WidgetKit extension, plus
/// source-level contract checks for the native sides (no device /
/// no Mac here — see docs/phase9-widgets.md for what is unverified).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, DateTime> day(DateTime base) => {
    'Isha': base.add(const Duration(hours: 14)),
    'Fajr': base,
    'Maghrib': base.add(const Duration(hours: 12)),
    'Sunrise': base.add(const Duration(hours: 2)),
    'Asr': base.add(const Duration(hours: 10)),
    'Dhuhr': base.add(const Duration(hours: 7)),
  };

  final base = DateTime.utc(2026, 12, 24, 2, 30); // Fajr instant

  group('payload build/parse', () {
    test('canonical order, max 30 days, language/timezone carried', () {
      final payload = HomeWidgetService.buildPayload(
        [for (var i = 0; i < 35; i++) day(base.add(Duration(days: i)))],
        languageCode: 'ar',
        ianaTimezone: 'Africa/Cairo',
        updatedAt: base,
      )!;
      expect(payload['v'], 1);
      expect(payload['language'], 'ar');
      expect(payload['timezone'], 'Africa/Cairo');
      final days = payload['days'] as List;
      expect(days, hasLength(30));
      final names = [
        for (final p in (days.first as Map)['prayers'] as List)
          (p as Map)['name'],
      ];
      expect(names, ['Fajr', 'Sunrise', 'Dhuhr', 'Asr', 'Maghrib', 'Isha']);
      // Round-trips through the parser native code mirrors.
      expect(HomeWidgetService.parsePayload(jsonEncode(payload)), isNotNull);
      // 30-day payload stays small enough for prefs/App Group.
      expect(jsonEncode(payload).length, lessThan(16 * 1024));
    });

    test('incomplete/empty days never blank a working widget', () {
      expect(
        HomeWidgetService.buildPayload(
          [
            {'Fajr': base},
          ],
          languageCode: 'en',
          ianaTimezone: null,
          updatedAt: base,
        ),
        isNull,
      );
      expect(
        HomeWidgetService.buildPayload(
          const [],
          languageCode: 'en',
          ianaTimezone: null,
          updatedAt: base,
        ),
        isNull,
      );
      // A complete later day survives an incomplete first day.
      final payload = HomeWidgetService.buildPayload(
        [
          {'Fajr': base},
          day(base.add(const Duration(days: 1))),
        ],
        languageCode: 'fr', // anything non-ar falls back to en
        ianaTimezone: null,
        updatedAt: base,
      )!;
      expect(payload['language'], 'en');
      expect(payload['timezone'], '');
      expect(payload['days'], hasLength(1));
    });

    test('corrupt payloads parse to null, never throw', () {
      for (final raw in [
        null,
        '',
        'not json',
        '{"v":2,"days":[]}',
        '{"v":1,"days":[]}',
        '{"v":1,"days":[{"prayers":[{"name":"Fajr"}]}]}',
        '{"v":1,"days":[{"prayers":[{"name":1,"epochMs":2}]}]}',
        '[]',
      ]) {
        expect(HomeWidgetService.parsePayload(raw), isNull, reason: '$raw');
      }
    });

    test('nextPrayer rolls across midnight and exhausts honestly', () {
      final payload = HomeWidgetService.buildPayload(
        [day(base), day(base.add(const Duration(days: 1)))],
        languageCode: 'en',
        ianaTimezone: 'Africa/Cairo',
        updatedAt: base,
      )!;
      int ms(DateTime d) => d.millisecondsSinceEpoch;
      // Before Fajr -> Fajr; exactly at Fajr -> Sunrise (strictly after).
      expect(
        HomeWidgetService.nextPrayer(
          payload,
          ms(base.subtract(const Duration(minutes: 1))),
        )?.name,
        'Fajr',
      );
      expect(HomeWidgetService.nextPrayer(payload, ms(base))?.name, 'Sunrise');
      // After Isha -> tomorrow's Fajr.
      expect(
        HomeWidgetService.nextPrayer(
          payload,
          ms(base.add(const Duration(hours: 15))),
        )?.name,
        'Fajr',
      );
      // Payload exhausted -> null (stale/open-app state, no wrong time).
      expect(
        HomeWidgetService.nextPrayer(
          payload,
          ms(base.add(const Duration(days: 5))),
        ),
        isNull,
      );
    });

    test('localized names AR/EN', () {
      expect(HomeWidgetService.localizedName('Maghrib', 'ar'), 'المغرب');
      expect(HomeWidgetService.localizedName('Maghrib', 'en'), 'Maghrib');
    });
  });

  group('publish/clear', () {
    test('publish stores payload and invokes channel update', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final calls = <String>[];
      final ok = await HomeWidgetService.publish(
        [day(base)],
        languageCode: 'ar',
        ianaTimezone: 'Africa/Cairo',
        prefsOverride: prefs,
        channelOverride: (method, payload) async => calls.add(method),
      );
      expect(ok, isTrue);
      expect(calls, ['update']);
      final stored = HomeWidgetService.parsePayload(
        prefs.getString(HomeWidgetService.payloadKey),
      );
      expect(stored?['language'], 'ar');
    });

    test('publish with no complete day stores nothing, no channel', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var called = false;
      final ok = await HomeWidgetService.publish(
        const [],
        languageCode: 'en',
        ianaTimezone: null,
        prefsOverride: prefs,
        channelOverride: (m, p) async => called = true,
      );
      expect(ok, isFalse);
      expect(called, isFalse);
      expect(prefs.getString(HomeWidgetService.payloadKey), isNull);
    });

    test('clear removes payload and invokes channel clear', () async {
      SharedPreferences.setMockInitialValues({
        HomeWidgetService.payloadKey: '{"v":1}',
      });
      final prefs = await SharedPreferences.getInstance();
      final calls = <String>[];
      await HomeWidgetService.clear(
        prefsOverride: prefs,
        channelOverride: (method, payload) async => calls.add(method),
      );
      expect(prefs.getString(HomeWidgetService.payloadKey), isNull);
      expect(calls, ['clear']);
    });

    test('channel failure never breaks publish (background isolate)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final ok = await HomeWidgetService.publish(
        [day(base)],
        languageCode: 'en',
        ianaTimezone: null,
        prefsOverride: prefs,
        channelOverride: (m, p) async => throw StateError('no channel'),
      );
      expect(ok, isTrue);
      expect(prefs.getString(HomeWidgetService.payloadKey), isNotNull);
    });
  });

  group('native contract (source checks)', () {
    String read(String path) => File(path).readAsStringSync();

    test('Android providers, layouts, manifest, channel agree', () {
      final manifest = read('android/app/src/main/AndroidManifest.xml');
      expect(manifest, contains('NextPrayerWidgetProvider'));
      expect(manifest, contains('PrayerTimesWidgetProvider'));
      expect(manifest, contains('android.appwidget.action.APPWIDGET_UPDATE'));
      final data = read(
        'android/app/src/main/kotlin/com/example/mosques_app/widgets/'
        'PrayerWidgetData.kt',
      );
      // shared_preferences on-disk format the Dart side writes.
      expect(data, contains('FlutterSharedPreferences'));
      expect(data, contains('flutter.widget_payload_v1'));
      final providers = read(
        'android/app/src/main/kotlin/com/example/mosques_app/widgets/'
        'PrayerWidgetProviders.kt',
      );
      expect(providers, contains('setChronometerCountDown'));
      final activity = read(
        'android/app/src/main/kotlin/com/example/mosques_app/MainActivity.kt',
      );
      expect(activity, contains('com.example.mosques_app/home_widget'));
      for (final f in [
        'android/app/src/main/res/layout/widget_next_prayer.xml',
        'android/app/src/main/res/layout/widget_prayer_times.xml',
        'android/app/src/main/res/xml/widget_next_prayer_info.xml',
        'android/app/src/main/res/xml/widget_prayer_times_info.xml',
        'android/app/src/main/res/values-ar/strings.xml',
      ]) {
        expect(File(f).existsSync(), isTrue, reason: f);
      }
      final info = read(
        'android/app/src/main/res/xml/widget_next_prayer_info.xml',
      );
      expect(info, contains('android:updatePeriodMillis="1800000"'));
    });

    test('iOS extension source, app group and channel agree', () {
      final swift = read('ios/PrayerWidget/MasjedyWidget.swift');
      expect(swift, contains('group.com.example.mosquesApp'));
      expect(swift, contains('widget_payload_v1'));
      expect(swift, contains('MasjedyNextPrayer'));
      expect(swift, contains('MasjedyPrayerTimes'));
      expect(swift, contains('timerInterval'));
      final delegate = read('ios/Runner/AppDelegate.swift');
      expect(delegate, contains('com.example.mosques_app/home_widget'));
      expect(delegate, contains('reloadAllTimelines'));
      for (final f in [
        'ios/Runner/Runner.entitlements',
        'ios/PrayerWidget/PrayerWidget.entitlements',
      ]) {
        expect(read(f), contains('group.com.example.mosquesApp'), reason: f);
      }
      expect(
        read('ios/PrayerWidget/Info.plist'),
        contains('com.apple.widgetkit-extension'),
      );
    });

    test('Dart hooks: publish on schedule, clear on cancel-all', () {
      final service = read('lib/core/services/notification_service.dart');
      expect(service, contains('HomeWidgetService.publish'));
      expect(service, contains('HomeWidgetService.clear'));
    });
  });
}

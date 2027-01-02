import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/services/home_widget_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_chapter_screen.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/more/views/adhan_sound_settings_screen.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/worship/worship_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/types.dart';

import 'screenshot_mosque_harness.dart';

/// Fixer regressions for the 2026-12-24 tester rounds (T1/T2/T3).
/// Ahmed's decisions are NOT changed here: privacy wording,
/// Wikimedia attribution visibility, About-only licenses and the
/// ODbL publish gate are untouched.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  /// EasyLocalization loads translation assets with real async IO;
  /// in a full suite pumpAndSettle alone can return before the
  /// child builds. Give it real time, like captureScreenshot does.
  Future<void> settleReal(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  AladhanPrayerTimesModel model({
    String fajr = '02:38',
    String sunrise = '02:38',
    String dhuhr = '14:29',
    String asr = '23:58',
    String maghrib = '00:06',
    String isha = '00:11',
    String source = 'local',
    String settingsKey = '',
    double latitude = 69.6492,
    double longitude = 18.9553,
    String tz = 'Europe/Oslo',
    String methodId = 'muslimWorldLeague',
  }) => AladhanPrayerTimesModel(
    fajr: fajr,
    sunrise: sunrise,
    dhuhr: dhuhr,
    asr: asr,
    maghrib: maghrib,
    isha: isha,
    latitude: latitude,
    longitude: longitude,
    date: DateTime.utc(2026, 6, 21),
    countryCode: 'NO',
    methodName: 'MWL',
    methodId: methodId,
    settingsKey: settingsKey,
    ianaTimezone: tz,
    source: source,
  );

  group('T1 apiCorrection chronology', () {
    test('Tromso-like: API Maghrib before local Asr rejects swap', () {
      const settings = PrayerSettings();
      final local = model(settingsKey: settings.cacheKeyFragment);
      // API Maghrib 23:57 is 9 min earlier (inside the 10-min
      // bound) but lands before the kept local Asr 23:58.
      final api = model(
        fajr: '02:40',
        sunrise: '02:40',
        dhuhr: '14:30',
        asr: '23:50',
        maghrib: '23:57',
        isha: '00:05',
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      expect(
        HomeRepository.apiCorrectionFor(local, api, settings: settings),
        isNull,
      );
    });

    test('API Maghrib still after local Asr swaps normally', () {
      const settings = PrayerSettings();
      final local = model(settingsKey: settings.cacheKeyFragment);
      final api = model(
        fajr: '02:40',
        sunrise: '02:40',
        dhuhr: '14:30',
        asr: '23:50',
        maghrib: '00:00',
        isha: '00:05',
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      final corrected = HomeRepository.apiCorrectionFor(
        local,
        api,
        settings: settings,
      );
      expect(corrected, isNotNull);
      expect(corrected!.asr, '23:58'); // local Asr kept
      expect(corrected.maghrib, '00:00');
    });
  });

  group('T1 validateChronological gaps', () {
    test('Isha 03:59 next night after evening Maghrib rejected', () {
      expect(
        () => AladhanPrayerTimesModel.validateChronological(
          fajr: '04:00',
          sunrise: '05:30',
          dhuhr: '12:00',
          asr: '15:30',
          maghrib: '18:00',
          isha: '03:59',
        ),
        throwsFormatException,
      );
    });

    test('legit polar sets still pass', () {
      // Tromso-like equal minutes + post-midnight Maghrib/Isha.
      AladhanPrayerTimesModel.validateChronological(
        fajr: '02:38',
        sunrise: '02:38',
        dhuhr: '14:29',
        asr: '19:26',
        maghrib: '02:23',
        isha: '02:23',
      );
      // Previous-evening Fajr (high-latitude summer).
      AladhanPrayerTimesModel.validateChronological(
        fajr: '23:47',
        sunrise: '23:53',
        dhuhr: '11:45',
        asr: '16:41',
        maghrib: '23:19',
        isha: '23:26',
      );
      // Normal day.
      AladhanPrayerTimesModel.validateChronological(
        fajr: '05:00',
        sunrise: '06:30',
        dhuhr: '12:00',
        asr: '15:30',
        maghrib: '18:00',
        isha: '19:30',
      );
    });
  });

  group('T1 GPS cache radius', () {
    test('5 km: ~4 km reuses, ~10 km recalculates', () {
      const settings = PrayerSettings();
      final cached = model(
        fajr: '05:30',
        sunrise: '06:50',
        dhuhr: '12:30',
        asr: '15:30',
        maghrib: '17:45',
        isha: '19:05',
        latitude: 25.2048,
        longitude: 55.2708,
        tz: 'Asia/Dubai',
        methodId: 'dubai',
        settingsKey: settings.cacheKeyFragment,
      );
      bool valid(double lat) => PrayerCacheService.isValidFor(
        cached,
        latitude: lat,
        longitude: 55.2708,
        ianaTimezone: 'Asia/Dubai',
        methodId: 'dubai',
        settingsKey: settings.cacheKeyFragment,
        date: DateTime.utc(2026, 6, 21),
      );
      expect(PrayerCacheService.locationThresholdKm, 5);
      expect(valid(25.2048 + 0.036), isTrue); // ~4 km north
      expect(valid(25.2048 + 0.09), isFalse); // ~10 km north
    });
  });

  group('T2 widget payload + Swift reload', () {
    test('maxDays covers Android horizon, payload stays small', () {
      expect(HomeWidgetService.maxDays, 30);
    });

    test('Swift timeline does not reload every 60s when stale', () {
      final swift = File(
        'ios/PrayerWidget/MasjedyWidget.swift',
      ).readAsStringSync();
      expect(swift, contains('lastFuture'));
      expect(swift, isNot(contains('entries.last?.date')));
      expect(swift, contains('now.addingTimeInterval(3600)'));
    });

    test('full-screen intent native grant path exists', () {
      final kt = File(
        'android/app/src/main/kotlin/com/masjedy/app/'
        'MainActivity.kt',
      ).readAsStringSync();
      expect(kt, contains('canUseFullScreenIntent'));
      expect(kt, contains('ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT'));
      expect(kt, contains('SDK_INT >= 34'));
    });
  });

  group('T2 preview adhan', () {
    test(
      'preview uses dedicated preview channel and auto-dismiss timeout',
      () async {
        final log = <({String method, Object? args})>[];
        AndroidFlutterLocalNotificationsPlugin.registerWith();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('dexterous.com/flutter/local_notifications'),
              (call) async {
                log.add((method: call.method, args: call.arguments));
                return switch (call.method) {
                  'initialize' => true,
                  'areNotificationsEnabled' => true,
                  _ => null,
                };
              },
            );
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel(
                  'dexterous.com/flutter/local_notifications',
                ),
                null,
              );
          NotificationService.instance.resetForTesting();
        });
        NotificationService.instance.resetForTesting();
        final sound = kAdhanSounds.first; // fajr_call, 3s
        await NotificationService.instance.previewAdhanSound(sound);
        final show = log.where((e) => e.method == 'show').toList();
        expect(show, hasLength(1));
        final args = show.single.args.toString();
        expect(args, contains(sound.previewChannelId));
        expect(args, isNot(contains(sound.fajrAlarmChannelId)));
        expect(args, isNot(contains("'channelId': ${sound.channelId}")));
        expect(
          args,
          contains(
            'timeoutAfter: '
            '${NotificationService.previewDismissAfter(sound).inMilliseconds}',
          ),
        );
        expect(NotificationService.previewDismissAfter(sound).inSeconds, 5);
      },
    );
  });

  group('T3 worship decode/prune', () {
    test('per-entry salvage keeps good days', () {
      final raw = jsonEncode({
        '2026-12-22': ['fajr', 'quran', 'bogus', 42],
        '2026-12-21': 'corrupt-not-a-list',
        'not-a-date': ['fajr'],
        '2026-02-31': ['fajr'],
        '2026-12-20': ['isha'],
      });
      final decoded = WorshipStore.decode(raw);
      expect(decoded.keys.toSet(), {'2026-12-22', '2026-12-20'});
      expect(decoded['2026-12-22'], {'fajr', 'quran'});
    });

    test('prune drops future and invalid entries', () {
      final today = DateTime(2026, 12, 23);
      final pruned = WorshipStore.prune({
        '2026-12-23': {'fajr'},
        '2026-12-24': {'fajr'}, // future
        '2027-06-01': {'fajr'}, // far future
        'garbage': {'fajr'},
        '2026-12-22': {'isha'},
      }, today);
      expect(pruned.keys.toSet(), {'2026-12-23', '2026-12-22'});
    });
  });

  group('T3 delete-my-data widget clear', () {
    test('widget cleared even when notification cancel throws', () async {
      SharedPreferences.setMockInitialValues({});
      var widgetCleared = false;
      final tmp = await Directory.systemTemp.createTemp('masjedy_del');
      addTearDown(() => tmp.delete(recursive: true));
      Hive.init(tmp.path);
      final result = await DeleteMyDataService.deleteAll(
        cancelNotifications: () async => throw StateError('cancel failed'),
        cancelBackgroundTasks: () async => true,
        clearImageCache: () async {},
        clearWidgetPayload: () async => widgetCleared = true,
        shareTempRoot: tmp,
        shareCacheRoot: tmp,
      );
      expect(result.notificationsCancelled, isFalse);
      expect(widgetCleared, isTrue);
    });
  });

  group('T3 analysis options', () {
    test('dist excluded from analysis', () {
      expect(
        File('analysis_options.yaml').readAsStringSync(),
        contains('dist/**'),
      );
    });
  });

  // One testWidgets for all UI scenarios: EasyLocalization only
  // loads translations reliably for the first widget test in a
  // file (see seasonal_en_test), so grant row + both races run
  // sequentially under one localization mount, swapping the child.
  testWidgets('grant row + worship/adhkar load-toggle races', (tester) async {
    SharedPreferences.setMockInitialValues({
      'fajr_alarm_enabled': true,
      'fajr_alarm_full_screen': true,
    });
    var opened = false;
    final child = ValueNotifier<Widget>(
      AdhanSoundSettingsScreen(
        canUseFullScreenIntentOverride: () async => false,
        onOpenFullScreenSettings: () async => opened = true,
      ),
    );
    await tester.pumpWidget(
      wrapScreenshot(
        ValueListenableBuilder<Widget>(
          valueListenable: child,
          builder: (_, w, _) => w,
        ),
        locale: const Locale('en'),
      ),
    );
    await settleReal(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -1600));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    // Label shortened in the 2027-01-02 UI pass.
    final row = find.text('Turn on full screen');
    expect(row, findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(row);
    await tester.pump();
    expect(opened, isTrue);

    // Worship: toggle before stored data arrives merges with it.
    final worshipStore = _GatedPrefsStore({
      'flutter.${WorshipStore.prefsKey}': jsonEncode({
        '2026-12-22': ['fajr'],
        '2026-12-23': ['dhuhr'],
      }),
    });
    worshipStore.install();
    child.value = WorshipScreen(now: DateTime(2026, 12, 23));
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    // Today ticks now ask on-time vs qada (2027-01-02); answer
    // while the stored data is still gated so the load-toggle
    // race this test guards is still exercised.
    await tester.tap(find.byKey(const ValueKey('worship-kind-onTime')));
    await tester.pump();
    worshipStore.release();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final savedWorship = worshipStore.saved[WorshipStore.prefsKey] as String?;
    expect(savedWorship, isNotNull);
    final worshipData = WorshipStore.decode(savedWorship);
    expect(worshipData['2026-12-22'], {'fajr'}); // history preserved
    expect(worshipData['2026-12-23'], {'dhuhr', 'fajr'}); // merged
    worshipStore.uninstall();

    // Adhkar: favorite before stored set arrives merges with it.
    final dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
    final chapter = dataset.chapters.first;
    final entries = dataset.entriesOfChapter(chapter.id);
    final adhkarStore = _GatedPrefsStore({
      'flutter.${AdhkarPreferences.kFavoritesKey}': <String>['stored-id'],
    });
    adhkarStore.install();
    child.value = AdhkarChapterScreen(
      dataset: dataset,
      title: chapter.titleEn,
      entries: entries,
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.favorite_border).first);
    await tester.pump();
    adhkarStore.release();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final savedFavorites =
        adhkarStore.saved[AdhkarPreferences.kFavoritesKey] as List<Object?>?;
    expect(savedFavorites, isNotNull);
    expect(savedFavorites!.toSet(), {'stored-id', entries.first.id});
    adhkarStore.uninstall();
  });
}

/// SharedPreferences store whose first read blocks until [release],
/// so a screen's async load is deterministically still pending
/// while the test toggles. Writes are captured in [saved] by
/// unprefixed key.
class _GatedPrefsStore extends SharedPreferencesStorePlatform {
  _GatedPrefsStore(this._data);

  final Map<String, Object> _data;
  final Completer<void> _gate = Completer<void>();
  final Map<String, Object> saved = {};

  void install() {
    SharedPreferencesStorePlatform.instance = this;
    SharedPreferences.resetStatic();
  }

  void uninstall() {
    SharedPreferences.setMockInitialValues({});
  }

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: 'flutter.')),
  );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    await _gate.future;
    return Map.of(_data);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    _data[key] = value;
    saved[key.replaceFirst('flutter.', '')] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _data.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    _data.clear();
    return true;
  }

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) => clear();
}

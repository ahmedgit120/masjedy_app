import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/extensions/time_format_helper.dart';
import 'package:mosques_app/core/services/initialization_guard.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_cubit.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_state.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

/// Coverage for live units not exercised by prayer_core_test /
/// mosque_overpass_test: notification config, formatting, distance,
/// settings persistence, cubits, favorites storage, bundled data.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  group('notification config', () {
    test('Sunrise is always call-only, even with azan enabled', () {
      final sunrise = kPrayerConfigs['Sunrise']!;
      expect(sunrise.alwaysCallOnly, isTrue);
      expect(sunrise.sound(azanEnabled: true), sunrise.callSound);
      expect(sunrise.channelId(azanEnabled: true), sunrise.callChannelId);
      expect(
        sunrise.channelDisplayName(azanEnabled: true),
        sunrise.channelName,
      );
    });

    test('Fajr switches channel and sound with the azan toggle', () {
      final fajr = kPrayerConfigs['Fajr']!;
      expect(fajr.channelId(azanEnabled: true), 'prayer_fajr_azan_v1');
      expect(fajr.channelId(azanEnabled: false), 'prayer_fajr_call_v1');
      expect(fajr.sound(azanEnabled: true), 'fajr_azan');
      expect(fajr.sound(azanEnabled: false), 'fajr_call');
      expect(fajr.channelDisplayName(azanEnabled: true), contains('Azan'));
    });

    test('every scheduled prayer has a config and an Arabic name', () {
      expect(kPrayerOrder, hasLength(kMaxPrayers));
      for (final prayer in kPrayerOrder) {
        expect(kPrayerConfigs, contains(prayer), reason: prayer);
        expect(kArabicNames[prayer], isNotEmpty, reason: prayer);
      }
      // Channel ids are unique per prayer/mode so Android settings
      // for one prayer never bleed into another.
      final ids = <String>{
        for (final c in kPrayerConfigs.values) ...[
          c.callChannelId,
          c.azanChannelId,
        ],
      };
      expect(ids.length, greaterThanOrEqualTo(kMaxPrayers));
      expect(kLegacyChannelIds.toSet(), hasLength(kLegacyChannelIds.length));
      expect(ids.intersection(kLegacyChannelIds.toSet()), isEmpty);
    });

    test('pending-notification budget stays under the iOS 64 limit', () {
      expect(NotificationHorizonPolicy.ios.maxPending, lessThanOrEqualTo(64));
      expect(NotificationHorizonPolicy.android.maxPending, 360);
      expect(kPreAlertBaseId, isNot(kAtTimeBaseId));
    });
  });

  group('time format helper', () {
    test('24-hour format zero-pads', () {
      expect(TimeFormatHelper.format('5:07', true), '05:07');
      expect(TimeFormatHelper.format('17:30', true), '17:30');
    });

    test('12-hour format handles midnight, noon and evening', () {
      expect(TimeFormatHelper.format('00:15', false), '12:15 AM');
      expect(TimeFormatHelper.format('12:15', false), '12:15 PM');
      expect(TimeFormatHelper.format('13:05', false), '1:05 PM');
      expect(TimeFormatHelper.format('11:59', false), '11:59 AM');
    });

    test('malformed input passes through unchanged', () {
      expect(TimeFormatHelper.format('noon', false), 'noon');
      expect(TimeFormatHelper.format('', true), '');
    });
  });

  group('distance', () {
    test('same point is zero', () {
      expect(LocationUtils.distanceKm(30.0444, 31.2357, 30.0444, 31.2357), 0);
    });

    test('Cairo to Alexandria is roughly 180 km', () {
      final d = LocationUtils.distanceKm(30.0444, 31.2357, 31.2001, 29.9187);
      expect(d, inInclusiveRange(170, 195));
    });

    test('distance is symmetric', () {
      final ab = LocationUtils.distanceKm(24.7136, 46.6753, 21.4225, 39.8262);
      final ba = LocationUtils.distanceKm(21.4225, 39.8262, 24.7136, 46.6753);
      expect(ab, closeTo(ba, 0.001));
      expect(ab, inInclusiveRange(780, 820)); // Riyadh -> Makkah
    });
  });

  group('timezone resolver formatting', () {
    test('formatHhMm converts UTC into the target zone', () {
      // 2026-06-01 00:30 UTC = 03:30 in Kuwait (+03).
      expect(
        TimezoneResolver.formatHhMm(
          DateTime.utc(2026, 6, 1, 0, 30),
          'Asia/Kuwait',
        ),
        '03:30',
      );
      // Null (polar-invalid) currently renders 00:00; parsers downstream
      // assume numeric HH:mm, so this is the established contract.
      expect(TimezoneResolver.formatHhMm(null, 'Asia/Kuwait'), '00:00');
    });
  });

  group('prayer settings persistence', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('save then load round-trips through SharedPreferences', () async {
      const settings = PrayerSettings(
        methodId: 'egyptian',
        madhab: 'hanafi',
        adjustments: {'fajr': 2, 'maghrib': -1},
      );
      await PrayerSettingsService.save(settings);
      final loaded = await PrayerSettingsService.load(forceReload: true);
      expect(loaded.methodId, 'egyptian');
      expect(loaded.madhab, 'hanafi');
      expect(loaded.adjustments['fajr'], 2);
      expect(loaded.adjustments['maghrib'], -1);
    });

    test('corrupt stored settings fall back to defaults', () async {
      SharedPreferences.setMockInitialValues({
        PrayerSettingsService.prefsKey: '{not json',
      });
      final loaded = await PrayerSettingsService.load(forceReload: true);
      expect(loaded.methodId, const PrayerSettings().methodId);
      expect(loaded.adjustments, isEmpty);
    });

    test('empty storage yields defaults', () async {
      final loaded = await PrayerSettingsService.load(forceReload: true);
      expect(loaded.madhab, const PrayerSettings().madhab);
    });
  });

  group('initialization guard', () {
    setUp(InitializationGuard.resetAll);

    test('first init proceeds, concurrent and repeat inits are skipped', () {
      expect(InitializationGuard.tryInit('svc'), isTrue);
      expect(InitializationGuard.tryInit('svc'), isFalse);
      InitializationGuard.markReady('svc');
      expect(InitializationGuard.tryInit('svc'), isFalse);
      expect(InitializationGuard.getState('svc'), contains('complete'));
    });

    test('failed init may retry; other services are independent', () {
      expect(InitializationGuard.tryInit('a'), isTrue);
      InitializationGuard.markFailed('a', reason: 'boom');
      expect(InitializationGuard.tryInit('a'), isTrue);
      expect(InitializationGuard.tryInit('b'), isTrue);
    });
  });

  group('cubits', () {
    test('bottom nav tracks the selected tab', () async {
      final cubit = BottomNavCubit();
      addTearDown(cubit.close);
      expect(cubit.currentIndex, 0);
      final emitted = expectLater(cubit.stream, emits(anything));
      cubit.changeTab(2);
      expect(cubit.currentIndex, 2);
      await emitted;
    });

    test('light theme disabled: toggle stays dark, stored light '
        'preference is migrated to dark', () async {
      // A user who enabled the (broken) light theme before it was
      // disabled must land back on dark, persisted.
      SharedPreferences.setMockInitialValues({'theme_mode': false});
      final cubit = ThemeCubit();
      addTearDown(cubit.close);
      await Future<void>.delayed(Duration.zero); // let _load settle
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.isDark, isTrue);
      expect(cubit.state.themeMode, ThemeMode.dark);
      var prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('theme_mode'), isTrue);
      // Toggling cannot enable light mode.
      await cubit.toggleTheme();
      expect(cubit.state.isDark, isTrue);
      expect(cubit.state.themeMode, ThemeMode.dark);
      prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('theme_mode'), isTrue);
    });
  });

  group('home state equality', () {
    test('identical errors are equal, different ones are not', () {
      expect(const HomeError(message: 'x'), const HomeError(message: 'x'));
      expect(
        const HomeError(message: 'x'),
        isNot(const HomeError(message: 'y')),
      );
      expect(HomeInitial(), HomeInitial());
      expect(HomeLoading(), isNot(HomeInitial()));
    });
  });

  group('mosque model labels', () {
    MosqueModel mosque({double distance = 450, double bearing = 0}) =>
        MosqueModel(
          id: 'osm:node/1',
          name: 'Test',
          address: '',
          distanceMeters: distance,
          bearingDegrees: bearing,
          lat: 30,
          lng: 31,
        );

    test('distance label switches m -> km at 1000', () {
      expect(mosque(distance: 450).distanceLabel, '450 m');
      expect(mosque(distance: 999).distanceLabel, '999 m');
      expect(mosque(distance: 1500).distanceLabel, '1.5 km');
    });

    test('bearing label covers the compass and wraps', () {
      expect(mosque(bearing: 0).bearingLabelKey, 'direction_north');
      expect(mosque(bearing: 90).bearingLabelKey, 'direction_east');
      expect(mosque(bearing: 180).bearingLabelKey, 'direction_south');
      expect(mosque(bearing: 270).bearingLabelKey, 'direction_west');
      expect(mosque(bearing: 359).bearingLabelKey, 'direction_north');
      expect(mosque(bearing: 45).bearingLabelKey, 'direction_northeast');
    });

    test('copyWith clearImage drops the photo only', () {
      final m = mosque().copyWith(distanceMeters: 2000);
      expect(m.distanceMeters, 2000);
      expect(m.name, 'Test');
      expect(m.copyWith(clearImage: true).image, isNull);
    });
  });

  group('favorites storage (Hive)', () {
    late Directory dir;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('masjedy_fav_test');
      Hive.init(dir.path);
    });

    tearDownAll(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    setUp(() async {
      if (Hive.isBoxOpen(FavoriteRepo.boxName)) {
        await Hive.box<Map>(FavoriteRepo.boxName).clear();
      }
    });

    FavoriteModel fav(String id, String name) => FavoriteModel(
      id: id,
      name: name,
      address: 'Cairo',
      distanceMeters: 300,
      lat: 30.0444,
      lng: 31.2357,
    );

    test('add, list, isFavorite, remove round-trip', () async {
      final repo = FavoriteRepo.instance;
      await repo.setFavorite(fav('osm:node/1', 'مسجد أ'), isFavorite: true);
      await repo.setFavorite(fav('osm:node/2', 'مسجد ب'), isFavorite: true);

      final all = await repo.getFavorites();
      expect(all, hasLength(2));
      expect(await repo.isFavorite('osm:node/1'), isTrue);
      expect(await repo.isFavorite('osm:node/404'), isFalse);
      expect(repo.isFavoriteSync('osm:node/2'), isTrue);

      await repo.setFavorite(fav('osm:node/1', 'مسجد أ'), isFavorite: false);
      expect(await repo.getFavorites(), hasLength(1));
      expect(await repo.isFavorite('osm:node/1'), isFalse);
    });

    test('legacy Places entry is migrated in storage, photo dropped', () async {
      final box = await Hive.openBox<Map>(FavoriteRepo.boxName);
      await box.put('ChIJlegacy', {
        'id': 'ChIJlegacy',
        'name': 'مسجد قديم',
        'address': 'Cairo',
        'distanceMeters': 100.0,
        'isOpen': true,
        'lat': 30.05,
        'lng': 31.24,
        'photoReference': 'SECRET_REFERENCE',
      });

      final all = await FavoriteRepo.instance.getFavorites();
      expect(all, hasLength(1));
      expect(all.single.id, startsWith('legacy:'));
      expect(all.single.image, isNull);
      // Storage rewritten: no Places key or photo reference remains.
      expect(box.keys, isNot(contains('ChIJlegacy')));
      for (final value in box.values) {
        expect(value.containsKey('photoReference'), isFalse);
      }
    });

    test('corrupt entry is skipped, valid ones survive', () async {
      final repo = FavoriteRepo.instance;
      await repo.setFavorite(fav('osm:node/7', 'مسجد سليم'), isFavorite: true);
      final box = Hive.box<Map>(FavoriteRepo.boxName);
      await box.put('broken', {'name': 42, 'lat': 'not-a-number'});

      final all = await repo.getFavorites();
      expect(all.map((f) => f.id), contains('osm:node/7'));
    });
  });

  group('bundled cities data', () {
    test('countries and cities are sane and unique', () {
      expect(kCountries, isNotEmpty);
      final codes = kCountries.map((c) => c.code).toList();
      expect(codes.toSet(), hasLength(codes.length));
      for (final country in kCountries) {
        expect(country.code, hasLength(2), reason: country.name);
        expect(country.cities, isNotEmpty, reason: country.name);
        for (final city in country.cities) {
          expect(city.lat, inInclusiveRange(-90, 90), reason: city.name);
          expect(city.lng, inInclusiveRange(-180, 180), reason: city.name);
          expect(city.nameAr, isNotEmpty, reason: city.name);
        }
      }
    });

    test('Egypt and Kuwait are present for the manual city picker', () {
      expect(kCountries.map((c) => c.code), containsAll(['EG', 'KW', 'SA']));
    });
  });

  group('notification scheduling plan', () {
    Map<String, DateTime> day(DateTime base) => {
      for (var i = 0; i < kPrayerOrder.length; i++)
        kPrayerOrder[i]: base.add(Duration(hours: i * 3)),
    };

    test('future day: all pre-alerts and at-times desired, ids unique', () {
      final now = DateTime(2026, 6, 1, 0, 0);
      final plan = NotificationService.planNotificationIds([
        day(DateTime(2026, 6, 2, 4)),
      ], now);
      expect(plan.preAlertIds, hasLength(6));
      expect(plan.atTimeIds, hasLength(6));
      expect(plan.preAlertIds.intersection(plan.atTimeIds), isEmpty);
    });

    test('past prayers excluded; pre-alert dropped inside 15 minutes', () {
      final now = DateTime(2026, 6, 1, 12, 0);
      final plan = NotificationService.planNotificationIds([
        {
          'Fajr': DateTime(2026, 6, 1, 4), // past
          'Dhuhr': DateTime(2026, 6, 1, 12, 10), // in 10 min: no pre-alert
          'Asr': DateTime(2026, 6, 1, 15, 30), // future with pre-alert
        },
      ], now);
      expect(plan.atTimeIds, hasLength(2));
      expect(plan.preAlertIds, hasLength(1));
    });

    test('iOS horizon: 8d at-time + 2d pre-alert within budget', () {
      final now = DateTime(2026, 6, 1);
      final days = [
        for (var d = 1; d <= 12; d++) day(DateTime(2026, 6, 1 + d, 4)),
      ];
      final plan = NotificationService.planNotificationIds(
        days,
        now,
        policy: NotificationHorizonPolicy.ios,
      );
      expect(plan.atTimeIds, hasLength(8 * kMaxPrayers));
      expect(plan.preAlertIds, hasLength(2 * kMaxPrayers));
      expect(
        plan.preAlertIds.length + plan.atTimeIds.length,
        lessThanOrEqualTo(64),
      );
    });

    test('missing prayer in a day map is skipped, not fatal', () {
      final plan = NotificationService.planNotificationIds([
        {'Fajr': DateTime(2027, 1, 1, 5)},
      ], DateTime(2026, 6, 1));
      expect(plan.atTimeIds, hasLength(1));
    });

    test('schedule mode: exact when permitted, inexact fallback otherwise', () {
      expect(
        NotificationService.scheduleModeFor(canExact: true),
        AndroidScheduleMode.alarmClock,
      );
      expect(
        NotificationService.scheduleModeFor(canExact: false),
        AndroidScheduleMode.inexactAllowWhileIdle,
      );
    });
  });
}

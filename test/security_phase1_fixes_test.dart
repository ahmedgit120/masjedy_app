import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/calendar/hijri_calendar.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/core/calendar/share_export.dart';
import 'package:mosques_app/core/calendar/share_temp_cleanup.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/calendar/views/widgets/share_card.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

class _FakeGateway implements LocationPermissionGateway {
  _FakeGateway({
    this.serviceEnabled = true,
    this.check = LocationPermission.whileInUse,
    this.request = LocationPermission.whileInUse,
  });

  bool serviceEnabled;
  LocationPermission check;
  LocationPermission request;
  int requestCount = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => check;

  @override
  Future<LocationPermission> requestPermission() async {
    requestCount++;
    return request;
  }
}

const _uuid1 = '123e4567-e89b-42d3-a456-426614174000';
const _uuid2 = '123e4567-e89b-42d3-a456-426614174001';

Future<File> _write(File file) async {
  await file.parent.create(recursive: true);
  await file.writeAsString('x');
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    tz_data.initializeTimeZones();
    final dir = await Directory.systemTemp.createTemp('masjedy_hive_test');
    Hive.init(dir.path);
    await Hive.openBox<Map>(FavoriteRepo.boxName);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
    PrayerSettingsService.invalidateCache();
    HijriOffsetService.invalidateCache();
  });

  group('share temp cleanup', () {
    test(
      'deletes only our masjedy files in UUID folders and cache/share_plus',
      () async {
        final root = await Directory.systemTemp.createTemp('share_cleanup');
        addTearDown(() => root.delete(recursive: true));
        final temp = Directory('${root.path}/temp');
        final cache = Directory('${root.path}/cache');

        final ours1 = await _write(
          File('${temp.path}/$_uuid1/masjedy-day.png'),
        );
        final ours2 = await _write(
          File('${temp.path}/$_uuid2/masjedy-month.pdf'),
        );
        final oursCache = await _write(
          File('${cache.path}/share_plus/masjedy-day.pdf'),
        );
        final legacy = await _write(
          File('${temp.path}/masjedy_share/masjedy-day.png'),
        );
        // Everything below must survive.
        final keepInUuid = await _write(File('${temp.path}/$_uuid2/keep.txt'));
        final keepOtherPng = await _write(
          File('${temp.path}/$_uuid1/other.png'),
        );
        final keepNonUuid = await _write(
          File('${temp.path}/not-a-uuid/masjedy-day.png'),
        );
        final keepCache = await _write(
          File('${cache.path}/share_plus/other.pdf'),
        );
        final keepTempFile = await _write(File('${temp.path}/keep.txt'));
        // A symlink with our name must not be followed/deleted through.
        final linkTarget = await _write(File('${root.path}/target.png'));
        final link = Link('${temp.path}/$_uuid1/masjedy-link.png');
        await link.create(linkTarget.path);

        final deleted = await ShareTempCleanup.clean(
          tempRoot: temp,
          cacheRoot: cache,
        );

        expect(deleted, 4);
        for (final gone in [ours1, ours2, oursCache, legacy]) {
          expect(await gone.exists(), isFalse, reason: gone.path);
        }
        for (final kept in [
          keepInUuid,
          keepOtherPng,
          keepNonUuid,
          keepCache,
          keepTempFile,
          linkTarget,
        ]) {
          expect(await kept.exists(), isTrue, reason: kept.path);
        }
        expect(await link.exists(), isTrue);
        // UUID folder with only our file is removed; mixed folder stays.
        expect(await Directory('${temp.path}/$_uuid1').exists(), isTrue);
        expect(await Directory('${temp.path}/$_uuid2').exists(), isTrue);
        expect(await Directory('${cache.path}/share_plus').exists(), isTrue);
      },
    );

    test('delete-my-data removes share copies and prefs', () async {
      final root = await Directory.systemTemp.createTemp('share_delete');
      addTearDown(() => root.delete(recursive: true));
      final temp = Directory('${root.path}/temp');
      final cache = Directory('${root.path}/cache');
      final ours = await _write(File('${temp.path}/$_uuid1/masjedy-day.png'));
      final oursCache = await _write(
        File('${cache.path}/share_plus/masjedy-month.png'),
      );
      final keep = await _write(File('${cache.path}/share_plus/keep.png'));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_city_name', 'Cairo');

      await DeleteMyDataService.deleteAll(
        cancelNotifications: () async => true,
        cancelBackgroundTasks: () async => true,
        clearImageCache: () async {},
        shareTempRoot: temp,
        shareCacheRoot: cache,
      );

      expect(await ours.exists(), isFalse);
      expect(await oursCache.exists(), isFalse);
      expect(await keep.exists(), isTrue);
      expect(prefs.getKeys(), {'delete_my_data_tombstone_v1'});
    });
  });

  group('share location preference', () {
    test('safe default is hidden and the choice is remembered', () async {
      expect(await ShareLocationPreference.load(), isTrue);
      await ShareLocationPreference.save(false);
      expect(await ShareLocationPreference.load(), isFalse);
      await ShareLocationPreference.save(true);
      expect(await ShareLocationPreference.load(), isTrue);
    });
  });

  group('PDF metadata', () {
    test('generic title, no author, creation date scrubbed', () async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGPglzb+DwAB9wFdGbZLogAAAABJRU5ErkJggg==',
      );
      final pdf = await ShareExport.buildPdfFromPng(png);
      final text = String.fromCharCodes(pdf);
      expect(text, contains('Masjedy'));
      expect(text, isNot(contains('/Author')));
      expect(text, isNot(contains('/Creator')));
      expect(text, contains('19700101000000'));
      expect(
        text,
        isNot(contains('${DateTime.now().year}')),
        reason: 'no current-date leak in metadata',
      );
    });
  });

  group('hijri offset save race', () {
    test('rapid saves persist the last choice, in call order', () async {
      await Future.wait([
        HijriOffsetService.save(1),
        HijriOffsetService.save(-1),
        HijriOffsetService.save(2),
      ]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(HijriOffsetService.prefsKey), 2);
      expect(await HijriOffsetService.load(), 2);
    });
  });

  group('converter / range boundaries', () {
    test('clampGregorianDay clamps both edges', () {
      expect(
        HijriCalendar.clampGregorianDay(DateTime.utc(1900, 1, 1)),
        DateTime.utc(1937, 3, 13),
      );
      expect(
        HijriCalendar.clampGregorianDay(DateTime.utc(2100, 1, 1)),
        DateTime.utc(2077, 11, 16),
      );
      expect(
        HijriCalendar.clampGregorianDay(DateTime.utc(2026, 12, 21, 23)),
        DateTime.utc(2026, 12, 21),
      );
    });

    test('offset label past the edges is out of range, not a date', () {
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2077, 11, 16), offset: 1),
        isNull,
      );
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(1937, 3, 13), offset: -1),
        isNull,
      );
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2077, 11, 16)),
        isNotNull,
      );
    });
  });

  group('month method name when every day fails', () {
    test('names the settings/country method, not MWL', () {
      const egyptian = PrayerLocationSnapshot(
        latitude: double.nan,
        longitude: 0,
        countryCode: 'EG',
        ianaTimezone: 'UTC',
      );
      final a = MonthPrayerTimesService.build(
        snapshot: egyptian,
        gregorianDays: [DateTime.utc(2026, 6, 15)],
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 6, 15),
      );
      expect(a.days.single.times, isNull);
      expect(a.methodName, 'Egyptian General Authority');

      const override = PrayerLocationSnapshot(
        latitude: double.nan,
        longitude: 0,
        countryCode: 'EG',
        ianaTimezone: 'UTC',
        settings: PrayerSettings(methodId: 'karachi'),
      );
      final b = MonthPrayerTimesService.build(
        snapshot: override,
        gregorianDays: [DateTime.utc(2026, 6, 15)],
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 6, 15),
      );
      expect(b.methodName, 'Univ. of Islamic Sciences, Karachi');
    });
  });

  group('calendar location gate', () {
    Future<void> seed({
      required bool manual,
      int? savedAtMs,
      String country = 'EG',
      double anchorLat = 30.0444,
      double anchorLng = 31.2357,
      bool names = true,
    }) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(BackgroundRescheduleService.prefsLat, 30.0444);
      await prefs.setDouble(BackgroundRescheduleService.prefsLng, 31.2357);
      await prefs.setBool(
        BackgroundRescheduleService.prefsLocationManual,
        manual,
      );
      if (savedAtMs != null) {
        await prefs.setInt(
          BackgroundRescheduleService.prefsLocationSavedAt,
          savedAtMs,
        );
      }
      await prefs.setString(LocationUtils.countryCodePrefsKey, country);
      await prefs.setDouble(LocationUtils.anchorLatPrefsKey, anchorLat);
      await prefs.setDouble(LocationUtils.anchorLngPrefsKey, anchorLng);
      // Stored timezone deliberately wrong: must be ignored.
      await prefs.setString(
        TimezoneResolver.ianaTimezonePrefsKey,
        'America/New_York',
      );
      if (names) {
        await prefs.setString(OnboardingCubit.kCachedCityName, 'Cairo');
        await prefs.setString(OnboardingCubit.kCachedCityNameAr, 'القاهرة');
        await prefs.setString(OnboardingCubit.kCachedCountryName, 'Egypt');
        await prefs.setString(OnboardingCubit.kCachedCountryNameAr, 'مصر');
      }
    }

    final now = DateTime(2026, 12, 21, 12);

    test('manual city needs no permission; tz from coordinates', () async {
      await seed(manual: true);
      final gateway = _FakeGateway(
        check: LocationPermission.denied,
        request: LocationPermission.denied,
      );
      final result = await CalendarLocationContext.load(
        permissionGateway: gateway,
        now: now,
      );
      expect(result.gate, CalendarLocationGate.ready);
      expect(gateway.requestCount, 0);
      expect(result.snapshot!.ianaTimezone, 'Africa/Cairo');
      expect(result.snapshot!.countryCode, 'EG');
      expect(result.snapshot!.cityLabel(arabic: true), 'القاهرة، مصر');
    });

    test('manual country without a valid 50km anchor is dropped', () async {
      // Anchor in Riyadh, coordinates in Cairo: country unverified.
      await seed(manual: true, anchorLat: 24.7136, anchorLng: 46.6753);
      final result = await CalendarLocationContext.load(
        permissionGateway: _FakeGateway(),
        now: now,
      );
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot!.countryCode, '');
      // City name (user-picked) stays; country name does not.
      expect(result.snapshot!.cityLabel(arabic: false), 'Cairo');
    });

    test('GPS with permission denied shows gate, no snapshot', () async {
      await seed(manual: false, savedAtMs: now.millisecondsSinceEpoch);
      final gateway = _FakeGateway(
        check: LocationPermission.denied,
        request: LocationPermission.denied,
      );
      final result = await CalendarLocationContext.load(
        permissionGateway: gateway,
        now: now,
      );
      expect(result.gate, CalendarLocationGate.permissionDenied);
      expect(result.snapshot, isNull);
      expect(gateway.requestCount, 0); // opening calendar never prompts
    });

    test('GPS permanently denied / service disabled gates', () async {
      await seed(manual: false, savedAtMs: now.millisecondsSinceEpoch);
      final forever = await CalendarLocationContext.load(
        permissionGateway: _FakeGateway(
          check: LocationPermission.deniedForever,
        ),
        now: now,
      );
      expect(forever.gate, CalendarLocationGate.permissionDeniedForever);
      expect(forever.snapshot, isNull);

      final disabled = await CalendarLocationContext.load(
        permissionGateway: _FakeGateway(serviceEnabled: false),
        now: now,
      );
      expect(disabled.gate, CalendarLocationGate.serviceDisabled);
      expect(disabled.snapshot, isNull);
    });

    test('GPS older than 7 days (or undated/future) is stale', () async {
      for (final savedAt in <int?>[
        now.subtract(const Duration(days: 8)).millisecondsSinceEpoch,
        null,
        now.add(const Duration(days: 1)).millisecondsSinceEpoch,
      ]) {
        SharedPreferences.setMockInitialValues({});
        await seed(manual: false, savedAtMs: savedAt);
        final result = await CalendarLocationContext.load(
          permissionGateway: _FakeGateway(),
          now: now,
        );
        expect(result.gate, CalendarLocationGate.staleGps);
        expect(result.snapshot, isNull);
      }
    });

    test('fresh GPS: names cleared, tz from coords, anchor checked', () async {
      await seed(
        manual: false,
        savedAtMs: now.millisecondsSinceEpoch,
        anchorLat: 24.7136, // far anchor: country must drop
        anchorLng: 46.6753,
      );
      final result = await CalendarLocationContext.load(
        permissionGateway: _FakeGateway(),
        now: now,
      );
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot!.ianaTimezone, 'Africa/Cairo');
      expect(result.snapshot!.countryCode, '');
      expect(result.snapshot!.cityLabel(arabic: true), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(OnboardingCubit.kCachedCityName), isNull);
      expect(prefs.getString(OnboardingCubit.kCachedCountryName), isNull);
    });

    test('refreshWithGps caches fresh fix and clears manual names', () async {
      await seed(
        manual: false,
        savedAtMs: now
            .subtract(const Duration(days: 30))
            .millisecondsSinceEpoch,
      );
      final result = await CalendarLocationContext.refreshWithGps(
        permissionGateway: _FakeGateway(),
        positionProvider: () async => (lat: 30.0444, lng: 31.2357),
        // cacheLastLocation stamps real now; judge age just after.
        now: DateTime.now().add(const Duration(minutes: 1)),
      );
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot!.isManual, isFalse);
      expect(result.snapshot!.cityLabel(arabic: false), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(OnboardingCubit.kCachedCityName), isNull);
    });

    test('returning to GPS via skipWithGps clears manual names', () async {
      await seed(manual: true);
      final cubit = OnboardingCubit();
      await cubit.skipWithGps();
      await cubit.close();
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isFalse,
      );
      expect(prefs.getString(OnboardingCubit.kCachedCityName), isNull);
      expect(prefs.getString(OnboardingCubit.kCachedCountryNameAr), isNull);
    });

    test('coherent reload sees a wholly replaced location', () async {
      await seed(manual: true);
      final first = await CalendarLocationContext.load(
        permissionGateway: _FakeGateway(),
        now: now,
      );
      expect(first.snapshot!.latitude, 30.0444);
      // Simulate another writer replacing the whole location.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(BackgroundRescheduleService.prefsLat, 24.7136);
      await prefs.setDouble(BackgroundRescheduleService.prefsLng, 46.6753);
      await prefs.setString(LocationUtils.countryCodePrefsKey, 'SA');
      await prefs.setDouble(LocationUtils.anchorLatPrefsKey, 24.7136);
      await prefs.setDouble(LocationUtils.anchorLngPrefsKey, 46.6753);
      final second = await CalendarLocationContext.load(
        permissionGateway: _FakeGateway(),
        now: now,
      );
      expect(second.snapshot!.latitude, 24.7136);
      expect(second.snapshot!.countryCode, 'SA');
      expect(second.snapshot!.ianaTimezone, 'Asia/Riyadh');
    });
  });
}

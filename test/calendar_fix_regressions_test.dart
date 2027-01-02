import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/data_epoch.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/features/calendar/views/widgets/share_card.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/home/view/cubit/home_state.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

class _Gateway implements LocationPermissionGateway {
  _Gateway({this.check = LocationPermission.whileInUse, this.request});
  LocationPermission check;
  LocationPermission? request;
  int requestCount = 0;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => check;
  @override
  Future<LocationPermission> requestPermission() async {
    requestCount++;
    return request ?? check;
  }
}

AladhanPrayerTimesModel _model({
  double lat = 30.0444,
  double lng = 31.2357,
  String country = 'EG',
  String tzName = 'Africa/Cairo',
}) => AladhanPrayerTimesModel(
  fajr: '05:12',
  sunrise: '06:43',
  dhuhr: '11:52',
  asr: '14:47',
  maghrib: '17:02',
  isha: '18:24',
  latitude: lat,
  longitude: lng,
  altitude: 0,
  date: DateTime.now(),
  countryCode: country,
  methodName: 'Egyptian',
  methodId: 'egyptian',
  settingsKey: '',
  ianaTimezone: tzName,
  source: 'local',
);

class _Repo extends HomeRepository {
  _Repo({this.locationResult, this.currentResult});
  Either<Failure, AladhanPrayerTimesModel>? locationResult;
  Either<Failure, AladhanPrayerTimesModel>? currentResult;
  int currentCalls = 0;
  int locationCalls = 0;
  bool? lastManual;

  @override
  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async {
    currentCalls++;
    return currentResult ?? Right(_model());
  }

  @override
  Future<Either<Failure, AladhanPrayerTimesModel>> getPrayerTimesForLocation({
    required double latitude,
    required double longitude,
    DateTime? date,
    String? countryCode,
    String? ianaTimezone,
    bool requireExactLocation = false,
    bool manual = false,
  }) async {
    locationCalls++;
    lastManual = manual;
    return locationResult ?? Right(_model(lat: latitude, lng: longitude));
  }
}

Future<void> _seed({
  bool manual = false,
  double lat = 30.0444,
  double lng = 31.2357,
  String? country = 'EG',
  bool names = true,
  int? savedAtMs,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('onboarding_done', true);
  await prefs.setDouble(BackgroundRescheduleService.prefsLat, lat);
  await prefs.setDouble(BackgroundRescheduleService.prefsLng, lng);
  await prefs.setBool(BackgroundRescheduleService.prefsLocationManual, manual);
  await prefs.setInt(
    BackgroundRescheduleService.prefsLocationSavedAt,
    savedAtMs ?? DateTime.now().millisecondsSinceEpoch,
  );
  if (country != null) {
    await prefs.setString(LocationUtils.countryCodePrefsKey, country);
    await prefs.setDouble(LocationUtils.anchorLatPrefsKey, lat);
    await prefs.setDouble(LocationUtils.anchorLngPrefsKey, lng);
  }
  if (names) {
    await prefs.setString(OnboardingCubit.kCachedCityName, 'Cairo');
    await prefs.setString(OnboardingCubit.kCachedCityNameAr, 'القاهرة');
    await prefs.setString(OnboardingCubit.kCachedCountryName, 'Egypt');
    await prefs.setString(OnboardingCubit.kCachedCountryNameAr, 'مصر');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    tz_data.initializeTimeZones();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('masjedy_fix_hive');
    Hive.init(dir.path);
    await Hive.openBox<Map>(FavoriteRepo.boxName);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
    PrayerSettingsService.invalidateCache();
    LocationUtils.resetCaches();
    CalendarLocationContext.resetFreshCheck();
  });

  group('defect 2: calendar GPS recovery resolves country', () {
    test('travel to another country: new country + anchor saved', () async {
      await _seed(manual: false);
      final result = await CalendarLocationContext.refreshWithGps(
        permissionGateway: _Gateway(),
        positionProvider: () async => (lat: 25.2048, lng: 55.2708), // Dubai
        geocoder: (_, _) async => 'AE',
      );
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot!.countryCode, 'AE');
      expect(result.snapshot!.ianaTimezone, 'Asia/Dubai');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocationUtils.countryCodePrefsKey), 'AE');
      expect(prefs.getDouble(LocationUtils.anchorLatPrefsKey), 25.2048);
    });

    test('geocode failure after travel: unknown, never old country', () async {
      await _seed(manual: false);
      final result = await CalendarLocationContext.refreshWithGps(
        permissionGateway: _Gateway(),
        positionProvider: () async => (lat: 25.2048, lng: 55.2708),
        geocoder: (_, _) async => '',
      );
      expect(result.snapshot!.countryCode, '');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocationUtils.countryCodePrefsKey), isNull);
    });

    test('border crossing <50km re-geocodes (anchor policy)', () async {
      await _seed(manual: false);
      // ~9 km from the Cairo anchor: inside the old 50 km reuse
      // radius, but the geocoder says a different country.
      final result = await CalendarLocationContext.refreshWithGps(
        permissionGateway: _Gateway(),
        positionProvider: () async => (lat: 30.10, lng: 31.30),
        geocoder: (_, _) async => 'SA',
      );
      expect(result.snapshot!.countryCode, 'SA');
    });

    test('load with unknown country retries instead of pinning MWL', () async {
      await _seed(manual: false, country: null);
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        geocoder: (_, _) async => 'EG',
      );
      expect(result.snapshot!.countryCode, 'EG');
    });

    test('opening calendar never requests permission by itself', () async {
      await _seed(manual: false);
      final gateway = _Gateway(
        check: LocationPermission.denied,
        request: LocationPermission.whileInUse,
      );
      final result = await CalendarLocationContext.load(
        permissionGateway: gateway,
        checkFreshFix: true,
        positionProvider: () async => (lat: 30.0444, lng: 31.2357),
      );
      expect(result.gate, CalendarLocationGate.permissionDenied);
      expect(gateway.requestCount, 0);
    });
  });

  group('defect 5: travel with app open', () {
    test('fresh fix moved >1km re-aims snapshot + country', () async {
      await _seed(manual: false);
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        checkFreshFix: true,
        positionProvider: () async => (lat: 25.2048, lng: 55.2708),
        geocoder: (_, _) async => 'AE',
      );
      expect(result.snapshot!.latitude, 25.2048);
      expect(result.snapshot!.countryCode, 'AE');
    });

    test('fix failure falls back to fresh saved location', () async {
      await _seed(manual: false);
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        checkFreshFix: true,
        positionProvider: () async => throw Exception('no fix'),
      );
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot!.latitude, 30.0444);
    });

    test('movement <1km does not re-save or renew savedAt', () async {
      final savedAt = DateTime.now()
          .subtract(const Duration(days: 2))
          .millisecondsSinceEpoch;
      await _seed(manual: false, savedAtMs: savedAt);
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        checkFreshFix: true,
        positionProvider: () async => (lat: 30.0480, lng: 31.2390),
      );
      expect(result.snapshot!.latitude, 30.0444);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getInt(BackgroundRescheduleService.prefsLocationSavedAt),
        savedAt,
      );
    });

    test('manual mode never takes a fix', () async {
      await _seed(manual: true);
      var calls = 0;
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(check: LocationPermission.denied),
        checkFreshFix: true,
        positionProvider: () async {
          calls++;
          return (lat: 25.2048, lng: 55.2708);
        },
      );
      expect(calls, 0);
      expect(result.snapshot!.latitude, 30.0444);
      expect(result.snapshot!.isManual, isTrue);
    });

    test('fresh checks are throttled / de-duplicated', () async {
      await _seed(manual: false);
      var calls = 0;
      Future<({double lat, double lng})> provider() async {
        calls++;
        return (lat: 25.2048, lng: 55.2708);
      }

      final now = DateTime.now();
      await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        checkFreshFix: true,
        positionProvider: provider,
        geocoder: (_, _) async => 'AE',
        now: now,
      );
      final second = await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        checkFreshFix: true,
        positionProvider: provider,
        geocoder: (_, _) async => 'AE',
        now: now.add(const Duration(seconds: 10)),
      );
      expect(calls, 1);
      expect(second.snapshot!.latitude, 25.2048);
    });
  });

  group('defect 3: return to GPS is a complete transition', () {
    test('skipWithGps clears coords/names/country/savedAt', () async {
      await _seed(manual: true);
      final cubit = OnboardingCubit();
      await cubit.skipWithGps();
      await cubit.close();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble(BackgroundRescheduleService.prefsLat), isNull);
      expect(prefs.getDouble(BackgroundRescheduleService.prefsLng), isNull);
      expect(
        prefs.getInt(BackgroundRescheduleService.prefsLocationSavedAt),
        isNull,
      );
      expect(prefs.getString(OnboardingCubit.kCachedCityName), isNull);
      expect(prefs.getString(LocationUtils.countryCodePrefsKey), isNull);
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isFalse,
      );
      expect(await OnboardingCubit.isOnboardingDone(), isTrue);
    });

    test(
      'denied permission after return: permission screen, no old city',
      () async {
        await _seed(manual: true);
        final onboarding = OnboardingCubit();
        await onboarding.skipWithGps();
        await onboarding.close();

        final repo = _Repo();
        final perm = LocationPermissionCubit(
          gateway: _Gateway(
            check: LocationPermission.denied,
            request: LocationPermission.denied,
          ),
        );
        final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
        await home.refreshAfterLocationChange();
        expect(home.state, isA<HomePermissionDenied>());
        expect(repo.currentCalls, 0);
        final prefs = await SharedPreferences.getInstance();
        // savedAt was not renewed without a real fix.
        expect(
          prefs.getInt(BackgroundRescheduleService.prefsLocationSavedAt),
          isNull,
        );
        await home.close();
        await perm.close();
      },
    );

    test('granted after return: GPS times, saved as GPS mode', () async {
      await _seed(manual: true);
      final onboarding = OnboardingCubit();
      await onboarding.skipWithGps();
      await onboarding.close();

      final repo = _Repo(
        currentResult: Right(
          _model(
            lat: 25.2048,
            lng: 55.2708,
            country: 'AE',
            tzName: 'Asia/Dubai',
          ),
        ),
      );
      final perm = LocationPermissionCubit(gateway: _Gateway());
      final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
      await home.refreshAfterLocationChange();
      expect(home.state, isA<HomeLoaded>());
      expect(
        (home.state as HomeLoaded).prayerTimes.latitude,
        closeTo(25.2048, 0.001),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isFalse,
      );
      await home.close();
      await perm.close();
    });
  });

  group('defect 4: manual city failure never falls back to GPS', () {
    test('explicit manual error, no GPS call, prefs unchanged', () async {
      await _seed(manual: true);
      final repo = _Repo(
        locationResult: Left(ServerFailure('calc failed', 422)),
        currentResult: Right(
          _model(
            lat: 25.2048,
            lng: 55.2708,
            country: 'AE',
            tzName: 'Asia/Dubai',
          ),
        ),
      );
      final perm = LocationPermissionCubit(gateway: _Gateway());
      final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
      await home.loadPrayerTimes();
      expect(home.state, isA<HomeError>());
      expect((home.state as HomeError).manualCityFailed, isTrue);
      expect(repo.currentCalls, 0);
      expect(repo.lastManual, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isTrue,
      );
      expect(prefs.getString(OnboardingCubit.kCachedCityName), 'Cairo');
      expect(prefs.getDouble(BackgroundRescheduleService.prefsLat), 30.0444);
      await home.close();
      await perm.close();
    });

    test('manual success saves manual=true explicitly', () async {
      await _seed(manual: true);
      final repo = _Repo();
      final perm = LocationPermissionCubit(gateway: _Gateway());
      final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
      await home.refreshAfterLocationChange();
      expect(home.state, isA<HomeLoaded>());
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isTrue,
      );
      await home.close();
      await perm.close();
    });
  });

  group('defect 6: polar day isolation', () {
    test(
      'Svalbard December now calculates every day (polar fallback)',
      () async {
        // Before the 2026-12-23 polar-Asr fallback the first 18
        // days were uncalculable; now the whole horizon builds.
        final built = BackgroundRescheduleService.buildPrayerDaysDetailed(
          latitude: 78.2232,
          longitude: 15.6267,
          countryCode: '',
          ianaTimezone: 'Arctic/Longyearbyen',
          settings: const PrayerSettings(),
          days: 30,
          startDate: DateTime.utc(2026, 12, 1),
        );
        expect(built.days.length, 30);
        expect(built.skippedDays, isEmpty);
        expect(built.days.every((d) => d.length == 6), isTrue);
        // Plan IDs belong to their absolute epoch-day (no shift).
        final plan = NotificationService.planNotifications(
          built.days,
          DateTime.utc(2026, 11, 30),
        );
        expect(plan, isNotEmpty);
        for (final entry in plan) {
          final expectedDay = DateTime.utc(
            2026,
            12,
            1,
          ).add(Duration(days: entry.dayIndex));
          expect(
            entry.epochDay,
            epochDayForDate(
              expectedDay.year,
              expectedDay.month,
              expectedDay.day,
            ),
            reason: '${entry.prayerName} dayIndex ${entry.dayIndex}',
          );
        }
        // Isolation mechanism: a day that still fails (here forced
        // via invalid coordinates) becomes an empty map at its own
        // index, and its previously scheduled IDs go stale.
        final broken = BackgroundRescheduleService.buildPrayerDaysDetailed(
          latitude: 91,
          longitude: 15.6267,
          countryCode: '',
          ianaTimezone: 'Arctic/Longyearbyen',
          settings: const PrayerSettings(),
          days: 30,
          startDate: DateTime.utc(2026, 12, 1),
        );
        expect(broken.skippedDays.length, 30);
        expect(broken.days.every((d) => d.isEmpty), isTrue);
        final desired = {for (final e in plan) e.id: 'sig'};
        final skippedId = notificationIdForEpochDay(
          epochDay: epochDayForDate(2026, 12, 1),
          prayerIndex: 0,
          isPreAlert: false,
        );
        final diff = NotificationService.diffPlan(
          desiredSignatures: <int, String>{},
          storedSignatures: {skippedId: 'old'},
          pendingIds: {skippedId},
        );
        expect(diff.stale, contains(skippedId));
        expect(desired, isNotEmpty);
      },
    );

    test('all days uncalculable: all empty, no throw', () {
      final built = BackgroundRescheduleService.buildPrayerDaysDetailed(
        latitude: 91,
        longitude: 15.6267,
        countryCode: '',
        ianaTimezone: 'Arctic/Longyearbyen',
        settings: const PrayerSettings(),
        days: 5,
        startDate: DateTime.utc(2026, 12, 1),
      );
      expect(built.days.every((d) => d.isEmpty), isTrue);
      expect(built.skippedDays.length, 5);
    });
  });

  group('defect 8: share hides method with place', () {
    test('withoutLocation removes location AND method, keeps dates', () {
      const data = ShareCardData(
        isMonth: true,
        title: 'Month',
        subtitleLines: ['Umm al-Qura'],
        locationLine: 'Cairo, Egypt',
        methodLine: 'Calculation method: Egyptian General Authority',
        rows: [],
      );
      final hidden = data.withoutLocation();
      expect(hidden.locationLine, isNull);
      expect(hidden.methodLine, isNull);
      expect(hidden.subtitleLines, ['Umm al-Qura']);
      expect(data.hasIdentifyingInfo, isTrue);
      expect(hidden.hasIdentifyingInfo, isFalse);
    });

    test('GPS month (method only) still offers the hide switch', () {
      const data = ShareCardData(
        isMonth: true,
        title: 'Month',
        subtitleLines: ['Umm al-Qura'],
        methodLine: 'Calculation method: Egyptian General Authority',
        rows: [],
      );
      expect(data.locationLine, isNull);
      expect(data.hasIdentifyingInfo, isTrue);
    });
  });

  group('defect 9: delete-my-data completeness', () {
    test('structured result, signatures preserved on cancel failure', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('onboarding_done', 'x');
      await prefs.setBool('onboarding_done', true);
      await prefs.setString(
        'scheduled_notification_signatures_v1',
        '{"42":"sig"}',
      );
      await prefs.setString('cached_city_name', 'Cairo');
      final box = Hive.box<Map>(FavoriteRepo.boxName);
      await box.put('osm:1', {'id': 'osm:1', 'name': 'x'});
      var imageCleared = false;
      final epochBefore = DataEpoch.current;

      final result = await DeleteMyDataService.deleteAll(
        cancelNotifications: () async => false, // cannot confirm
        cancelBackgroundTasks: () async => true,
        clearImageCache: () async => imageCleared = true,
        shareTempRoot: Directory.systemTemp,
        shareCacheRoot: Directory.systemTemp,
      );

      expect(result.isComplete, isFalse);
      expect(result.failedSteps, contains('notifications'));
      expect(result.backgroundTasksCancelled, isTrue);
      expect(result.favoritesCleared, isTrue);
      expect(result.imageCacheCleared, isTrue);
      expect(imageCleared, isTrue);
      expect(box.isEmpty, isTrue);
      expect(DataEpoch.current, greaterThan(epochBefore));
      // Only the signature record survives, for a retry.
      expect(prefs.getKeys(), {
        'scheduled_notification_signatures_v1',
        'delete_my_data_tombstone_v1',
      });
    });

    test('complete delete leaves no prefs at all', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarding_done', true);
      await prefs.setString(
        'scheduled_notification_signatures_v1',
        '{"1":"s"}',
      );
      final result = await DeleteMyDataService.deleteAll(
        cancelNotifications: () async => true,
        cancelBackgroundTasks: () async => true,
        clearImageCache: () async {},
        shareTempRoot: Directory.systemTemp,
        shareCacheRoot: Directory.systemTemp,
        clearRecitations: () async {},
      );
      expect(result.isComplete, isTrue);
      expect(prefs.getKeys(), {'delete_my_data_tombstone_v1'});
    });

    test('background gate: no onboarding/location means no run', () async {
      // The gate is checked BEFORE any plugin/timezone init, so
      // refusal here proves the gate itself — not an init failure
      // (the old version returned false via LateInitializationError
      // before ever reaching the gate).
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(
        await BackgroundRescheduleService.backgroundGateAllows(prefs),
        isFalse,
      );
      final ok = await BackgroundRescheduleService.rescheduleNow();
      expect(ok, isFalse);
      expect(prefs.getKeys(), isEmpty);

      // Location present but onboarding wiped (delete mid-task):
      // still refused, prefs byte-identical.
      await _seed(manual: false);
      await prefs.setBool('onboarding_done', false);
      await prefs.setString(
        'scheduled_notification_signatures_v1',
        '{"42":"old"}',
      );
      final keysBefore = prefs.getKeys().toSet();
      expect(
        await BackgroundRescheduleService.backgroundGateAllows(prefs),
        isFalse,
      );
      expect(await BackgroundRescheduleService.rescheduleNow(), isFalse);
      expect(prefs.getKeys().toSet(), keysBefore);
      expect(
        prefs.getString('scheduled_notification_signatures_v1'),
        '{"42":"old"}',
      );
    });
  });
}

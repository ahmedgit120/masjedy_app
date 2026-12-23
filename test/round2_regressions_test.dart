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
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/home/view/cubit/home_state.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// Round-2 re-review regressions: stale-place notifications (item 2),
// delete races / background gate (item 4), manual-anchor + stale-GPS
// renewal (item 5). Timezone items live in timezone_overrides_test,
// calendar gate-leak in calendar_widget_test.
class _Gateway implements LocationPermissionGateway {
  _Gateway({this.check = LocationPermission.whileInUse, this.request});
  LocationPermission check;
  LocationPermission? request;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => check;
  @override
  Future<LocationPermission> requestPermission() async => request ?? check;
}

AladhanPrayerTimesModel _model() => AladhanPrayerTimesModel(
  fajr: '05:12',
  sunrise: '06:43',
  dhuhr: '11:52',
  asr: '14:47',
  maghrib: '17:02',
  isha: '18:24',
  latitude: 30.0444,
  longitude: 31.2357,
  altitude: 0,
  date: DateTime.now(),
  countryCode: 'EG',
  methodName: 'Egyptian',
  methodId: 'egyptian',
  settingsKey: '',
  ianaTimezone: 'Africa/Cairo',
  source: 'local',
);

class _Repo extends HomeRepository {
  _Repo({this.locationResult});
  Either<Failure, AladhanPrayerTimesModel>? locationResult;
  @override
  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async => Right(_model());
  @override
  Future<Either<Failure, AladhanPrayerTimesModel>> getPrayerTimesForLocation({
    required double latitude,
    required double longitude,
    DateTime? date,
    String? countryCode,
    String? ianaTimezone,
    bool requireExactLocation = false,
    bool manual = false,
  }) async => locationResult ?? Right(_model());
}

Future<void> _seed({
  bool manual = false,
  int? savedAtMs,
  bool onboarding = true,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('onboarding_done', onboarding);
  await prefs.setDouble(BackgroundRescheduleService.prefsLat, 30.0444);
  await prefs.setDouble(BackgroundRescheduleService.prefsLng, 31.2357);
  await prefs.setBool(BackgroundRescheduleService.prefsLocationManual, manual);
  await prefs.setInt(
    BackgroundRescheduleService.prefsLocationSavedAt,
    savedAtMs ?? DateTime.now().millisecondsSinceEpoch,
  );
  await prefs.setString(LocationUtils.countryCodePrefsKey, 'EG');
  await prefs.setDouble(LocationUtils.anchorLatPrefsKey, 30.0444);
  await prefs.setDouble(LocationUtils.anchorLngPrefsKey, 31.2357);
  await prefs.setString(OnboardingCubit.kCachedCityName, 'Cairo');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    tz_data.initializeTimeZones();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('masjedy_r2_hive');
    Hive.init(dir.path);
    if (!Hive.isBoxOpen(FavoriteRepo.boxName)) {
      await Hive.openBox<Map>(FavoriteRepo.boxName);
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
    PrayerSettingsService.invalidateCache();
    LocationUtils.resetCaches();
    CalendarLocationContext.resetFreshCheck();
    NotificationService.instance.resetDiagnostics();
  });

  group('item 2: previous place notifications are cancelled', () {
    test('return to GPS cancels old manual horizon immediately', () async {
      await _seed(manual: true);
      var cancels = 0;
      final onboarding = OnboardingCubit(
        cancelNotifications: () async {
          cancels++;
          return true;
        },
      );
      await onboarding.skipWithGps();
      await onboarding.close();
      expect(cancels, 1);
    });

    test('GPS return + permission denied cancels (home)', () async {
      await _seed(manual: false);
      var cancels = 0;
      final perm = LocationPermissionCubit(
        gateway: _Gateway(
          check: LocationPermission.denied,
          request: LocationPermission.denied,
        ),
      );
      final home = HomeCubit(
        repository: _Repo(),
        locationPermissionCubit: perm,
        cancelNotifications: () async {
          cancels++;
          return true;
        },
      );
      await home.refreshAfterLocationChange();
      expect(home.state, isA<HomePermissionDenied>());
      expect(cancels, 1);
      await home.close();
      await perm.close();
    });

    test('new manual city calculation failure cancels', () async {
      await _seed(manual: true);
      var cancels = 0;
      final perm = LocationPermissionCubit(gateway: _Gateway());
      final home = HomeCubit(
        repository: _Repo(
          locationResult: Left(ServerFailure('calc failed', 422)),
        ),
        locationPermissionCubit: perm,
        cancelNotifications: () async {
          cancels++;
          return true;
        },
      );
      await home.refreshAfterLocationChange();
      expect(home.state, isA<HomeError>());
      expect((home.state as HomeError).manualCityFailed, isTrue);
      expect(cancels, 1);
      // Same through the plain load path.
      await home.loadPrayerTimes();
      expect(cancels, 2);
      await home.close();
      await perm.close();
    });

    test('calendar GPS gate denied cancels; manual mode does not', () async {
      await _seed(manual: false);
      var cancels = 0;
      Future<bool> cancel() async {
        cancels++;
        return true;
      }

      final denied = await CalendarLocationContext.load(
        permissionGateway: _Gateway(check: LocationPermission.denied),
        cancelNotifications: cancel,
      );
      expect(denied.gate, CalendarLocationGate.permissionDenied);
      expect(cancels, 1);

      final refreshDenied = await CalendarLocationContext.refreshWithGps(
        permissionGateway: _Gateway(
          check: LocationPermission.denied,
          request: LocationPermission.denied,
        ),
        cancelNotifications: cancel,
      );
      expect(refreshDenied.gate, CalendarLocationGate.permissionDenied);
      expect(cancels, 2);

      await _seed(manual: true);
      final manual = await CalendarLocationContext.load(
        permissionGateway: _Gateway(check: LocationPermission.denied),
        cancelNotifications: cancel,
      );
      expect(manual.gate, CalendarLocationGate.ready);
      expect(cancels, 2); // manual city needs no permission, no cancel
    });

    test('all-polar horizon cancels explicitly, mixed does not', () async {
      var cancels = 0;
      Future<bool> cancel() async {
        cancels++;
        return true;
      }

      final polar = BackgroundRescheduleService.buildPrayerDaysDetailed(
        latitude: 78.2232,
        longitude: 15.6267,
        countryCode: '',
        ianaTimezone: 'Arctic/Longyearbyen',
        settings: const PrayerSettings(),
        days: 5,
        startDate: DateTime.utc(2026, 12, 1),
      );
      // Polar fallback (2026-12-23): Longyearbyen December now
      // calculates, so the explicit-cancel path is exercised with
      // a genuinely empty horizon below.
      expect(polar.days.every((d) => d.length == 6), isTrue);
      final emptyHorizon = <Map<String, tz.TZDateTime>>[const {}, const {}];
      expect(
        await BackgroundRescheduleService.cancelNotificationsIfHorizonEmpty(
          emptyHorizon,
          cancelNotifications: cancel,
        ),
        isTrue,
      );
      expect(cancels, 1);

      final mixed = <Map<String, tz.TZDateTime>>[
        const {},
        {'Fajr': tz.TZDateTime.utc(2026, 12, 2, 5)},
      ];
      expect(
        await BackgroundRescheduleService.cancelNotificationsIfHorizonEmpty(
          mixed,
          cancelNotifications: cancel,
        ),
        isFalse,
      );
      expect(cancels, 1);
    });
  });

  group('item 4: delete races (DataEpoch + background gate)', () {
    test('cacheLastLocation with stale epoch writes nothing', () async {
      final epoch = DataEpoch.current;
      DataEpoch.bump(); // delete landed after capture
      await BackgroundRescheduleService.cacheLastLocation(
        25.2048,
        55.2708,
        manual: false,
        epoch: epoch,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });

    test('LocationUtils: delete during geocode writes no country', () async {
      await _seed();
      final epoch = DataEpoch.current;
      final code = await LocationUtils.resolveCountryForFix(
        25.2048,
        55.2708,
        epoch: epoch,
        geocoder: (_, _) async {
          DataEpoch.bump(); // delete while geocoding
          return 'AE';
        },
      );
      expect(code, '');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocationUtils.countryCodePrefsKey), 'EG');
      expect(prefs.getDouble(LocationUtils.anchorLatPrefsKey), 30.0444);
    });

    test(
      'LocationUtils prepare/saveManual with stale epoch: no writes',
      () async {
        await _seed(manual: true);
        final epoch = DataEpoch.current;
        DataEpoch.bump();
        await LocationUtils.prepareForGpsFix(25.2048, 55.2708, epoch: epoch);
        await LocationUtils.saveManualCountry(
          'AE',
          25.2048,
          55.2708,
          epoch: epoch,
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(LocationUtils.countryCodePrefsKey), 'EG');
        expect(prefs.getDouble(LocationUtils.anchorLatPrefsKey), 30.0444);
      },
    );

    test('calendar load: delete during country retry -> no snapshot', () async {
      await _seed(manual: false);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(LocationUtils.countryCodePrefsKey);
      await prefs.remove(LocationUtils.anchorLatPrefsKey);
      await prefs.remove(LocationUtils.anchorLngPrefsKey);
      final epoch = DataEpoch.current;
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(),
        epoch: epoch,
        geocoder: (_, _) async {
          DataEpoch.bump();
          return 'EG';
        },
      );
      expect(result.gate, CalendarLocationGate.noLocation);
      expect(result.snapshot, isNull);
      expect(prefs.getString(LocationUtils.countryCodePrefsKey), isNull);
    });

    test(
      'calendar refreshWithGps: delete during fix -> nothing saved',
      () async {
        await _seed(manual: false);
        final epoch = DataEpoch.current;
        final result = await CalendarLocationContext.refreshWithGps(
          permissionGateway: _Gateway(),
          epoch: epoch,
          positionProvider: () async {
            DataEpoch.bump();
            return (lat: 25.2048, lng: 55.2708);
          },
          geocoder: (_, _) async => 'AE',
        );
        expect(result.gate, CalendarLocationGate.noLocation);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getDouble(BackgroundRescheduleService.prefsLat), 30.0444);
        expect(prefs.getString(LocationUtils.countryCodePrefsKey), 'EG');
      },
    );

    test(
      'onboarding skip: delete mid-transition stops commit writes',
      () async {
        await _seed(manual: true);
        final onboarding = OnboardingCubit(
          cancelNotifications: () async {
            DataEpoch.bump(); // delete lands during the transition
            return true;
          },
        );
        await onboarding.skipWithGps();
        await onboarding.close();
        final prefs = await SharedPreferences.getInstance();
        // Manual flag was never flipped after the delete bump.
        expect(
          prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
          isTrue,
        );
      },
    );

    test('scheduling with stale epoch writes no signatures', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'scheduled_notification_signatures_v1',
        '{"42":"old"}',
      );
      final epoch = DataEpoch.current;
      DataEpoch.bump();
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      await NotificationService.instance.schedulePrayerNotifications(
        [
          {'Fajr': DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 5)},
        ],
        azanEnabled: false,
        ianaTimezone: 'Africa/Cairo',
        requestPermission: false,
        epoch: epoch,
      );
      expect(
        prefs.getString('scheduled_notification_signatures_v1'),
        '{"42":"old"}',
      );
      expect(NotificationService.instance.lastScheduleReport, isNull);
    });

    test(
      'background gate helper: onboarding + location, after reload',
      () async {
        final prefs = await SharedPreferences.getInstance();
        expect(
          await BackgroundRescheduleService.backgroundGateAllows(prefs),
          isFalse,
        );
        await _seed(onboarding: false);
        expect(
          await BackgroundRescheduleService.backgroundGateAllows(prefs),
          isFalse,
        );
        await _seed(onboarding: true);
        expect(
          await BackgroundRescheduleService.backgroundGateAllows(prefs),
          isTrue,
        );
        await prefs.remove(BackgroundRescheduleService.prefsLat);
        expect(
          await BackgroundRescheduleService.backgroundGateAllows(prefs),
          isFalse,
        );
      },
    );

    test('background run refused by gate itself, prefs untouched', () async {
      // Onboarding not done but a location + signatures exist (task
      // already running when delete wiped onboarding): the gate —
      // checked before any plugin init — refuses, nothing written.
      await _seed(onboarding: false);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'scheduled_notification_signatures_v1',
        '{"42":"old"}',
      );
      final before = prefs.getKeys().toSet();
      final ok = await BackgroundRescheduleService.rescheduleNow();
      expect(ok, isFalse);
      expect(prefs.getKeys().toSet(), before);
      expect(
        prefs.getString('scheduled_notification_signatures_v1'),
        '{"42":"old"}',
      );
      expect(prefs.getBool('onboarding_done'), isFalse);
    });

    test(
      'schedule gate: onboarding gone after reload -> no signatures',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('onboarding_done', false);
        final tomorrow = DateTime.now().add(const Duration(days: 1));
        await NotificationService.instance.schedulePrayerNotifications(
          [
            {'Fajr': DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 5)},
          ],
          azanEnabled: false,
          ianaTimezone: 'Africa/Cairo',
          requestPermission: false,
          requireOnboardingGate: true,
        );
        expect(prefs.getString('scheduled_notification_signatures_v1'), isNull);
      },
    );
  });

  group('item 5: manual anchor + stale GPS renewal', () {
    test(
      'background manual country verifies anchor like home/calendar',
      () async {
        await _seed(manual: true);
        final prefs = await SharedPreferences.getInstance();
        // Anchor at the manual city: country trusted.
        expect(
          BackgroundRescheduleService.countryForBackground(
            prefs,
            30.0444,
            31.2357,
          ),
          'EG',
        );
        // Same cached code, coordinates far from its anchor: dropped.
        expect(
          BackgroundRescheduleService.countryForBackground(
            prefs,
            25.2048,
            55.2708,
          ),
          '',
        );
      },
    );

    test(
      'stale GPS + fix confirms same place: savedAt renewed, ready',
      () async {
        final staleAt = DateTime.now()
            .subtract(const Duration(days: 8))
            .millisecondsSinceEpoch;
        await _seed(manual: false, savedAtMs: staleAt);
        final result = await CalendarLocationContext.load(
          permissionGateway: _Gateway(),
          checkFreshFix: true,
          positionProvider: () async => (lat: 30.0480, lng: 31.2390),
        );
        expect(result.gate, CalendarLocationGate.ready);
        final prefs = await SharedPreferences.getInstance();
        final renewed = prefs.getInt(
          BackgroundRescheduleService.prefsLocationSavedAt,
        );
        expect(renewed, isNotNull);
        expect(renewed!, greaterThan(staleAt));
        expect(
          DateTime.now().millisecondsSinceEpoch - renewed,
          lessThan(const Duration(minutes: 1).inMilliseconds),
        );
      },
    );

    test(
      'stale GPS + fix fails: stale gate stays, savedAt untouched',
      () async {
        final staleAt = DateTime.now()
            .subtract(const Duration(days: 8))
            .millisecondsSinceEpoch;
        await _seed(manual: false, savedAtMs: staleAt);
        final result = await CalendarLocationContext.load(
          permissionGateway: _Gateway(),
          checkFreshFix: true,
          positionProvider: () async => throw Exception('no fix'),
        );
        expect(result.gate, CalendarLocationGate.staleGps);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getInt(BackgroundRescheduleService.prefsLocationSavedAt),
          staleAt,
        );
      },
    );
  });
}

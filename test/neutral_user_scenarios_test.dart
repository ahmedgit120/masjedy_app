import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/home/view/cubit/home_state.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'location_permission_gate_test.dart' show FakeGateway;

/// Independent user-scenario tests added by a neutral tester.
///
/// These tests intentionally assert the user-visible contract, not the
/// implementation. A failure here is a defect report, not something to
/// weaken or skip.
class _FakeHomeRepository extends HomeRepository {
  _FakeHomeRepository(this.result);

  final Either<Failure, AladhanPrayerTimesModel> result;
  int calls = 0;

  @override
  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async {
    calls++;
    return result;
  }
}

AladhanPrayerTimesModel _cairoModel() => AladhanPrayerTimesModel(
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await AppPreferences.init();
    hiveDir = await Directory.systemTemp.createTemp('masjedy_neutral_test');
    Hive.init(hiveDir.path);
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveDir.exists()) {
      await hiveDir.delete(recursive: true);
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
    PrayerSettingsService.resetCacheForTest();
    if (Hive.isBoxOpen(FavoriteRepo.boxName)) {
      await Hive.box<Map>(FavoriteRepo.boxName).clear();
    }
  });

  group('neutral user scenarios', () {
    test(
      'allow once across separate Home sessions asks again after expiry',
      () async {
        final gateway = FakeGateway(
          current: LocationPermission.denied,
          afterRequest: LocationPermission.whileInUse,
        );
        final repository = _FakeHomeRepository(Right(_cairoModel()));

        // First app open: the user grants location for this session.
        var permissionCubit = LocationPermissionCubit(gateway: gateway);
        var homeCubit = HomeCubit(
          repository: repository,
          locationPermissionCubit: permissionCubit,
        );
        await homeCubit.loadPrayerTimes();
        expect(homeCubit.state, isA<HomeLoaded>());
        expect(gateway.requestCalls, 1);
        expect(repository.calls, 1);
        await homeCubit.close();
        await permissionCubit.close();

        // Next app open: the one-time grant has expired and the user
        // declines the new request. No stale times should be loaded.
        gateway.current = LocationPermission.denied;
        gateway.afterRequest = LocationPermission.denied;
        permissionCubit = LocationPermissionCubit(gateway: gateway);
        homeCubit = HomeCubit(
          repository: repository,
          locationPermissionCubit: permissionCubit,
        );
        await homeCubit.loadPrayerTimes();
        expect(homeCubit.state, isA<HomePermissionDenied>());
        expect(gateway.requestCalls, 2);
        expect(repository.calls, 1);
        await homeCubit.close();
        await permissionCubit.close();

        // Third app open: asking again and granting loads times again.
        gateway.current = LocationPermission.denied;
        gateway.afterRequest = LocationPermission.whileInUse;
        permissionCubit = LocationPermissionCubit(gateway: gateway);
        homeCubit = HomeCubit(
          repository: repository,
          locationPermissionCubit: permissionCubit,
        );
        await homeCubit.loadPrayerTimes();
        expect(homeCubit.state, isA<HomeLoaded>());
        expect(gateway.requestCalls, 3);
        expect(repository.calls, 2);
        await homeCubit.close();
        await permissionCubit.close();
      },
    );

    test('manual city can be replaced by returning to GPS', () async {
      final cubit = OnboardingCubit();
      final egypt = kCountries.firstWhere((country) => country.code == 'EG');

      cubit.pickCountry(egypt);
      cubit.pickCity(egypt.cities.first);
      await cubit.confirm();
      expect(cubit.state, isA<OnboardingDone>());

      var prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('last_known_location_manual'), isTrue);
      await cubit.close();

      // Reopening Change Location creates a fresh cubit and restores
      // the manual city before the user chooses current location.
      final reopenedCubit = OnboardingCubit();
      await reopenedCubit.initFromCache();
      expect(reopenedCubit.state, isA<OnboardingCityPicked>());
      await reopenedCubit.skipWithGps();
      prefs = await SharedPreferences.getInstance();
      expect(reopenedCubit.state, isA<OnboardingDone>());
      expect(prefs.getBool('last_known_location_manual'), isFalse);

      await reopenedCubit.close();
    });

    test(
      'repeated prayer-setting switches persist the latest choice',
      () async {
        const egyptianHanafi = PrayerSettings(
          methodId: 'egyptian',
          madhab: 'hanafi',
          adjustments: {'fajr': 2},
        );
        const automaticShafi = PrayerSettings(madhab: 'shafi');

        await PrayerSettingsService.save(egyptianHanafi);
        var loaded = await PrayerSettingsService.load(forceReload: true);
        expect(loaded.methodId, 'egyptian');
        expect(loaded.madhab, 'hanafi');
        expect(loaded.adjustmentFor('fajr'), 2);

        await PrayerSettingsService.save(automaticShafi);
        loaded = await PrayerSettingsService.load(forceReload: true);
        expect(loaded.methodId, isNull);
        expect(loaded.madhab, 'shafi');
        expect(loaded.adjustmentFor('fajr'), 0);
        expect(loaded.cacheKeyFragment, isNot(egyptianHanafi.cacheKeyFragment));
      },
    );

    test(
      'delete my data clears preferences, favorites, settings, and cancels',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_known_location', '30.0444,31.2357');
        await prefs.setBool('last_known_location_manual', true);
        await PrayerSettingsService.save(
          const PrayerSettings(methodId: 'egyptian', madhab: 'hanafi'),
        );

        final favorites = await Hive.openBox<Map>(FavoriteRepo.boxName);
        await favorites.put('osm:way/1', {
          'id': 'osm:way/1',
          'name': 'الجامع الأزهر',
          'address': 'القاهرة',
          'distanceMeters': 450,
          'lat': 30.0459,
          'lng': 31.2627,
        });
        expect(favorites, isNotEmpty);

        var cancelCalls = 0;
        await DeleteMyDataService.deleteAll(
          cancelNotifications: () async {
            cancelCalls++;
            return true;
          },
          cancelBackgroundTasks: () async => true,
          clearImageCache: () async {},
        );

        expect(cancelCalls, 2); // initial + post-clear second pass
        expect(prefs.getKeys(), {'delete_my_data_tombstone_v1'});
        expect(favorites, isEmpty);

        // The settings are part of the data the user asked to delete.
        // Loading them in the same app session must not resurrect the
        // pre-delete in-memory copy.
        final loaded = await PrayerSettingsService.load();
        expect(loaded.methodId, isNull);
        expect(loaded.madhab, 'auto');
      },
    );

    test(
      'delete my data still clears local data if cancelling fails',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('cached_city_name', 'Cairo');
        final favorites = await Hive.openBox<Map>(FavoriteRepo.boxName);
        await favorites.put('osm:node/2', {
          'id': 'osm:node/2',
          'name': 'مسجد الحسين',
          'address': 'القاهرة',
          'distanceMeters': 900,
          'lat': 30.0478,
          'lng': 31.2630,
        });

        await DeleteMyDataService.deleteAll(
          cancelNotifications: () async => throw StateError('plugin missing'),
        );

        expect(prefs.getKeys(), {'delete_my_data_tombstone_v1'});
        expect(favorites, isEmpty);
      },
    );
  });
}

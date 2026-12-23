import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_states.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/home/view/cubit/home_state.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/mosque_search_repo.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_cubit.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_states.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'location_permission_gate_test.dart' show FakeGateway;

class FakeHomeRepository extends HomeRepository {
  FakeHomeRepository(this.result);
  final Either<Failure, AladhanPrayerTimesModel> result;
  int calls = 0;

  @override
  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async {
    calls++;
    return result;
  }
}

AladhanPrayerTimesModel cairoModel() => AladhanPrayerTimesModel(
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
  methodId: 'egypt',
  settingsKey: '',
  ianaTimezone: 'Africa/Cairo',
  source: 'local',
);

Position pos(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime.now(),
  accuracy: 10,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await AppPreferences.init();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  group('onboarding cubit', () {
    test('pickCity before country is ignored, not a cast crash', () async {
      final cubit = OnboardingCubit();
      cubit.pickCity(kCountries.first.cities.first);
      expect(cubit.state, isA<OnboardingInitial>());
      await cubit.close();
    });

    test('pick country then city, confirm persists manual city', () async {
      final cubit = OnboardingCubit();
      final egypt = kCountries.firstWhere((c) => c.code == 'EG');
      cubit.pickCountry(egypt);
      cubit.pickCity(egypt.cities.first);
      expect(cubit.state, isA<OnboardingCityPicked>());
      await cubit.confirm();
      expect(cubit.state, isA<OnboardingDone>());
      expect(await OnboardingCubit.isOnboardingDone(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('last_known_location_manual'), isTrue);
      await cubit.close();
    });

    test('skipWithGps marks done and GPS mode', () async {
      final cubit = OnboardingCubit();
      await cubit.skipWithGps();
      expect(await OnboardingCubit.isOnboardingDone(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('last_known_location_manual'), isFalse);
      await cubit.close();
    });

    test('initFromCache with unknown country does not crash', () async {
      SharedPreferences.setMockInitialValues({
        'cached_country_name': 'Atlantis',
        'cached_city_name': 'Nowhere',
      });
      await AppPreferences.init();
      final cubit = OnboardingCubit();
      await cubit.initFromCache();
      expect(cubit.state, isA<OnboardingInitial>());
      await cubit.close();
    });
  });

  group('home cubit permission flow (user scenarios)', () {
    test(
      'denied on open: asks, then permission screen, no stale times',
      () async {
        final gateway = FakeGateway(
          current: LocationPermission.denied,
          afterRequest: LocationPermission.denied,
        );
        final perm = LocationPermissionCubit(gateway: gateway);
        final repo = FakeHomeRepository(Right(cairoModel()));
        final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
        await home.loadPrayerTimes();
        expect(gateway.requestCalls, 1);
        expect(home.state, isA<HomePermissionDenied>());
        expect((home.state as HomePermissionDenied).permanentlyDenied, isFalse);
        expect(repo.calls, 0);
        await home.close();
        await perm.close();
      },
    );

    test('allow once: granted this open, times load', () async {
      final gateway = FakeGateway(
        current: LocationPermission.denied,
        afterRequest: LocationPermission.whileInUse,
      );
      final perm = LocationPermissionCubit(gateway: gateway);
      final repo = FakeHomeRepository(Right(cairoModel()));
      final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
      await home.loadPrayerTimes();
      expect(home.state, isA<HomeLoaded>());
      expect(repo.calls, 1);
      await home.close();
      await perm.close();
    });

    test('deniedForever: no dialog, settings variant', () async {
      final gateway = FakeGateway(current: LocationPermission.deniedForever);
      final perm = LocationPermissionCubit(gateway: gateway);
      final home = HomeCubit(
        repository: FakeHomeRepository(Right(cairoModel())),
        locationPermissionCubit: perm,
      );
      await home.loadPrayerTimes();
      expect(gateway.requestCalls, 0);
      expect((home.state as HomePermissionDenied).permanentlyDenied, isTrue);
      await home.close();
      await perm.close();
    });

    test('service disabled: permission screen, no dialog', () async {
      final gateway = FakeGateway(serviceEnabled: false);
      final perm = LocationPermissionCubit(gateway: gateway);
      final home = HomeCubit(
        repository: FakeHomeRepository(Right(cairoModel())),
        locationPermissionCubit: perm,
      );
      await home.loadPrayerTimes();
      expect(gateway.requestCalls, 0);
      expect(home.state, isA<HomePermissionDenied>());
      await home.close();
      await perm.close();
    });

    test('repository failure surfaces as error after retries', () async {
      final gateway = FakeGateway(current: LocationPermission.whileInUse);
      final perm = LocationPermissionCubit(gateway: gateway);
      final repo = FakeHomeRepository(Left(ServerFailure('boom', 500)));
      final home = HomeCubit(repository: repo, locationPermissionCubit: perm);
      await home.loadPrayerTimes();
      expect(home.state, isA<HomeError>());
      expect(repo.calls, 3);
      await home.close();
      await perm.close();
    });
  });

  group('favorite cubit', () {
    late Directory dir;
    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('masjedy_fav_cubit');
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

    test('load, toggle on, toggle off round-trip', () async {
      final cubit = FavoriteCubit();
      await cubit.loadFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cubit.state, isA<FavoriteSuccess>());
      expect((cubit.state as FavoriteSuccess).favorites, isEmpty);

      const fav = FavoriteModel(
        id: 'osm:way/1',
        name: 'الجامع الأزهر',
        address: 'القاهرة',
        distanceMeters: 450,
        lat: 30.0459,
        lng: 31.2627,
      );
      await cubit.toggleFavorite(fav);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((cubit.state as FavoriteSuccess).favorites, hasLength(1));

      await cubit.toggleFavorite(fav);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((cubit.state as FavoriteSuccess).favorites, isEmpty);
      await cubit.close();
    });
  });

  group('mosque search cubit', () {
    test('load success, Arabic search filters, empty query restores', () async {
      final cubit = MosqueSearchCubit(repo: FakeMosqueRepo());
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      expect(cubit.state, isA<MosqueSearchSuccess>());
      expect((cubit.state as MosqueSearchSuccess).mosques, hasLength(2));
      cubit.search('الأزهر');
      expect((cubit.state as MosqueSearchSuccess).mosques, hasLength(1));
      cubit.search('   ');
      expect((cubit.state as MosqueSearchSuccess).mosques, hasLength(2));
      cubit.search('لا يوجد مسجد بهذا الاسم');
      expect((cubit.state as MosqueSearchSuccess).mosques, isEmpty);
      await cubit.close();
    });

    test('search before load does not fabricate success', () async {
      final cubit = MosqueSearchCubit(repo: FakeMosqueRepo());
      cubit.search('الأزهر');
      expect(cubit.state, isA<MosqueSearchInitial>());
      await cubit.close();
    });

    test('fetch failure without cache surfaces retryable error', () async {
      final cubit = MosqueSearchCubit(repo: FakeMosqueRepo(fail: true));
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      expect(cubit.state, isA<MosqueSearchError>());
      await cubit.close();
    });
  });
}

class FakeMosqueRepo extends MosqueSearchRepo {
  FakeMosqueRepo({this.fail = false});
  final bool fail;

  static const _mosques = [
    MosqueModel(
      id: 'osm:way/1',
      name: 'الجامع الأزهر',
      address: 'شارع الأزهر، القاهرة',
      distanceMeters: 450,
      bearingDegrees: 60,
      lat: 30.0459,
      lng: 31.2627,
    ),
    MosqueModel(
      id: 'osm:node/2',
      name: 'مسجد الحسين',
      address: 'ميدان الحسين، القاهرة',
      distanceMeters: 900,
      bearingDegrees: 45,
      lat: 30.0478,
      lng: 31.2630,
    ),
  ];

  @override
  Future<List<MosqueModel>?> loadCache({
    required double lat,
    required double lng,
    DateTime? now,
  }) async => null;

  @override
  Future<List<MosqueModel>> fetchNearbyMosques({
    required double lat,
    required double lng,
  }) async {
    if (fail) throw Exception('network down');
    return _mosques;
  }

  @override
  Future<void> saveCache({
    required double lat,
    required double lng,
    required List<MosqueModel> mosques,
    DateTime? now,
  }) async {}

  @override
  Future<List<MosqueModel>> enrichImages(List<MosqueModel> mosques) async =>
      mosques;
}

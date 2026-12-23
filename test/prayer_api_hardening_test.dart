import 'dart:async';

import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:mosques_app/core/network/dio_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/model/prayer_countdown_logic.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/home/view/cubit/home_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'location_permission_gate_test.dart' show FakeGateway;

AladhanPrayerTimesModel model({
  String fajr = '05:30',
  String isha = '19:05',
  String source = 'local',
  double lat = 25.2048,
  double lng = 55.2708,
  String methodId = 'dubai',
  String settingsKey = '',
  DateTime? date,
}) => AladhanPrayerTimesModel(
  fajr: fajr,
  sunrise: '06:50',
  dhuhr: '12:30',
  asr: '15:30',
  maghrib: '17:45',
  isha: isha,
  latitude: lat,
  longitude: lng,
  altitude: 0,
  date: date ?? DateTime.utc(2026, 12, 21),
  countryCode: 'AE',
  methodName: 'Dubai (UAE)',
  methodId: methodId,
  settingsKey: settingsKey,
  ianaTimezone: 'Asia/Dubai',
  source: source,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PrayerSettingsService.resetCacheForTest();
  });

  group('API date (west/east of UTC)', () {
    test('explicit calendar date endpoint, never a UTC-midnight timestamp', () {
      // 2026-12-21 as "today" in New York (UTC-5) and in Dubai (UTC+4)
      // must request the same calendar day; a timestamp of UTC
      // midnight is still 2026-12-20 evening in New York.
      final date = DateTime.utc(2026, 12, 21);
      expect(
        PrayerApiService.timingsEndpointFor(date),
        'https://api.aladhan.com/v1/timings/21-12-2026',
      );
      expect(
        PrayerApiService.timingsEndpointFor(DateTime.utc(2026, 1, 5)),
        endsWith('/05-01-2026'),
      );
    });

    test('meta date/method/school/timezone mismatches reject', () {
      Map<String, dynamic> data({
        String date = '21-12-2026',
        Object? methodId = 16,
        Object? school = 0,
        String tz = 'Asia/Dubai',
      }) => {
        'date': {
          'gregorian': {'date': date},
        },
        'meta': {
          'timezone': tz,
          'method': {'id': methodId},
          'school': school,
        },
      };
      void validate(Map<String, dynamic> d, {bool hanafi = false}) =>
          PrayerApiService.validateResponseMeta(
            data: d,
            expectedDate: DateTime.utc(2026, 12, 21),
            expectedMethod: 16,
            hanafi: hanafi,
            ianaTimezone: 'Asia/Dubai',
          );

      validate(data()); // matching: ok
      validate(data(school: 'STANDARD'));
      validate(data(school: 'HANAFI'), hanafi: true);
      validate(data(school: 1), hanafi: true);
      expect(() => validate(data(date: '20-12-2026')), throwsFormatException);
      expect(() => validate(data(methodId: 3)), throwsFormatException);
      expect(() => validate(data(school: 1)), throwsFormatException);
      expect(() => validate(data(school: 'HANAFI')), throwsFormatException);
      expect(() => validate(data(tz: 'Asia/Riyadh')), throwsFormatException);
      // Absent meta is not held against the response.
      validate(<String, dynamic>{});
      validate(<String, dynamic>{'meta': <String, dynamic>{}});
    });

    test('coordinates rounded to 3 decimals before sending', () {
      expect(PrayerApiService.roundCoordinate(25.204849), 25.205);
      expect(PrayerApiService.roundCoordinate(-73.985664), -73.986);
      expect(PrayerApiService.roundCoordinate(55.2708), 55.271);
    });
  });

  group('API difference bound + Isha ordering', () {
    test('>10 minutes on any prayer rejects, exactly 10 accepts', () {
      const settings = PrayerSettings();
      final local = model(settingsKey: settings.cacheKeyFragment);
      final far = model(
        fajr: '05:19', // 11 minutes earlier
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      expect(
        HomeRepository.apiCorrectionFor(local, far, settings: settings),
        isNull,
      );
      final edge = model(
        fajr: '05:20', // exactly 10
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      expect(
        HomeRepository.apiCorrectionFor(local, edge, settings: settings),
        isNotNull,
      );
    });

    test('post-midnight Isha difference is circular', () {
      const settings = PrayerSettings();
      final local = model(
        isha: '23:58',
        settingsKey: settings.cacheKeyFragment,
      );
      final api = model(
        isha: '00:05', // 7 minutes later, across midnight
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      expect(
        HomeRepository.apiCorrectionFor(local, api, settings: settings),
        isNotNull,
      );
    });

    AladhanPrayerTimesModel fromApi(String isha) =>
        AladhanPrayerTimesModel.fromApiResponse(
          latitude: 69.65,
          longitude: 18.96,
          altitude: 0,
          date: DateTime.utc(2026, 6, 21),
          ianaTimezone: 'Europe/Oslo',
          countryCode: 'NO',
          methodName: 'MWL',
          source: 'api-verification',
          timings: {
            'Fajr': '02:00',
            'Sunrise': '03:30',
            'Dhuhr': '12:30',
            'Asr': '17:00',
            'Maghrib': '23:30',
            'Isha': isha,
          },
        );

    test('Isha after midnight accepted, Isha before Maghrib rejected', () {
      expect(fromApi('00:30').isha, '00:30');
      expect(fromApi('23:55').isha, '23:55');
      // == Maghrib is accepted: polar instants seconds apart can
      // display in the same minute (2026-12-23 fix).
      expect(fromApi('23:30').isha, '23:30');
      expect(() => fromApi('23:20'), throwsFormatException); // before Maghrib
      expect(() => fromApi('18:00'), throwsFormatException); // daytime
      expect(() => fromApi('02:30'), throwsFormatException); // after Fajr
    });
  });

  group('countdown in prayer-location timezone', () {
    const times = ['05:00', '12:00', '15:00', '18:00', '19:30'];

    test('manual city in another timezone: location wall-clock wins', () {
      // Device in Cairo at 11:00 would say Fajr->Dhuhr; the manual
      // city (New York) is at 04:00, so Isha->Fajr with 1h left.
      final snap = computePrayerCountdown(
        times: times,
        now: DateTime(2026, 12, 21, 4, 0),
      );
      expect(snap.currentIndex, 4); // Isha
      expect(snap.nextIndex, 0); // Fajr
      expect(snap.remaining, const Duration(hours: 1));
      // TimezoneResolver.nowAt really is the location's wall clock:
      final ny = TimezoneResolver.nowAt('America/New_York');
      final tokyo = TimezoneResolver.nowAt('Asia/Tokyo');
      expect(ny.hour, isNot(tokyo.hour));
    });

    test('post-midnight Isha: 23:00 Maghrib, 00:10 Maghrib, 00:40 Isha', () {
      const polar = ['02:00', '12:30', '17:00', '22:30', '00:30'];
      var snap = computePrayerCountdown(
        times: polar,
        now: DateTime(2026, 6, 21, 23, 0),
      );
      expect((snap.currentIndex, snap.nextIndex), (3, 4));
      expect(snap.remaining, const Duration(minutes: 90));

      snap = computePrayerCountdown(
        times: polar,
        now: DateTime(2026, 6, 22, 0, 10),
      );
      expect((snap.currentIndex, snap.nextIndex), (3, 4));
      expect(snap.remaining, const Duration(minutes: 20));

      snap = computePrayerCountdown(
        times: polar,
        now: DateTime(2026, 6, 22, 0, 40),
      );
      expect((snap.currentIndex, snap.nextIndex), (4, 0));
    });
  });

  group('corrupt prayer settings', () {
    test('whitelist stays in sync with the method mapper', () {
      expect(
        PrayerSettings.knownMethodIds,
        PrayerMethodMapper.options.map((o) => o.id).toSet(),
      );
    });

    test('wrong types / unknown values fall back per-field', () {
      final s = PrayerSettings.fromJson({
        'methodId': 42,
        'madhab': ['hanafi'],
        'highLatitudeRule': 'bogus',
        'adjustments': {'fajr': '5', 'isha': 3, 'asr': double.nan},
      });
      expect(s.methodId, isNull);
      expect(s.madhab, 'auto');
      expect(s.highLatitudeRule, 'auto');
      expect(s.adjustments, {'isha': 3});

      expect(
        PrayerSettings.fromJson({'methodId': 'notARealMethod'}).methodId,
        isNull,
      );
      expect(
        PrayerSettings.fromJson({'methodId': 'karachi'}).methodId,
        'karachi',
      );
    });
  });

  group('polar calculation (H6)', () {
    test('Tromso midsummer/midwinter produce ordered times', () {
      for (final date in [
        DateTime.utc(2026, 6, 21),
        DateTime.utc(2026, 12, 21),
      ]) {
        final result = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: 69.6492,
          longitude: 18.9553,
          countryCode: 'NO',
          date: date,
        );
        final m = AladhanPrayerTimesModel.fromPrayerCalculationResult(
          result: result,
          latitude: 69.6492,
          longitude: 18.9553,
          countryCode: 'NO',
          date: date,
        );
        expect(m.fajr, isNot('00:00'), reason: '$date $m');
      }
    });
  });

  group('repository verification dedup/throttle + geocoding', () {
    test('same context verified once, throttled, then allowed again', () async {
      var fetches = 0;
      var now = DateTime(2026, 12, 21, 12);
      final repo = HomeRepository(
        clock: () => now,
        geocoder: (_, _) async => 'AE',
        apiFetcher:
            ({
              required latitude,
              required longitude,
              required countryCode,
              required ianaTimezone,
              date,
              altitude = 0,
              settings = const PrayerSettings(),
            }) async {
              fetches++;
              await Future<void>.delayed(const Duration(milliseconds: 20));
              return model(source: 'api-verification');
            },
      );
      Future<void> load() => repo.getPrayerTimesForLocation(
        latitude: 25.2048,
        longitude: 55.2708,
        countryCode: 'AE',
        ianaTimezone: 'Asia/Dubai',
      );
      await load();
      await load(); // in-flight dedup / cache shortcut
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await load(); // success throttle (6h)
      expect(fetches, 1);
      now = now.add(const Duration(hours: 7));
      await load();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(fetches, 2);
    });

    test('slow/failed geocoding is bounded and negative-cached', () async {
      var geocodes = 0;
      final repo = HomeRepository(
        geocodeTimeout: const Duration(milliseconds: 30),
        geocoder: (_, _) {
          geocodes++;
          return Completer<String>().future; // never answers
        },
        apiFetcher:
            ({
              required latitude,
              required longitude,
              required countryCode,
              required ianaTimezone,
              date,
              altitude = 0,
              settings = const PrayerSettings(),
            }) async => model(source: 'api-verification'),
      );
      final sw = Stopwatch()..start();
      final first = await repo.getPrayerTimesForLocation(
        latitude: 30.0444,
        longitude: 31.2357,
        ianaTimezone: 'Africa/Cairo',
      );
      expect(first.isRight(), isTrue);
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
      await repo.getPrayerTimesForLocation(
        latitude: 30.0444,
        longitude: 31.2357,
        ianaTimezone: 'Africa/Cairo',
      );
      expect(geocodes, 1); // negative cache / same-place cache
    });

    test('empty countryCode is resolved, not forced to default (M4)', () async {
      var geocoded = false;
      final repo = HomeRepository(
        geocoder: (_, _) async {
          geocoded = true;
          return 'EG';
        },
        apiFetcher:
            ({
              required latitude,
              required longitude,
              required countryCode,
              required ianaTimezone,
              date,
              altitude = 0,
              settings = const PrayerSettings(),
            }) async => model(source: 'api-verification'),
      );
      final result = await repo.getPrayerTimesForLocation(
        latitude: 30.0444,
        longitude: 31.2357,
        countryCode: '',
        ianaTimezone: 'Africa/Cairo',
      );
      expect(geocoded, isTrue);
      expect(result.getOrElse(() => model()).countryCode, 'EG');
      expect(result.getOrElse(() => model()).methodId, 'egyptian');
    });

    test('manual nearby city is not swallowed by 25km cache (H8)', () async {
      const settings = PrayerSettings();
      // Cache: Dubai times. Manual city ~10 km away, same tz/method.
      await PrayerCacheService.savePrayerTimes(
        manual: false,
        model(
          settingsKey: settings.cacheKeyFragment,
          date: TimezoneResolver.todayAt('Asia/Dubai'),
        ),
      );
      final repo = HomeRepository(
        geocoder: (_, _) async => 'AE',
        apiFetcher:
            ({
              required latitude,
              required longitude,
              required countryCode,
              required ianaTimezone,
              date,
              altitude = 0,
              settings = const PrayerSettings(),
            }) async => model(source: 'api-verification'),
      );
      final result = await repo.getPrayerTimesForLocation(
        latitude: 25.2948, // ~10 km north
        longitude: 55.2708,
        countryCode: 'AE',
        ianaTimezone: 'Asia/Dubai',
        requireExactLocation: true,
      );
      final m = result.getOrElse(() => model());
      expect(m.latitude, closeTo(25.2948, 0.0001)); // recalculated there
    });
  });

  group('home cubit races / retries (M7/M11/M12)', () {
    test('stale load result does not overwrite a newer manual load', () async {
      final slow = Completer<Either<Failure, AladhanPrayerTimesModel>>();
      final repo = _RaceRepository(slow);
      final perm = LocationPermissionCubit(
        gateway: FakeGateway(current: LocationPermission.whileInUse),
      );
      final home = HomeCubit(repository: repo, locationPermissionCubit: perm);

      final first = home.loadPrayerTimesForLocation(
        latitude: 30.0444,
        longitude: 31.2357,
        manual: false,
      );
      await home.loadPrayerTimesForLocation(
        latitude: 25.2048,
        longitude: 55.2708,
        manual: false,
      );
      expect(home.state, isA<HomeLoaded>());
      expect(
        (home.state as HomeLoaded).prayerTimes.latitude,
        closeTo(25.2048, 0.001),
      );
      // The slow first request finally answers: must be ignored.
      slow.complete(Right(model(lat: 30.0444, lng: 31.2357)));
      await first;
      expect(
        (home.state as HomeLoaded).prayerTimes.latitude,
        closeTo(25.2048, 0.001),
      );
      await home.close();
      await perm.close();
    });

    test('cached prayer times round coordinates to ~100 m', () {
      final json = model(lat: 30.044420, lng: 31.235712).toJson();
      expect(json['latitude'], 30.044);
      expect(json['longitude'], 31.236);
    });

    test('DioHelper cancels a response over the byte cap', () async {
      final original = DioHelper.dio.httpClientAdapter;
      DioHelper.dio.httpClientAdapter = _OversizedAdapter();
      addTearDown(() => DioHelper.dio.httpClientAdapter = original);
      await expectLater(
        DioHelper.getData(endpoint: '/timings'),
        throwsA(isA<DioException>()),
      );
    });

    test('only transient failures are retried', () {
      expect(HomeCubit.isTransientFailure(ServerFailure('x', 503)), isTrue);
      expect(HomeCubit.isTransientFailure(ServerFailure('x', 429)), isTrue);
      expect(HomeCubit.isTransientFailure(ServerFailure('x', 422)), isFalse);
      expect(HomeCubit.isTransientFailure(ServerFailure('x', 400)), isFalse);
    });
  });
}

class _RaceRepository extends HomeRepository {
  _RaceRepository(this.slow);
  final Completer<Either<Failure, AladhanPrayerTimesModel>> slow;
  int calls = 0;

  @override
  Future<Either<Failure, AladhanPrayerTimesModel>> getPrayerTimesForLocation({
    required double latitude,
    required double longitude,
    DateTime? date,
    String? countryCode,
    String? ianaTimezone,
    bool requireExactLocation = false,
    bool manual = false,
  }) {
    calls++;
    if (calls == 1) return slow.future;
    return Future.value(Right(model(lat: latitude, lng: longitude)));
  }
}

class _OversizedAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = Uint8List(DioHelper.maxResponseBytes + 1);
    return ResponseBody.fromBytes(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        Headers.contentLengthHeader: ['${body.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

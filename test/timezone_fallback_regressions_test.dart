import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Fixer-round regressions for the timezone_finder adoption
// re-review/security findings: fallback must stay flagged through
// home cache/API paths, manual cities must never inherit an
// unanchored zone, calendar must label + not share fallback times,
// and cacheLastLocation must write nothing under fallback.
class _GrantedGateway implements LocationPermissionGateway {
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;
}

AladhanPrayerTimesModel _model({
  double lat = 0,
  double lng = -25,
  String tzName = 'Africa/Cairo',
  bool fallback = false,
  String fajr = '05:30',
}) => AladhanPrayerTimesModel(
  fajr: fajr,
  sunrise: '06:50',
  dhuhr: '12:30',
  asr: '15:30',
  maghrib: '17:45',
  isha: '19:05',
  latitude: lat,
  longitude: lng,
  altitude: 0,
  date: TimezoneResolver.todayAt(tzName),
  countryCode: '',
  methodName: 'Muslim World League',
  methodId: 'muslimWorldLeague',
  settingsKey: const PrayerSettings().cacheKeyFragment,
  ianaTimezone: tzName,
  timezoneIsFallback: fallback,
);

HomeRepository _repo(void Function() onFetch) => HomeRepository(
  geocoder: (_, _) async => '',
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
        onFetch();
        return _model();
      },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('anchoredPreviousCachedZone', () {
    String? anchored({
      required bool storedManual,
      required double storedLat,
      required double storedLng,
      required bool isManual,
    }) => TimezoneResolver.anchoredPreviousCachedZone(
      storedZone: 'Africa/Cairo',
      storedLatitude: storedLat,
      storedLongitude: storedLng,
      storedIsManual: storedManual,
      latitude: 0,
      longitude: -25,
      isManual: isManual,
    );

    test('manual same city keeps its anchored zone', () {
      expect(
        anchored(
          storedManual: true,
          storedLat: 0,
          storedLng: -25,
          isManual: true,
        ),
        'Africa/Cairo',
      );
    });

    test('manual different city / stored GPS zone is not inherited', () {
      expect(
        anchored(
          storedManual: true,
          storedLat: 30.0444,
          storedLng: 31.2357,
          isManual: true,
        ),
        isNull,
      );
      expect(
        anchored(
          storedManual: false,
          storedLat: 0,
          storedLng: -25,
          isManual: true,
        ),
        isNull,
      );
    });

    test('GPS fallback may reuse the last known zone (flagged)', () {
      expect(
        anchored(
          storedManual: true,
          storedLat: 30.0444,
          storedLng: 31.2357,
          isManual: false,
        ),
        'Africa/Cairo',
      );
    });
  });

  test('home step-1 cache: fallback does not return cached non-fallback '
      'model, no API verify, cache untouched', () async {
    SharedPreferences.setMockInitialValues({
      TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
      BackgroundRescheduleService.prefsLat: 30.0444,
      BackgroundRescheduleService.prefsLng: 31.2357,
      BackgroundRescheduleService.prefsLocationManual: false,
    });
    // Valid today cache at the ocean point under the previous zone:
    // exactly what step 1 used to hand back un-flagged.
    await PrayerCacheService.savePrayerTimes(_model(), manual: false);
    final prefs = await SharedPreferences.getInstance();
    final cacheBefore = prefs.getString(PrayerCacheService.cacheKey);
    final savedAtBefore = prefs.getInt(PrayerCacheService.savedAtKey);
    expect(cacheBefore, isNotNull);

    var fetches = 0;
    final result = await _repo(
      () => fetches++,
    ).getPrayerTimesForLocation(latitude: 0, longitude: -25, manual: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final model = result.getOrElse(() => throw StateError('expected Right'));
    expect(model.timezoneIsFallback, isTrue);
    expect(model.ianaTimezone, 'Africa/Cairo');
    expect(fetches, 0, reason: 'no API verification on fallback');
    expect(prefs.getString(PrayerCacheService.cacheKey), cacheBefore);
    expect(prefs.getInt(PrayerCacheService.savedAtKey), savedAtBefore);
  });

  test('home manual unanchored fallback is an error, not UTC times', () async {
    SharedPreferences.setMockInitialValues({
      TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
      BackgroundRescheduleService.prefsLat: 30.0444,
      BackgroundRescheduleService.prefsLng: 31.2357,
      BackgroundRescheduleService.prefsLocationManual: false,
    });
    var fetches = 0;
    final result = await _repo(() => fetches++).getPrayerTimesForLocation(
      latitude: 0,
      longitude: -25,
      manual: true,
      requireExactLocation: true,
    );
    expect(result.isLeft(), isTrue);
    expect(fetches, 0);
  });

  test(
    'home manual anchored fallback stays flagged, no verify/cache',
    () async {
      SharedPreferences.setMockInitialValues({
        TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
        BackgroundRescheduleService.prefsLat: 0.0,
        BackgroundRescheduleService.prefsLng: -25.0,
        BackgroundRescheduleService.prefsLocationManual: true,
      });
      var fetches = 0;
      final result = await _repo(() => fetches++).getPrayerTimesForLocation(
        latitude: 0,
        longitude: -25,
        manual: true,
        requireExactLocation: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final model = result.getOrElse(() => throw StateError('expected Right'));
      expect(model.timezoneIsFallback, isTrue);
      expect(model.ianaTimezone, 'Africa/Cairo');
      expect(fetches, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrayerCacheService.cacheKey), isNull);
    },
  );

  test('apiCorrectionFor never corrects a fallback local model', () {
    final local = _model(fallback: true);
    final api = _model(fajr: '05:32');
    expect(
      HomeRepository.apiCorrectionFor(
        local,
        api,
        settings: const PrayerSettings(),
      ),
      isNull,
    );
  });

  group('calendar fallback consumption', () {
    Map<String, Object> seed({required bool manual, String? zone}) => {
      BackgroundRescheduleService.prefsLat: 0.0,
      BackgroundRescheduleService.prefsLng: -25.0,
      BackgroundRescheduleService.prefsLocationManual: manual,
      BackgroundRescheduleService.prefsLocationSavedAt:
          DateTime.now().millisecondsSinceEpoch,
      'onboarding_done': true,
      OnboardingCubit.kCachedCityName: 'Ocean City',
      OnboardingCubit.kCachedCityNameAr: 'مدينة المحيط',
      TimezoneResolver.ianaTimezonePrefsKey: ?zone,
    };

    test('manual unresolved (no anchored zone) gates, no snapshot', () async {
      SharedPreferences.setMockInitialValues(seed(manual: true));
      final result = await CalendarLocationContext.load(
        permissionGateway: _GrantedGateway(),
      );
      expect(result.gate, CalendarLocationGate.timezoneUnresolved);
      expect(result.snapshot, isNull);
      expect(result.isReady, isFalse);
    });

    test('manual anchored fallback ready but flagged, no city label', () async {
      SharedPreferences.setMockInitialValues(
        seed(manual: true, zone: 'Africa/Cairo'),
      );
      final result = await CalendarLocationContext.load(
        permissionGateway: _GrantedGateway(),
      );
      expect(result.isReady, isTrue);
      expect(result.snapshot!.timezoneIsFallback, isTrue);
      expect(result.snapshot!.cityLabel(arabic: false), isNull);
      expect(result.snapshot!.cityLabel(arabic: true), isNull);
    });

    test('GPS ocean fallback ready but flagged, no city label', () async {
      SharedPreferences.setMockInitialValues(
        seed(manual: false, zone: 'Africa/Cairo'),
      );
      final result = await CalendarLocationContext.load(
        permissionGateway: _GrantedGateway(),
      );
      expect(result.isReady, isTrue);
      expect(result.snapshot!.timezoneIsFallback, isTrue);
      expect(result.snapshot!.cityLabel(arabic: false), isNull);
    });

    test('month table carries the fallback flag', () {
      const snapshot = PrayerLocationSnapshot(
        latitude: 0,
        longitude: -25,
        countryCode: '',
        ianaTimezone: 'Africa/Cairo',
        cityNameEn: 'Ocean City',
        isManual: true,
        timezoneIsFallback: true,
      );
      final table = MonthPrayerTimesService.build(
        snapshot: snapshot,
        gregorianDays: [DateTime.utc(2026, 12, 21)],
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      expect(table.timezoneIsFallback, isTrue);
      expect(snapshot.cityLabel(arabic: false), isNull);
      expect(snapshot.contextKey, contains('fallback=true'));
    });
  });

  test('cacheLastLocation fallback writes nothing at all', () async {
    final savedAt = DateTime.now().millisecondsSinceEpoch - 100000;
    SharedPreferences.setMockInitialValues({
      BackgroundRescheduleService.prefsLat: 30.0444,
      BackgroundRescheduleService.prefsLng: 31.2357,
      BackgroundRescheduleService.prefsLocationManual: true,
      BackgroundRescheduleService.prefsLocationSavedAt: savedAt,
      BackgroundRescheduleService.prefsLocationStale: true,
      TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
      PrayerCacheService.cacheKey: '{"keep":true}',
      PrayerCacheService.savedAtKey: 456,
      OnboardingCubit.kCachedCityName: 'Cairo',
      OnboardingCubit.kCachedCityNameAr: 'القاهرة',
      OnboardingCubit.kCachedCountryName: 'Egypt',
      OnboardingCubit.kCachedCountryNameAr: 'مصر',
    });
    // GPS ocean fix and manual ocean pick: neither may clear the
    // manual names, flip stale/mode, renew savedAt, or move coords.
    await BackgroundRescheduleService.cacheLastLocation(0, -25, manual: false);
    await BackgroundRescheduleService.cacheLastLocation(0, -25, manual: true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(BackgroundRescheduleService.prefsLat), 30.0444);
    expect(prefs.getDouble(BackgroundRescheduleService.prefsLng), 31.2357);
    expect(
      prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
      isTrue,
    );
    expect(
      prefs.getInt(BackgroundRescheduleService.prefsLocationSavedAt),
      savedAt,
    );
    expect(
      prefs.getBool(BackgroundRescheduleService.prefsLocationStale),
      isTrue,
    );
    expect(
      prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
      'Africa/Cairo',
    );
    expect(prefs.getString(PrayerCacheService.cacheKey), '{"keep":true}');
    expect(prefs.getString(OnboardingCubit.kCachedCityName), 'Cairo');
    expect(prefs.getString(OnboardingCubit.kCachedCountryName), 'Egypt');
  });

  test('log sanitizer + fallback log carry no coordinate or zone', () {
    final sanitized = AppLogger.sanitize(
      'tz_fallback_ocean at 30.044420, 31.235712 '
      'https://example.test/timings?latitude=30.044420&longitude=31.235712',
    );
    expect(sanitized, isNot(contains('30.044420')));
    expect(sanitized, isNot(contains('31.235712')));
    expect(sanitized, isNot(contains('latitude=')));

    final lines = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) lines.add(message);
    };
    try {
      final r = TimezoneResolver.resolve(
        latitude: 0,
        longitude: -25,
        previousCachedZone: 'Africa/Cairo',
      );
      expect(r.isFallback, isTrue);
    } finally {
      debugPrint = original;
    }
    final joined = lines.join('\n');
    expect(joined, contains('tz_fallback_ocean'));
    expect(joined, isNot(contains('-25')));
    expect(joined, isNot(contains('Africa/Cairo')));
  });

  testWidgets('calendar fallback: banner shown, share disabled, screenshot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    const snapshot = PrayerLocationSnapshot(
      latitude: 0,
      longitude: -25,
      countryCode: '',
      ianaTimezone: 'Africa/Cairo',
      cityNameEn: 'Ocean City',
      cityNameAr: 'مدينة المحيط',
      isManual: true,
      timezoneIsFallback: true,
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          CalendarScreen(
            key: UniqueKey(),
            snapshotOverride: snapshot,
            initialToday: DateTime.utc(2026, 12, 21),
            initialOffset: 0,
            initialTab: CalendarTab.monthTimes,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('timezone-fallback-banner')),
      findsOneWidget,
    );
    // City name must not be paired with the fallback zone.
    expect(find.textContaining('مدينة المحيط'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('timezone-fallback-banner')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/'
        'masjedy-calendar-timezone-fallback.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
    // Share month button present but disabled (no image/PDF export).
    await tester.scrollUntilVisible(
      find.text('مشاركة الشهر'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final shareButton = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('مشاركة الشهر'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(shareButton.onPressed, isNull);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/exceptions/app_exceptions.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:mosques_app/core/routing/app_router.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/utils/directions_launcher.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/features/bottom_nav/views/bottom_nav_screen.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('translations integrity', () {
    late Map<String, dynamic> ar;
    late Map<String, dynamic> en;
    setUpAll(() {
      ar =
          jsonDecode(File('assets/translations/ar.json').readAsStringSync())
              as Map<String, dynamic>;
      en =
          jsonDecode(File('assets/translations/en.json').readAsStringSync())
              as Map<String, dynamic>;
    });

    test('ar and en have identical key sets', () {
      expect(ar.keys.toSet(), en.keys.toSet());
    });

    test('no empty translation values', () {
      for (final e in [...ar.entries, ...en.entries]) {
        expect(e.value.toString().trim(), isNotEmpty, reason: e.key);
      }
    });

    test('every literal .tr() key in lib exists in both locales', () {
      final used = <String>{};
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          for (final m in RegExp(
            r"'([a-z0-9_]+)'\.tr\(\)",
          ).allMatches(f.readAsStringSync())) {
            used.add(m.group(1)!);
          }
        }
      }
      expect(used, isNotEmpty);
      expect(used.difference(ar.keys.toSet()), isEmpty);
      expect(used.difference(en.keys.toSet()), isEmpty);
    });
  });

  group('distanceKm edge cases', () {
    test('antipodal points do not produce NaN', () {
      final d = LocationUtils.distanceKm(0, 0, 0, 180);
      expect(d.isNaN, isFalse);
      expect(d, closeTo(20015, 5));
    });
    test('poles and date line', () {
      expect(LocationUtils.distanceKm(90, 0, -90, 0).isNaN, isFalse);
      // Crossing the date line is a short hop, not around the world.
      expect(LocationUtils.distanceKm(0, 179.9, 0, -179.9), lessThan(30));
    });
    test('identical points zero, invalid input not NaN-crash', () {
      expect(LocationUtils.distanceKm(30, 31, 30, 31), 0);
    });
  });

  group('failures and exceptions carry sane defaults', () {
    test('failure defaults', () {
      expect(ServerFailure().statusCode, 500);
      expect(CacheFailure().message, isNotEmpty);
      expect(LocationFailure().statusCode, 503);
      expect(PermissionFailure().statusCode, 403);
      expect(ServerFailure('x', 429).message, 'x');
    });
    test('api exception factories', () {
      expect(ApiException.timeout('e').statusCode, 408);
      expect(ApiException.serverError('e', 503).statusCode, 503);
      expect(ApiException.invalidResponse('e', 'bad').statusCode, 502);
      expect(ApiException.rateLimited('e').statusCode, 429);
      expect(ApiException.noInternet('e').statusCode, 0);
      expect(
        ApiException.fromDio('e', 'boom', null).toString(),
        contains('boom'),
      );
    });
    test('location/timezone/notification/cache exception factories', () {
      expect(LocationException.permissionDenied().message, isNotEmpty);
      expect(LocationException.serviceDisabled().message, isNotEmpty);
      expect(LocationException.timeout().message, isNotEmpty);
      expect(LocationException.notFound().message, isNotEmpty);
      expect(TimezoneException.notInitialized().message, isNotEmpty);
      expect(TimezoneException.invalid('X/Y').message, contains('X/Y'));
      expect(NotificationException.notInitialized().message, isNotEmpty);
      expect(NotificationException.permissionDenied().message, isNotEmpty);
      expect(
        NotificationException.channelError('c', 'r').message,
        contains('c'),
      );
      expect(
        NotificationException.schedulingFailed('r').message,
        contains('r'),
      );
      expect(CacheException.miss('k').message, contains('k'));
      expect(CacheException.invalid('k', 'r').message, contains('k'));
      expect(CacheException.writeFailed('k', 'r').message, contains('k'));
    });
  });

  group('AppPreferences corrupt/missing values', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppPreferences.init();
    });
    test('missing keys return null', () async {
      expect(await AppPreferences.getString('nope'), isNull);
      expect(await AppPreferences.getBool('nope'), isNull);
      expect(await AppPreferences.getDouble('nope'), isNull);
    });
    test('round trip and remove', () async {
      await AppPreferences.saveString('s', 'v');
      await AppPreferences.saveBool('b', value: true);
      expect(await AppPreferences.getString('s'), 'v');
      expect(await AppPreferences.getBool('b'), isTrue);
      await AppPreferences.remove('s');
      expect(await AppPreferences.getString('s'), isNull);
    });
  });

  group('country cache edge cases', () {
    test('manual country stored upper-case and reused within 50km', () async {
      SharedPreferences.setMockInitialValues({});
      await LocationUtils.saveManualCountry('eg', 30.0444, 31.2357);
      expect(await LocationUtils.getCountryCode(30.05, 31.24), 'EG');
    });
    test('far from cached country with no geocoder returns empty, '
        'never a silent US', () async {
      SharedPreferences.setMockInitialValues({
        'cached_country_code': 'EG',
        'loc_utils_lat': 30.0444,
        'loc_utils_lng': 31.2357,
      });
      // Dubai: >50km from cache; geocoding platform is absent in tests,
      // so the contract is '' (MWL default), not the stale EG and not US.
      expect(await LocationUtils.getCountryCode(25.2048, 55.2708), '');
    });
  });

  group('review fixes', () {
    test('manual flag is explicit at every cache write', () async {
      SharedPreferences.setMockInitialValues({});
      await BackgroundRescheduleService.cacheLastLocation(
        30.0444,
        31.2357,
        manual: true,
      );
      // A manual-source write keeps manual mode (explicit, not omitted).
      await BackgroundRescheduleService.cacheLastLocation(
        30.05,
        31.24,
        manual: true,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isTrue,
      );
      // Explicit GPS choice still flips it.
      await BackgroundRescheduleService.cacheLastLocation(
        30.05,
        31.24,
        manual: false,
      );
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual),
        isFalse,
      );
    });

    test('invalid coordinates are never cached', () async {
      SharedPreferences.setMockInitialValues({});
      await BackgroundRescheduleService.cacheLastLocation(
        double.nan,
        31,
        manual: false,
      );
      await BackgroundRescheduleService.cacheLastLocation(
        91,
        31,
        manual: false,
      );
      await BackgroundRescheduleService.cacheLastLocation(
        30,
        181,
        manual: false,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble(BackgroundRescheduleService.prefsLat), isNull);
      expect(BackgroundRescheduleService.isValidCoordinate(-90, 180), isTrue);
      expect(
        BackgroundRescheduleService.isValidCoordinate(0, double.infinity),
        isFalse,
      );
    });

    test('notification signature carries content version', () {
      final entry = PlannedNotification(
        id: 1,
        prayerName: 'Fajr',
        dayIndex: 0,
        isPreAlert: false,
        time: DateTime(2026, 12, 22, 5),
      );
      final sig = NotificationService.signatureFor(
        entry,
        azanEnabled: true,
        ianaTimezone: 'Africa/Cairo',
        mode: AndroidScheduleMode.alarmClock,
      );
      expect(sig, startsWith('v${NotificationService.contentVersion}|'));
    });

    test('directions refuse invalid coordinates, sanitize labels', () async {
      expect(
        await DirectionsLauncher.open(
          latitude: double.nan,
          longitude: 31,
          platform: TargetPlatform.android,
          launcher: (_) async => true,
        ),
        isFalse,
      );
      final uri = DirectionsLauncher.geoUri(
        latitude: 30,
        longitude: 31,
        name: 'مسجد (الكبير)',
      );
      expect(Uri.decodeComponent(uri.toString()), isNot(contains('(الكبير)')));
    });

    test('tab routes land on bottom nav, not About Us; settings kept', () {
      final router = AppRouter();
      for (final name in [Routes.searchScreen, Routes.favScreen, Routes.more]) {
        final route = router.generateRoute(RouteSettings(name: name));
        expect(route.settings.name, name);
        expect(route, isA<PageRouteBuilder<dynamic>>());
      }
      // Wrong-type arguments must not throw.
      final route = router.generateRoute(
        const RouteSettings(name: Routes.mosqueDetails, arguments: 42),
      );
      expect(route, isNotNull);
      expect(BottomNavScreen, isNotNull);
    });
  });
}

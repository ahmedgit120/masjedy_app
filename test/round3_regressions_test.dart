import 'dart:async';
import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/more/views/widgets/delete_progress_dialog.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'screenshot_mosque_harness.dart';

// Round-3 re-review regressions:
// 1) West Bank armistice-line polygon (towns outside city centres).
// 2) Background/rescheduleNow permission gate (no cache resurrection).
// 3) Cadiz coast + Benzu.
// 4) Delete dialog back-block + concurrent-delete guard.
// 5) Cancel/schedule generation + mode-change races, empty horizon.
class _Gateway implements LocationPermissionGateway {
  _Gateway({
    this.check = LocationPermission.whileInUse,
    this.serviceEnabled = true,
    this.throwOnCheck = false,
    this.onCheck,
    this.onRequest,
  });
  LocationPermission check;
  bool serviceEnabled;
  bool throwOnCheck;
  Future<void> Function()? onCheck;
  Future<void> Function()? onRequest;
  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;
  @override
  Future<LocationPermission> checkPermission() async {
    await onCheck?.call();
    if (throwOnCheck) throw Exception('platform hiccup');
    return check;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    await onRequest?.call();
    return check;
  }
}

Position _pos(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime.now(),
  accuracy: 50,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Future<void> _seed({
  bool manual = false,
  int? savedAtMs,
  double lat = 30.0444,
  double lng = 31.2357,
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
    final dir = await Directory.systemTemp.createTemp('masjedy_r3_hive');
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

  group('item 1: West Bank polygon, towns beyond city centres', () {
    final towns = <String, (double, double)>{
      // Named in the round-3 review.
      'Tubas': (32.3209, 35.3696),
      'Dura': (31.5060, 35.0260),
      'Yatta': (31.4450, 35.0970),
      'Halhul': (31.5820, 35.0990),
      'Birzeit': (31.9780, 35.1990),
      'Bidya': (32.1170, 35.0200),
      'Azzun': (32.1810, 35.0190),
      'Huwara': (32.1600, 35.2520),
      'Beit Ummar': (31.6150, 35.1020),
      'Al-Eizariya': (31.7710, 35.2610),
      // Jordan Valley.
      'Al-Jiftlik': (32.1580, 35.4580),
      'Bardala': (32.4130, 35.5160),
      'Al-Auja': (31.9280, 35.4440),
      'Tayasir': (32.3310, 35.4230),
      // Jenin-area villages.
      "Ya'bad": (32.4500, 35.1830),
      'Qabatiya': (32.4090, 35.2880),
      'Silat al-Harithiya': (32.4550, 35.1710),
      // Tulkarm-area villages.
      'Deir al-Ghusun': (32.3760, 35.0780),
      'Attil': (32.3880, 35.0630),
      'Baqa ash-Sharqiyya': (32.4100, 35.0490),
      // Salfit-area villages.
      'Bruqin': (32.0660, 35.0830),
      'Deir Ballut': (32.0570, 34.9640),
      'Kifl Haris': (32.1150, 35.1580),
      // Ramallah-area villages.
      'Beitunia': (31.8950, 35.1690),
      'Al-Bireh': (31.9050, 35.2160),
      'Deir Dibwan': (31.9060, 35.2630),
      "Ni'lin": (31.9640, 35.0230),
      'Budrus': (31.9620, 34.9810),
      // Hebron-area villages.
      'Idhna': (31.5380, 34.9780),
      'Tarqumiya': (31.5800, 35.0100),
      "Bani Na'im": (31.5190, 35.1640),
      "Sa'ir": (31.5720, 35.1350),
      "As-Samu'": (31.3970, 35.0680),
      'Adh-Dhahiriya': (31.4120, 34.9800),
      // Jerusalem-notch neighbours (Palestinian side).
      'Battir': (31.7280, 35.1320),
      'Husan': (31.7200, 35.0900),
      'Abu Dis': (31.7650, 35.2610),
      'Anata': (31.8090, 35.2570),
      'Al-Jib': (31.8490, 35.1830),
      // City centres (round-2 coverage must not regress).
      'Hebron': (31.5320, 35.0998),
      'Bethlehem': (31.7054, 35.2024),
      'Jericho': (31.8611, 35.4611),
      'Ramallah': (31.9038, 35.2034),
      'Salfit': (32.0833, 35.1833),
      'Qalqilya': (32.1897, 34.9706),
      'Tulkarm': (32.3100, 35.0300),
      'Nablus': (32.2211, 35.2544),
      'Jenin': (32.4600, 35.3000),
    };
    towns.forEach((name, c) {
      test('$name -> Asia/Hebron', () {
        expect(TimezoneResolver.fromCoordinates(c.$1, c.$2), 'Asia/Hebron');
      });
    });

    final neighbours = <String, ((double, double), String)>{
      'Jerusalem': ((31.7683, 35.2137), 'Asia/Jerusalem'),
      "Modi'in": ((31.8969, 35.0103), 'Asia/Jerusalem'),
      'Kfar Saba': ((32.1750, 34.9069), 'Asia/Jerusalem'),
      'Afula': ((32.6092, 35.2892), 'Asia/Jerusalem'),
      'Beersheba': ((31.2518, 34.7913), 'Asia/Jerusalem'),
      'Beit Shemesh': ((31.7514, 34.9885), 'Asia/Jerusalem'),
      'Netanya': ((32.3215, 34.8532), 'Asia/Jerusalem'),
      "Beit She'an": ((32.4970, 35.4970), 'Asia/Jerusalem'),
      'Baqa al-Gharbiyya': ((32.4170, 35.0390), 'Asia/Jerusalem'),
      'Nazareth': ((32.7021, 35.2978), 'Asia/Jerusalem'),
      'Amman': ((31.9539, 35.9106), 'Asia/Amman'),
      'Gaza': ((31.5017, 34.4668), 'Asia/Gaza'),
      // Settlements carved out of the polygon.
      'Ariel': ((32.1040, 35.1740), 'Asia/Jerusalem'),
      'Alfei Menashe': ((32.1710, 34.9680), 'Asia/Jerusalem'),
      'Kiryat Arba': ((31.5250, 35.1150), 'Asia/Jerusalem'),
      'Givat Zeev': ((31.8690, 35.1660), 'Asia/Jerusalem'),
      'Beit El': ((31.9420, 35.2220), 'Asia/Jerusalem'),
      "Ma'ale Adumim": ((31.7770, 35.2980), 'Asia/Jerusalem'),
      'Beitar Illit': ((31.6970, 35.1160), 'Asia/Jerusalem'),
      "Modi'in Illit": ((31.9320, 35.0420), 'Asia/Jerusalem'),
      'Efrat': ((31.6520, 35.1520), 'Asia/Jerusalem'),
    };
    neighbours.forEach((name, c) {
      test('$name -> ${c.$2} (not swallowed)', () {
        expect(TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2), c.$2);
      });
    });

    test('Palestinian towns beside settlement boxes stay Hebron', () {
      final beside = <String, (double, double)>{
        'Salfit (S of Ariel)': (32.0833, 35.1833),
        'Iskaka (N of Ariel)': (32.1170, 35.1760),
        "Ras Atiya (SE of Alfei Menashe)": (32.1530, 34.9770),
        'Hebron (W of Kiryat Arba)': (31.5320, 35.0998),
        'Al-Jib (S of Givat Zeev)': (31.8490, 35.1830),
        'Beitin (E of Beit El)': (31.9270, 35.2420),
        'Dura al-Qar (N of Beit El)': (31.9590, 35.2240),
        'Al-Eizariya (W of Maale Adumim)': (31.7710, 35.2610),
        'Nahalin (W of Beitar Illit)': (31.6970, 35.0930),
        'Kharbatha (SW of Modiin Illit)': (31.9180, 35.0260),
        'Beit Fajjar (S of Efrat)': (31.6180, 35.1470),
        'Al-Khader (N of Efrat)': (31.6970, 35.1660),
      };
      beside.forEach((name, c) {
        expect(
          TimezoneResolver.fromCoordinates(c.$1, c.$2),
          'Asia/Hebron',
          reason: name,
        );
      });
    });
  });

  group('item 3: Cadiz coast + Benzu', () {
    final spain = <String, (double, double)>{
      'Barbate': (36.1910, -5.9210),
      'Conil de la Frontera': (36.2790, -6.0870),
      'Vejer de la Frontera': (36.2520, -5.9630),
      'Chiclana de la Frontera': (36.4190, -6.1460),
      'Los Canos de Meca': (36.1850, -6.0120),
      'Cadiz': (36.5270, -6.2880),
      'San Fernando': (36.4660, -6.1970),
      'Tarifa': (36.0140, -5.6040),
      'Algeciras': (36.1400, -5.4540),
      'Jerez': (36.6860, -6.1360),
      'Sanlucar': (36.7780, -6.3530),
      'Rota': (36.6170, -6.3590),
      'Chipiona': (36.7360, -6.4370),
      'Zahara de los Atunes': (36.1350, -5.8430),
      'Bolonia': (36.0890, -5.7720),
      'Huelva': (37.2610, -6.9450),
      'Ayamonte': (37.2140, -7.4070),
    };
    spain.forEach((name, c) {
      test('$name -> Europe/Madrid', () {
        expect(TimezoneResolver.fromCoordinates(c.$1, c.$2), 'Europe/Madrid');
      });
    });

    final neighbours = <String, ((double, double), String)>{
      'Tangier': ((35.7595, -5.8330), 'Africa/Casablanca'),
      'Tetouan': ((35.5780, -5.3680), 'Africa/Casablanca'),
      'Casablanca': ((33.5731, -7.5898), 'Africa/Casablanca'),
      'Asilah': ((35.4650, -6.0340), 'Africa/Casablanca'),
      'Larache': ((35.1930, -6.1570), 'Africa/Casablanca'),
      'Chefchaouen': ((35.1690, -5.2630), 'Africa/Casablanca'),
      'Fnideq': ((35.8460, -5.3540), 'Africa/Casablanca'),
      'Ceuta': ((35.8883, -5.3531), 'Africa/Ceuta'),
      'Benzu': ((35.9167, -5.4375), 'Africa/Ceuta'),
      'Gibraltar': ((36.1408, -5.3536), 'Europe/Gibraltar'),
      'Faro': ((37.0194, -7.9322), 'Europe/Lisbon'),
      'Vila Real de Santo Antonio': ((37.1950, -7.4170), 'Europe/Lisbon'),
    };
    neighbours.forEach((name, c) {
      test('$name -> ${c.$2} (not swallowed)', () {
        expect(TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2), c.$2);
      });
    });

    test('Barbate summer offset is +2 (Madrid), Tangier +1', () {
      final july = DateTime.utc(2026, 7, 1, 12);
      final barbate = tz.TZDateTime.from(
        july,
        tz.getLocation(TimezoneResolver.fromCoordinates(36.1910, -5.9210)),
      );
      expect(barbate.timeZoneOffset, const Duration(hours: 2));
      final tangier = tz.TZDateTime.from(
        july,
        tz.getLocation(TimezoneResolver.fromCoordinates(35.7595, -5.8330)),
      );
      expect(tangier.timeZoneOffset, const Duration(hours: 1));
    });
  });

  group('item 2: background/rescheduleNow permission gate', () {
    Future<({bool ok, int cancels, int schedules, int fixes})> run({
      required _Gateway gateway,
      bool manual = false,
      int? savedAtMs,
      Future<Position> Function()? fix,
    }) async {
      await _seed(manual: manual, savedAtMs: savedAtMs);
      var cancels = 0;
      var schedules = 0;
      var fixes = 0;
      final ok = await BackgroundRescheduleService.rescheduleNow(
        permissionGateway: gateway,
        positionProvider: () async {
          fixes++;
          return fix != null ? fix() : _pos(30.0444, 31.2357);
        },
        cancelNotifications: () async {
          cancels++;
          return true;
        },
        scheduleNotifications: (_) async {
          schedules++;
        },
      );
      return (ok: ok, cancels: cancels, schedules: schedules, fixes: fixes);
    }

    test('denied + fresh cache: cancels, never schedules/fixes', () async {
      final r = await run(gateway: _Gateway(check: LocationPermission.denied));
      expect(r.ok, isFalse);
      expect(r.cancels, 1);
      expect(r.schedules, 0);
      expect(r.fixes, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationStale),
        isTrue,
      );
    });

    test('deniedForever + fresh cache: cancels, no schedule', () async {
      final r = await run(
        gateway: _Gateway(check: LocationPermission.deniedForever),
      );
      expect(r.ok, isFalse);
      expect(r.cancels, 1);
      expect(r.schedules, 0);
    });

    test('service disabled + fresh cache: cancels, no schedule', () async {
      final r = await run(gateway: _Gateway(serviceEnabled: false));
      expect(r.ok, isFalse);
      expect(r.cancels, 1);
      expect(r.schedules, 0);
      expect(r.fixes, 0);
    });

    test('manual city + denied: schedules, no cancel/fix', () async {
      final r = await run(
        gateway: _Gateway(check: LocationPermission.denied),
        manual: true,
      );
      expect(r.ok, isTrue);
      expect(r.cancels, 0);
      expect(r.schedules, 1);
      expect(r.fixes, 0);
    });

    test('granted + transient fix failure + fresh cache: schedules '
        'from cache, no cancel', () async {
      final r = await run(
        gateway: _Gateway(),
        fix: () async => throw Exception('GPS timeout'),
      );
      expect(r.ok, isTrue);
      expect(r.cancels, 0);
      expect(r.schedules, 1);
    });

    test('granted + transient fix failure + stale cache: no schedule, '
        'horizon untouched', () async {
      final staleAt = DateTime.now()
          .subtract(const Duration(days: 8))
          .millisecondsSinceEpoch;
      final r = await run(
        gateway: _Gateway(),
        savedAtMs: staleAt,
        fix: () async => throw Exception('GPS timeout'),
      );
      expect(r.ok, isFalse);
      expect(r.cancels, 0);
      expect(r.schedules, 0);
    });

    test('permission check itself fails transiently: cache still '
        'usable within limit', () async {
      final r = await run(
        gateway: _Gateway(throwOnCheck: true),
        fix: () async => throw Exception('GPS timeout'),
      );
      expect(r.ok, isTrue);
      expect(r.cancels, 0);
      expect(r.schedules, 1);
    });

    test('granted at check, denied at fix: cancels, no schedule', () async {
      final r = await run(
        gateway: _Gateway(),
        fix: () async =>
            throw const PermissionDeniedException('revoked mid-run'),
      );
      expect(r.ok, isFalse);
      expect(r.cancels, 1);
      expect(r.schedules, 0);
    });

    test('granted + fresh fix same place: schedules', () async {
      final r = await run(gateway: _Gateway());
      expect(r.ok, isTrue);
      expect(r.schedules, 1);
      expect(r.cancels, 0);
      expect(r.fixes, 1);
    });
  });

  group('item 5: cancel/schedule races', () {
    test('empty list never cancels; all-empty does; guard blocks', () async {
      var cancels = 0;
      Future<bool> cancel() async {
        cancels++;
        return true;
      }

      expect(
        await BackgroundRescheduleService.cancelNotificationsIfHorizonEmpty(
          const [],
          cancelNotifications: cancel,
        ),
        isFalse,
      );
      expect(cancels, 0);
      expect(
        await BackgroundRescheduleService.cancelNotificationsIfHorizonEmpty(
          const [{}, {}],
          cancelNotifications: cancel,
          shouldCancel: () => false,
        ),
        isFalse,
      );
      expect(cancels, 0);
      expect(
        await BackgroundRescheduleService.cancelNotificationsIfHorizonEmpty(
          const [{}, {}],
          cancelNotifications: cancel,
          shouldCancel: () => true,
        ),
        isTrue,
      );
      expect(cancels, 1);
    });

    test('superseded background run neither schedules nor cancels', () async {
      await _seed();
      final fixCompleter = Completer<Position>();
      var fixStarted = false;
      var cancels = 0;
      var schedules = 0;
      Future<bool> cancel() async {
        cancels++;
        return true;
      }

      Future<void> schedule(List<Map<String, tz.TZDateTime>> _) async {
        schedules++;
      }

      // Older run: hangs in the fix.
      final older = BackgroundRescheduleService.rescheduleNow(
        permissionGateway: _Gateway(),
        positionProvider: () {
          fixStarted = true;
          return fixCompleter.future;
        },
        cancelNotifications: cancel,
        scheduleNotifications: schedule,
      );
      for (var i = 0; i < 50 && !fixStarted; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(fixStarted, isTrue);
      // Newer run completes first (transient fix failure, fresh cache).
      final newerOk = await BackgroundRescheduleService.rescheduleNow(
        permissionGateway: _Gateway(),
        positionProvider: () async => throw Exception('GPS timeout'),
        cancelNotifications: cancel,
        scheduleNotifications: schedule,
      );
      expect(newerOk, isTrue);
      expect(schedules, 1);
      // Older run's fix finally lands: it must not schedule again.
      fixCompleter.complete(_pos(30.0444, 31.2357));
      expect(await older, isFalse);
      expect(schedules, 1);
      expect(cancels, 0);
    });

    test('calendar: mode switch during permission check -> no cancel, '
        'manual snapshot', () async {
      await _seed(manual: false);
      var cancels = 0;
      final result = await CalendarLocationContext.load(
        permissionGateway: _Gateway(
          check: LocationPermission.denied,
          onCheck: () async {
            // User picks a manual city while permission is checked.
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(
              BackgroundRescheduleService.prefsLocationManual,
              true,
            );
          },
        ),
        cancelNotifications: () async {
          cancels++;
          return true;
        },
      );
      expect(cancels, 0);
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot?.isManual, isTrue);
    });

    test('calendar refreshWithGps: mode switch during request -> '
        'no cancel', () async {
      await _seed(manual: false);
      var cancels = 0;
      final result = await CalendarLocationContext.refreshWithGps(
        permissionGateway: _Gateway(
          check: LocationPermission.denied,
          onRequest: () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(
              BackgroundRescheduleService.prefsLocationManual,
              true,
            );
          },
        ),
        cancelNotifications: () async {
          cancels++;
          return true;
        },
      );
      expect(cancels, 0);
      expect(result.gate, CalendarLocationGate.ready);
      expect(result.snapshot?.isManual, isTrue);
    });

    test(
      'home: delete during polar schedule preparation -> no cancel',
      () async {
        await _seed(manual: true, lat: 78.2232, lng: 15.6267);
        var cancels = 0;
        final perm = LocationPermissionCubit(gateway: _Gateway());
        final home = HomeCubit(
          repository: _PolarRepo(),
          locationPermissionCubit: perm,
          cancelNotifications: () async {
            cancels++;
            return true;
          },
        );
        await home.loadPrayerTimes();
        // _scheduleNotifications is still preparing (awaiting prefs/
        // settings); delete lands now and must win.
        home.resetForDelete();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(cancels, 0);
        await home.close();
        await perm.close();
      },
    );
  });

  group('item 4: delete dialog + concurrent delete guard', () {
    testWidgets('progress dialog: Android back and barrier do not '
        'dismiss it', (tester) async {
      await tester.pumpWidget(
        wrapScreenshot(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    final route = DialogRoute<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const DeleteProgressDialog(),
                    );
                    Navigator.of(context, rootNavigator: true).push(route);
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(DeleteProgressDialog), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Android back button.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(DeleteProgressDialog), findsOneWidget);

      // Barrier tap.
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(DeleteProgressDialog), findsOneWidget);
    });

    test('concurrent deleteAll calls share one wipe', () async {
      await _seed();
      var backgroundCancels = 0;
      final gate = Completer<bool>();
      Future<DeleteMyDataResult> start() => DeleteMyDataService.deleteAll(
        cancelBackgroundTasks: () {
          backgroundCancels++;
          return gate.future;
        },
        cancelNotifications: () async => true,
        clearImageCache: () async {},
        shareTempRoot: Directory.systemTemp,
        shareCacheRoot: Directory.systemTemp,
      );
      final first = start();
      final second = start();
      expect(identical(first, second), isTrue);
      expect(DeleteMyDataService.isDeleting, isTrue);
      gate.complete(true);
      final result = await first;
      expect(result.preferencesCleared, isTrue);
      // One shared wipe, which itself cancels twice: first pass
      // plus the post-prefs.clear second pass (2026-12-26).
      expect(backgroundCancels, 2);
      expect(DeleteMyDataService.isDeleting, isFalse);
    });
  });
}

class _PolarRepo extends HomeRepository {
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
  }) async => Right(_model());

  AladhanPrayerTimesModel _model() => AladhanPrayerTimesModel(
    fajr: '05:12',
    sunrise: '06:43',
    dhuhr: '11:52',
    asr: '14:47',
    maghrib: '17:02',
    isha: '18:24',
    latitude: 78.2232,
    longitude: 15.6267,
    altitude: 0,
    date: DateTime.now(),
    countryCode: '',
    methodName: 'MWL',
    methodId: 'mwl',
    settingsKey: '',
    ianaTimezone: 'Arctic/Longyearbyen',
    source: 'local',
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// Regression tests for the 2026-12-23 prayer-accuracy fixes
// (docs/prayer-accuracy.md): exact Asr, never swap Asr from the
// API, polar-winter fallback, date-line normalisation,
// post-midnight Maghrib unwrap, TR/JAKIM/Kemenag official
// alignment, Sunrise floor rounding, sea-level elevation.

AladhanPrayerTimesModel calc(
  double lat,
  double lng,
  String country,
  String zone,
  DateTime date, [
  PrayerSettings settings = const PrayerSettings(),
]) {
  final result = AdhanPrayerService.calculatePrayerTimesSync(
    latitude: lat,
    longitude: lng,
    countryCode: country,
    ianaTimezone: zone,
    date: date,
    settings: settings,
  );
  return AladhanPrayerTimesModel.fromPrayerCalculationResult(
    result: result,
    latitude: lat,
    longitude: lng,
    countryCode: country,
    date: date,
    settingsKey: settings.cacheKeyFragment,
  );
}

List<String> times(AladhanPrayerTimesModel m) => [
  m.fajr,
  m.sunrise,
  m.dhuhr,
  m.asr,
  m.maghrib,
  m.isha,
];

void main() {
  setUpAll(() => tz_data.initializeTimeZones());

  group('exact Asr (adhan_dart stale-declination fix)', () {
    // Expected = ceil display of the exact shadow solution
    // cot(alt) = cot(alt(transit)) + k, independently computed.
    final shafi = {
      DateTime.utc(2026, 12, 23): '13:49', // exact 13:48:09
      DateTime.utc(2026, 12, 21): '13:48', // exact 13:47:02
      DateTime.utc(2026, 1, 15): '14:19', // was 14:24 (+4.7 min)
      DateTime.utc(2026, 11, 15): '14:13', // was 14:09 (−4.2 min)
      DateTime.utc(2026, 3, 20): '16:35', // was 16:36
      DateTime.utc(2026, 6, 21): '18:23', // unchanged
    };
    shafi.forEach((date, asr) {
      test('Reykjavik $date Shafi Asr $asr', () {
        final m = calc(64.1466, -21.9426, 'IS', 'Atlantic/Reykjavik', date);
        expect(m.asr, asr);
      });
    });

    test('Reykjavik Hanafi Asr', () {
      const hanafi = PrayerSettings(madhab: 'hanafi');
      expect(
        calc(
          64.1466,
          -21.9426,
          'IS',
          'Atlantic/Reykjavik',
          DateTime.utc(2026, 1, 15),
          hanafi,
        ).asr,
        '14:34', // was 14:37
      );
      expect(
        calc(
          64.1466,
          -21.9426,
          'IS',
          'Atlantic/Reykjavik',
          DateTime.utc(2026, 11, 15),
          hanafi,
        ).asr,
        '14:33', // was 14:31
      );
      expect(
        calc(
          64.1466,
          -21.9426,
          'IS',
          'Atlantic/Reykjavik',
          DateTime.utc(2026, 12, 23),
          hanafi,
        ).asr,
        '13:57',
      );
    });

    test('user Asr adjustment is preserved on the exact Asr', () {
      final base = calc(
        64.1466,
        -21.9426,
        'IS',
        'Atlantic/Reykjavik',
        DateTime.utc(2026, 1, 15),
      );
      final adj = calc(
        64.1466,
        -21.9426,
        'IS',
        'Atlantic/Reykjavik',
        DateTime.utc(2026, 1, 15),
        const PrayerSettings(adjustments: {'asr': 5}),
      );
      expect(base.asr, '14:19');
      expect(adj.asr, '14:24');
    });

    test('Cairo Asr matches the official table after the fix', () {
      final m = calc(
        30.0444,
        31.2357,
        'EG',
        'Africa/Cairo',
        DateTime.utc(2026, 12, 23),
      );
      expect(m.asr, '14:42'); // official 14:42, was 14:43
    });
  });

  group('Asr is never swapped from the API', () {
    AladhanPrayerTimesModel model({
      String fajr = '08:33',
      String asr = '13:49',
      String source = 'local',
    }) => AladhanPrayerTimesModel(
      fajr: fajr,
      sunrise: '11:23',
      dhuhr: '13:28',
      asr: asr,
      maghrib: '15:31',
      isha: '18:22',
      latitude: 64.1466,
      longitude: -21.9426,
      date: DateTime.utc(2026, 12, 23),
      countryCode: 'IS',
      methodName: 'Muslim World League',
      methodId: 'muslimWorldLeague',
      settingsKey: const PrayerSettings().cacheKeyFragment,
      ianaTimezone: 'Atlantic/Reykjavik',
      source: source,
    );

    test('far-off API Asr neither swaps nor vetoes the correction', () {
      final corrected = HomeRepository.apiCorrectionFor(
        model(),
        model(fajr: '08:32', asr: '13:00', source: 'api-verification'),
        settings: const PrayerSettings(),
      );
      expect(corrected, isNotNull);
      expect(corrected!.fajr, '08:32'); // other prayers swap
      expect(corrected.asr, '13:49'); // Asr stays local
    });

    test('API differing only in Asr does not swap at all', () {
      expect(
        HomeRepository.apiCorrectionFor(
          model(),
          model(asr: '13:47', source: 'api-verification'),
          settings: const PrayerSettings(),
        ),
        isNull,
      );
    });

    test('background merge keeps local Asr and unwraps Maghrib', () {
      final cached = AladhanPrayerTimesModel(
        fajr: '01:00',
        sunrise: '01:05',
        dhuhr: '12:47',
        asr: '17:58', // stale/API Asr must not survive the merge
        maghrib: '00:27',
        isha: '00:32',
        latitude: 69.6492,
        longitude: 18.9553,
        date: DateTime.utc(2026, 6, 21),
        countryCode: 'NO',
        methodName: 'Muslim World League',
        methodId: 'muslimWorldLeague',
        ianaTimezone: 'Europe/Oslo',
        source: 'api-verification',
      );
      final localDay = BackgroundRescheduleService.buildPrayerDays(
        latitude: 69.6492,
        longitude: 18.9553,
        countryCode: 'NO',
        ianaTimezone: 'Europe/Oslo',
        settings: const PrayerSettings(),
        days: 1,
        startDate: DateTime.utc(2026, 6, 21),
      ).first;
      final merged = BackgroundRescheduleService.mergeApiVerifiedDay(
        cached: cached,
        localDay: localDay,
      );
      expect(merged['Asr'], localDay['Asr']);
      // Post-midnight Maghrib/Isha belong to the following night,
      // not the previous one (the old background merge lost them).
      expect(merged['Maghrib']!.day, 22);
      expect(merged['Maghrib']!.hour, 0);
      expect(merged['Maghrib']!.minute, 27);
      expect(merged['Isha']!.day, 22);
      expect(merged['Isha']!.isAfter(merged['Maghrib']!), isTrue);
      final at23 = tz.TZDateTime(
        tz.getLocation('Europe/Oslo'),
        2026,
        6,
        21,
        23,
      );
      expect(merged['Maghrib']!.isAfter(at23), isTrue);
    });

    test('unwrapDayTimes: timer scenario Tromso June evening', () {
      final unwrapped = BackgroundRescheduleService.unwrapDayTimes(
        date: DateTime.utc(2026, 6, 21),
        ianaTimezone: 'Europe/Oslo',
        fajr: '01:00',
        sunrise: '01:05',
        dhuhr: '12:47',
        asr: '17:44',
        maghrib: '00:27',
        isha: '00:32',
      );
      final oslo = tz.getLocation('Europe/Oslo');
      final at23 = tz.TZDateTime(oslo, 2026, 6, 21, 23);
      final upcoming = unwrapped.values.where((t) => t.isAfter(at23)).toList()
        ..sort();
      expect(upcoming.first, unwrapped['Maghrib']);
      expect(upcoming.first.day, 22);
      final at0029 = tz.TZDateTime(oslo, 2026, 6, 22, 0, 29);
      final next = unwrapped.values.where((t) => t.isAfter(at0029)).toList()
        ..sort();
      expect(next.first, unwrapped['Isha']);
    });
  });

  group('polar winter: no day throws', () {
    final places = <(String, double, double, String, String)>[
      ('Tromso', 69.6492, 18.9553, 'NO', 'Europe/Oslo'),
      ('Murmansk', 68.9585, 33.0827, 'RU', 'Europe/Moscow'),
      ('Kiruna', 67.8558, 20.2253, 'SE', 'Europe/Stockholm'),
      ('Rovaniemi', 66.5039, 25.7294, 'FI', 'Europe/Helsinki'),
      ('Utqiagvik', 71.2906, -156.7886, 'US', 'America/Anchorage'),
      ('Longyearbyen', 78.2232, 15.6267, 'SJ', 'Arctic/Longyearbyen'),
      ('Alert', 82.5018, -62.3481, 'CA', 'America/Iqaluit'),
      ('McMurdo', -77.8419, 166.6863, 'AQ', 'Antarctica/McMurdo'),
    ];
    for (final (name, lat, lng, country, zone) in places) {
      test('$name: all 365 days of 2026 calculate, ordered', () {
        for (var i = 0; i < 365; i++) {
          final date = DateTime.utc(2026, 1, 1 + i);
          final result = AdhanPrayerService.calculatePrayerTimesSync(
            latitude: lat,
            longitude: lng,
            countryCode: country,
            ianaTimezone: zone,
            date: date,
          );
          final instants = [
            result.prayerTimes.fajr,
            result.prayerTimes.sunrise,
            result.prayerTimes.dhuhr,
            result.prayerTimes.asr,
            result.prayerTimes.maghrib,
            result.prayerTimes.isha,
          ];
          for (var j = 1; j < instants.length; j++) {
            expect(
              instants[j].isAfter(instants[j - 1]),
              isTrue,
              reason: '$name $date',
            );
          }
          // Display model must not throw either.
          calc(lat, lng, country, zone, date);
        }
      });
    }

    test('Tromso pinned degenerate days', () {
      // Was: Asr before Dhuhr / after Maghrib, whole day failed.
      expect(
        times(
          calc(
            69.6492,
            18.9553,
            'NO',
            'Europe/Oslo',
            DateTime.utc(2026, 11, 16),
          ),
        ),
        ['06:39', '09:31', '11:30', '11:44', '13:26', '16:19'],
      );
      expect(
        times(
          calc(69.6492, 18.9553, 'NO', 'Europe/Oslo', DateTime.utc(2026, 1, 5)),
        ),
        ['08:08', '11:25', '11:51', '12:03', '12:15', '15:32'],
      );
      expect(
        times(
          calc(
            69.6492,
            18.9553,
            'NO',
            'Europe/Oslo',
            DateTime.utc(2026, 12, 21),
          ),
        ),
        ['07:51', '11:06', '11:44', '11:47', '12:18', '15:34'],
      );
      expect(
        times(
          calc(
            69.6492,
            18.9553,
            'NO',
            'Europe/Oslo',
            DateTime.utc(2026, 6, 21),
          ),
        ),
        ['01:00', '01:05', '12:47', '17:44', '00:27', '00:32'],
      );
    });

    test('notification horizon across polar winter has no empty days', () {
      final built = BackgroundRescheduleService.buildPrayerDaysDetailed(
        latitude: 69.6492,
        longitude: 18.9553,
        countryCode: 'NO',
        ianaTimezone: 'Europe/Oslo',
        settings: const PrayerSettings(),
        days: 40,
        startDate: DateTime.utc(2026, 11, 16),
      );
      expect(built.skippedDays, isEmpty);
      expect(built.days.every((d) => d.length == 6), isTrue);
    });
  });

  group('date-line normalisation', () {
    final places = <(String, double, double, String, String)>[
      ('Apia', -13.8507, -171.7514, 'WS', 'Pacific/Apia'),
      ('Kiritimati', 1.8721, -157.4278, 'KI', 'Pacific/Kiritimati'),
      ('Nukualofa', -21.1393, -175.2049, 'TO', 'Pacific/Tongatapu'),
      ('Chatham', -43.9539, -176.5103, 'NZ', 'Pacific/Chatham'),
      ('AnadyrWest', 64.7349, -177.5103, 'RU', 'Asia/Anadyr'),
      ('PagoPago', -14.2756, -170.7020, 'AS', 'Pacific/Pago_Pago'),
      ('Auckland', -36.8485, 174.7633, 'NZ', 'Pacific/Auckland'),
    ];
    for (final (name, lat, lng, country, zone) in places) {
      test('$name: Dhuhr local date == requested date', () {
        for (final date in [
          DateTime.utc(2026, 12, 23),
          DateTime.utc(2026, 6, 21),
        ]) {
          final result = AdhanPrayerService.calculatePrayerTimesSync(
            latitude: lat,
            longitude: lng,
            countryCode: country,
            ianaTimezone: zone,
            date: date,
          );
          final dhuhrLocal = TimezoneResolver.utcToLocationLocal(
            result.prayerTimes.dhuhr,
            zone,
          );
          expect(
            (dhuhrLocal.year, dhuhrLocal.month, dhuhrLocal.day),
            (date.year, date.month, date.day),
            reason: name,
          );
          final days = BackgroundRescheduleService.buildPrayerDays(
            latitude: lat,
            longitude: lng,
            countryCode: country,
            ianaTimezone: zone,
            settings: const PrayerSettings(),
            days: 1,
            startDate: date,
          );
          expect(days.first['Fajr']!.day, date.day, reason: name);
          expect(days.first['Dhuhr']!.day, date.day, reason: name);
        }
      });
    }
  });

  group('official alignment: TR, MY (JAKIM), ID (Kemenag)', () {
    test('Istanbul auto Asr is first/Shafi, matching Diyanet', () {
      final m = calc(
        41.0082,
        28.9784,
        'TR',
        'Europe/Istanbul',
        DateTime.utc(2026, 12, 23),
      );
      // Diyanet official: 06:47/08:19/13:08/15:26/17:47/19:13.
      expect(times(m), ['06:48', '08:19', '13:09', '15:27', '17:47', '19:14']);
      expect(PrayerMethodMapper.isHanafiAutoCountry('TR'), isFalse);
      // User override still works.
      final hanafi = calc(
        41.0082,
        28.9784,
        'TR',
        'Europe/Istanbul',
        DateTime.utc(2026, 12, 23),
        const PrayerSettings(madhab: 'hanafi'),
      );
      expect(hanafi.asr, '16:04');
    });

    test('Kuala Lumpur matches JAKIM e-Solat WLY01 within 1 min', () {
      final m = calc(
        3.1390,
        101.6869,
        'MY',
        'Asia/Kuala_Lumpur',
        DateTime.utc(2026, 12, 23),
      );
      expect(m.methodId, 'jakim');
      // e-Solat: 06:02/07:13/13:15/16:38/19:12/20:27.
      expect(times(m), ['06:01', '07:13', '13:15', '16:38', '19:12', '20:27']);
      // API alignment: custom method 99 at 18/0/18 + tune, NOT
      // Aladhan 17 (Fajr 20°). Verified live 2026-12-23: tuned API
      // returns exactly the local display above.
      final option = PrayerMethodMapper.optionForCountry('MY');
      expect(option.apiMethod, 99);
      expect(option.apiMethodSettings, '18,0,18');
      expect(PrayerApiService.tuneForMethodId('jakim'), '0,2,-1,3,2,2,0,2,0');
    });

    test('SG and BN keep the Singapore preset', () {
      expect(PrayerMethodMapper.optionForCountry('SG').id, 'singapore');
      expect(PrayerMethodMapper.optionForCountry('BN').id, 'singapore');
    });

    test('Jakarta matches the Kemenag table exactly', () {
      final m = calc(
        -6.2088,
        106.8456,
        'ID',
        'Asia/Jakarta',
        DateTime.utc(2026, 12, 23),
      );
      expect(times(m), ['04:14', '05:34', '11:55', '15:21', '18:09', '19:25']);
      // Verified live: Aladhan method 20 + this tune returns the
      // same six times.
      expect(
        PrayerApiService.tuneForMethodId('indonesian'),
        '0,2,-3,3,2,3,0,3,0',
      );
    });
  });

  group('Sunrise floor rounding', () {
    test('formatHhMm floors only when asked; ceil includes microseconds', () {
      final utc = DateTime.utc(2026, 12, 23, 4, 47, 42); // Cairo 06:47:42
      expect(TimezoneResolver.formatHhMm(utc, 'Africa/Cairo'), '06:48');
      expect(
        TimezoneResolver.formatHhMm(utc, 'Africa/Cairo', floor: true),
        '06:47',
      );
      final micro = DateTime.utc(2026, 12, 23, 4, 47, 0, 0, 500);
      expect(TimezoneResolver.formatHhMm(micro, 'Africa/Cairo'), '06:48');
    });

    test('Cairo displayed Sunrise is floored, prayers ceiled', () {
      final m = calc(
        30.0444,
        31.2357,
        'EG',
        'Africa/Cairo',
        DateTime.utc(2026, 12, 23),
      );
      expect(m.sunrise, '06:47'); // raw 06:47:42, end of Fajr
      expect(m.fajr, '05:15');
    });

    test('notification Sunrise instant is floored to the minute', () {
      final day = BackgroundRescheduleService.buildPrayerDays(
        latitude: 30.0444,
        longitude: 31.2357,
        countryCode: 'EG',
        ianaTimezone: 'Africa/Cairo',
        settings: const PrayerSettings(),
        days: 1,
        startDate: DateTime.utc(2026, 12, 23),
      ).first;
      expect(day['Sunrise']!.hour, 6);
      expect(day['Sunrise']!.minute, 47);
      expect(day['Sunrise']!.second, 0);
      expect(day['Fajr']!.minute, 15);
    });
  });

  group('method/madhab mapping honesty', () {
    test('expanded mapping is pinned', () {
      expect(PrayerMethodMapper.optionForCountry('MY').id, 'jakim');
      expect(PrayerMethodMapper.optionForCountry('UZ').id, 'karachi');
      expect(PrayerMethodMapper.optionForCountry('KZ').id, 'karachi');
      expect(PrayerMethodMapper.optionForCountry('MM').id, 'karachi');
      expect(PrayerMethodMapper.isCountryMapped('EG'), isTrue);
      expect(PrayerMethodMapper.isCountryMapped('IQ'), isFalse);
      for (final code in PrayerMethodMapper.intentionalMwlCountries) {
        expect(
          PrayerMethodMapper.optionForCountry(code).id,
          'muslimWorldLeague',
          reason: code,
        );
      }
    });

    test('auto madhab table corrections', () {
      for (final code in ['RU', 'NP', 'MM', 'CN', 'MN', 'UA', 'PK', 'JO']) {
        expect(
          PrayerMethodMapper.isHanafiAutoCountry(code),
          isTrue,
          reason: code,
        );
      }
      for (final code in ['TR', 'AZ', 'IQ', 'PS', 'EG', 'MY', 'ID']) {
        expect(
          PrayerMethodMapper.isHanafiAutoCountry(code),
          isFalse,
          reason: code,
        );
      }
    });

    test('jakim is a known settings method id', () {
      expect(PrayerSettings.knownMethodIds, contains('jakim'));
      expect(
        PrayerSettings.knownMethodIds,
        PrayerMethodMapper.options.map((o) => o.id).toSet(),
      );
    });
  });

  group('sea-level elevation decision', () {
    test('altitude is never persisted; old caches still parse', () {
      final m = calc(
        30.0444,
        31.2357,
        'EG',
        'Africa/Cairo',
        DateTime.utc(2026, 12, 23),
      );
      expect(m.altitude, 0);
      expect(m.toJson().containsKey('altitude'), isFalse);
      final legacy = Map<String, dynamic>.from(m.toJson())
        ..['altitude'] = 1234.5;
      expect(AladhanPrayerTimesModel.fromJson(legacy).fajr, m.fajr);
    });
  });

  group('display validation', () {
    test('degenerate API polar sets are still rejected', () {
      // Aladhan Tromso 2026-12-21 / Longyearbyen / Alert sets.
      for (final t in [
        ['08:16', '11:42', '11:43', '12:14', '11:42', '15:08'],
        ['08:30', '11:55', '11:57', '14:46', '11:56', '15:21'],
        ['11:07', '11:07', '11:09', '16:23', '11:08', '11:08'],
      ]) {
        expect(
          () => AladhanPrayerTimesModel.validateChronological(
            fajr: t[0],
            sunrise: t[1],
            dhuhr: t[2],
            asr: t[3],
            maghrib: t[4],
            isha: t[5],
          ),
          throwsFormatException,
          reason: '$t',
        );
      }
    });

    test('equal adjacent minutes and previous-evening Fajr pass', () {
      AladhanPrayerTimesModel.validateChronological(
        fajr: '02:38',
        sunrise: '02:38',
        dhuhr: '14:29',
        asr: '19:26',
        maghrib: '02:23',
        isha: '02:23',
      );
      AladhanPrayerTimesModel.validateChronological(
        fajr: '23:47',
        sunrise: '23:53',
        dhuhr: '11:45',
        asr: '16:41',
        maghrib: '23:19',
        isha: '23:26',
      );
    });

    test('invalid coordinates throw instead of mirroring latitude', () {
      expect(
        () => AdhanPrayerService.calculatePrayerTimesSync(
          latitude: 91,
          longitude: 0,
          ianaTimezone: 'UTC',
          date: DateTime.utc(2026, 12, 23),
        ),
        throwsArgumentError,
      );
      expect(
        () => AdhanPrayerService.calculatePrayerTimesSync(
          latitude: double.nan,
          longitude: 0,
          ianaTimezone: 'UTC',
          date: DateTime.utc(2026, 12, 23),
        ),
        throwsArgumentError,
      );
    });
  });
}

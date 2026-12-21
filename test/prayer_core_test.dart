import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

int mins(String hhmm) =>
    int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3, 5));

AladhanPrayerTimesModel calc({
  required double lat,
  required double lng,
  required String country,
  required DateTime date,
  PrayerSettings settings = const PrayerSettings(),
}) {
  final result = AdhanPrayerService.calculatePrayerTimesSync(
    latitude: lat,
    longitude: lng,
    countryCode: country,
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

void expectOrdered(AladhanPrayerTimesModel m) {
  final times = [m.fajr, m.sunrise, m.dhuhr, m.asr, m.maghrib].map(mins);
  final list = times.toList();
  for (var i = 1; i < list.length; i++) {
    expect(list[i], greaterThan(list[i - 1]), reason: '$m');
  }
}

void main() {
  setUpAll(() => tz_data.initializeTimeZones());

  group('method mapping', () {
    test('default API method is MWL=3, not ISNA=2', () {
      expect(PrayerMethodMapper.apiMethodForCountry('XX'), 3);
      expect(PrayerMethodMapper.apiMethodForCountry(''), 3);
      expect(
        PrayerMethodMapper.methodNameForCountry('XX'),
        'Muslim World League',
      );
    });

    test('official methods per country', () {
      expect(PrayerMethodMapper.optionForCountry('EG').id, 'egyptian');
      expect(PrayerMethodMapper.optionForCountry('SA').id, 'ummAlQura');
      expect(PrayerMethodMapper.optionForCountry('KW').id, 'kuwait');
      expect(PrayerMethodMapper.optionForCountry('AE').id, 'dubai');
      expect(PrayerMethodMapper.optionForCountry('QA').id, 'qatar');
      expect(PrayerMethodMapper.optionForCountry('JO').id, 'jordan');
      expect(PrayerMethodMapper.optionForCountry('PK').id, 'karachi');
      expect(PrayerMethodMapper.optionForCountry('TR').id, 'turkiye');
      expect(PrayerMethodMapper.optionForCountry('ID').id, 'indonesian');
      expect(PrayerMethodMapper.optionForCountry('US').id, 'northAmerica');
    });

    test('user override wins over country', () {
      const s = PrayerSettings(methodId: 'karachi');
      expect(PrayerMethodMapper.resolve('EG', s).id, 'karachi');
    });
  });

  group('timezone from coordinates', () {
    test('Gulf and Levant cities resolve to their own zones', () {
      expect(TimezoneResolver.fromCoordinates(25.2048, 55.2708), 'Asia/Dubai');
      expect(TimezoneResolver.fromCoordinates(25.2854, 51.5310), 'Asia/Qatar');
      expect(
        TimezoneResolver.fromCoordinates(26.2285, 50.5860),
        'Asia/Bahrain',
      );
      expect(TimezoneResolver.fromCoordinates(31.9454, 35.9284), 'Asia/Amman');
    });

    test('multi-zone countries resolve per city', () {
      expect(
        TimezoneResolver.fromCoordinates(49.2827, -123.1207),
        'America/Vancouver',
      );
      expect(
        TimezoneResolver.fromCoordinates(40.7128, -74.0060),
        'America/New_York',
      );
      expect(
        TimezoneResolver.fromCoordinates(-31.9505, 115.8605),
        'Australia/Perth',
      );
      expect(
        TimezoneResolver.fromCoordinates(-33.8688, 151.2093),
        'Australia/Sydney',
      );
    });
  });

  group('reference city matrix (ordering + plausible ranges)', () {
    final winter = DateTime.utc(2026, 12, 21);
    final cities = <(String, double, double, String)>[
      ('Cairo', 30.0444, 31.2357, 'EG'),
      ('Makkah', 21.4225, 39.8262, 'SA'),
      ('Kuwait City', 29.3759, 47.9774, 'KW'),
      ('Dubai', 25.2048, 55.2708, 'AE'),
      ('Doha', 25.2854, 51.5310, 'QA'),
      ('Manama', 26.2285, 50.5860, 'BH'),
      ('Amman', 31.9454, 35.9284, 'JO'),
      ('Jerusalem', 31.7683, 35.2137, 'PS'),
      ('Karachi', 24.8608, 67.0011, 'PK'),
      ('Istanbul', 41.0082, 28.9784, 'TR'),
      ('New York', 40.7128, -74.0060, 'US'),
      ('Vancouver', 49.2827, -123.1207, 'CA'),
      ('Jakarta', -6.2088, 106.8456, 'ID'),
      ('Kuala Lumpur', 3.1390, 101.6869, 'MY'),
      ('Sydney', -33.8688, 151.2093, 'AU'),
      ('Perth', -31.9505, 115.8605, 'AU'),
    ];
    for (final (name, lat, lng, country) in cities) {
      test(name, () {
        final m = calc(lat: lat, lng: lng, country: country, date: winter);
        expectOrdered(m);
        // Fajr before sunrise, Dhuhr around midday local time.
        expect(mins(m.fajr), lessThan(mins(m.sunrise)));
        expect(mins(m.dhuhr), inInclusiveRange(10 * 60, 14 * 60));
        expect(mins(m.maghrib), inInclusiveRange(15 * 60, 21 * 60));
      });
    }

    test('London summer high latitude still ordered', () {
      final m = calc(
        lat: 51.5074,
        lng: -0.1278,
        country: 'GB',
        date: DateTime.utc(2026, 6, 21),
      );
      expectOrdered(m);
    });

    test('Reykjavik summer polar wrap is handled', () {
      final m = calc(
        lat: 64.1466,
        lng: -21.9426,
        country: 'IS',
        date: DateTime.utc(2026, 6, 21),
      );
      // Fajr..Asr stay ordered; Maghrib/Isha legitimately fall after
      // midnight at this latitude in summer.
      expect(mins(m.fajr), lessThan(mins(m.sunrise)));
      expect(mins(m.sunrise), lessThan(mins(m.dhuhr)));
      expect(mins(m.dhuhr), lessThan(mins(m.asr)));
      expect(mins(m.isha), greaterThan(mins(m.maghrib)));
    });
  });

  group('madhab and Ramadan', () {
    test('Hanafi Asr is substantially later in Karachi (auto)', () {
      final auto = calc(
        lat: 24.8608,
        lng: 67.0011,
        country: 'PK',
        date: DateTime.utc(2026, 12, 21),
      );
      final shafi = calc(
        lat: 24.8608,
        lng: 67.0011,
        country: 'PK',
        date: DateTime.utc(2026, 12, 21),
        settings: const PrayerSettings(madhab: 'shafi'),
      );
      expect(mins(auto.asr) - mins(shafi.asr), greaterThan(20));
    });

    test('Umm Al-Qura Isha is Maghrib+120 in Ramadan, +90 otherwise', () {
      // Tabular Ramadan 1447 falls around Feb-Mar 2026.
      final ramadan = calc(
        lat: 21.4225,
        lng: 39.8262,
        country: 'SA',
        date: DateTime.utc(2026, 2, 25),
      );
      expect(mins(ramadan.isha) - mins(ramadan.maghrib), 120);
      final normal = calc(
        lat: 21.4225,
        lng: 39.8262,
        country: 'SA',
        date: DateTime.utc(2026, 12, 21),
      );
      expect(mins(normal.isha) - mins(normal.maghrib), 90);
    });

    test('per-prayer adjustments shift only that prayer', () {
      final base = calc(
        lat: 30.0444,
        lng: 31.2357,
        country: 'EG',
        date: DateTime.utc(2026, 12, 21),
      );
      final adj = calc(
        lat: 30.0444,
        lng: 31.2357,
        country: 'EG',
        date: DateTime.utc(2026, 12, 21),
        settings: const PrayerSettings(adjustments: {'fajr': 3}),
      );
      expect(mins(adj.fajr) - mins(base.fajr), 3);
      expect(adj.dhuhr, base.dhuhr);
    });
  });

  group('rounding up', () {
    test('seconds round up to the next minute', () {
      final utc = DateTime.utc(2026, 12, 21, 3, 20, 30);
      expect(TimezoneResolver.formatHhMm(utc, 'Africa/Cairo'), '05:21');
      final exact = DateTime.utc(2026, 12, 21, 3, 20, 0);
      expect(TimezoneResolver.formatHhMm(exact, 'Africa/Cairo'), '05:20');
    });
  });

  group('cache validation', () {
    const settings = PrayerSettings();
    AladhanPrayerTimesModel todayModel() => calc(
      lat: 25.2048,
      lng: 55.2708,
      country: 'AE',
      date: TimezoneResolver.todayAt('Asia/Dubai'),
      settings: settings,
    );

    test('valid for same place/day/settings', () {
      final m = todayModel();
      expect(
        PrayerCacheService.isValidFor(
          m,
          latitude: 25.21,
          longitude: 55.27,
          ianaTimezone: 'Asia/Dubai',
          methodId: m.methodId,
          settingsKey: settings.cacheKeyFragment,
        ),
        isTrue,
      );
    });

    test('invalid after travel, settings change, or wrong timezone', () {
      final m = todayModel();
      expect(
        PrayerCacheService.isValidFor(
          m,
          latitude: 30.0444, // Cairo
          longitude: 31.2357,
          ianaTimezone: 'Africa/Cairo',
          methodId: m.methodId,
          settingsKey: settings.cacheKeyFragment,
        ),
        isFalse,
      );
      expect(
        PrayerCacheService.isValidFor(
          m,
          latitude: 25.2048,
          longitude: 55.2708,
          ianaTimezone: 'Asia/Dubai',
          methodId: m.methodId,
          settingsKey: const PrayerSettings(madhab: 'hanafi').cacheKeyFragment,
        ),
        isFalse,
      );
    });

    test('corrupt cache is ignored and removed', () async {
      SharedPreferences.setMockInitialValues({
        'cached_prayer_times_json': '{"fajr":"99:99"}',
      });
      expect(await PrayerCacheService.loadCachedPrayerTimes(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_prayer_times_json'), isNull);
    });
  });

  group('settings', () {
    test('cache key changes with every relevant setting', () {
      const a = PrayerSettings();
      expect(
        a.cacheKeyFragment,
        isNot(const PrayerSettings(madhab: 'hanafi').cacheKeyFragment),
      );
      expect(
        a.cacheKeyFragment,
        isNot(const PrayerSettings(methodId: 'karachi').cacheKeyFragment),
      );
      expect(
        a.cacheKeyFragment,
        isNot(const PrayerSettings(adjustments: {'isha': 2}).cacheKeyFragment),
      );
    });

    test('round-trips through JSON and clamps adjustments', () {
      const s = PrayerSettings(
        methodId: 'kuwait',
        madhab: 'hanafi',
        adjustments: {'fajr': 99},
      );
      final back = PrayerSettings.fromJson(s.toJson());
      expect(back.methodId, 'kuwait');
      expect(back.madhab, 'hanafi');
      expect(back.adjustmentFor('fajr'), 30);
    });
  });

  group('API response validation', () {
    test('missing prayer rejects the whole response', () {
      expect(
        () => AladhanPrayerTimesModel.fromApiResponse(
          latitude: 0,
          longitude: 0,
          altitude: 0,
          date: DateTime.utc(2026, 12, 21),
          ianaTimezone: 'Asia/Dubai',
          countryCode: 'AE',
          methodName: 'Dubai (UAE)',
          source: 'api-verification',
          timings: const {
            'Fajr': '05:30',
            'Sunrise': '06:50',
            'Dhuhr': '12:30',
            'Asr': '15:30',
            'Maghrib': '17:45',
            // Isha missing
          },
        ),
        throwsFormatException,
      );
    });
  });

  group('silent API swap', () {
    AladhanPrayerTimesModel model({
      String fajr = '05:30',
      String source = 'local',
      DateTime? date,
      String tz = 'Asia/Dubai',
      String methodId = 'dubai',
      String settingsKey = '',
    }) => AladhanPrayerTimesModel(
      fajr: fajr,
      sunrise: '06:50',
      dhuhr: '12:30',
      asr: '15:30',
      maghrib: '17:45',
      isha: '19:05',
      latitude: 25.2048,
      longitude: 55.2708,
      altitude: 0,
      date: date ?? DateTime.utc(2026, 12, 21),
      countryCode: 'AE',
      methodName: 'Dubai (UAE)',
      methodId: methodId,
      settingsKey: settingsKey,
      ianaTimezone: tz,
      source: source,
    );

    test('different valid API times swap in (adjustments preserved)', () {
      const settings = PrayerSettings(adjustments: {'fajr': 2});
      final local = model(
        fajr: '05:32',
        settingsKey: settings.cacheKeyFragment,
      );
      final api = model(
        fajr: '05:31',
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      final corrected = HomeRepository.apiCorrectionFor(
        local,
        api,
        settings: settings,
      );
      expect(corrected, isNotNull);
      expect(corrected!.fajr, '05:33'); // API 05:31 + user adjustment 2
      expect(corrected.source, 'api-verification');
    });

    test('identical API times do not swap', () {
      const settings = PrayerSettings();
      final local = model(settingsKey: settings.cacheKeyFragment);
      final api = model(
        source: 'api-verification',
        settingsKey: settings.cacheKeyFragment,
      );
      expect(
        HomeRepository.apiCorrectionFor(local, api, settings: settings),
        isNull,
      );
    });

    test('mismatched context keeps local times', () {
      const settings = PrayerSettings();
      final local = model(settingsKey: settings.cacheKeyFragment);
      for (final api in [
        model(
          fajr: '05:31',
          source: 'api-verification',
          date: DateTime.utc(2026, 12, 22),
          settingsKey: settings.cacheKeyFragment,
        ),
        model(
          fajr: '05:31',
          source: 'api-verification',
          tz: 'Asia/Riyadh',
          settingsKey: settings.cacheKeyFragment,
        ),
        model(
          fajr: '05:31',
          source: 'api-verification',
          methodId: 'mwl',
          settingsKey: settings.cacheKeyFragment,
        ),
      ]) {
        expect(
          HomeRepository.apiCorrectionFor(local, api, settings: settings),
          isNull,
        );
      }
    });
  });

  group('scenarios: midnight, travel, notification horizon', () {
    test('cache from yesterday is invalid today (midnight rollover)', () {
      final today = TimezoneResolver.todayAt('Africa/Cairo');
      final m = calc(lat: 30.0444, lng: 31.2357, country: 'EG', date: today);
      expect(
        PrayerCacheService.isValidFor(
          m,
          latitude: 30.0444,
          longitude: 31.2357,
          ianaTimezone: 'Africa/Cairo',
          methodId: m.methodId,
          settingsKey: m.settingsKey,
          date: today.add(const Duration(days: 1)),
        ),
        isFalse,
      );
    });

    test('API verification is always on, legacy saved off is ignored', () {
      expect(const PrayerSettings().apiVerificationEnabled, isTrue);
      expect(PrayerSettings.fromJson(const {}).apiVerificationEnabled, isTrue);
      expect(
        PrayerSettings.fromJson(const {
          'apiVerificationEnabled': false,
        }).apiVerificationEnabled,
        isTrue,
      );
    });

    test('notification horizons: iOS under 64, Android 30 days', () {
      expect(NotificationHorizonPolicy.ios.maxPending, lessThanOrEqualTo(64));
      expect(NotificationHorizonPolicy.android.atTimeDays, 30);
      expect(kPrayerOrder.length, 6);
      expect(kPrayerOrder, contains('Sunrise'));
    });

    test('buildPrayerDays: 30 local days incl. Sunrise, ordered instants', () {
      final days = BackgroundRescheduleService.buildPrayerDays(
        latitude: 30.0444,
        longitude: 31.2357,
        countryCode: 'EG',
        ianaTimezone: 'Africa/Cairo',
        settings: const PrayerSettings(),
      );
      expect(days.length, NotificationHorizonPolicy.android.atTimeDays);
      for (final day in days) {
        expect(day.keys, containsAll(kPrayerOrder));
        final instants = kPrayerOrder.map((k) => day[k]!).toList();
        for (var i = 1; i < instants.length; i++) {
          expect(instants[i].isAfter(instants[i - 1]), isTrue);
        }
      }
      // Consecutive days advance by ~24h.
      expect(
        days[1]['Fajr']!.difference(days[0]['Fajr']!).inHours,
        inInclusiveRange(23, 25),
      );
    });

    test('high-latitude day keeps Maghrib/Isha after Asr', () {
      final days = BackgroundRescheduleService.buildPrayerDays(
        latitude: 64.1466,
        longitude: -21.9426,
        countryCode: 'IS',
        ianaTimezone: 'Atlantic/Reykjavik',
        settings: const PrayerSettings(),
      );
      final day = days.first;
      expect(day['Maghrib']!.isAfter(day['Asr']!), isTrue);
      expect(day['Isha']!.isAfter(day['Maghrib']!), isTrue);
    });
  });
}

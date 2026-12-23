import 'package:adhan_dart/adhan_dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

// Dubai Asr custom override (2026-12-23): stock adhan_dart Dubai
// preset Asr method adjustment +3 -> +1, everything else kept
// (Fajr/Isha 18.2 degrees, Sunrise -3, Dhuhr +3, Maghrib +3).
// Reference dates/times are the local column of
// docs/official-accuracy-2026-12-23.md (Dubai 25.2048, 55.2708,
// Asia/Dubai, displayed ceil-rounded times), with Asr exactly
// 2 minutes earlier and every other prayer unchanged.
void main() {
  setUpAll(() => tz_data.initializeTimeZones());

  group('Dubai preset override', () {
    test('angles and non-Asr adjustments match the stock preset', () {
      final params = PrayerMethodMapper.byId('dubai').parameters();
      final stock = CalculationMethodParameters.dubai();

      expect(params.method, CalculationMethod.dubai);
      expect(params.fajrAngle, 18.2);
      expect(params.ishaAngle, 18.2);
      expect(params.fajrAngle, stock.fajrAngle);
      expect(params.ishaAngle, stock.ishaAngle);
      expect(params.methodAdjustments[Prayer.sunrise], -3);
      expect(params.methodAdjustments[Prayer.dhuhr], 3);
      expect(params.methodAdjustments[Prayer.maghrib], 3);
      expect(
        params.methodAdjustments[Prayer.sunrise],
        stock.methodAdjustments[Prayer.sunrise],
      );
      expect(
        params.methodAdjustments[Prayer.dhuhr],
        stock.methodAdjustments[Prayer.dhuhr],
      );
      expect(
        params.methodAdjustments[Prayer.maghrib],
        stock.methodAdjustments[Prayer.maghrib],
      );
    });

    test('only Asr adjustment changes: +3 stock -> +1 custom', () {
      final params = PrayerMethodMapper.byId('dubai').parameters();
      expect(
        CalculationMethodParameters.dubai().methodAdjustments[Prayer.asr],
        3,
      );
      expect(params.methodAdjustments[Prayer.asr], 1);
      // Still the Aladhan Dubai method for API verification.
      expect(PrayerMethodMapper.byId('dubai').apiMethod, 16);
      expect(PrayerMethodMapper.optionForCountry('AE').id, 'dubai');
    });

    test('parametersFor (AE auto) carries the override', () {
      final params = PrayerMethodMapper.parametersFor(
        countryCode: 'AE',
        latitude: 25.2048,
        settings: const PrayerSettings(),
      );
      expect(params.methodAdjustments[Prayer.asr], 1);
      expect(params.methodAdjustments[Prayer.sunrise], -3);
      expect(params.fajrAngle, 18.2);
      expect(params.ishaAngle, 18.2);
    });
  });

  group('Dubai dates (displayed local times)', () {
    AladhanPrayerTimesModel dubaiOn(DateTime date) {
      final result = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: 25.2048,
        longitude: 55.2708,
        countryCode: 'AE',
        ianaTimezone: 'Asia/Dubai',
        date: date,
      );
      expect(result.methodId, 'dubai');
      return AladhanPrayerTimesModel.fromPrayerCalculationResult(
        result: result,
        latitude: 25.2048,
        longitude: 55.2708,
        countryCode: 'AE',
        date: date,
      );
    }

    // (date, fajr, sunrise, dhuhr, asr, maghrib, isha)
    // Asr is the pre-override doc value minus 2 minutes
    // (2026-12-23: 15:19 -> 15:17; 2026-06-21: 15:47 -> 15:45).
    // Sunrise is 1 minute earlier than the doc's ceil values
    // since the 2026-12-23 Sunrise-floor fix; every other prayer
    // is the doc value unchanged.
    final cases = <(DateTime, String, String, String, String, String, String)>[
      (
        DateTime.utc(2026, 12, 23),
        '05:39',
        '06:57', // Sunrise floored (end of Fajr), was ceil 06:58
        '12:21',
        '15:17',
        '17:39',
        '18:58',
      ),
      (
        DateTime.utc(2026, 6, 21),
        '03:59',
        '05:26', // Sunrise floored, was ceil 05:27
        '12:24',
        '15:45',
        '19:15',
        '20:43',
      ),
    ];
    for (final (date, fajr, sunrise, dhuhr, asr, maghrib, isha) in cases) {
      test('Dubai $date', () {
        final m = dubaiOn(date);
        expect(m.fajr, fajr);
        expect(m.sunrise, sunrise);
        expect(m.dhuhr, dhuhr);
        expect(m.asr, asr);
        expect(m.maghrib, maghrib);
        expect(m.isha, isha);
      });
    }

    test('Asr instant is exactly 2 min before stock preset, others equal', () {
      for (final date in [
        DateTime.utc(2026, 1, 15),
        DateTime.utc(2026, 3, 20),
        DateTime.utc(2026, 6, 21),
        DateTime.utc(2026, 9, 23),
        DateTime.utc(2026, 12, 23),
      ]) {
        final custom = PrayerTimes(
          coordinates: Coordinates(25.2048, 55.2708),
          date: date,
          calculationParameters: PrayerMethodMapper.byId('dubai').parameters(),
          precision: true,
        );
        final stock = PrayerTimes(
          coordinates: Coordinates(25.2048, 55.2708),
          date: date,
          calculationParameters: CalculationMethodParameters.dubai(),
          precision: true,
        );
        expect(custom.fajr, stock.fajr, reason: '$date fajr');
        expect(custom.sunrise, stock.sunrise, reason: '$date sunrise');
        expect(custom.dhuhr, stock.dhuhr, reason: '$date dhuhr');
        expect(
          stock.asr.difference(custom.asr),
          const Duration(minutes: 2),
          reason: '$date asr',
        );
        expect(custom.maghrib, stock.maghrib, reason: '$date maghrib');
        expect(custom.isha, stock.isha, reason: '$date isha');
      }
    });
  });
  group('Dubai Aladhan tune', () {
    test('sunrise -3 and asr +1 only, no double-count', () {
      expect(PrayerApiService.tuneForMethodId('dubai'), '0,0,-3,0,1,0,0,0,0');
      expect(PrayerApiService.tuneForMethodId('egyptian'), '0,0,0,1,0,0,0,0,0');
      expect(PrayerApiService.tuneForMethodId('morocco'), '0,0,-3,0,0,0,0,0,0');
      expect(
        PrayerApiService.tuneForMethodId('moonsightingCommittee'),
        '0,0,0,5,0,3,3,0,0',
      );
      expect(PrayerApiService.tuneForMethodId('ummAlQura'), isNull);
    });
  });
}

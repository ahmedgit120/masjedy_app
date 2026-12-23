import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// Ahmed's priority (2026-12-23): Kuwait, Egypt (normal + DST) and
// the Gulf must have zero Ramadan imsak/iftar errors. Pinned
// against published official/attributed Ramadan 1447 tables:
// KW Awqaf e-portal, EG Dar al-Ifta/Survey imsakiya, QA Qatar
// Calendar House, BH published Manama table, OM Ministry of
// Endowments Muscat table, SA Umm al-Qura. Display ceil can put
// Fajr 1 min after the table (never earlier = imsak-safe);
// Maghrib must never be before the table (iftar-safe).

AladhanPrayerTimesModel calc(
  double lat,
  double lng,
  String country,
  String zone,
  DateTime date,
) {
  final r = AdhanPrayerService.calculatePrayerTimesSync(
    latitude: lat,
    longitude: lng,
    countryCode: country,
    ianaTimezone: zone,
    date: date,
    settings: const PrayerSettings(),
  );
  return AladhanPrayerTimesModel.fromPrayerCalculationResult(
    result: r,
    latitude: lat,
    longitude: lng,
    countryCode: country,
    date: date,
    settingsKey: '',
  );
}

int mins(String hhmm) =>
    int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3));

void expectWithin1(String actual, String official, String label) {
  expect(
    (mins(actual) - mins(official)).abs(),
    lessThanOrEqualTo(1),
    reason: '$label actual $actual official $official',
  );
}

void main() {
  setUpAll(() => tz_data.initializeTimeZones());

  group('Gulf/Egypt method mapping', () {
    test('each Gulf country has its own authority preset', () {
      expect(PrayerMethodMapper.optionForCountry('KW').id, 'kuwait');
      expect(PrayerMethodMapper.optionForCountry('EG').id, 'egyptian');
      expect(PrayerMethodMapper.optionForCountry('SA').id, 'ummAlQura');
      expect(PrayerMethodMapper.optionForCountry('AE').id, 'dubai');
      expect(PrayerMethodMapper.optionForCountry('QA').id, 'qatar');
      expect(PrayerMethodMapper.optionForCountry('BH').id, 'bahrain');
      expect(PrayerMethodMapper.optionForCountry('OM').id, 'oman');
    });
  });

  group('Ramadan 1447 imsak/iftar vs published tables', () {
    // (label, lat, lng, cc, zone, date, official Fajr, official Maghrib)
    final cases = <(String, double, double, String, String, DateTime, String, String)>[
      ('Kuwait 1 Ramadan', 29.3759, 47.9774, 'KW', 'Asia/Kuwait',
          DateTime.utc(2026, 2, 18), '05:05', '17:40'),
      ('Kuwait mid', 29.3759, 47.9774, 'KW', 'Asia/Kuwait',
          DateTime.utc(2026, 3, 1), '04:55', '17:48'),
      ('Kuwait last', 29.3759, 47.9774, 'KW', 'Asia/Kuwait',
          DateTime.utc(2026, 3, 19), '04:35', '17:59'),
      ('Cairo 1 Ramadan', 30.0444, 31.2357, 'EG', 'Africa/Cairo',
          DateTime.utc(2026, 2, 18), '05:05', '17:46'),
      ('Doha 1 Ramadan', 25.2854, 51.5310, 'QA', 'Asia/Qatar',
          DateTime.utc(2026, 2, 18), '04:49', '17:32'),
      ('Doha last', 25.2854, 51.5310, 'QA', 'Asia/Qatar',
          DateTime.utc(2026, 3, 19), '04:22', '17:47'),
      ('Manama 2 Ramadan', 26.2285, 50.5860, 'BH', 'Asia/Bahrain',
          DateTime.utc(2026, 2, 19), '04:52', '17:34'),
      ('Muscat 2 Ramadan', 23.5880, 58.3829, 'OM', 'Asia/Muscat',
          DateTime.utc(2026, 2, 19), '05:21', '18:09'),
      ('Makkah 1 Ramadan', 21.3891, 39.8579, 'SA', 'Asia/Riyadh',
          DateTime.utc(2026, 2, 18), '05:33', '18:20'),
      ('Makkah last', 21.3891, 39.8579, 'SA', 'Asia/Riyadh',
          DateTime.utc(2026, 3, 19), '05:10', '18:32'),
    ];
    for (final c in cases) {
      test('${c.$1}: Fajr/Maghrib within 1 min, Maghrib never early', () {
        final m = calc(c.$2, c.$3, c.$4, c.$5, c.$6);
        expectWithin1(m.fajr, c.$7, '${c.$1} Fajr');
        expectWithin1(m.maghrib, c.$8, '${c.$1} Maghrib');
        expect(mins(m.maghrib), greaterThanOrEqualTo(mins(c.$8)),
            reason: '${c.$1} iftar must not be early');
      });
    }

    test('Muscat full day matches Oman ministry table', () {
      final m = calc(23.5880, 58.3829, 'OM', 'Asia/Muscat',
          DateTime.utc(2026, 2, 18));
      // Ministry 2026-02-19: 05:21/06:37/12:26/15:43/18:09/19:20;
      // Feb 18 is the same Maghrib/Isha within a minute.
      expectWithin1(m.fajr, '05:21', 'Muscat Fajr');
      expectWithin1(m.dhuhr, '12:26', 'Muscat Dhuhr');
      expectWithin1(m.asr, '15:43', 'Muscat Asr');
      expectWithin1(m.maghrib, '18:09', 'Muscat Maghrib');
      expectWithin1(m.isha, '19:20', 'Muscat Isha');
    });

    test('Bahrain Isha is 18 degrees, never Maghrib+90/+120', () {
      // Official Zubarah methodology (ministry statement
      // 2021-07-31): Isha at 18° below horizon. Ramadan
      // 2026-02-19 rebuilt official: Isha ~18:49 (Maghrib+75),
      // and BNA 2026-12-23 official Isha 18:13 (Maghrib+81).
      final m = calc(26.2285, 50.5860, 'BH', 'Asia/Bahrain',
          DateTime.utc(2026, 2, 19));
      expectWithin1(m.isha, '18:49', 'Manama Ramadan Isha');
      expect(mins(m.isha) - mins(m.maghrib), lessThan(85));
    });

    test('Bahrain unified national table matches BNA 2026-12-23', () {
      // BNA official (Zubarah/Bahrain calendar) 2026-12-23:
      // 04:58/06:21/11:38/14:32/16:52/18:13. Any Bahrain
      // coordinates must give the same national table.
      for (final (lat, lng) in [(26.2285, 50.5860), (26.27, 50.68), (26.22, 50.44)]) {
        final m = calc(lat, lng, 'BH', 'Asia/Bahrain',
            DateTime.utc(2026, 12, 23));
        expectWithin1(m.fajr, '04:58', 'BH Fajr');
        expectWithin1(m.sunrise, '06:21', 'BH Sunrise');
        expectWithin1(m.dhuhr, '11:38', 'BH Dhuhr');
        expectWithin1(m.asr, '14:32', 'BH Asr');
        expectWithin1(m.maghrib, '16:52', 'BH Maghrib');
        expectWithin1(m.isha, '18:13', 'BH Isha');
        expect(mins(m.maghrib), greaterThanOrEqualTo(mins('16:52')));
      }
    });

    test('Qatar matches QNA official 2026-12-23', () {
      // QNA infographic Doha 2026-12-23:
      // 04:53/06:16/11:34/14:31/16:52/18:22.
      final m = calc(25.2854, 51.5310, 'QA', 'Asia/Qatar',
          DateTime.utc(2026, 12, 23));
      expectWithin1(m.fajr, '04:53', 'Doha Fajr');
      expectWithin1(m.sunrise, '06:16', 'Doha Sunrise');
      expectWithin1(m.dhuhr, '11:34', 'Doha Dhuhr');
      expectWithin1(m.asr, '14:31', 'Doha Asr');
      expectWithin1(m.maghrib, '16:52', 'Doha Maghrib');
      expectWithin1(m.isha, '18:22', 'Doha Isha');
    });

    test('Saudi Ramadan Isha is Maghrib+120', () {
      final m = calc(21.3891, 39.8579, 'SA', 'Asia/Riyadh',
          DateTime.utc(2026, 2, 18));
      expect(mins(m.isha) - mins(m.maghrib), 120);
    });
  });

  group('Egypt DST 2026 (Africa/Cairo)', () {
    test('spring forward Fri 2026-04-24: +02 -> +03 at midnight', () {
      final cairo = tz.getLocation('Africa/Cairo');
      final before = tz.TZDateTime.from(
          DateTime.utc(2026, 4, 23, 21, 59), cairo);
      final after = tz.TZDateTime.from(
          DateTime.utc(2026, 4, 23, 22, 0), cairo);
      expect(before.timeZoneOffset, const Duration(hours: 2));
      expect(after.timeZoneOffset, const Duration(hours: 3));
      expect(after.hour, 1); // 00:xx does not exist
    });

    test('fall back Thu 2026-10-29 24:00: +03 -> +02', () {
      final cairo = tz.getLocation('Africa/Cairo');
      final before = tz.TZDateTime.from(
          DateTime.utc(2026, 10, 29, 20, 59), cairo);
      final after = tz.TZDateTime.from(
          DateTime.utc(2026, 10, 29, 21, 0), cairo);
      expect(before.timeZoneOffset, const Duration(hours: 3));
      expect(after.timeZoneOffset, const Duration(hours: 2));
      expect(after.hour, 23); // 23:xx repeats
      expect(after.day, 29);
    });

    test('Cairo prayer wall-clock shifts 1h across both transitions', () {
      final apr23 = calc(30.0444, 31.2357, 'EG', 'Africa/Cairo',
          DateTime.utc(2026, 4, 23));
      final apr24 = calc(30.0444, 31.2357, 'EG', 'Africa/Cairo',
          DateTime.utc(2026, 4, 24));
      expect(mins(apr24.maghrib) - mins(apr23.maghrib),
          inInclusiveRange(59, 61));
      final oct29 = calc(30.0444, 31.2357, 'EG', 'Africa/Cairo',
          DateTime.utc(2026, 10, 29));
      final oct30 = calc(30.0444, 31.2357, 'EG', 'Africa/Cairo',
          DateTime.utc(2026, 10, 30));
      expect(mins(oct29.maghrib) - mins(oct30.maghrib),
          inInclusiveRange(59, 61));
    });

    test('Gulf zones have no DST in 2026', () {
      for (final zone in [
        'Asia/Kuwait',
        'Asia/Riyadh',
        'Asia/Qatar',
        'Asia/Bahrain',
        'Asia/Dubai',
        'Asia/Muscat',
      ]) {
        final loc = tz.getLocation(zone);
        final jan = tz.TZDateTime.from(DateTime.utc(2026, 1, 15), loc);
        final jul = tz.TZDateTime.from(DateTime.utc(2026, 7, 15), loc);
        expect(jan.timeZoneOffset, jul.timeZoneOffset, reason: zone);
      }
    });
  });
}

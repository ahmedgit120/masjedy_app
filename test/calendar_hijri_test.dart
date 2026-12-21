import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/hijri_calendar.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/core/calendar/share_export.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;

// Phase 1 (Hijri calendar + month times) verification.
//
// Reference dates below are published Umm al-Qura calendar dates
// (Saudi official calendar): Ramadan/Eid/Muharram starts that are
// matters of public record. The 1440-1450 month-start table is the
// licensing-gate condition for adopting hijri_core (MIT): if a future
// package update shifts any of these, this test fails loudly.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  group('Umm al-Qura reference conversions', () {
    // [hijri y, m, d, gregorian y, m, d]
    const reference = <List<int>>[
      [1400, 1, 1, 1979, 11, 20],
      [1430, 9, 1, 2009, 8, 22],
      [1444, 9, 1, 2023, 3, 23],
      [1445, 1, 1, 2023, 7, 19],
      [1445, 9, 1, 2024, 3, 11],
      [1445, 12, 10, 2024, 6, 16], // Eid al-Adha 1445
      [1446, 1, 1, 2024, 7, 7],
      [1446, 9, 1, 2025, 3, 1],
      [1446, 10, 1, 2025, 3, 30], // Eid al-Fitr 1446
      [1446, 12, 9, 2025, 6, 5], // Arafah 1446
      [1447, 1, 1, 2025, 6, 26],
      [1447, 9, 1, 2026, 2, 18],
      [1448, 1, 1, 2026, 6, 16],
      [1448, 7, 12, 2026, 12, 21],
    ];
    for (final r in reference) {
      test('${r[0]}-${r[1]}-${r[2]}H == ${r[3]}-${r[4]}-${r[5]}', () {
        final hijri = HijriDateValue(r[0], r[1], r[2]);
        expect(
          HijriCalendar.toGregorian(hijri),
          DateTime.utc(r[3], r[4], r[5]),
        );
        expect(
          HijriCalendar.fromGregorian(DateTime.utc(r[3], r[4], r[5])),
          hijri,
        );
      });
    }
  });

  group('month starts 1440-1450 (licensing gate)', () {
    // 1 Muharram, 1 Ramadan, 1 Shawwal, 1 Dhul-Hijjah per year.
    const starts = <int, List<String>>{
      1440: ['2018-09-11', '2019-05-06', '2019-06-04', '2019-08-02'],
      1441: ['2019-08-31', '2020-04-24', '2020-05-24', '2020-07-22'],
      1442: ['2020-08-20', '2021-04-13', '2021-05-13', '2021-07-11'],
      1443: ['2021-08-09', '2022-04-02', '2022-05-02', '2022-06-30'],
      1444: ['2022-07-30', '2023-03-23', '2023-04-21', '2023-06-19'],
      1445: ['2023-07-19', '2024-03-11', '2024-04-10', '2024-06-07'],
      1446: ['2024-07-07', '2025-03-01', '2025-03-30', '2025-05-28'],
      1447: ['2025-06-26', '2026-02-18', '2026-03-20', '2026-05-18'],
      1448: ['2026-06-16', '2027-02-08', '2027-03-09', '2027-05-07'],
      1449: ['2027-06-06', '2028-01-28', '2028-02-26', '2028-04-26'],
      1450: ['2028-05-25', '2029-01-16', '2029-02-14', '2029-04-15'],
    };
    const months = [1, 9, 10, 12];
    starts.forEach((year, dates) {
      test('$year month starts', () {
        for (var i = 0; i < months.length; i++) {
          final g = HijriCalendar.toGregorian(
            HijriDateValue(year, months[i], 1),
          )!;
          expect(
            g.toIso8601String().substring(0, 10),
            dates[i],
            reason: '$year-${months[i]}-01',
          );
        }
        // Year length is 354 or 355 and months are 29/30 only.
        var sum = 0;
        for (var m = 1; m <= 12; m++) {
          final dim = HijriCalendar.daysInMonth(year, m);
          expect(dim, anyOf(29, 30));
          sum += dim;
        }
        expect(sum, anyOf(354, 355));
      });
    });
  });

  group('range bounds 1356-1500 AH', () {
    test('first and last supported days', () {
      expect(
        HijriCalendar.toGregorian(const HijriDateValue(1356, 1, 1)),
        DateTime.utc(1937, 3, 13),
      );
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(1937, 3, 12)),
        isNull,
      );
      final lastDim = HijriCalendar.daysInMonth(1500, 12);
      expect(
        HijriCalendar.toGregorian(HijriDateValue(1500, 12, lastDim)),
        DateTime.utc(2077, 11, 16),
      );
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2077, 11, 17)),
        isNull,
      );
      expect(HijriCalendar.isValid(1355, 12, 29), isFalse);
      expect(HijriCalendar.isValid(1501, 1, 1), isFalse);
      expect(() => HijriCalendar.daysInMonth(1501, 1), throwsRangeError);
    });

    test('29/30 month boundaries and invalid days', () {
      expect(HijriCalendar.daysInMonth(1445, 9), 30); // Ramadan 1445
      expect(HijriCalendar.daysInMonth(1446, 9), 29); // Ramadan 1446
      expect(HijriCalendar.isValid(1445, 9, 30), isTrue);
      expect(HijriCalendar.isValid(1446, 9, 30), isFalse);
      expect(
        HijriCalendar.toGregorian(const HijriDateValue(1446, 9, 30)),
        isNull,
      );
      // Day after 29 Ramadan 1446 is 1 Shawwal.
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2025, 3, 29)),
        const HijriDateValue(1446, 9, 29),
      );
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2025, 3, 30)),
        const HijriDateValue(1446, 10, 1),
      );
    });

    test('Gregorian leap day', () {
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2024, 2, 29)),
        const HijriDateValue(1445, 8, 19),
      );
      expect(HijriCalendar.daysInGregorianMonth(2024, 2), 29);
      expect(HijriCalendar.daysInGregorianMonth(2026, 2), 28);
      expect(HijriCalendar.daysInGregorianMonth(2000, 2), 29);
      expect(HijriCalendar.daysInGregorianMonth(1900, 2), 28);
    });

    test('roundtrip across the supported range (sampled)', () {
      for (var y = 1356; y <= 1500; y += 7) {
        for (var m = 1; m <= 12; m++) {
          for (final d in [1, HijriCalendar.daysInMonth(y, m)]) {
            final h = HijriDateValue(y, m, d);
            final g = HijriCalendar.toGregorian(h)!;
            expect(HijriCalendar.fromGregorian(g), h, reason: '$h');
          }
        }
      }
    });
  });

  group('manual offset -2..+2 (label only)', () {
    test('shifts the label, inverse shifts back', () {
      final g = DateTime.utc(2026, 12, 21); // 12 Rajab 1448
      expect(
        HijriCalendar.fromGregorian(g, offset: 1),
        const HijriDateValue(1448, 7, 13),
      );
      expect(
        HijriCalendar.fromGregorian(g, offset: -2),
        const HijriDateValue(1448, 7, 10),
      );
      expect(
        HijriCalendar.toGregorian(
          const HijriDateValue(1448, 7, 13),
          offset: 1,
        ),
        g,
      );
      // Offset is clamped.
      expect(
        HijriCalendar.fromGregorian(g, offset: 99),
        HijriCalendar.fromGregorian(g, offset: 2),
      );
    });

    test('offset crosses month boundary consistently', () {
      // 2025-02-28 is 29 Shaaban 1446; +1 labels it 1 Ramadan.
      expect(
        HijriCalendar.fromGregorian(DateTime.utc(2025, 2, 28), offset: 1),
        const HijriDateValue(1446, 9, 1),
      );
      final days = HijriCalendar.gregorianDaysOfHijriMonth(
        1446,
        9,
        offset: 1,
      );
      expect(days.length, 29);
      expect(days.first, DateTime.utc(2025, 2, 28));
      for (final d in days) {
        expect(HijriCalendar.fromGregorian(d, offset: 1)!.month, 9);
      }
    });

    test('offset persists and clamps', () async {
      SharedPreferences.setMockInitialValues({});
      HijriOffsetService.invalidateCache();
      expect(await HijriOffsetService.load(), 0);
      await HijriOffsetService.save(2);
      HijriOffsetService.invalidateCache();
      expect(await HijriOffsetService.load(), 2);
      await HijriOffsetService.save(-99);
      expect(await HijriOffsetService.load(), -2);
    });
  });

  group('single Hijri source: Ramadan boundary', () {
    test('isRamadan follows Umm al-Qura, not the tabular calendar', () {
      // Ramadan 1447: 2026-02-18 .. 2026-03-19 (30 days).
      expect(AdhanPrayerService.isRamadan(DateTime.utc(2026, 2, 17)), isFalse);
      expect(AdhanPrayerService.isRamadan(DateTime.utc(2026, 2, 18)), isTrue);
      expect(AdhanPrayerService.isRamadan(DateTime.utc(2026, 3, 19)), isTrue);
      expect(AdhanPrayerService.isRamadan(DateTime.utc(2026, 3, 20)), isFalse);
      expect(AdhanPrayerService.hijriMonth(DateTime.utc(2026, 12, 21)), 7);
    });

    test('Umm al-Qura Isha interval flips on the Ramadan boundary', () {
      int ishaMinusMaghrib(DateTime date) {
        final r = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: 21.4225,
          longitude: 39.8262,
          countryCode: 'SA',
          ianaTimezone: 'Asia/Riyadh',
          date: date,
        );
        final maghrib = TimezoneResolver.formatHhMm(
          r.prayerTimes.maghrib,
          'Asia/Riyadh',
        );
        final isha = TimezoneResolver.formatHhMm(
          r.prayerTimes.isha,
          'Asia/Riyadh',
        );
        int mins(String s) =>
            int.parse(s.split(':')[0]) * 60 + int.parse(s.split(':')[1]);
        return mins(isha) - mins(maghrib);
      }

      expect(ishaMinusMaghrib(DateTime.utc(2026, 2, 17)), 90);
      expect(ishaMinusMaghrib(DateTime.utc(2026, 2, 18)), 120);
      expect(ishaMinusMaghrib(DateTime.utc(2026, 3, 20)), 90);
    });
  });

  group('month prayer times (pure, one snapshot)', () {
    const cairo = PrayerLocationSnapshot(
      latitude: 30.0444,
      longitude: 31.2357,
      countryCode: 'EG',
      ianaTimezone: 'Africa/Cairo',
      cityNameEn: 'Cairo',
      cityNameAr: 'القاهرة',
      countryNameEn: 'Egypt',
      countryNameAr: 'مصر',
      isManual: true,
    );

    test('Gregorian month: 31 rows, today matches home calculation', () {
      final table = MonthPrayerTimesService.build(
        snapshot: cairo,
        gregorianDays: HijriCalendar.gregorianDaysOfGregorianMonth(2026, 12),
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      expect(table.days.length, 31);
      final today = table.days.singleWhere((d) => d.isToday);
      expect(today.gregorianDay, DateTime.utc(2026, 12, 21));
      expect(today.hijriLabel, const HijriDateValue(1448, 7, 12));

      // Same engine/settings/formatting as the home screen model.
      final result = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: cairo.latitude,
        longitude: cairo.longitude,
        countryCode: 'EG',
        ianaTimezone: 'Africa/Cairo',
        date: DateTime.utc(2026, 12, 21),
        settings: cairo.settings,
      );
      final home = AladhanPrayerTimesModel.fromPrayerCalculationResult(
        result: result,
        latitude: cairo.latitude,
        longitude: cairo.longitude,
        countryCode: 'EG',
        date: DateTime.utc(2026, 12, 21),
      );
      expect(today.times, [
        home.fajr,
        home.sunrise,
        home.dhuhr,
        home.asr,
        home.maghrib,
        home.isha,
      ]);
      expect(table.methodName, home.methodName);
    });

    test('Hijri month Ramadan 1447: 30 rows from 2026-02-18', () {
      final table = MonthPrayerTimesService.build(
        snapshot: cairo,
        gregorianDays: HijriCalendar.gregorianDaysOfHijriMonth(1447, 9),
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 2, 18),
      );
      expect(table.days.length, 30);
      expect(table.days.first.gregorianDay, DateTime.utc(2026, 2, 18));
      expect(table.days.first.hijriLabel, const HijriDateValue(1447, 9, 1));
      expect(table.days.last.hijriLabel, const HijriDateValue(1447, 9, 30));
      expect(table.days.every((d) => d.times != null), isTrue);
    });

    test('offset relabels rows but never changes calculated times', () {
      final days = HijriCalendar.gregorianDaysOfGregorianMonth(2026, 12);
      final base = MonthPrayerTimesService.build(
        snapshot: cairo,
        gregorianDays: days,
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      final shifted = MonthPrayerTimesService.build(
        snapshot: cairo,
        gregorianDays: days,
        hijriOffset: 2,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      for (var i = 0; i < days.length; i++) {
        expect(shifted.days[i].times, base.days[i].times);
        expect(shifted.days[i].gregorianDay, base.days[i].gregorianDay);
      }
      expect(
        shifted.days[20].hijriLabel,
        const HijriDateValue(1448, 7, 14),
      );
    });

    test('manual city in another timezone uses that timezone', () {
      const newYork = PrayerLocationSnapshot(
        latitude: 40.7128,
        longitude: -74.0060,
        countryCode: 'US',
        ianaTimezone: 'America/New_York',
        isManual: true,
      );
      final table = MonthPrayerTimesService.build(
        snapshot: newYork,
        gregorianDays: HijriCalendar.gregorianDaysOfGregorianMonth(2026, 12),
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      final today = table.days.singleWhere((d) => d.isToday);
      final direct = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: newYork.latitude,
        longitude: newYork.longitude,
        countryCode: 'US',
        ianaTimezone: 'America/New_York',
        date: DateTime.utc(2026, 12, 21),
      );
      expect(
        today.times!.first,
        TimezoneResolver.formatHhMm(direct.prayerTimes.fajr, 'America/New_York'),
      );
      // Sanity: New York Fajr wall-clock is not Cairo's.
      final cairoTable = MonthPrayerTimesService.build(
        snapshot: cairo,
        gregorianDays: [DateTime.utc(2026, 12, 21)],
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      expect(today.times, isNot(cairoTable.days.first.times));
    });

    test('settings (madhab/adjustments) flow into the month', () {
      const hanafi = PrayerLocationSnapshot(
        latitude: 30.0444,
        longitude: 31.2357,
        countryCode: 'EG',
        ianaTimezone: 'Africa/Cairo',
        settings: PrayerSettings(madhab: 'hanafi'),
      );
      final a = MonthPrayerTimesService.build(
        snapshot: cairo,
        gregorianDays: [DateTime.utc(2026, 12, 21)],
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      final b = MonthPrayerTimesService.build(
        snapshot: hanafi,
        gregorianDays: [DateTime.utc(2026, 12, 21)],
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 12, 21),
      );
      expect(b.days.first.times![3], isNot(a.days.first.times![3])); // Asr
      expect(b.contextKey, isNot(a.contextKey));
    });

    test('one invalid day does not drop the month', () {
      // NaN coordinates make every day uncalculable; the month must
      // still return all rows as placeholders instead of throwing.
      const pole = PrayerLocationSnapshot(
        latitude: double.nan,
        longitude: 0,
        countryCode: '',
        ianaTimezone: 'UTC',
      );
      final table = MonthPrayerTimesService.build(
        snapshot: pole,
        gregorianDays: HijriCalendar.gregorianDaysOfGregorianMonth(2026, 6),
        hijriOffset: 0,
        todayAtLocation: DateTime.utc(2026, 6, 15),
      );
      expect(table.days.length, 30);
      // Every row exists; uncalculable days are placeholders.
      expect(table.days.where((d) => d.times == null), isNotEmpty);
    });
  });

  group('share export', () {
    test('PDF embeds image, generic metadata, no location leak', () async {
      // 1x1 transparent PNG.
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGPglzb+DwAB9wFdGbZLogAAAABJRU5ErkJggg==',
      );
      final pdf = await ShareExport.buildPdfFromPng(png);
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      final text = String.fromCharCodes(pdf);
      expect(text, isNot(contains('Cairo')));
      expect(text, isNot(contains('30.0444')));
      expect(ShareExport.dayPngName, 'masjedy-day.png');
      expect(ShareExport.monthPdfName, 'masjedy-month.pdf');
    });
  });
}

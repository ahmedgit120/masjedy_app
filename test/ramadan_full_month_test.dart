import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/seasonal/seasonal_logic.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// Ahmed's order (2026-12-23): a proper test of Ramadan itself —
// EVERY day of the month, Kuwait + Egypt + the Gulf, imsak /
// iftar / Isha (taraweeh follows Isha; the app has no separate
// taraweeh time and invents none) / notifications.
//
// Ramadan 1447 = 2026-02-18 .. 2026-03-19 (30 days, Umm al-Qura;
// Egypt/Kuwait/Gulf announced the same start). 10 cities x 30
// days = 300 city-days, each fully checked, plus notification
// plans covering the whole month.

typedef City = ({
  String label,
  double lat,
  double lng,
  String cc,
  String zone,
});

const cities = <City>[
  (label: 'Kuwait City', lat: 29.3759, lng: 47.9774, cc: 'KW', zone: 'Asia/Kuwait'),
  (label: 'Cairo', lat: 30.0444, lng: 31.2357, cc: 'EG', zone: 'Africa/Cairo'),
  (label: 'Alexandria', lat: 31.2001, lng: 29.9187, cc: 'EG', zone: 'Africa/Cairo'),
  (label: 'Riyadh', lat: 24.7136, lng: 46.6753, cc: 'SA', zone: 'Asia/Riyadh'),
  (label: 'Makkah', lat: 21.3891, lng: 39.8579, cc: 'SA', zone: 'Asia/Riyadh'),
  (label: 'Dubai', lat: 25.2048, lng: 55.2708, cc: 'AE', zone: 'Asia/Dubai'),
  (label: 'Abu Dhabi', lat: 24.4539, lng: 54.3773, cc: 'AE', zone: 'Asia/Dubai'),
  (label: 'Doha', lat: 25.2854, lng: 51.5310, cc: 'QA', zone: 'Asia/Qatar'),
  (label: 'Manama', lat: 26.2285, lng: 50.5860, cc: 'BH', zone: 'Asia/Bahrain'),
  (label: 'Muscat', lat: 23.5880, lng: 58.3829, cc: 'OM', zone: 'Asia/Muscat'),
];

final ramadanDays = List.generate(
  30,
  (i) => DateTime.utc(2026, 2, 18 + i),
);

AladhanPrayerTimesModel calc(City c, DateTime date) {
  final r = AdhanPrayerService.calculatePrayerTimesSync(
    latitude: c.lat,
    longitude: c.lng,
    countryCode: c.cc,
    ianaTimezone: c.zone,
    date: date,
    settings: const PrayerSettings(),
  );
  return AladhanPrayerTimesModel.fromPrayerCalculationResult(
    result: r,
    latitude: c.lat,
    longitude: c.lng,
    countryCode: c.cc,
    date: date,
    settingsKey: '',
  );
}

int mins(String hhmm) =>
    int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3));

void main() {
  setUpAll(() => tz_data.initializeTimeZones());

  group('Ramadan 1447 calendar frame', () {
    test('30 days: 2026-02-18 is day 1, 2026-03-19 day 30', () {
      for (var i = 0; i < 30; i++) {
        final s = seasonalStateFor(ramadanDays[i]);
        expect(s.isRamadan, isTrue, reason: '${ramadanDays[i]}');
        expect(s.ramadanDay, i + 1);
        expect(s.ramadanLength, 30);
        expect(s.ramadanDaysRemaining, 30 - i);
        expect(AdhanPrayerService.isRamadan(ramadanDays[i]), isTrue);
      }
      expect(seasonalStateFor(DateTime.utc(2026, 2, 17)).isRamadan, isFalse);
      expect(seasonalStateFor(DateTime.utc(2026, 3, 20)).isRamadan, isFalse);
      expect(AdhanPrayerService.isRamadan(DateTime.utc(2026, 3, 20)), isFalse);
    });

    test('last ten nights + odd nights labelled correctly', () {
      for (var d = 21; d <= 30; d++) {
        final s = seasonalStateFor(ramadanDays[d - 1]);
        expect(s.isLastTenNights, isTrue, reason: 'day $d');
        expect(s.isOddLastTenNight, d.isOdd, reason: 'day $d');
      }
      expect(seasonalStateFor(ramadanDays[19]).isLastTenNights, isFalse);
    });

    test('Egypt stays on winter time (+02) for all of Ramadan', () {
      final cairo = tz.getLocation('Africa/Cairo');
      for (final d in ramadanDays) {
        final offset = tz.TZDateTime(cairo, d.year, d.month, d.day, 12)
            .timeZoneOffset;
        expect(offset, const Duration(hours: 2), reason: '$d');
      }
    });
  });

  group('every Ramadan day, every city (300 city-days)', () {
    for (final city in cities) {
      test('${city.label}: imsak/iftar/Isha sane and monotonic', () {
        int? prevFajr;
        int? prevMaghrib;
        for (var i = 0; i < 30; i++) {
          final m = calc(city, ramadanDays[i]);
          final fajr = mins(m.fajr); // imsak
          final sunrise = mins(m.sunrise);
          final dhuhr = mins(m.dhuhr);
          final asr = mins(m.asr);
          final maghrib = mins(m.maghrib); // iftar
          final isha = mins(m.isha); // taraweeh follows Isha
          final at = '${city.label} Ramadan day ${i + 1}';

          // Strict ordering, no missing/duplicated times.
          expect(fajr < sunrise && sunrise < dhuhr && dhuhr < asr &&
              asr < maghrib && maghrib < isha, isTrue,
              reason: '$at ${m.fajr}/${m.sunrise}/${m.dhuhr}/${m.asr}/'
                  '${m.maghrib}/${m.isha}');

          // Fasting length and gaps in plausible Gulf/Egypt ranges.
          expect(maghrib - fajr, inInclusiveRange(11 * 60, 14 * 60 + 30),
              reason: '$at fast ${maghrib - fajr}min');
          expect(sunrise - fajr, inInclusiveRange(55, 115), reason: at);
          expect(isha - maghrib, inInclusiveRange(65, 125), reason: at);

          // Country Isha rules, every single day:
          if (city.cc == 'SA') {
            expect(isha - maghrib, 120, reason: '$at Saudi Ramadan +120');
          }
          if (city.cc == 'QA') {
            expect(isha - maghrib, 90, reason: '$at Qatar +90');
          }
          if (city.cc == 'BH') {
            // 18 degrees, never +90 (official Zubarah method).
            expect(isha - maghrib, inInclusiveRange(70, 85), reason: at);
          }

          // Seasonal drift: imsak never gets later, iftar never
          // earlier, and neither jumps (a jump = wrong zone/method).
          if (prevFajr != null) {
            expect(fajr - prevFajr, inInclusiveRange(-3, 0),
                reason: '$at Fajr drift');
            expect(maghrib - prevMaghrib!, inInclusiveRange(0, 2),
                reason: '$at Maghrib drift');
          }
          prevFajr = fajr;
          prevMaghrib = maghrib;
        }
      });
    }

    test('Bahrain: one unified national table all 30 days', () {
      const east = (label: 'BH east', lat: 26.27, lng: 50.68, cc: 'BH', zone: 'Asia/Bahrain');
      const west = (label: 'BH west', lat: 26.22, lng: 50.44, cc: 'BH', zone: 'Asia/Bahrain');
      for (final d in ramadanDays) {
        final a = calc(east, d);
        final b = calc(west, d);
        expect([a.fajr, a.sunrise, a.dhuhr, a.asr, a.maghrib, a.isha],
            [b.fajr, b.sunrise, b.dhuhr, b.asr, b.maghrib, b.isha],
            reason: '$d');
      }
    });

    test('imsak/iftar countdown logic across a Ramadan day', () {
      final city = cities.first; // Kuwait
      final today = calc(city, ramadanDays[14]);
      final tomorrow = calc(city, ramadanDays[15]);
      DateTime at(String hhmm, DateTime day) => DateTime.utc(
          day.year, day.month, day.day,
          int.parse(hhmm.substring(0, 2)) - 3, // Kuwait +03
          int.parse(hhmm.substring(3)));
      final fajr = at(today.fajr, ramadanDays[14]);
      final maghrib = at(today.maghrib, ramadanDays[14]);
      final fajrTomorrow = at(tomorrow.fajr, ramadanDays[15]);

      var e = nextFastingEvent(
          now: fajr.subtract(const Duration(minutes: 30)),
          fajrToday: fajr, maghribToday: maghrib,
          fajrTomorrow: fajrTomorrow)!;
      expect(e.event, FastingEvent.imsak);
      expect(e.isTomorrow, isFalse);

      e = nextFastingEvent(
          now: fajr.add(const Duration(hours: 6)),
          fajrToday: fajr, maghribToday: maghrib,
          fajrTomorrow: fajrTomorrow)!;
      expect(e.event, FastingEvent.iftar);

      e = nextFastingEvent(
          now: maghrib.add(const Duration(hours: 2)),
          fajrToday: fajr, maghribToday: maghrib,
          fajrTomorrow: fajrTomorrow)!;
      expect(e.event, FastingEvent.imsak);
      expect(e.isTomorrow, isTrue);
      expect(e.at, fajrTomorrow);
    });
  });

  group('Ramadan notifications cover the whole month', () {
    for (final city in cities) {
      test('${city.label}: Android 30d plan = all Ramadan, no dupes', () {
        final days = BackgroundRescheduleService.buildPrayerDays(
          latitude: city.lat,
          longitude: city.lng,
          countryCode: city.cc,
          ianaTimezone: city.zone,
          settings: const PrayerSettings(),
          days: 30,
          startDate: DateTime.utc(2026, 2, 18),
        );
        expect(days.length, 30);
        expect(days.every((d) => d.length == 6), isTrue,
            reason: '${city.label} skipped a Ramadan day');

        final loc = tz.getLocation(city.zone);
        final now = tz.TZDateTime(loc, 2026, 2, 18);
        final plan = NotificationService.planNotifications(
          days, now,
          policy: NotificationHorizonPolicy.android,
          soundSettings: const AdhanSoundSettings(
              fajrAlarmEnabled: true, fajrAlarmMinutesBefore: 30),
        );
        final atTime = plan.where((p) => !p.isPreAlert && !p.isFajrAlarm);
        final pre = plan.where((p) => p.isPreAlert);
        final alarms = plan.where((p) => p.isFajrAlarm);
        expect(atTime.length, 30 * 6, reason: city.label);
        expect(pre.length, 30 * 6, reason: city.label);
        expect(alarms.length, 30, reason: city.label);
        // Unique IDs across the whole month.
        expect(plan.map((p) => p.id).toSet().length, plan.length);

        // Imsak (Fajr), iftar (Maghrib), Isha/taraweeh entries
        // exist every day, match the displayed times, pre-alert
        // exactly 15 min before, Fajr alarm 30 min before imsak.
        for (var i = 0; i < 30; i++) {
          final shown = calc(city, ramadanDays[i]);
          for (final (name, hhmm) in [
            ('Fajr', shown.fajr),
            ('Maghrib', shown.maghrib),
            ('Isha', shown.isha),
          ]) {
            final entry = atTime.singleWhere(
                (p) => p.dayIndex == i && p.prayerName == name);
            final local = tz.TZDateTime.from(entry.time, loc);
            expect(
                '${local.hour.toString().padLeft(2, '0')}:'
                '${local.minute.toString().padLeft(2, '0')}',
                hhmm,
                reason: '${city.label} day ${i + 1} $name notification');
            final preEntry = pre.singleWhere(
                (p) => p.dayIndex == i && p.prayerName == name);
            expect(entry.time.difference(preEntry.time),
                const Duration(minutes: 15));
          }
          final alarm = alarms.singleWhere((p) => p.dayIndex == i);
          final fajrEntry = atTime.singleWhere(
              (p) => p.dayIndex == i && p.prayerName == 'Fajr');
          expect(fajrEntry.time.difference(alarm.time),
              const Duration(minutes: 30),
              reason: '${city.label} day ${i + 1} suhoor alarm');
        }
      });
    }

    test('iOS plan stays under the 64 cap and rolls to month end', () {
      final city = cities.first;
      List<PlannedNotification> planFrom(DateTime start) {
        final days = BackgroundRescheduleService.buildPrayerDays(
          latitude: city.lat,
          longitude: city.lng,
          countryCode: city.cc,
          ianaTimezone: city.zone,
          settings: const PrayerSettings(),
          days: 8,
          startDate: start,
        );
        final loc = tz.getLocation(city.zone);
        return NotificationService.planNotifications(
          days,
          tz.TZDateTime(loc, start.year, start.month, start.day),
          policy: NotificationHorizonPolicy.ios,
          soundSettings: const AdhanSoundSettings(
              fajrAlarmEnabled: true, fajrAlarmMinutesBefore: 30),
        );
      }

      final first = planFrom(DateTime.utc(2026, 2, 18));
      expect(first.length, lessThanOrEqualTo(62));
      // Opening the app on 12 Mar covers through the last day
      // (19 Mar) with imsak/iftar/Isha adhan intact.
      final last = planFrom(DateTime.utc(2026, 3, 12));
      for (var i = 0; i < 8; i++) {
        for (final name in ['Fajr', 'Maghrib', 'Isha']) {
          expect(
              last.any((p) =>
                  p.dayIndex == i && p.prayerName == name && !p.isPreAlert),
              isTrue,
              reason: 'iOS dayIndex $i $name');
        }
      }
      // Roll-forward ID stability: overlapping prayers keep IDs.
      final rolled = planFrom(DateTime.utc(2026, 2, 19));
      final firstIds = first.map((p) => p.id).toSet();
      // At-time + Fajr alarms overlap; pre-alerts intentionally
      // re-window to the nearest days on each open.
      final overlap = rolled
          .where((p) => p.dayIndex < 7 && !p.isPreAlert)
          .toList();
      expect(overlap.every((p) => firstIds.contains(p.id)), isTrue);
    });
  });
}

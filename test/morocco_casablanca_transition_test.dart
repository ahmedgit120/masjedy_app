import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Africa/Casablanca transitions in the bundled tzdb (timezone
/// 0.11.2, tzdb 2026e) — THREE in 2026, probed directly:
/// +01 -> +00 at 2026-02-15T02:00:00Z (Ramadan-season suspension,
/// wall 02:59 +01 falls back to 02:00 +00), back +00 -> +01 at
/// 2026-03-22T02:00:00Z (wall 01:59 +00 springs to 03:00 +01),
/// then +01 -> +00 at 2026-09-20T01:00:00Z, and +00 for the
/// rest of the bundled data (daily-noon scan through 2027 finds
/// no further transition). An earlier version of this file
/// wrongly claimed no Ramadan rule was bundled for 2026; the
/// Feb/Mar pair above is exactly that rule, and it is now
/// pinned explicitly below.
///
/// IMPORTANT — this is NOT a bug and must NOT be "corrected":
/// per Ahmed's preliminary decision (2026-12-22) the bundled
/// transition is compatible with Morocco's new decree on legal
/// time, so the -60 wall-clock shift for Moroccan prayer times
/// from 2026-09-20 is the intended behaviour, superseding the
/// earlier "prediction horizon" framing. Do not add a +01
/// override, do not pin the old timezone package, and do not
/// adjust displayed times to hide it.
///
/// The flip side: this behaviour is only as current as the
/// bundled tzdb. If a later Moroccan decree (or a later tzdb
/// release) changes Morocco's rules again, the fix is a
/// `timezone` package bump + re-running this file and the
/// 511-case matrix — never a hand-rolled offset in app code.
/// The 2027 assertions below are therefore labelled as
/// bundled-data behaviour: they pin what THIS build ships, and
/// a tzdb bump that changes them must update them deliberately.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  tz.TZDateTime at(String zone, DateTime utc) =>
      tz.TZDateTime.from(utc, tz.getLocation(zone));

  final transition = DateTime.utc(2026, 9, 20, 1); // 01:00:00Z

  group('Africa/Casablanca +01 -> +00 at 2026-09-20T01:00:00Z', () {
    test('minute before is +01, at/after the instant is +00', () {
      final before = at(
        'Africa/Casablanca',
        transition.subtract(const Duration(minutes: 1)),
      );
      expect(before.timeZoneOffset, const Duration(hours: 1));
      expect(before.hour, 1);
      expect(before.minute, 59); // 00:59Z reads 01:59 local

      final atInstant = at('Africa/Casablanca', transition);
      expect(atInstant.timeZoneOffset, Duration.zero);
      expect(atInstant.hour, 1);
      expect(atInstant.minute, 0); // clocks fall back to 01:00

      final after = at(
        'Africa/Casablanca',
        transition.add(const Duration(minutes: 1)),
      );
      expect(after.timeZoneOffset, Duration.zero);
      expect(after.hour, 1);
      expect(after.minute, 1);
    });

    test('the 01:xx wall hour repeats (ambiguous local time)', () {
      // 01:30 local happens twice, an hour apart in absolute
      // time: first at +01 (00:30Z), then at +00 (01:30Z).
      // Anything keying on wall time alone around this night
      // (notification IDs use epoch-day + absolute instant, so
      // they are safe) would collide; the instants must not.
      final first = at('Africa/Casablanca', DateTime.utc(2026, 9, 20, 0, 30));
      final second = at('Africa/Casablanca', DateTime.utc(2026, 9, 20, 1, 30));
      expect((first.hour, first.minute), (1, 30));
      expect((second.hour, second.minute), (1, 30));
      expect(first.timeZoneOffset, const Duration(hours: 1));
      expect(second.timeZoneOffset, Duration.zero);
      expect(
        second.difference(first),
        const Duration(hours: 1),
        reason: 'same wall reading, one real hour apart',
      );
    });

    test('stays +00 through 2027 in the bundled data (data-dependent)', () {
      // Bundled-data pin, not a claim about future decrees: if a
      // tzdb bump restores +01 (or a new decree lands), this test
      // is supposed to fail and be updated with the bump.
      for (final utc in [
        DateTime.utc(2026, 10, 15, 12),
        DateTime.utc(2026, 12, 31, 12),
        DateTime.utc(2027, 1, 15, 12),
        DateTime.utc(2027, 6, 15, 12),
        DateTime.utc(2027, 9, 20, 12),
        DateTime.utc(2027, 12, 15, 12),
      ]) {
        expect(
          at('Africa/Casablanca', utc).timeZoneOffset,
          Duration.zero,
          reason: 'bundled tzdb at $utc',
        );
      }
      // And before the September transition the same build reads
      // +01 (after the March return; see the Ramadan pair below).
      expect(
        at('Africa/Casablanca', DateTime.utc(2026, 9, 19, 12)).timeZoneOffset,
        const Duration(hours: 1),
      );
    });

    test('Ramadan pair 2026: +01 -> +00 Feb 15, back +01 Mar 22', () {
      // 2026-02-15T02:00:00Z: clocks fall back, 02:xx repeats.
      final feb = DateTime.utc(2026, 2, 15, 2);
      final febBefore = at(
        'Africa/Casablanca',
        feb.subtract(const Duration(minutes: 1)),
      );
      expect(febBefore.timeZoneOffset, const Duration(hours: 1));
      expect((febBefore.hour, febBefore.minute), (2, 59));
      final febAt = at('Africa/Casablanca', feb);
      expect(febAt.timeZoneOffset, Duration.zero);
      expect((febAt.hour, febAt.minute), (2, 0));
      // Mid-Ramadan-season the offset really is +00.
      expect(
        at('Africa/Casablanca', DateTime.utc(2026, 3, 1, 12)).timeZoneOffset,
        Duration.zero,
      );
      expect(
        at('Africa/Casablanca', DateTime.utc(2026, 2, 14, 12)).timeZoneOffset,
        const Duration(hours: 1),
      );

      // 2026-03-22T02:00:00Z: clocks spring forward, 02:xx skipped.
      final mar = DateTime.utc(2026, 3, 22, 2);
      final marBefore = at(
        'Africa/Casablanca',
        mar.subtract(const Duration(minutes: 1)),
      );
      expect(marBefore.timeZoneOffset, Duration.zero);
      expect((marBefore.hour, marBefore.minute), (1, 59));
      final marAt = at('Africa/Casablanca', mar);
      expect(marAt.timeZoneOffset, const Duration(hours: 1));
      expect((marAt.hour, marAt.minute), (3, 0));
      expect(
        at('Africa/Casablanca', DateTime.utc(2026, 3, 23, 12)).timeZoneOffset,
        const Duration(hours: 1),
      );
    });

    test('daily-noon scan 2026-2027: exactly three transitions, '
        'none in 2027, +00 every day of 2027', () {
      // Stronger than monthly sampling: every day at noon UTC
      // from 2026-01-01 to 2027-12-31. Bundled-data pin — a tzdb
      // bump that changes Morocco must fail here deliberately.
      final changes = <(DateTime, Duration, Duration)>[];
      var prev = at(
        'Africa/Casablanca',
        DateTime.utc(2026, 1, 1, 12),
      ).timeZoneOffset;
      expect(prev, const Duration(hours: 1));
      for (var i = 1; i < 731; i++) {
        final day = DateTime.utc(2026, 1, 1, 12).add(Duration(days: i));
        final offset = at('Africa/Casablanca', day).timeZoneOffset;
        if (day.year == 2027) {
          expect(offset, Duration.zero, reason: '2027 day $day stays +00');
        }
        if (offset != prev) {
          changes.add((day, prev, offset));
          prev = offset;
        }
      }
      expect(changes, hasLength(3));
      expect(changes[0].$1, DateTime.utc(2026, 2, 15, 12));
      expect(
        (changes[0].$2, changes[0].$3),
        (const Duration(hours: 1), Duration.zero),
      );
      expect(changes[1].$1, DateTime.utc(2026, 3, 22, 12));
      expect(
        (changes[1].$2, changes[1].$3),
        (Duration.zero, const Duration(hours: 1)),
      );
      expect(changes[2].$1, DateTime.utc(2026, 9, 20, 12));
      expect(
        (changes[2].$2, changes[2].$3),
        (const Duration(hours: 1), Duration.zero),
      );
      // Monthly first-of-month samples in 2027 as a second lens.
      for (var m = 1; m <= 12; m++) {
        expect(
          at('Africa/Casablanca', DateTime.utc(2027, m, 1, 12)).timeZoneOffset,
          Duration.zero,
          reason: '2027-$m-01',
        );
      }
    });

    test('planNotifications across the Sep 2026 transition night: '
        'unique IDs, 25h Fajr gap, pre-alert -15m absolute', () {
      // Pure planner (no FLN future-date validation): wall-clock
      // prayer days in Africa/Casablanca straddling 2026-09-20.
      final loc = tz.getLocation('Africa/Casablanca');
      const wall = <String, (int, int)>{
        'Fajr': (5, 0),
        'Sunrise': (6, 30),
        'Dhuhr': (12, 0),
        'Asr': (15, 30),
        'Maghrib': (18, 45),
        'Isha': (20, 15),
      };
      final days = [
        for (var d = 0; d < 3; d++)
          {
            for (final name in kPrayerOrder)
              name: tz.TZDateTime(
                loc,
                2026,
                9,
                19 + d,
                wall[name]!.$1,
                wall[name]!.$2,
              ),
          },
      ];
      final plan = NotificationService.planNotifications(
        days,
        DateTime.utc(2026, 9, 18, 12),
        policy: const NotificationHorizonPolicy(atTimeDays: 3, preAlertDays: 3),
      );
      expect(plan, hasLength(36)); // 3d x 6 x (at-time + pre-alert)
      expect(
        plan.map((e) => e.id).toSet(),
        hasLength(36),
        reason: 'no dup IDs',
      );
      // Epoch-days are consecutive calendar days across the jump.
      expect(plan.map((e) => e.epochDay).toSet(), hasLength(3));
      final fajr = [
        for (final e in plan)
          if (e.prayerName == 'Fajr' && !e.isPreAlert) e,
      ]..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
      expect(fajr, hasLength(3));
      // Sep 19 Fajr 05:00 +01 = 04:00Z; Sep 20 Fajr 05:00 +00 =
      // 05:00Z: same wall reading, 25 absolute hours apart.
      expect(fajr[0].time.toUtc(), DateTime.utc(2026, 9, 19, 4));
      expect(fajr[1].time.toUtc(), DateTime.utc(2026, 9, 20, 5));
      expect(fajr[1].time.difference(fajr[0].time), const Duration(hours: 25));
      expect(fajr[2].time.difference(fajr[1].time), const Duration(hours: 24));
      // Every pre-alert is exactly 15 absolute minutes before its
      // at-time partner, transition night included.
      final byId = {for (final e in plan) e.id: e};
      for (final e in plan.where((e) => e.isPreAlert)) {
        final partner = byId[e.id - kMaxPrayers]!;
        expect(
          partner.time.difference(e.time),
          const Duration(minutes: 15),
          reason: '${e.prayerName} day ${e.dayIndex}',
        );
      }
    });

    test('planNotifications across the Feb 2026 Ramadan fall-back', () {
      final loc = tz.getLocation('Africa/Casablanca');
      final days = [
        for (var d = 0; d < 2; d++)
          {
            for (final name in kPrayerOrder)
              name: tz.TZDateTime(loc, 2026, 2, 14 + d, 5, 0),
          },
      ];
      final plan = NotificationService.planNotifications(
        days,
        DateTime.utc(2026, 2, 13, 12),
        policy: const NotificationHorizonPolicy(atTimeDays: 2, preAlertDays: 2),
      );
      expect(plan.map((e) => e.id).toSet(), hasLength(plan.length));
      final fajr = [
        for (final e in plan)
          if (e.prayerName == 'Fajr' && !e.isPreAlert) e,
      ]..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
      // Feb 14 05:00 +01 = 04:00Z; Feb 15 05:00 +00 = 05:00Z.
      expect(fajr[0].time.toUtc(), DateTime.utc(2026, 2, 14, 4));
      expect(fajr[1].time.toUtc(), DateTime.utc(2026, 2, 15, 5));
      expect(fajr[1].time.difference(fajr[0].time), const Duration(hours: 25));
    });
  });

  group('prayer wall times shift -60 (intended, decree-compatible)', () {
    test('Tangier prayer instants unchanged, wall readings -60 vs +01', () {
      // Same coordinates/date/method; only the zone used to read
      // the wall clock differs: Africa/Casablanca as bundled
      // (+00 on 2026-10-15) vs Africa/Algiers (+01) standing in
      // for the old +01 reading. The solar instants must be
      // identical — only the clock label moves, by exactly -60.
      final date = DateTime.utc(2026, 10, 15);
      final casablanca = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: 35.7595,
        longitude: -5.8330,
        countryCode: 'MA',
        ianaTimezone: 'Africa/Casablanca',
        date: date,
      );
      final plusOne = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: 35.7595,
        longitude: -5.8330,
        countryCode: 'MA',
        ianaTimezone: 'Africa/Algiers',
        date: date,
      );

      final a = casablanca.prayerTimes;
      final b = plusOne.prayerTimes;
      final pairs = <String, (DateTime, DateTime)>{
        'Fajr': (a.fajr, b.fajr),
        'Sunrise': (a.sunrise, b.sunrise),
        'Dhuhr': (a.dhuhr, b.dhuhr),
        'Asr': (a.asr, b.asr),
        'Maghrib': (a.maghrib, b.maghrib),
        'Isha': (a.isha, b.isha),
      };
      pairs.forEach((name, p) {
        expect(
          p.$1.millisecondsSinceEpoch,
          p.$2.millisecondsSinceEpoch,
          reason: '$name instant must not move',
        );
        final wallCasa = TimezoneResolver.formatHhMm(
          p.$1.toUtc(),
          'Africa/Casablanca',
        );
        final wallPlusOne = TimezoneResolver.formatHhMm(
          p.$2.toUtc(),
          'Africa/Algiers',
        );
        int mins(String hhmm) =>
            int.parse(hhmm.substring(0, 2)) * 60 +
            int.parse(hhmm.substring(3, 5));
        expect(
          mins(wallCasa) - mins(wallPlusOne),
          -60,
          reason: '$name wall $wallCasa vs +01 reading $wallPlusOne',
        );
      });
    });

    test('formatHhMm across the transition night', () {
      // One absolute instant either side: 00:30Z formats 01:30
      // (still +01); 02:30Z formats 02:30 (+00), where the old
      // +01 reading would have said 03:30.
      expect(
        TimezoneResolver.formatHhMm(
          DateTime.utc(2026, 9, 20, 0, 30),
          'Africa/Casablanca',
        ),
        '01:30',
      );
      expect(
        TimezoneResolver.formatHhMm(
          DateTime.utc(2026, 9, 20, 2, 30),
          'Africa/Casablanca',
        ),
        '02:30',
      );
    });
  });

  group('neighbouring zones', () {
    test('Africa/El_Aaiun makes the identical transition', () {
      expect(
        at(
          'Africa/El_Aaiun',
          transition.subtract(const Duration(minutes: 1)),
        ).timeZoneOffset,
        const Duration(hours: 1),
      );
      expect(at('Africa/El_Aaiun', transition).timeZoneOffset, Duration.zero);
      expect(
        at('Africa/El_Aaiun', DateTime.utc(2027, 6, 15, 12)).timeZoneOffset,
        Duration.zero,
        reason: 'bundled-data pin, same caveat as Casablanca',
      );
      // Including the 2026 Ramadan pair.
      expect(
        at('Africa/El_Aaiun', DateTime.utc(2026, 2, 15, 1, 59)).timeZoneOffset,
        const Duration(hours: 1),
      );
      expect(
        at('Africa/El_Aaiun', DateTime.utc(2026, 2, 15, 2)).timeZoneOffset,
        Duration.zero,
      );
      expect(
        at('Africa/El_Aaiun', DateTime.utc(2026, 3, 22, 2)).timeZoneOffset,
        const Duration(hours: 1),
      );
    });

    test('Africa/Ceuta and Benzu are unaffected by the transition', () {
      // Ceuta follows EU rules (+02 summer / +01 winter) straight
      // through Morocco's transition night.
      expect(
        at(
          'Africa/Ceuta',
          transition.subtract(const Duration(minutes: 1)),
        ).timeZoneOffset,
        const Duration(hours: 2),
      );
      expect(
        at('Africa/Ceuta', transition).timeZoneOffset,
        const Duration(hours: 2),
      );
      expect(
        at('Africa/Ceuta', DateTime.utc(2027, 1, 15, 12)).timeZoneOffset,
        const Duration(hours: 1),
      );
      // Benzu still resolves through the retained box to Ceuta,
      // so it keeps EU offsets while Fnideq across the border
      // follows Casablanca to +00.
      final benz = TimezoneResolver.resolve(
        latitude: 35.9167,
        longitude: -5.4375,
      );
      expect(benz.zone, 'Africa/Ceuta');
      expect(benz.source, TimezoneResolutionSource.retainedOverride);
      final fnideq = TimezoneResolver.resolve(
        latitude: 35.8460,
        longitude: -5.3540,
      );
      expect(fnideq.zone, 'Africa/Casablanca');
      expect(fnideq.source, TimezoneResolutionSource.finder);
    });
  });
}

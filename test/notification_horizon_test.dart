import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

/// Horizon guarantees when the app is not opened for days.
///
/// Before: 5 days x 6 x 2 = 60 on both platforms, and coverage
/// depended on background maintenance rolling it forward — which
/// Android force-stop / OEM killing and iOS BGTask discretion can
/// prevent, so notifications simply stopped after a few days.
///
/// Now: Android pre-schedules 30 days (360 alarms), iOS prioritises
/// the at-time adhan for 8 days with pre-alerts for the nearest 2
/// days (60 pending, under the iOS 64 cap).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  // Prayer-like day: 6 times spread across the day.
  Map<String, DateTime> day(DateTime base) => {
    for (var i = 0; i < kPrayerOrder.length; i++)
      kPrayerOrder[i]: base.add(Duration(hours: i * 3)),
  };

  List<Map<String, DateTime>> daysFrom(DateTime first, int count) => [
    for (var d = 0; d < count; d++) day(first.add(Duration(days: d))),
  ];

  group('horizon policy numbers', () {
    test('Android: 30 days pre-alert + at-time = 360, no cap issue', () {
      const p = NotificationHorizonPolicy.android;
      expect(p.atTimeDays, 30);
      expect(p.preAlertDays, 30);
      expect(p.maxPending, 360);
    });

    test('iOS: 8d at-time + 2d pre-alert = 60, under the 64 cap', () {
      const p = NotificationHorizonPolicy.ios;
      expect(p.atTimeDays, 8);
      expect(p.preAlertDays, 2);
      expect(p.maxPending, 60);
      expect(p.maxPending, lessThanOrEqualTo(64));
    });

    test('IDs never overlap between kinds or with legacy scheme', () {
      final now = DateTime(2026, 6, 1);
      final plan = NotificationService.planNotifications(
        daysFrom(DateTime(2026, 6, 2, 4), 40),
        now,
        policy: NotificationHorizonPolicy.android,
      );
      final ids = plan.map((e) => e.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids, hasLength(360));
      for (final entry in plan) {
        expect(NotificationService.isManagedNotificationId(entry.id), isTrue);
        expect(isEpochDayNotificationId(entry.id), isTrue);
        expect(entry.id, greaterThanOrEqualTo(kNotificationIdBase));
        // ID decodes back to the entry's absolute epoch-day.
        expect(
          (entry.id - kNotificationIdBase) ~/ kNotificationSlotsPerDay,
          entry.epochDay,
        );
      }
    });

    test('epoch-day IDs: same prayer/date same ID, any roll start', () {
      // Plan starting Jun 2 vs starting Jun 5: the overlapping
      // Jun 5.. prayers must keep identical IDs (the old relative
      // scheme renumbered everything on every roll-forward).
      final a = NotificationService.planNotifications(
        daysFrom(DateTime(2026, 6, 2, 4), 40),
        DateTime(2026, 6, 1),
        policy: NotificationHorizonPolicy.android,
      );
      final b = NotificationService.planNotifications(
        daysFrom(DateTime(2026, 6, 5, 4), 40),
        DateTime(2026, 6, 4),
        policy: NotificationHorizonPolicy.android,
      );
      final aByKey = {
        for (final e in a)
          '${e.epochDay}|${e.prayerName}|${e.isPreAlert}': e.id,
      };
      var overlap = 0;
      for (final e in b) {
        final key = '${e.epochDay}|${e.prayerName}|${e.isPreAlert}';
        if (aByKey.containsKey(key)) {
          overlap++;
          expect(e.id, aByKey[key], reason: key);
        }
      }
      expect(overlap, 27 * 12); // Jun 5..Jul 1 shared horizon

      // Non-overlapping date ranges never share an ID, even a year
      // apart, and IDs stay in signed 32-bit range.
      final c = NotificationService.planNotifications(
        daysFrom(DateTime(2027, 6, 2, 4), 40),
        DateTime(2027, 6, 1),
        policy: NotificationHorizonPolicy.android,
      );
      expect(
        a.map((e) => e.id).toSet().intersection(c.map((e) => e.id).toSet()),
        isEmpty,
      );
      expect(c.every((e) => e.id <= 0x7fffffff), isTrue);
      expect(
        notificationIdForEpochDay(
          epochDay: epochDayForDate(2026, 6, 2),
          prayerIndex: 0,
          isPreAlert: false,
        ),
        a.first.id,
      );
    });
  });

  group('absence simulation (app opened once, then never)', () {
    // Opened 2026-06-01 00:00, scheduling from that day.
    final openedAt = DateTime(2026, 6, 1);
    final prayerDays = daysFrom(DateTime(2026, 6, 1, 4), 40);

    bool coveredOn(
      NotificationHorizonPolicy policy,
      int dayOffset, {
      required bool preAlert,
    }) {
      final plan = NotificationService.planNotifications(
        prayerDays,
        openedAt,
        policy: policy,
      );
      return plan
              .where((e) => e.dayIndex == dayOffset && e.isPreAlert == preAlert)
              .length ==
          kMaxPrayers;
    }

    test('Android: adhan + pre-alert survive 3, 7 and 14 days away', () {
      for (final away in [3, 7, 14, 29]) {
        expect(
          coveredOn(NotificationHorizonPolicy.android, away, preAlert: false),
          isTrue,
          reason: 'at-time day $away',
        );
        expect(
          coveredOn(NotificationHorizonPolicy.android, away, preAlert: true),
          isTrue,
          reason: 'pre-alert day $away',
        );
      }
      // Day 30 is beyond the horizon: maintenance/open must roll it.
      expect(
        coveredOn(NotificationHorizonPolicy.android, 30, preAlert: false),
        isFalse,
      );
    });

    test('iOS: adhan survives 3 and 7 days away, pre-alert nearest 2', () {
      for (final away in [3, 7]) {
        expect(
          coveredOn(NotificationHorizonPolicy.ios, away, preAlert: false),
          isTrue,
          reason: 'at-time day $away',
        );
      }
      expect(
        coveredOn(NotificationHorizonPolicy.ios, 0, preAlert: true),
        isTrue,
      );
      expect(
        coveredOn(NotificationHorizonPolicy.ios, 1, preAlert: true),
        isTrue,
      );
      // Pre-alerts deliberately yield to adhan coverage on iOS.
      expect(
        coveredOn(NotificationHorizonPolicy.ios, 3, preAlert: true),
        isFalse,
      );
      // 14 days away exceeds the iOS 64 cap: adhan needs a background
      // refresh or an app open before day 8. Documented limit.
      expect(
        coveredOn(NotificationHorizonPolicy.ios, 14, preAlert: false),
        isFalse,
      );
    });

    test('adhan entries are planned before pre-alerts (priority)', () {
      final plan = NotificationService.planNotifications(
        prayerDays,
        openedAt,
        policy: NotificationHorizonPolicy.ios,
      );
      final firstPre = plan.indexWhere((e) => e.isPreAlert);
      expect(firstPre, 8 * kMaxPrayers);
      expect(plan.take(firstPre).every((e) => !e.isPreAlert), isTrue);
    });
  });

  group('diff-based rescheduling', () {
    Map<int, String> sigs(
      NotificationHorizonPolicy policy, {
      bool azan = true,
      String tzName = 'Africa/Cairo',
      AndroidScheduleMode mode = AndroidScheduleMode.alarmClock,
      DateTime? firstDay,
      AdhanSoundSettings soundSettings = const AdhanSoundSettings(),
    }) {
      final entries = NotificationService.planNotifications(
        daysFrom(firstDay ?? DateTime(2026, 6, 2, 4), 40),
        DateTime(2026, 6, 1),
        policy: policy,
      );
      return {
        for (final e in entries)
          e.id: NotificationService.signatureFor(
            e,
            azanEnabled: azan,
            ianaTimezone: tzName,
            mode: mode,
            soundSettings: soundSettings,
          ),
      };
    }

    test('unchanged horizon: nothing rescheduled, nothing stale', () {
      final desired = sigs(NotificationHorizonPolicy.android);
      final diff = NotificationService.diffPlan(
        desiredSignatures: desired,
        storedSignatures: desired,
        pendingIds: desired.keys.toSet(),
      );
      expect(diff.toSchedule, isEmpty);
      expect(diff.stale, isEmpty);
    });

    test('rolling forward one day only adds the new tail day', () {
      final before = sigs(NotificationHorizonPolicy.android);
      // Next day the horizon starts Jun 3 instead of Jun 2. With
      // absolute epoch-day IDs the 29 overlapping days keep ID and
      // signature, so the real diff is exactly: schedule the new
      // tail day (12) and cancel the elapsed day (12) — not
      // recreate all 360 as the relative-ID scheme did.
      final after = sigs(
        NotificationHorizonPolicy.android,
        firstDay: DateTime(2026, 6, 3, 4),
      );
      final diff = NotificationService.diffPlan(
        desiredSignatures: after,
        storedSignatures: before,
        pendingIds: before.keys.toSet(),
      );
      expect(diff.toSchedule, hasLength(12));
      expect(diff.stale, hasLength(12));
      int epochDayOf(int id) =>
          (id - kNotificationIdBase) ~/ kNotificationSlotsPerDay;
      expect(diff.stale.map(epochDayOf).toSet(), {epochDayForDate(2026, 6, 2)});
      expect(diff.toSchedule.map(epochDayOf).toSet(), {
        epochDayForDate(2026, 7, 2),
      });
    });

    test('travel/timezone change reschedules, azan toggle spares pre', () {
      final base = sigs(NotificationHorizonPolicy.ios);
      final travelled = sigs(
        NotificationHorizonPolicy.ios,
        tzName: 'Asia/Kuwait',
      );
      final travelDiff = NotificationService.diffPlan(
        desiredSignatures: travelled,
        storedSignatures: base,
        pendingIds: base.keys.toSet(),
      );
      expect(travelDiff.toSchedule, hasLength(base.length));

      // No voice selected = sound only either way (Ahmed's
      // default): toggling azan recreates nothing.
      final azanOff = sigs(NotificationHorizonPolicy.ios, azan: false);
      final azanDiff = NotificationService.diffPlan(
        desiredSignatures: azanOff,
        storedSignatures: base,
        pendingIds: base.keys.toSet(),
      );
      expect(azanDiff.toSchedule, isEmpty);

      // With a voice selected, toggle OFF forces sound only:
      // only the five prayers' at-time entries change (40);
      // pre-alerts (12) and call-only Sunrise (8) are kept —
      // recreating Sunrise on an azan toggle was signature churn.
      const voice = AdhanSoundSettings(soundId: 'adhan_makkah');
      final voiceOn = sigs(NotificationHorizonPolicy.ios, soundSettings: voice);
      final voiceOff = sigs(
        NotificationHorizonPolicy.ios,
        azan: false,
        soundSettings: voice,
      );
      final voiceDiff = NotificationService.diffPlan(
        desiredSignatures: voiceOff,
        storedSignatures: voiceOn,
        pendingIds: voiceOn.keys.toSet(),
      );
      expect(voiceDiff.toSchedule, hasLength(8 * (kMaxPrayers - 1)));
    });

    test('legacy IDs are stale and get cancelled after migration', () {
      final desired = sigs(NotificationHorizonPolicy.ios);
      final diff = NotificationService.diffPlan(
        desiredSignatures: desired,
        storedSignatures: const {},
        // Old 5-day scheme + previous relative-day scheme (1000s/2000s).
        pendingIds: {
          100,
          129,
          200,
          229,
          300,
          305,
          1000,
          1179,
          2000,
          2179,
          9999,
        },
      );
      expect(
        diff.stale,
        containsAll([100, 129, 200, 229, 300, 305, 1000, 1179, 2000, 2179]),
      );
      expect(diff.stale, isNot(contains(9999))); // not ours
      expect(diff.toSchedule, hasLength(desired.length));
    });

    test('partial failure keeps old signature for retry, rest stored', () {
      final desired = {1000: 'new-a', 1001: 'new-b', 1002: 'new-c'};
      final stored = {1000: 'old-a', 1001: 'old-b'};
      final merged = NotificationService.mergeStoredSignatures(
        desiredSignatures: desired,
        storedSignatures: stored,
        succeededIds: {1000},
        alreadyCorrectIds: {1002},
      );
      expect(merged[1000], 'new-a');
      // Failed 1001 keeps old signature: next diff retries it, and
      // its old pending notification was never cancelled.
      expect(merged[1001], 'old-b');
      expect(merged[1002], 'new-c');
      final retry = NotificationService.diffPlan(
        desiredSignatures: desired,
        storedSignatures: merged,
        pendingIds: {1000, 1001, 1002},
      );
      expect(retry.toSchedule, {1001});
      expect(retry.stale, isEmpty);
    });
  });

  group('permission action', () {
    test('enabled -> none, never asked -> request, denied -> settings', () {
      expect(
        NotificationService.permissionActionFor(
          enabled: true,
          hasRequestedBefore: true,
        ),
        NotificationPermissionAction.none,
      );
      expect(
        NotificationService.permissionActionFor(
          enabled: false,
          hasRequestedBefore: false,
        ),
        NotificationPermissionAction.request,
      );
      expect(
        NotificationService.permissionActionFor(
          enabled: false,
          hasRequestedBefore: true,
        ),
        NotificationPermissionAction.openSettings,
      );
    });
  });

  group('localized notification text', () {
    test('Arabic for ar, English otherwise, Sunrise is not a prayer', () {
      final ar = NotificationService.notificationText(
        prayerName: 'Fajr',
        isPreAlert: false,
        timeLabel: '05:12',
        languageCode: 'ar',
      );
      expect(ar.title, contains('الفجر'));
      expect(ar.title, isNot(contains('Fajr')));
      expect(ar.body, contains('05:12'));
      final arPre = NotificationService.notificationText(
        prayerName: 'Maghrib',
        isPreAlert: true,
        timeLabel: '18:30',
        languageCode: 'ar',
      );
      expect(arPre.title, contains('المغرب'));
      expect(arPre.title, contains('15'));
      final en = NotificationService.notificationText(
        prayerName: 'Fajr',
        isPreAlert: false,
        timeLabel: '05:12',
        languageCode: 'en',
      );
      expect(en.title, contains('Fajr'));
      final sunrise = NotificationService.notificationText(
        prayerName: 'Sunrise',
        isPreAlert: false,
        timeLabel: '06:40',
        languageCode: 'en',
      );
      expect(sunrise.title, isNot(contains('prayer time')));
      final sunriseAr = NotificationService.notificationText(
        prayerName: 'Sunrise',
        isPreAlert: false,
        timeLabel: '06:40',
        languageCode: 'ar',
      );
      expect(sunriseAr.title, isNot(contains('صلاة')));
    });
  });

  group('background country resolution', () {
    String resolve({
      String cached = 'EG',
      String geocoded = '',
      bool movedFar = false,
      bool manual = false,
    }) => BackgroundRescheduleService.resolveCountryForBackground(
      cachedCountry: cached,
      geocodedCountry: geocoded,
      movedFar: movedFar,
      manual: manual,
    );

    test('travel + failed geocode never pins the old country', () {
      expect(resolve(movedFar: true), '');
      expect(resolve(movedFar: true, geocoded: 'KW'), 'KW');
    });

    test('no travel + failed geocode keeps cached country', () {
      expect(resolve(), 'EG');
      expect(resolve(cached: '', geocoded: 'SA'), 'SA');
      expect(resolve(cached: ''), '');
    });

    test('manual city country is never overridden by GPS geocode', () {
      expect(resolve(manual: true, geocoded: 'KW', movedFar: true), 'EG');
    });
  });

  group('AppLogger sanitizing', () {
    test('strips URL query, coordinates and long tokens', () {
      final out = AppLogger.sanitize(
        'GET https://api.example.com/v1/timings?latitude=30.0444201'
        '&longitude=31.2357123&method=5 at 30.0444201, 31.2357123 '
        'key=abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJ',
      );
      expect(out, isNot(contains('latitude')));
      expect(out, isNot(contains('30.0444')));
      expect(out, isNot(contains('31.2357')));
      expect(out, isNot(contains('abcdefghijklmnopqrstuvwxyz')));
      expect(out, contains('https://api.example.com/v1/timings'));
      AppLogger.log('sanitize smoke test'); // debug-only, must not throw
    });

    test('strips labelled lat:/lng: coordinates in every spelling', () {
      for (final message in [
        'fix lat: 30.044420, lng: 31.235712 done',
        'fix lat=30.044420 lng=31.235712 done',
        'latitude: 30.044420 longitude: 31.235712',
        'latitude=30.044420&longitude=31.235712',
        'lon: 31.235712 lat:30.044420',
        'at 30.044420 alone',
      ]) {
        final out = AppLogger.sanitize(message);
        expect(out, isNot(contains('30.044420')), reason: message);
        expect(out, isNot(contains('31.235712')), reason: message);
        expect(out, isNot(contains('30.0444')), reason: message);
      }
    });

    test('strips IANA zone names and labelled zone/country values', () {
      for (final message in [
        'scheduled tz=Africa/Cairo count=24',
        'timezone: Asia/Kuwait',
        'ianaTimezone=Africa/Casablanca',
        'zone: Europe/Madrid prayers',
        'prayers loaded countryCode=EG',
        'country: Egypt method=5',
        'resolved Africa/Cairo for user',
        'fallback Etc/UTC used',
      ]) {
        final out = AppLogger.sanitize(message);
        for (final leak in [
          'Africa/Cairo',
          'Asia/Kuwait',
          'Africa/Casablanca',
          'Europe/Madrid',
          'Etc/UTC',
          'countryCode=EG',
          'Egypt',
        ]) {
          expect(out, isNot(contains(leak)), reason: '$message leaks $leak');
        }
      }
      // Ordinary diagnostics survive: counts, categories, and the
      // fixed fallback category are not location data.
      final kept = AppLogger.sanitize(
        'tz_fallback_ocean desired=24 scheduled=24 failed=0',
      );
      expect(kept, contains('tz_fallback_ocean'));
      expect(kept, contains('desired=24'));
    });

    test('notifSchedule log line carries no zone or country', () {
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) lines.add(message);
      };
      try {
        AppLogger.notifSchedule('AllPrayers', count: 24);
      } finally {
        debugPrint = original;
      }
      final joined = lines.join('\n');
      expect(joined, contains('24'));
      expect(joined, isNot(contains('tz=')));
      expect(joined, isNot(contains('/')));
    });
  });

  group('cached location rounding', () {
    test('coordinates stored at 4 decimal places (~11 m)', () async {
      SharedPreferences.setMockInitialValues({});
      await BackgroundRescheduleService.cacheLastLocation(
        30.0444201,
        31.2357123,
        manual: true,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble(BackgroundRescheduleService.prefsLat), 30.0444);
      expect(prefs.getDouble(BackgroundRescheduleService.prefsLng), 31.2357);
      expect(BackgroundRescheduleService.roundCoordinate(-0.1277583), -0.1278);
    });
  });

  group('cancelAllPrayerNotifications', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final cancelled = <int>[];
    var failCancelFor = <int>{};

    setUp(() {
      // No generated plugin registrant in unit tests: register the
      // method-channel implementation so pending/cancel hit the mock.
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      cancelled.clear();
      failCancelFor = {};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'pendingNotificationRequests':
                return [
                  {'id': 1250000, 'title': 'a', 'body': 'b', 'payload': 'x'},
                  {'id': 1000, 'title': 'legacy', 'body': 'b', 'payload': 'x'},
                  {'id': 9999, 'title': 'foreign', 'body': 'b', 'payload': 'x'},
                ];
              case 'cancel':
                final args = call.arguments;
                final id = args is Map ? args['id'] as int : args as int;
                if (failCancelFor.contains(id)) {
                  throw PlatformException(code: 'cancel_failed');
                }
                cancelled.add(id);
                return null;
              default:
                return null;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'cancels managed + stored, spares foreign, clears signatures',
      () async {
        SharedPreferences.setMockInitialValues({
          'scheduled_notification_signatures_v1': jsonEncode({
            '1250000': 'sig-a',
            '1250001': 'sig-b', // stored but no longer pending
            '2000': 'sig-legacy',
          }),
        });
        final ok = await NotificationService.instance
            .cancelAllPrayerNotifications();
        expect(ok, isTrue);
        // 999001 = preview, 999002 = app-lock renewal reminder:
        // both explicitly cancelled by delete-my-data path.
        expect(cancelled.toSet(), {
          1250000,
          1250001,
          1000,
          2000,
          999001,
          999002,
        });
        expect(cancelled, isNot(contains(9999)));
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        expect(prefs.getString('scheduled_notification_signatures_v1'), isNull);
      },
    );

    test('failed cancel reports false and keeps that signature', () async {
      failCancelFor = {1250001};
      SharedPreferences.setMockInitialValues({
        'scheduled_notification_signatures_v1': jsonEncode({
          '1250000': 'sig-a',
          '1250001': 'sig-b',
        }),
      });
      final ok = await NotificationService.instance
          .cancelAllPrayerNotifications();
      expect(ok, isFalse);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final kept =
          jsonDecode(prefs.getString('scheduled_notification_signatures_v1')!)
              as Map<String, dynamic>;
      expect(kept.keys, ['1250001']);
    });
  });

  group('buildPrayerDays horizon length', () {
    test('explicit 30 and 8 day builds are complete and ordered', () {
      for (final count in [30, 8]) {
        final days = BackgroundRescheduleService.buildPrayerDays(
          latitude: 30.0444,
          longitude: 31.2357,
          countryCode: 'EG',
          ianaTimezone: 'Africa/Cairo',
          settings: const PrayerSettings(),
          days: count,
        );
        expect(days, hasLength(count));
        for (final day in days) {
          expect(day.keys, containsAll(kPrayerOrder));
        }
        // Last day is ~count-1 days after the first.
        final span = days.last['Fajr']!.difference(days.first['Fajr']!).inDays;
        expect(span, inInclusiveRange(count - 2, count));
      }
    });
  });
}

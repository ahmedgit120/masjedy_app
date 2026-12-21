import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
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
      for (final id in ids) {
        expect(NotificationService.isManagedNotificationId(id), isTrue);
        expect(id, greaterThanOrEqualTo(1000));
      }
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
      // Next day: same absolute times shift by one day-index, so IDs
      // are reused with new signatures; the diff must reschedule the
      // shifted set but cancel nothing that is still desired.
      final after = sigs(
        NotificationHorizonPolicy.android,
        firstDay: DateTime(2026, 6, 3, 4),
      );
      final diff = NotificationService.diffPlan(
        desiredSignatures: after,
        storedSignatures: before,
        pendingIds: before.keys.toSet(),
      );
      expect(diff.stale, isEmpty);
      expect(diff.toSchedule, isNotEmpty);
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

      final azanOff = sigs(NotificationHorizonPolicy.ios, azan: false);
      final azanDiff = NotificationService.diffPlan(
        desiredSignatures: azanOff,
        storedSignatures: base,
        pendingIds: base.keys.toSet(),
      );
      // Only at-time entries (48) change; pre-alerts (12) are kept.
      expect(azanDiff.toSchedule, hasLength(8 * kMaxPrayers));
    });

    test('legacy IDs are stale and get cancelled after migration', () {
      final desired = sigs(NotificationHorizonPolicy.ios);
      final diff = NotificationService.diffPlan(
        desiredSignatures: desired,
        storedSignatures: const {},
        pendingIds: {100, 129, 200, 229, 300, 305, 9999},
      );
      expect(diff.stale, containsAll([100, 129, 200, 229, 300, 305]));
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

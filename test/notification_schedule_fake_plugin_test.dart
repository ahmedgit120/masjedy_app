import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// End-to-end scheduling behaviour against a fake
/// flutter_local_notifications platform, using the same
/// method-channel mock pattern as notification_horizon_test.dart
/// (Android implementation registered, channel intercepted).
///
/// The fake keeps `pending` as id -> zonedSchedule arguments and an
/// ordered call log, so tests can assert replacement-vs-addition,
/// schedule-before-cancel ordering, and exact channel/zone/mode
/// arguments — the things the pure diff/plan tests cannot see.
///
/// Determinism: `nowOverride`/`policyOverride` are the documented
/// test seam on schedulePrayerNotifications (null in production).
/// All scheduled dates are in 2027, i.e. in the future relative to
/// FLN 21's own `validateDateIsInTheFuture` wall-clock check at
/// authoring time (Dec 2026); the Sep-2026 Casablanca transition
/// night itself therefore cannot be scheduled through FLN from
/// here and is pinned as tzdb behaviour in
/// morocco_casablanca_transition_test.dart instead — the
/// post-transition +00 regime is exercised below.
///
/// LIMITS of this fake vs a real device (do not over-claim):
/// - No AlarmManager/UNUserNotificationCenter: exact-alarm
///   permission, Doze/OEM deferral, iOS 64-cap eviction, boot
///   rescheduling and TIME_SET/TIMEZONE_CHANGED handling are NOT
///   exercised. FLN 21's boot receiver ignores TIME_SET /
///   TIMEZONE_CHANGED; the app-owned TimeChangeReceiver now
///   enqueues the same one-off WorkManager reschedule for those
///   actions (see AndroidManifest comment), alongside app resume
///   and the 6-hourly maintenance — only the Dart scheduling leg
///   runs here, pinned to the receiver by
///   timezone_receiver_contract_test.dart. Native behaviour needs
///   the real-device checklist in
///   docs/timezone-receiver-device-test-plan.md.
/// - `Platform.isAndroid/isIOS` are false on the test host, so
///   canScheduleExactAlarms() short-circuits true (alarmClock mode)
///   and the iOS image cache is skipped. The exact_alarms_not_
///   permitted retry is therefore simulated by the fake throwing
///   that PlatformException, exactly as Android would.
/// - defaultTargetPlatform is Android in flutter_test, which is
///   what routes plugin calls to the Android method channel.
class FakeNotificationsPlatform {
  final pending = <int, Map<dynamic, dynamic>>{};
  final log = <({String method, Object? args})>[];

  /// IDs whose zonedSchedule throws a generic PlatformException.
  final failScheduleIds = <int>{};

  /// IDs whose cancel throws.
  final failCancelIds = <int>{};

  /// IDs that throw exact_alarms_not_permitted on their first
  /// zonedSchedule attempt only (revoked between check and use).
  final exactNotPermittedOnceIds = <int>{};
  final _exactThrown = <int>{};

  static const channel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  void install() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, _handle);
  }

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }

  Future<Object?> _handle(MethodCall call) async {
    log.add((method: call.method, args: call.arguments));
    switch (call.method) {
      case 'initialize':
        return true;
      case 'deleteNotificationChannel':
      case 'createNotificationChannel':
        return null;
      case 'requestNotificationsPermission':
      case 'areNotificationsEnabled':
      case 'canScheduleExactNotifications':
        return true;
      case 'pendingNotificationRequests':
        return [
          for (final e in pending.entries)
            {
              'id': e.key,
              'title': e.value['title'] ?? 't',
              'body': e.value['body'] ?? 'b',
              'payload': e.value['payload'] ?? '',
            },
        ];
      case 'zonedSchedule':
        final args = call.arguments as Map<dynamic, dynamic>;
        final id = args['id'] as int;
        if (exactNotPermittedOnceIds.contains(id) &&
            !_exactThrown.contains(id)) {
          _exactThrown.add(id);
          throw PlatformException(code: 'exact_alarms_not_permitted');
        }
        if (failScheduleIds.contains(id)) {
          throw PlatformException(code: 'schedule_failed');
        }
        // Same-ID schedule replaces, like the real platform.
        pending[id] = args;
        return null;
      case 'cancel':
        final args = call.arguments;
        final id = args is Map ? args['id'] as int : args as int;
        if (failCancelIds.contains(id)) {
          throw PlatformException(code: 'cancel_failed');
        }
        pending.remove(id);
        return null;
      default:
        return null;
    }
  }

  List<({String method, Object? args})> calls(String method) => [
    for (final c in log)
      if (c.method == method) c,
  ];

  List<int> scheduledIdsInOrder() => [
    for (final c in calls('zonedSchedule'))
      (c.args as Map<dynamic, dynamic>)['id'] as int,
  ];

  List<int> cancelledIdsInOrder() => [
    for (final c in calls('cancel'))
      c.args is Map
          ? (c.args as Map<dynamic, dynamic>)['id'] as int
          : c.args as int,
  ];

  String zoneOf(int id) => pending[id]!['timeZoneName'] as String;
  String isoOf(int id) => pending[id]!['scheduledDateTimeISO8601'] as String;
  String modeOf(int id) =>
      (pending[id]!['platformSpecifics']
              as Map<dynamic, dynamic>)['scheduleMode']
          as String;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  late FakeNotificationsPlatform fake;
  const policy = NotificationHorizonPolicy(atTimeDays: 2, preAlertDays: 2);
  // 2 days x 6 prayers x (at-time + pre-alert).
  const desiredCount = 24;

  /// Prayer-like days as TZDateTimes in [zone] (the shape
  /// buildPrayerDays produces), wall times fixed per prayer.
  List<Map<String, DateTime>> prayerDays(
    String zone,
    DateTime firstDay, {
    int days = 2,
  }) {
    final loc = tz.getLocation(zone);
    const wall = <String, (int, int)>{
      'Fajr': (5, 0),
      'Sunrise': (6, 30),
      'Dhuhr': (12, 0),
      'Asr': (15, 30),
      'Maghrib': (18, 45),
      'Isha': (20, 15),
    };
    return [
      for (var d = 0; d < days; d++)
        {
          for (final name in kPrayerOrder)
            name: tz.TZDateTime(
              loc,
              firstDay.year,
              firstDay.month,
              firstDay.day + d,
              wall[name]!.$1,
              wall[name]!.$2,
            ),
        },
    ];
  }

  Future<void> schedule(
    List<Map<String, DateTime>> days, {
    required String zone,
    required DateTime now,
    bool azanEnabled = true,
    bool requestPermission = false,
    NotificationHorizonPolicy policyOverride = policy,
  }) {
    return NotificationService.instance.schedulePrayerNotifications(
      days,
      azanEnabled: azanEnabled,
      ianaTimezone: zone,
      requestPermission: requestPermission,
      nowOverride: now,
      policyOverride: policyOverride,
    );
  }

  Future<Map<String, String>> storedSignatures() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString('scheduled_notification_signatures_v1');
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, v as String),
    );
  }

  void resetAll() {
    fake = FakeNotificationsPlatform()..install();
    SharedPreferences.setMockInitialValues({});
    NotificationService.instance.resetForTesting();
  }

  setUp(resetAll);
  tearDown(() => fake.uninstall());

  final juneNow = DateTime.utc(2027, 5, 31, 12);
  List<Map<String, DateTime>> juneDays(String zone) =>
      prayerDays(zone, DateTime(2027, 6, 1));

  test('init: initialize, legacy channels deleted, channels created, '
      'then pending, then schedule', () async {
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
      requestPermission: true,
    );

    final methods = [for (final c in fake.log) c.method];
    expect(methods.first, 'initialize');
    final deleted = [
      for (final c in fake.calls('deleteNotificationChannel')) c.args as String,
    ];
    expect(deleted, kLegacyChannelIds);
    final created = [
      for (final c in fake.calls('createNotificationChannel'))
        (c.args as Map<dynamic, dynamic>)['id'] as String,
    ];
    expect(created.first, kPreAlertChannelId);
    expect(
      created.toSet(),
      {
        kPreAlertChannelId,
        for (final c in kPrayerConfigs.values) ...[
          c.callChannelId,
          c.azanChannelId,
        ],
      },
      reason: 'every prayer call/azan channel created exactly once',
    );
    expect(created, hasLength(created.toSet().length));
    // Ordering: init + channel setup strictly before pending/schedule.
    final firstPending = methods.indexOf('pendingNotificationRequests');
    final lastChannel = methods.lastIndexOf('createNotificationChannel');
    final firstSchedule = methods.indexOf('zonedSchedule');
    expect(lastChannel, lessThan(firstPending));
    expect(firstPending, lessThan(firstSchedule));
    expect(methods, contains('requestNotificationsPermission'));
  });

  test('first schedule: no duplicates, unique IDs, at-time before '
      'pre-alerts', () async {
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );

    expect(fake.pending, hasLength(desiredCount));
    final scheduled = fake.scheduledIdsInOrder();
    expect(scheduled, hasLength(desiredCount));
    expect(scheduled.toSet(), hasLength(desiredCount), reason: 'no dup IDs');
    expect(fake.cancelledIdsInOrder(), isEmpty);
    // At-time block first (adhan priority), then pre-alerts.
    final payloads = [
      for (final c in fake.calls('zonedSchedule'))
        (c.args as Map<dynamic, dynamic>)['payload'] as String,
    ];
    expect(payloads.take(12).every((p) => p.startsWith('at_time:')), isTrue);
    expect(payloads.skip(12).every((p) => p.startsWith('pre_alert:')), isTrue);
    expect(
      fake.pending.keys.every(NotificationService.isManagedNotificationId),
      isTrue,
    );
    final report = NotificationService.instance.lastScheduleReport!;
    expect(report.desired, desiredCount);
    expect(report.scheduled, desiredCount);
    expect(report.failed, 0);
    expect(await storedSignatures(), hasLength(desiredCount));
  });

  test('identical re-schedule: zero schedule, zero cancel', () async {
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );
    final logMark = fake.log.length;
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );

    final second = fake.log.sublist(logMark);
    expect(second.where((c) => c.method == 'zonedSchedule'), isEmpty);
    expect(second.where((c) => c.method == 'cancel'), isEmpty);
    expect(
      second.where((c) => c.method == 'pendingNotificationRequests'),
      hasLength(1),
      reason: 'diff still reads pending, then does nothing',
    );
    expect(fake.pending, hasLength(desiredCount));
  });

  test('travel Cairo -> Kuwait -> Casablanca: same IDs replaced, '
      'zone updated, schedule before any cancel, no stale', () async {
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );
    final cairoIds = fake.pending.keys.toSet();
    // A stale legacy ID appears (old app version) before travel:
    // it must be cancelled only AFTER the new set is scheduled.
    fake.pending[1000] = {'title': 'legacy', 'body': 'b', 'payload': 'x'};

    var logMark = fake.log.length;
    await schedule(juneDays('Asia/Kuwait'), zone: 'Asia/Kuwait', now: juneNow);
    var run = fake.log.sublist(logMark);
    expect(fake.pending.keys.toSet(), cairoIds, reason: 'replaced, not added');
    expect(fake.pending, hasLength(desiredCount));
    expect(
      fake.pending.keys.every((id) => fake.zoneOf(id) == 'Asia/Kuwait'),
      isTrue,
    );
    expect(
      run.where((c) => c.method == 'zonedSchedule'),
      hasLength(desiredCount),
    );
    final runMethods = [for (final c in run) c.method];
    expect(
      runMethods.lastIndexOf('zonedSchedule'),
      lessThan(runMethods.indexOf('cancel')),
      reason: 'new horizon in place before stale cancel',
    );
    expect(fake.cancelledIdsInOrder(), [1000]);

    logMark = fake.log.length;
    await schedule(
      juneDays('Africa/Casablanca'),
      zone: 'Africa/Casablanca',
      now: juneNow,
    );
    run = fake.log.sublist(logMark);
    expect(fake.pending.keys.toSet(), cairoIds);
    expect(
      fake.pending.keys.every((id) => fake.zoneOf(id) == 'Africa/Casablanca'),
      isTrue,
    );
    expect(run.where((c) => c.method == 'cancel'), isEmpty);
    final sigs = await storedSignatures();
    expect(sigs.keys.map(int.parse).toSet(), cairoIds);
    expect(sigs.values.every((s) => s.contains('Africa/Casablanca')), isTrue);
  });

  test('zone-only change (same instants) still reschedules all', () async {
    // January: Cairo +02, Kuwait +03, so the ISO offset in the
    // platform arguments must change even though instants do not.
    final days = prayerDays('Africa/Cairo', DateTime(2027, 1, 10));
    final now = DateTime.utc(2027, 1, 9, 12);
    await schedule(days, zone: 'Africa/Cairo', now: now);
    final ids = fake.pending.keys.toSet();
    final isoBefore = {for (final id in ids) id: fake.isoOf(id)};

    final logMark = fake.log.length;
    await schedule(days, zone: 'Asia/Kuwait', now: now);
    final run = fake.log.sublist(logMark);
    expect(
      run.where((c) => c.method == 'zonedSchedule'),
      hasLength(desiredCount),
      reason: 'zone is part of the signature',
    );
    expect(fake.pending.keys.toSet(), ids);
    for (final id in ids) {
      expect(fake.zoneOf(id), 'Asia/Kuwait');
      // Same absolute instant, different wall/offset rendering.
      expect(
        DateTime.parse(fake.isoOf(id)).millisecondsSinceEpoch,
        DateTime.parse(isoBefore[id]!).millisecondsSinceEpoch,
        reason: 'id $id instant unchanged',
      );
      expect(fake.isoOf(id), isNot(isoBefore[id]));
    }
  });

  group('DST transitions: no loss, no duplicates, pre-alert -15m absolute', () {
    Future<void> expectCleanTransition({
      required String zone,
      required DateTime firstDay,
      required DateTime now,
      required int days,
    }) async {
      final p = NotificationHorizonPolicy(atTimeDays: days, preAlertDays: days);
      await schedule(
        prayerDays(zone, firstDay, days: days),
        zone: zone,
        now: now,
        policyOverride: p,
      );
      final expected = days * kMaxPrayers * 2;
      expect(fake.pending, hasLength(expected));
      expect(fake.scheduledIdsInOrder().toSet(), hasLength(expected));
      expect(fake.cancelledIdsInOrder(), isEmpty);
      // Every pre-alert fires exactly 15 absolute minutes before
      // its at-time partner (same epoch-day/prayer slot +6).
      for (final id in fake.pending.keys) {
        final slot = (id - kNotificationIdBase) % kNotificationSlotsPerDay;
        if (slot < kMaxPrayers) continue; // at-time
        final atId = id - kMaxPrayers;
        final delta = DateTime.parse(
          fake.isoOf(atId),
        ).difference(DateTime.parse(fake.isoOf(id)));
        expect(delta, const Duration(minutes: 15), reason: 'pre $id');
      }
    }

    test('spring forward America/New_York 2027-03-14', () async {
      await expectCleanTransition(
        zone: 'America/New_York',
        firstDay: DateTime(2027, 3, 13),
        now: DateTime.utc(2027, 3, 12, 12),
        days: 3,
      );
      final isos = fake.pending.keys.map(fake.isoOf).toList();
      expect(
        isos.any((i) => i.contains('2027-03-13') && i.endsWith('-0500')),
        isTrue,
      );
      expect(
        isos.any((i) => i.contains('2027-03-14') && i.endsWith('-0400')),
        isTrue,
      );
    });

    test('fall back America/New_York 2027-11-07', () async {
      await expectCleanTransition(
        zone: 'America/New_York',
        firstDay: DateTime(2027, 11, 6),
        now: DateTime.utc(2027, 11, 5, 12),
        days: 3,
      );
      final isos = fake.pending.keys.map(fake.isoOf).toList();
      expect(
        isos.any((i) => i.contains('2027-11-06') && i.endsWith('-0400')),
        isTrue,
      );
      expect(
        isos.any((i) => i.contains('2027-11-07') && i.endsWith('-0500')),
        isTrue,
      );
    });

    test(
      'Hebron vs Jerusalem mismatch day 2027-03-26: offsets differ 60m',
      () async {
        // Same wall days, two zones: IDs identical, ISO offsets
        // +0200 (Hebron, DST not yet) vs +0300 (Jerusalem).
        await schedule(
          prayerDays('Asia/Hebron', DateTime(2027, 3, 26)),
          zone: 'Asia/Hebron',
          now: DateTime.utc(2027, 3, 25, 12),
        );
        final hebronIds = fake.pending.keys.toSet();
        final hebronIso = {for (final id in hebronIds) id: fake.isoOf(id)};
        expect(
          hebronIso.values
              .where((i) => i.contains('2027-03-26'))
              .every((i) => i.endsWith('+0200')),
          isTrue,
        );

        resetAll();
        await schedule(
          prayerDays('Asia/Jerusalem', DateTime(2027, 3, 26)),
          zone: 'Asia/Jerusalem',
          now: DateTime.utc(2027, 3, 25, 12),
        );
        expect(fake.pending.keys.toSet(), hebronIds);
        for (final id in hebronIds) {
          if (!hebronIso[id]!.contains('2027-03-26')) continue;
          expect(fake.isoOf(id), endsWith('+0300'), reason: 'id $id');
          expect(
            DateTime.parse(
              hebronIso[id]!,
            ).difference(DateTime.parse(fake.isoOf(id))),
            const Duration(hours: 1),
            reason: 'same wall reading, Jerusalem instant 60m earlier',
          );
        }
      },
    );

    test('Casablanca post-transition +00 vs Ceuta +02 (Oct 2027)', () async {
      await schedule(
        prayerDays('Africa/Casablanca', DateTime(2027, 10, 15)),
        zone: 'Africa/Casablanca',
        now: DateTime.utc(2027, 10, 14, 12),
      );
      expect(fake.pending, hasLength(desiredCount));
      expect(
        fake.pending.keys.map(fake.isoOf).every((i) => i.endsWith('+0000')),
        isTrue,
        reason: 'bundled +00 regime reaches the platform arguments',
      );
      final casaIds = fake.pending.keys.toSet();

      resetAll();
      await schedule(
        prayerDays('Africa/Ceuta', DateTime(2027, 10, 15)),
        zone: 'Africa/Ceuta',
        now: DateTime.utc(2027, 10, 14, 12),
      );
      expect(fake.pending.keys.toSet(), casaIds);
      expect(
        fake.pending.keys
            .map(fake.isoOf)
            .where((i) => i.contains('2027-10-15'))
            .every((i) => i.endsWith('+0200')),
        isTrue,
      );
    });
  });

  test('upgrade migration: legacy IDs cancelled, foreign kept, '
      'stored-UTC signatures modernised', () async {
    final legacy = [100, 129, 200, 229, 300, 305, 1000, 1179, 2000, 2179];
    for (final id in [...legacy, 9999]) {
      fake.pending[id] = {'title': 'old', 'body': 'b', 'payload': 'x'};
    }
    // Desired IDs are known from the plan; seed one with a stored
    // signature from the UTC era so it must be recreated, plus
    // legacy stored signatures.
    final plan = NotificationService.planNotifications(
      juneDays('Africa/Cairo'),
      juneNow,
      policy: policy,
    );
    final desiredIds = plan.map((e) => e.id).toSet();
    SharedPreferences.setMockInitialValues({
      'scheduled_notification_signatures_v1': jsonEncode({
        '${plan.first.id}': 'v1|at|0|azan|Etc/UTC|alarmClock|en',
        '1000': 'legacy-sig',
        '2000': 'legacy-sig',
      }),
    });
    // That desired ID is also (stale-)pending from the old build.
    fake.pending[plan.first.id] = {'title': 'old', 'body': 'b', 'payload': 'x'};

    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );

    expect(fake.pending.keys.toSet(), {...desiredIds, 9999});
    expect(fake.cancelledIdsInOrder().toSet(), legacy.toSet());
    expect(fake.pending.containsKey(9999), isTrue, reason: 'foreign kept');
    final sigs = await storedSignatures();
    expect(sigs.keys.map(int.parse).toSet(), desiredIds);
    expect(sigs.values.every((s) => s.contains('Africa/Cairo')), isTrue);
    expect(sigs.values.any((s) => s.contains('UTC')), isFalse);
    expect(
      sigs.values.every(
        (s) => s.startsWith('v${NotificationService.contentVersion}|'),
      ),
      isTrue,
    );
  });

  test(
    'empty-plan guard keeps horizon; cancelAll then clears managed only',
    () async {
      await schedule(
        juneDays('Africa/Cairo'),
        zone: 'Africa/Cairo',
        now: juneNow,
      );
      fake.pending[9999] = {'title': 'foreign', 'body': 'b', 'payload': 'x'};

      final logMark = fake.log.length;
      // All-past input -> empty desired plan. Must not silence the
      // working horizon.
      await schedule(
        prayerDays('Africa/Cairo', DateTime(2027, 5, 1)),
        zone: 'Africa/Cairo',
        now: juneNow,
      );
      final guardRun = fake.log.sublist(logMark);
      expect(guardRun.where((c) => c.method == 'zonedSchedule'), isEmpty);
      expect(guardRun.where((c) => c.method == 'cancel'), isEmpty);
      expect(fake.pending, hasLength(desiredCount + 1));
      final report = NotificationService.instance.lastScheduleReport!;
      expect((report.desired, report.failed), (0, 1));

      final ok = await NotificationService.instance
          .cancelAllPrayerNotifications();
      expect(ok, isTrue);
      expect(fake.pending.keys.toSet(), {9999});
      expect(await storedSignatures(), isEmpty);
    },
  );

  test('empty plan with NO stored signatures still never cancels a '
      'pending managed horizon; explicit cancelAll still clears it', () async {
    // The guard-bypass case: pending managed notifications exist
    // (epoch-day + legacy IDs) but stored signatures are EMPTY
    // (fresh install / cleared prefs / older build). An empty
    // desired plan must not cancel anything.
    final plan = NotificationService.planNotifications(
      juneDays('Africa/Cairo'),
      juneNow,
      policy: policy,
    );
    for (final e in plan) {
      fake.pending[e.id] = {'title': 't', 'body': 'b', 'payload': 'x'};
    }
    fake.pending[1000] = {'title': 'legacy', 'body': 'b', 'payload': 'x'};
    fake.pending[9999] = {'title': 'foreign', 'body': 'b', 'payload': 'x'};
    expect(await storedSignatures(), isEmpty);

    await schedule(
      prayerDays('Africa/Cairo', DateTime(2027, 5, 1)),
      zone: 'Africa/Cairo',
      now: juneNow,
    );
    expect(fake.calls('cancel'), isEmpty, reason: 'empty plan cancels nothing');
    expect(fake.calls('zonedSchedule'), isEmpty);
    expect(fake.pending, hasLength(desiredCount + 2));
    expect(await storedSignatures(), isEmpty, reason: 'no signatures written');
    final report = NotificationService.instance.lastScheduleReport!;
    expect((report.desired, report.failed), (0, 1));

    // The explicit path (delete-my-data) is unchanged: it clears
    // every managed ID and leaves foreign notifications alone.
    final ok = await NotificationService.instance
        .cancelAllPrayerNotifications();
    expect(ok, isTrue);
    expect(fake.pending.keys.toSet(), {9999});
  });

  test(
    'partial schedule+cancel failure, then repair run fixes exactly those',
    () async {
      final plan = NotificationService.planNotifications(
        juneDays('Africa/Cairo'),
        juneNow,
        policy: policy,
      );
      final failId = plan[3].id;
      // Stale managed ID with a stored signature, whose cancel fails.
      const staleId = 1000;
      fake.pending[staleId] = {'title': 'old', 'body': 'b', 'payload': 'x'};
      SharedPreferences.setMockInitialValues({
        'scheduled_notification_signatures_v1': jsonEncode({
          '$staleId': 'legacy-sig',
        }),
      });
      fake.failScheduleIds.add(failId);
      fake.failCancelIds.add(staleId);

      await schedule(
        juneDays('Africa/Cairo'),
        zone: 'Africa/Cairo',
        now: juneNow,
      );
      var report = NotificationService.instance.lastScheduleReport!;
      expect(report.failed, 1);
      expect(fake.pending.containsKey(failId), isFalse);
      expect(
        fake.pending.containsKey(staleId),
        isTrue,
        reason: 'cancel failed',
      );
      expect(fake.pending, hasLength(desiredCount)); // 23 desired + stale
      var sigs = await storedSignatures();
      expect(sigs.containsKey('$failId'), isFalse, reason: 'retry next run');
      expect(sigs['$staleId'], 'legacy-sig', reason: 'kept for cancel retry');

      // Repair: platform healthy again, same desired plan.
      fake.failScheduleIds.clear();
      fake.failCancelIds.clear();
      final logMark = fake.log.length;
      await schedule(
        juneDays('Africa/Cairo'),
        zone: 'Africa/Cairo',
        now: juneNow,
      );
      final repair = fake.log.sublist(logMark);
      expect(
        [
          for (final c in repair.where((c) => c.method == 'zonedSchedule'))
            (c.args as Map<dynamic, dynamic>)['id'],
        ],
        [failId],
        reason: 'only the failed entry is rescheduled',
      );
      expect(fake.pending.keys.toSet(), plan.map((e) => e.id).toSet());
      report = NotificationService.instance.lastScheduleReport!;
      expect(report.failed, 0);
      sigs = await storedSignatures();
      expect(sigs.keys.map(int.parse).toSet(), plan.map((e) => e.id).toSet());
    },
  );

  test(
    'exact_alarms_not_permitted retries once inexact per notification',
    () async {
      final plan = NotificationService.planNotifications(
        juneDays('Africa/Cairo'),
        juneNow,
        policy: policy,
      );
      fake.exactNotPermittedOnceIds.addAll(plan.map((e) => e.id));

      await schedule(
        juneDays('Africa/Cairo'),
        zone: 'Africa/Cairo',
        now: juneNow,
      );

      // Two attempts per ID: alarmClock (throws) + inexact retry.
      final attempts = fake.scheduledIdsInOrder();
      expect(attempts, hasLength(desiredCount * 2));
      for (final e in plan) {
        expect(
          attempts.where((id) => id == e.id),
          hasLength(2),
          reason: '${e.id}',
        );
        expect(fake.modeOf(e.id), 'inexactAllowWhileIdle');
      }
      expect(fake.pending, hasLength(desiredCount));
      final report = NotificationService.instance.lastScheduleReport!;
      expect(report.failed, 0);
      expect(report.scheduled, desiredCount);
    },
  );

  test('inexact downgrade stores inexact signature; next run after '
      'exact is granted upgrades in place, then diff is quiet', () async {
    final plan = NotificationService.planNotifications(
      juneDays('Africa/Cairo'),
      juneNow,
      policy: policy,
    );
    // Run 1: exact revoked between check and schedule for every
    // entry -> all land inexact via the retry.
    fake.exactNotPermittedOnceIds.addAll(plan.map((e) => e.id));
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );
    expect(fake.pending, hasLength(desiredCount));
    expect(
      fake.pending.keys.every(
        (id) => fake.modeOf(id) == 'inexactAllowWhileIdle',
      ),
      isTrue,
    );
    // Stored signatures must tell the truth: inexact, not the
    // desired alarmClock. (Before the fix they claimed alarmClock
    // and no later run ever upgraded.)
    var sigs = await storedSignatures();
    expect(sigs, hasLength(desiredCount));
    expect(
      sigs.values.every((s) => s.contains('|inexactAllowWhileIdle|')),
      isTrue,
      reason: 'stored signature records the achieved mode',
    );
    expect(sigs.values.any((s) => s.contains('|alarmClock|')), isFalse);

    // Run 2: exact permission now granted (fake no longer throws).
    // Same desired plan must upgrade every entry in place: same
    // IDs, no duplicates, no cancels.
    final logMark = fake.log.length;
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );
    final upgrade = fake.log.sublist(logMark);
    expect(
      upgrade.where((c) => c.method == 'zonedSchedule'),
      hasLength(desiredCount),
      reason: 'every inexact entry is upgraded exactly once',
    );
    expect(upgrade.where((c) => c.method == 'cancel'), isEmpty);
    expect(fake.pending, hasLength(desiredCount), reason: 'no duplicates');
    expect(
      fake.pending.keys.every((id) => fake.modeOf(id) == 'alarmClock'),
      isTrue,
    );
    sigs = await storedSignatures();
    expect(sigs.values.every((s) => s.contains('|alarmClock|')), isTrue);

    // Run 3: identical plan, exact still granted -> diff quiet.
    final logMark3 = fake.log.length;
    await schedule(
      juneDays('Africa/Cairo'),
      zone: 'Africa/Cairo',
      now: juneNow,
    );
    final third = fake.log.sublist(logMark3);
    expect(third.where((c) => c.method == 'zonedSchedule'), isEmpty);
    expect(third.where((c) => c.method == 'cancel'), isEmpty);
    expect(fake.pending, hasLength(desiredCount));
  });

  test('policy override outside supported bounds is rejected', () async {
    expect(
      () => NotificationService.instance.schedulePrayerNotifications(
        juneDays('Africa/Cairo'),
        azanEnabled: true,
        ianaTimezone: 'Africa/Cairo',
        requestPermission: false,
        nowOverride: juneNow,
        policyOverride: const NotificationHorizonPolicy(
          atTimeDays: 31,
          preAlertDays: 31,
        ),
      ),
      throwsArgumentError,
    );
    expect(
      () => NotificationService.instance.schedulePrayerNotifications(
        juneDays('Africa/Cairo'),
        azanEnabled: true,
        ianaTimezone: 'Africa/Cairo',
        requestPermission: false,
        nowOverride: juneNow,
        policyOverride: const NotificationHorizonPolicy(
          atTimeDays: 2,
          preAlertDays: 3,
        ),
      ),
      throwsArgumentError,
    );
    expect(fake.pending, isEmpty, reason: 'rejected before any scheduling');
  });

  test(
    'concurrent schedules serialize: last desired wins, no duplicates',
    () async {
      final first = schedule(
        juneDays('Africa/Cairo'),
        zone: 'Africa/Cairo',
        now: juneNow,
      );
      final secondDays = prayerDays('Asia/Kuwait', DateTime(2027, 6, 10));
      final second = schedule(
        secondDays,
        zone: 'Asia/Kuwait',
        now: DateTime.utc(2027, 6, 9, 12),
      );
      await Future.wait([first, second]);

      final secondPlan = NotificationService.planNotifications(
        secondDays,
        DateTime.utc(2027, 6, 9, 12),
        policy: policy,
      );
      final secondIds = secondPlan.map((e) => e.id).toSet();
      expect(fake.pending.keys.toSet(), secondIds);
      expect(fake.pending, hasLength(desiredCount));
      expect(
        fake.pending.keys.every((id) => fake.zoneOf(id) == 'Asia/Kuwait'),
        isTrue,
      );
      final sigs = await storedSignatures();
      expect(sigs.keys.map(int.parse).toSet(), secondIds);
      // Serialization evidence: the first run's schedules all precede
      // the second run's (no interleaving through the queue).
      final attempts = fake.scheduledIdsInOrder();
      expect(attempts, hasLength(desiredCount * 2));
      expect(
        attempts.take(desiredCount).toSet().intersection(secondIds),
        isEmpty,
      );
      expect(attempts.skip(desiredCount).toSet(), secondIds);
    },
  );
}

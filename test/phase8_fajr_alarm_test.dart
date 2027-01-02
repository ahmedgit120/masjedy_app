import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Phase 8: adhan sound selection + Fajr alarm.
///
/// Fake-plugin limits (same as notification_schedule_fake_plugin_test):
/// no AlarmManager/UNUserNotificationCenter, so alarm-stream
/// audibility, full-screen-intent grant, DND/silent behaviour and
/// iOS Time Sensitive delivery are NOT exercised here — only the
/// exact arguments handed to the platform. Device behaviour is
/// in docs/phase8-fajr-alarm-limits.md as Not Verified.
class FakePlatform {
  final pending = <int, Map<dynamic, dynamic>>{};
  final log = <({String method, Object? args})>[];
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
        pending[args['id'] as int] = args;
        return null;
      case 'cancel':
        final args = call.arguments;
        pending.remove(args is Map ? args['id'] as int : args as int);
        return null;
      default:
        return null;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  group('catalogue and bundled files', () {
    test('legacy ten + eleven named voices, call+adhan per prayer', () {
      expect(kAdhanSounds.length, 21);
      expect(kAdhanVoices.length, 11);
      expect(kAdhanSounds.map((s) => s.id).toSet().length, 21);
      for (final prayer in ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha']) {
        final pair = kAdhanSounds.where((s) => s.prayerName == prayer);
        expect(pair.length, 2, reason: prayer);
        expect(pair.where((s) => s.isFullAdhan).length, 1, reason: prayer);
      }
    });

    test('every sound exists on Android raw and as an iOS file '
        'registered in the Xcode project', () {
      final pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      for (final s in kAdhanSounds) {
        expect(
          File('android/app/src/main/res/raw/${s.id}.mp3').existsSync(),
          isTrue,
          reason: 'android ${s.id}',
        );
        expect(
          File('ios/Runner/${s.iosFileName}').existsSync(),
          isTrue,
          reason: 'ios ${s.iosFileName}',
        );
        // Pre-Phase-8 the iOS files were absent from the project
        // and never bundled; pin registration, not just presence.
        expect(
          pbxproj.contains('${s.iosFileName} in Resources'),
          isTrue,
          reason: 'pbxproj ${s.iosFileName}',
        );
        if (s.isFullAdhan) {
          expect(s.iosFileName, endsWith('_ios.mp3'));
        } else {
          expect(s.iosFileName, '${s.id}.mp3');
        }
      }
    });

    test('iOS: Time Sensitive entitlement present, Critical Alerts '
        'NOT claimed; Android full-screen permission declared', () {
      final ent = File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(
        ent,
        contains('com.apple.developer.usernotifications.time-sensitive'),
      );
      expect(ent, isNot(contains('critical-alerts')));
      final pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(
        pbxproj,
        contains('CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements'),
      );
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android.permission.USE_FULL_SCREEN_INTENT'));
      expect(manifest, contains('android.permission.SCHEDULE_EXACT_ALARM'));
    });
  });

  group('settings persistence', () {
    test('defaults preserve pre-Phase-8 behaviour', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await AdhanSoundSettings.load();
      expect(s.soundId, isNull);
      expect(s.fajrAlarmEnabled, isFalse);
      expect(s.fajrAlarmMinutesBefore, 0);
      expect(s.fajrAlarmSoundId, 'fajr_azan');
    });

    test('roundtrip + corrupt values fall back safely', () async {
      SharedPreferences.setMockInitialValues({});
      await const AdhanSoundSettings(
        soundId: 'isha_azan',
        fajrAlarmEnabled: true,
        fajrAlarmMinutesBefore: 15,
        fajrAlarmSoundId: 'fajr_call',
        fajrFullScreen: false,
      ).save();
      final s = await AdhanSoundSettings.load();
      expect(s.soundId, 'isha_azan');
      expect(s.fajrAlarmEnabled, isTrue);
      expect(s.fajrAlarmMinutesBefore, 15);
      expect(s.fajrAlarmSoundId, 'fajr_call');
      expect(s.fajrFullScreen, isFalse);

      SharedPreferences.setMockInitialValues({
        'adhan_sound_id': 'not_a_sound',
        'fajr_alarm_sound_id': 'nope',
        'fajr_alarm_minutes_before': 999,
      });
      final corrupt = await AdhanSoundSettings.load();
      expect(corrupt.soundId, isNull);
      expect(corrupt.fajrAlarmSoundId, 'fajr_azan');
      expect(
        corrupt.fajrAlarmMinutesBefore,
        AdhanSoundSettings.kMaxMinutesBefore,
      );
    });
  });

  group('planning', () {
    late tz.Location loc;
    setUpAll(() => loc = tz.getLocation('Africa/Cairo'));
    List<Map<String, DateTime>> days() => [
      for (var d = 0; d < 2; d++)
        {
          'Fajr': tz.TZDateTime(loc, 2027, 6, 1 + d, 5),
          'Sunrise': tz.TZDateTime(loc, 2027, 6, 1 + d, 6, 30),
          'Dhuhr': tz.TZDateTime(loc, 2027, 6, 1 + d, 12),
          'Asr': tz.TZDateTime(loc, 2027, 6, 1 + d, 15, 30),
          'Maghrib': tz.TZDateTime(loc, 2027, 6, 1 + d, 18, 45),
          'Isha': tz.TZDateTime(loc, 2027, 6, 1 + d, 20, 15),
        },
    ];
    final now = DateTime.utc(2027, 5, 31, 12);
    const policy = NotificationHorizonPolicy(atTimeDays: 2, preAlertDays: 2);

    test('alarm disabled: plan identical to before Phase 8', () {
      final plan = NotificationService.planNotifications(
        days(),
        now,
        policy: policy,
      );
      expect(plan.where((e) => e.isFajrAlarm), isEmpty);
      expect(plan.length, 24);
    });

    test('alarm enabled: one entry per day, first, minutes before Fajr', () {
      final plan = NotificationService.planNotifications(
        days(),
        now,
        policy: policy,
        soundSettings: const AdhanSoundSettings(
          fajrAlarmEnabled: true,
          fajrAlarmMinutesBefore: 15,
        ),
      );
      final alarms = plan.where((e) => e.isFajrAlarm).toList();
      expect(alarms.length, 2);
      expect(plan.first.isFajrAlarm, isTrue);
      expect(alarms.first.time, tz.TZDateTime(loc, 2027, 6, 1, 4, 45));
      expect(
        alarms.first.id,
        fajrAlarmIdForEpochDay(epochDayForDate(2027, 6, 1)),
      );
      expect(
        NotificationService.isManagedNotificationId(alarms.first.id),
        isTrue,
      );
    });

    test('iOS policy shrinks pre-alerts so total stays under 64', () {
      final effective = NotificationService.effectivePolicy(
        NotificationHorizonPolicy.ios,
        fajrAlarmEnabled: true,
      );
      // 48 at-time + 8 alarms + 6 pre-alerts = 62.
      expect(effective.preAlertDays, 1);
      expect(
        kMaxPrayers * (effective.atTimeDays + effective.preAlertDays) +
            effective.atTimeDays,
        62,
      );
      final android = NotificationService.effectivePolicy(
        NotificationHorizonPolicy.android,
        fajrAlarmEnabled: true,
      );
      expect(android.preAlertDays, 30);
    });

    test('signature changes with sound/alarm, pre-alert unaffected', () {
      final atTime = PlannedNotification(
        id: 1,
        prayerName: 'Dhuhr',
        dayIndex: 0,
        isPreAlert: false,
        time: _epoch,
      );
      final pre = PlannedNotification(
        id: 2,
        prayerName: 'Dhuhr',
        dayIndex: 0,
        isPreAlert: true,
        time: _epoch,
      );
      String sig(PlannedNotification e, AdhanSoundSettings s) =>
          NotificationService.signatureFor(
            e,
            azanEnabled: true,
            ianaTimezone: 'Africa/Cairo',
            mode: AndroidScheduleMode.alarmClock,
            soundSettings: s,
          );
      const base = AdhanSoundSettings();
      const changed = AdhanSoundSettings(
        soundId: 'isha_azan',
        fajrAlarmEnabled: true,
      );
      expect(sig(atTime, base), isNot(sig(atTime, changed)));
      expect(sig(pre, base), sig(pre, changed));
    });

    test('alarm text ar/en, no silent-mode promise', () {
      final ar = NotificationService.fajrAlarmText(
        minutesBefore: 10,
        fajrTimeLabel: '05:00',
        languageCode: 'ar',
      );
      expect(ar.title, contains('منبه الفجر'));
      expect(ar.body, contains('05:00'));
      final en = NotificationService.fajrAlarmText(
        minutesBefore: 0,
        fajrTimeLabel: '05:00',
        languageCode: 'en',
      );
      expect(en.title, contains('Fajr alarm'));
    });
  });

  group('fake-plugin integration', () {
    late FakePlatform fake;
    late tz.Location loc;
    setUpAll(() => loc = tz.getLocation('Africa/Cairo'));
    List<Map<String, DateTime>> days() => [
      for (var d = 0; d < 2; d++)
        {
          'Fajr': tz.TZDateTime(loc, 2027, 6, 1 + d, 5),
          'Sunrise': tz.TZDateTime(loc, 2027, 6, 1 + d, 6, 30),
          'Dhuhr': tz.TZDateTime(loc, 2027, 6, 1 + d, 12),
          'Asr': tz.TZDateTime(loc, 2027, 6, 1 + d, 15, 30),
          'Maghrib': tz.TZDateTime(loc, 2027, 6, 1 + d, 18, 45),
          'Isha': tz.TZDateTime(loc, 2027, 6, 1 + d, 20, 15),
        },
    ];

    Future<void> schedule() =>
        NotificationService.instance.schedulePrayerNotifications(
          days(),
          azanEnabled: true,
          ianaTimezone: 'Africa/Cairo',
          requestPermission: false,
          nowOverride: DateTime.utc(2027, 5, 31, 12),
          policyOverride: const NotificationHorizonPolicy(
            atTimeDays: 2,
            preAlertDays: 2,
          ),
        );

    setUp(() {
      fake = FakePlatform()..install();
      NotificationService.instance.resetForTesting();
    });
    tearDown(() => fake.uninstall());

    test(
      'selected sound + Fajr alarm reach the platform; disabling '
      'the alarm cancels it; cancelAll (delete-my-data) clears all',
      () async {
        SharedPreferences.setMockInitialValues({
          'adhan_sound_id': 'isha_azan',
          'fajr_alarm_enabled': true,
          'fajr_alarm_minutes_before': 10,
          'fajr_alarm_sound_id': 'fajr_azan',
          'fajr_alarm_full_screen': true,
        });
        await schedule();

        final alarmIds = fake.pending.keys
            .where(isFajrAlarmNotificationId)
            .toList();
        expect(alarmIds.length, 2);
        final alarmArgs = fake.pending[alarmIds.first].toString();
        expect(alarmArgs, contains('fajr_alarm_fajr_azan_v1'));
        expect(alarmArgs, contains('fullScreenIntent: true'));
        expect(alarmArgs, contains('fajr_alarm:Fajr'));

        // At-time prayers use the selected sound channel; Sunrise
        // keeps its own call channel.
        final allArgs = fake.pending.values.map((e) => e.toString()).join();
        expect(allArgs, contains('adhan_sound_isha_azan_v1'));
        expect(allArgs, contains('prayer_sunrise_call_v1'));

        // Disable alarm -> stale-diff cancels exactly the alarms.
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('fajr_alarm_enabled', false);
        await schedule();
        expect(fake.pending.keys.where(isFajrAlarmNotificationId), isEmpty);

        // Re-enable, then delete-my-data path cancels everything.
        await prefs.setBool('fajr_alarm_enabled', true);
        await schedule();
        expect(fake.pending.keys.where(isFajrAlarmNotificationId).length, 2);
        final ok = await NotificationService.instance
            .cancelAllPrayerNotifications();
        expect(ok, isTrue);
        expect(fake.pending, isEmpty);
      },
    );
  });
}

final _epoch = DateTime.utc(2027, 6, 1, 12);

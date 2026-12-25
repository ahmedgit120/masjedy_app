import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 6, 1);
  List<Map<String, DateTime>> days() => [
    for (var d = 0; d < 3; d++)
      {
        for (var i = 0; i < kPrayerOrder.length; i++)
          kPrayerOrder[i]: DateTime(2026, 6, 2 + d, 4 + i * 3),
      },
  ];

  test('default is 15 and choices include off', () {
    expect(const AdhanSoundSettings().preAlertMinutesBefore, 15);
    expect(AdhanSoundSettings.kPreAlertChoices, containsAll([0, 5, 15, 60]));
  });

  test('plan uses chosen minutes; 0 disables pre-alerts', () {
    final plan30 = NotificationService.planNotifications(
      days(),
      now,
      policy: NotificationHorizonPolicy.android,
      soundSettings: const AdhanSoundSettings(preAlertMinutesBefore: 30),
    );
    final pre = plan30.where((e) => e.isPreAlert).toList();
    expect(pre, isNotEmpty);
    // Fajr day0 04:00 -> pre-alert 03:30
    expect(
      pre.firstWhere((e) => e.prayerName == 'Fajr' && e.dayIndex == 0).time,
      DateTime(2026, 6, 2, 3, 30),
    );
    final off = NotificationService.planNotifications(
      days(),
      now,
      policy: NotificationHorizonPolicy.android,
      soundSettings: const AdhanSoundSettings(preAlertMinutesBefore: 0),
    );
    expect(off.where((e) => e.isPreAlert), isEmpty);
    expect(off, isNotEmpty); // at-time still scheduled
  });

  test('notification text carries chosen minutes', () {
    final ar = NotificationService.notificationText(
      prayerName: 'Asr',
      isPreAlert: true,
      timeLabel: '15:00',
      languageCode: 'ar',
      preAlertMinutesBefore: 30,
    );
    expect(ar.title, contains('30'));
    final en = NotificationService.notificationText(
      prayerName: 'Asr',
      isPreAlert: true,
      timeLabel: '15:00',
      languageCode: 'en',
      preAlertMinutesBefore: 5,
    );
    expect(en.title, contains('5 minutes'));
  });

  test('prefs round-trip and clamp', () async {
    SharedPreferences.setMockInitialValues({});
    await const AdhanSoundSettings(preAlertMinutesBefore: 45).save();
    expect((await AdhanSoundSettings.load()).preAlertMinutesBefore, 45);
    SharedPreferences.setMockInitialValues({'pre_alert_minutes_before': 999});
    expect((await AdhanSoundSettings.load()).preAlertMinutesBefore, 60);
    SharedPreferences.setMockInitialValues({});
    expect((await AdhanSoundSettings.load()).preAlertMinutesBefore, 15);
  });
}

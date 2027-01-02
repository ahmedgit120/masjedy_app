import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/home_widget_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/widgets/tablet_width.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/worship/worship_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Fixer round 2 (2026-12-24 tester defects): Fajr-alarm double
/// sound, preview id/permission/channel/cancel, races, signature
/// churn, widget tomorrow/publish, keep.xml logo, nav semantics,
/// worship midnight/backfill/future, distance RTL, tablet width.
/// Ahmed's decisions unchanged: privacy text, hidden Wikimedia.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Map<String, DateTime> day(DateTime base) => {
    'Fajr': base,
    'Sunrise': base.add(const Duration(hours: 2)),
    'Dhuhr': base.add(const Duration(hours: 7)),
    'Asr': base.add(const Duration(hours: 10)),
    'Maghrib': base.add(const Duration(hours: 12)),
    'Isha': base.add(const Duration(hours: 14)),
  };
  final base = DateTime(2027, 6, 1, 5);
  final now = DateTime(2027, 5, 31, 12);
  const policy = NotificationHorizonPolicy(atTimeDays: 2, preAlertDays: 2);

  group('Fajr alarm coincident suppression', () {
    test('alarm at Fajr suppresses at-time Fajr, keeps others', () {
      final plan = NotificationService.planNotifications(
        [day(base), day(base.add(const Duration(days: 1)))],
        now,
        policy: policy,
        soundSettings: const AdhanSoundSettings(fajrAlarmEnabled: true),
      );
      expect(plan.where((e) => e.isFajrAlarm), hasLength(2));
      expect(
        plan.where(
          (e) => !e.isFajrAlarm && !e.isPreAlert && e.prayerName == 'Fajr',
        ),
        isEmpty,
      );
      // No two entries share a minute at all.
      final minutes = plan.map((e) => e.time.millisecondsSinceEpoch ~/ 60000);
      expect(minutes.toSet(), hasLength(plan.length));
    });

    test('alarm 15m before suppresses Fajr pre-alert only', () {
      final plan = NotificationService.planNotifications(
        [day(base)],
        now,
        policy: policy,
        soundSettings: const AdhanSoundSettings(
          fajrAlarmEnabled: true,
          fajrAlarmMinutesBefore: 15,
        ),
      );
      expect(
        plan.where((e) => e.isPreAlert && e.prayerName == 'Fajr'),
        isEmpty,
      );
      expect(
        plan.where(
          (e) => !e.isPreAlert && !e.isFajrAlarm && e.prayerName == 'Fajr',
        ),
        hasLength(1),
      );
      expect(plan.where((e) => e.isPreAlert), hasLength(5));
    });

    test('alarm 10m before suppresses nothing', () {
      final plan = NotificationService.planNotifications(
        [day(base)],
        now,
        policy: policy,
        soundSettings: const AdhanSoundSettings(
          fajrAlarmEnabled: true,
          fajrAlarmMinutesBefore: 10,
        ),
      );
      expect(plan, hasLength(13)); // 6 at + 6 pre + 1 alarm
    });
  });

  group('signature churn', () {
    PlannedNotification entry(
      String name, {
      bool pre = false,
      bool alarm = false,
    }) => PlannedNotification(
      id: 1,
      prayerName: name,
      dayIndex: 0,
      isPreAlert: pre,
      isFajrAlarm: alarm,
      time: base,
    );
    String sig(
      PlannedNotification e, {
      bool azan = true,
      AdhanSoundSettings s = const AdhanSoundSettings(),
    }) => NotificationService.signatureFor(
      e,
      azanEnabled: azan,
      ianaTimezone: 'Africa/Cairo',
      mode: AndroidScheduleMode.alarmClock,
      soundSettings: s,
    );

    test('Sunrise ignores azan toggle and selected sound', () {
      expect(sig(entry('Sunrise')), sig(entry('Sunrise'), azan: false));
      expect(
        sig(entry('Sunrise')),
        sig(
          entry('Sunrise'),
          s: const AdhanSoundSettings(soundId: 'isha_azan'),
        ),
      );
    });

    test('default is sound only: short call, never full adhan', () {
      // Ahmed 2027-01-02: no selected adhan = each prayer's short
      // call only, even with the azan toggle on.
      for (final name in ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha']) {
        expect(sig(entry(name)), contains('snd=${name.toLowerCase()}_call'));
        expect(sig(entry(name)), sig(entry(name), azan: false));
      }
    });

    test('azan toggle off forces sound only despite selected voice', () {
      const s = AdhanSoundSettings(soundId: 'isha_azan');
      // Toggle ON plays the selected voice; OFF is sound only
      // (short call) — the toggle must actually control sound.
      expect(sig(entry('Dhuhr'), s: s), contains('snd=isha_azan'));
      expect(
        sig(entry('Dhuhr'), azan: false, s: s),
        contains('snd=dhuhr_call'),
      );
      expect(
        sig(entry('Dhuhr'), s: s),
        isNot(sig(entry('Dhuhr'), azan: false, s: s)),
      );
      // But changing the selected sound still recreates.
      expect(
        sig(entry('Dhuhr'), s: s),
        isNot(
          sig(entry('Dhuhr'), s: const AdhanSoundSettings(soundId: 'asr_azan')),
        ),
      );
    });

    test('Fajr alarm ignores at-time sound and azan toggle', () {
      const a = AdhanSoundSettings(fajrAlarmEnabled: true);
      const b = AdhanSoundSettings(
        fajrAlarmEnabled: true,
        soundId: 'isha_azan',
      );
      expect(
        sig(entry('Fajr', alarm: true), s: a),
        sig(entry('Fajr', alarm: true), azan: false, s: b),
      );
    });
  });

  group('preview permission/channel/cancel', () {
    late List<({String method, Object? args})> log;
    late bool enabled;

    setUp(() {
      log = [];
      enabled = true;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            (call) async {
              log.add((method: call.method, args: call.arguments));
              return switch (call.method) {
                'initialize' => true,
                'areNotificationsEnabled' => enabled,
                'requestNotificationsPermission' => enabled,
                _ => null,
              };
            },
          );
      NotificationService.instance.resetForTesting();
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            null,
          );
      NotificationService.instance.resetForTesting();
    });

    test('dedicated preview channel, cancel stops it, id managed', () async {
      final sound = kAdhanSounds.first;
      expect(
        await NotificationService.instance.previewAdhanSound(sound),
        isTrue,
      );
      final show = log.where((e) => e.method == 'show').single;
      expect(show.args.toString(), contains(sound.previewChannelId));
      expect(show.args.toString(), isNot(contains(sound.fajrAlarmChannelId)));
      expect(
        NotificationService.isManagedNotificationId(
          NotificationService.previewNotificationId,
        ),
        isTrue,
      );
      await NotificationService.instance.cancelPreview();
      expect(
        log.where((e) => e.method == 'cancel').last.args.toString(),
        contains('${NotificationService.previewNotificationId}'),
      );
    });

    test('permission denied: returns false, never shows', () async {
      enabled = false;
      SharedPreferences.setMockInitialValues({
        'notif_permission_requested': true,
      });
      expect(
        await NotificationService.instance.previewAdhanSound(
          kAdhanSounds.first,
        ),
        isFalse,
      );
      expect(log.where((e) => e.method == 'show'), isEmpty);
    });
  });

  group('widget tomorrow + publish race', () {
    test('isTomorrow after Isha, not before Fajr', () {
      final payload = HomeWidgetService.buildPayload(
        [day(base), day(base.add(const Duration(days: 1)))],
        languageCode: 'en',
        ianaTimezone: 'Africa/Cairo',
        updatedAt: base,
      )!;
      int ms(DateTime d) => d.millisecondsSinceEpoch;
      final tomorrowFajr = ms(base.add(const Duration(days: 1)));
      // After today's Isha (base+14h) -> tomorrow.
      expect(
        HomeWidgetService.isTomorrow(
          payload,
          tomorrowFajr,
          ms(base.add(const Duration(hours: 15))),
        ),
        isTrue,
      );
      // Before today's Fajr -> today's Fajr is not tomorrow.
      expect(
        HomeWidgetService.isTomorrow(
          payload,
          ms(base),
          ms(base.subtract(const Duration(hours: 5))),
        ),
        isFalse,
      );
      // Midday today -> tomorrow Fajr is tomorrow.
      expect(
        HomeWidgetService.isTomorrow(
          payload,
          tomorrowFajr,
          ms(base.add(const Duration(hours: 8))),
        ),
        isTrue,
      );
      final kt = File(
        'android/app/src/main/kotlin/com/masjedy/app/widgets/PrayerWidgetProviders.kt',
      ).readAsStringSync();
      expect(kt, contains('isTomorrow'));
      final swift = File(
        'ios/PrayerWidget/MasjedyWidget.swift',
      ).readAsStringSync();
      expect(swift, contains('isTomorrow'));
    });

    test('clear invalidates a queued publish', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final publish = HomeWidgetService.publish(
        [day(base)],
        languageCode: 'en',
        ianaTimezone: null,
        prefsOverride: prefs,
        channelOverride: (_, _) async {},
      );
      final clear = HomeWidgetService.clear(
        prefsOverride: prefs,
        channelOverride: (_, _) async {},
      );
      await Future.wait([publish, clear]);
      expect(prefs.getString(HomeWidgetService.payloadKey), isNull);
    });
  });

  test('keep.xml keeps notification logo + exactly the 21 sounds', () {
    final keep = File(
      'android/app/src/main/res/raw/keep.xml',
    ).readAsStringSync();
    expect(keep, contains('@drawable/notification_logo'));
    final attr = RegExp(r'tools:keep="([^"]+)"').firstMatch(keep)!.group(1)!;
    final raw = attr
        .split(',')
        .where((s) => s.trim().startsWith('@raw/'))
        .map((s) => s.trim().substring(5))
        .toSet();
    expect(raw, hasLength(21));
  });

  test('distance label Arabic unit + bidi isolate', () {
    MosqueModel m(double d) => MosqueModel(
      id: 'x',
      name: 'x',
      address: '',
      distanceMeters: d,
      lat: 0,
      lng: 0,
    );
    expect(m(450).distanceLabelFor(arabic: true), '\u2066450 م\u2069');
    expect(m(1500).distanceLabelFor(arabic: true), '\u20661.5 كم\u2069');
    expect(m(1500).distanceLabel, '1.5 km');
  });

  test('worship editable window: no future, 365-day backfill', () {
    final today = DateTime(2026, 12, 24);
    expect(WorshipStore.isEditableDay(today, today), isTrue);
    expect(WorshipStore.isEditableDay(DateTime(2026, 12, 25), today), isFalse);
    expect(
      WorshipStore.isEditableDay(
        today.subtract(const Duration(days: 364)),
        today,
      ),
      isTrue,
    );
    expect(
      WorshipStore.isEditableDay(
        today.subtract(const Duration(days: 365)),
        today,
      ),
      isFalse,
    );
  });

  testWidgets('nav semantics + tablet width + worship backfill', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 1366);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('ar')],
        path: 'assets/translations',
        fallbackLocale: const Locale('en'),
        startLocale: const Locale('en'),
        child: Builder(
          builder: (context) => ScreenUtilInit(
            designSize: const Size(390, 911),
            builder: (_, _) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              home: Scaffold(
                body: TabletWidth(
                  child: WorshipScreen(
                    now: DateTime(2026, 12, 24, 10),
                    initialData: {
                      '2026-12-23': {'fajr'},
                    },
                  ),
                ),
                bottomNavigationBar: GlassNavBar(
                  currentIndex: 0,
                  onTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Tablet cap: content narrower than the 1024dp screen.
    expect(
      tester.getSize(find.byType(WorshipScreen)).width,
      lessThanOrEqualTo(840),
    );
    // Nav items are labelled buttons with selected state.
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('Home|الرئيسية')), findsWidgets);
    semantics.dispose();
    // Backfill: go to yesterday, Fajr is ticked there.
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pump();
    expect(find.textContaining('2026-12-23'), findsOneWidget);
    final fajrTile = tester.widget<CheckboxListTile>(
      find.byType(CheckboxListTile).first,
    );
    expect(fajrTile.value, isTrue);
    // Future guard: next-day from today is disabled.
    await tester.tap(find.byTooltip('Next day'));
    await tester.pump();
    final nextBtn = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('Next day'),
        matching: find.byType(IconButton),
      ),
    );
    expect(nextBtn.onPressed, isNull);
  });
}

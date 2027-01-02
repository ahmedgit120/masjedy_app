import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:mosques_app/features/more/views/prayer_settings_screen.dart';
import 'package:mosques_app/features/mushaf/recitation/mushaf_recitation_card.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';
import 'package:mosques_app/features/onboarding/views/onboarding_screen.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Responsive/clipping audit (2026-12-29): every main screen at
// 320/360/390/430dp widths, Arabic + English where text length
// differs, no overflow exceptions, bottom content clears the
// floating nav / system inset, Wednesday never wraps, lock-theme
// Andalus card is centred, onboarding has no void gap.
// Captures are golden renders (not a real device), written to
// ~/workspace/your_files/responsive-2026-12-29/.

const _sizes = <String, Size>{
  '320': Size(320, 568),
  '360': Size(360, 800),
  '390': Size(390, 844),
  '430': Size(430, 932),
};

const _cairo = PrayerLocationSnapshot(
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AdhkarDataset dataset;
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
    dataset = AdhkarRepository.parse(File(kAdhkarAssetPath).readAsStringSync());
  });

  final boundaryKey = GlobalKey();

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    Size size, {
    Locale locale = const Locale('ar'),
    double textScale = 1,
    double bottomInset = 0,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    // EasyLocalization persists locale; seed it so ar/en pumps
    // in one file really switch language.
    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('locale', locale.languageCode);
    });
    tester.view.padding = FakeViewPadding(bottom: bottomInset * 2);
    tester.view.viewPadding = FakeViewPadding(bottom: bottomInset * 2);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        // UniqueKey forces a fresh EasyLocalization state so the
        // ar/en locale actually switches between pumps.
        child: KeyedSubtree(
          key: UniqueKey(),
          child: wrapScreenshot(
            KeyedSubtree(
              key: UniqueKey(),
              child: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: screen,
                ),
              ),
            ),
            locale: locale,
          ),
        ),
      ),
    );
    // EasyLocalization loads async on the first pump of a test;
    // wait until real content (text/scrollable) is on screen.
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      if (i >= 4 &&
          find.byType(Text).evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> capture(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/responsive-2026-12-29/$name.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Future<void> scrollToEnd(WidgetTester tester) async {
    final scrollable = find.byType(Scrollable).first;
    final state = tester.state<ScrollableState>(scrollable);
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Widget homeWithNav() {
    final times = AladhanPrayerTimesModel(
      fajr: '05:12',
      sunrise: '06:43',
      dhuhr: '11:52',
      asr: '14:47',
      maghrib: '17:02',
      isha: '18:24',
      latitude: 30.0444,
      longitude: 31.2357,
      altitude: 0,
      date: DateTime(2026, 12, 29),
      countryCode: 'EG',
      methodName: 'Egyptian General Authority of Survey',
      methodId: 'egypt',
      settingsKey: '',
      ianaTimezone: 'Africa/Cairo',
      source: 'local',
    );
    return BlocProvider(
      create: (_) => TimeFormatCubit()..init(),
      child: Scaffold(
        extendBody: true,
        body: LoadedView(
          prayerTimes: times,
          prayers: times.toHousePrayerModels('العشاء'),
        ),
        bottomNavigationBar: GlassNavBar(currentIndex: 0, onTap: (_) {}),
      ),
    );
  }

  Widget calendar(CalendarTab tab) => CalendarScreen(
    key: UniqueKey(),
    snapshotOverride: _cairo,
    initialToday: DateTime.utc(2026, 12, 23), // a Wednesday
    initialOffset: 0,
    initialTab: tab,
  );

  Widget appLock() => AppLockScreen(
    initialSettings: const AppLockSettings(
      enabled: true,
      durationMinutes: 15,
      selectedPackages: {'com.instagram.android'},
    ),
    initialStatus: const AppLockStatus(
      platform: 'android',
      usageAccess: true,
      overlay: true,
      selectedCount: 1,
    ),
    service: AppLockService(),
    onSave: (_) async {},
  );

  Map<String, Widget Function()> screens() => {
    'home-nav': homeWithNav,
    'more': () => const MoreScreen(),
    'calendar': () => calendar(CalendarTab.calendar),
    'month-times': () => calendar(CalendarTab.monthTimes),
    'prayer-settings': () => const PrayerSettingsScreen(),
    'adhkar': () => AdhkarScreen(dataset: dataset),
    'mushaf': () =>
        const MushafScreen(initialBookmarks: [], initialKhatmahFurthest: 0),
    'recitations': () => RecitationsScreen(
      previewPlayer: true,
      initialTracks: [
        for (final s in [2, 36, 114])
          RecitationTrack(
            reciter: defaultReciters.first,
            surah: s,
            url: 'https://example.invalid/$s.mp3',
            durationMs: 7540000,
          ),
      ],
    ),
    'onboarding': () => const OnboardingScreen(),
    'app-lock': appLock,
  };

  testWidgets('all screens: no overflow at 320/360/390/430 (ar+en)', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final locale in [const Locale('ar'), const Locale('en')]) {
      for (final size in _sizes.entries) {
        for (final screen in screens().entries) {
          await pump(tester, screen.value(), size.value, locale: locale);
          expect(
            tester.takeException(),
            isNull,
            reason: '${screen.key} ${locale.languageCode} @${size.key}',
          );
          // Bottom of scrollable content must also render clean.
          if (find.byType(Scrollable).evaluate().isNotEmpty) {
            await scrollToEnd(tester);
            expect(
              tester.takeException(),
              isNull,
              reason:
                  '${screen.key} bottom ${locale.languageCode} @${size.key}',
            );
          }
        }
      }
    }
    // Large text on the narrowest width.
    for (final screen in screens().entries) {
      await pump(tester, screen.value(), _sizes['320']!, textScale: 1.3);
      expect(
        tester.takeException(),
        isNull,
        reason: '${screen.key} @320 textScale 1.3',
      );
    }

    // ── Geometry assertions (same test: EasyLocalization does
    // not reliably reload in a second testWidgets in one file).

    // Home bottom rows clear the floating nav on a short screen,
    // even with a 34dp system bottom inset.
    await pump(tester, homeWithNav(), _sizes['320']!, bottomInset: 34);
    // New Home is a fixed no-scroll canvas: nothing to scroll.
    if (find.byType(Scrollable).evaluate().isNotEmpty) {
      await scrollToEnd(tester);
    }
    final navTop = tester.getRect(find.byType(GlassNavBar)).top;
    // New Home (2027-01-02) has no PrayerScheduleSection; the
    // bottom-most content is the worship-tracking rich card.
    final scheduleBottom = tester.getRect(find.text('متابعة العبادة')).bottom;
    expect(scheduleBottom, lessThanOrEqualTo(navTop));
    // Nav labels are 12sp (was 10).
    final labelStyle = tester
        .widget<AnimatedDefaultTextStyle>(
          find
              .ancestor(
                of: find.text('الرئيسية'),
                matching: find.byType(AnimatedDefaultTextStyle),
              )
              .first,
        )
        .style;
    expect(labelStyle.fontSize, 12);
    await capture(tester, 'home-nav-320-bottom');

    // Wednesday header + month-table weekday: one line, no wrap.
    await pump(tester, calendar(CalendarTab.calendar), _sizes['320']!);
    final wed = tester.getSize(find.text('الأربعاء').first);
    expect(wed.height, lessThan(28), reason: 'Wednesday header wrapped');
    await capture(tester, 'calendar-320');
    await pump(tester, calendar(CalendarTab.monthTimes), _sizes['320']!);
    for (final e in find.text('الأربعاء').evaluate()) {
      expect(tester.getSize(find.byWidget(e.widget)).height, lessThan(28));
    }
    await capture(tester, 'month-times-320');
    await pump(
      tester,
      calendar(CalendarTab.monthTimes),
      _sizes['320']!,
      locale: const Locale('en'),
    );
    await capture(tester, 'month-times-320-en');
    await tester.scrollUntilVisible(
      find.text('Wednesday').first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Wednesday'), findsWidgets);

    // Andalus (9th theme) centred on its row; cards not clipped.
    await pump(tester, appLock(), _sizes['390']!);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('app-lock-theme-andalus')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final andalus = tester.getRect(
      find.byKey(const ValueKey('app-lock-theme-andalus')),
    );
    expect((andalus.center.dx - 195).abs(), lessThan(2));
    expect(tester.takeException(), isNull);
    await capture(tester, 'app-lock-themes-390');

    // Onboarding: no void between selectors and actions on tall.
    await pump(tester, const OnboardingScreen(), _sizes['430']!);
    final cityBottom = tester.getRect(find.text('اختر المدينة')).bottom;
    final startTop = tester.getRect(find.text('ابدأ الآن')).top;
    expect(startTop - cityBottom, lessThan(180));
    await capture(tester, 'onboarding-430');
    await pump(tester, const OnboardingScreen(), _sizes['320']!);
    await capture(tester, 'onboarding-320');

    // Mushaf Play-surah button stacks (never truncates) at 320.
    await pump(
      tester,
      const Scaffold(body: MushafRecitationCard(surah: 114)),
      _sizes['320']!,
    );
    expect(tester.takeException(), isNull);
    await capture(tester, 'mushaf-play-sura-320');

    // Evidence captures at the remaining widths.
    await pump(tester, calendar(CalendarTab.calendar), _sizes['360']!);
    await capture(tester, 'calendar-360');
    await pump(tester, calendar(CalendarTab.calendar), _sizes['430']!);
    await capture(tester, 'calendar-430');
    await pump(tester, const PrayerSettingsScreen(), _sizes['320']!);
    await scrollToEnd(tester);
    await capture(tester, 'prayer-settings-320-bottom');
    await pump(tester, AdhkarScreen(dataset: dataset), _sizes['320']!);
    await scrollToEnd(tester);
    await capture(tester, 'adhkar-320-bottom');
    await pump(tester, screens()['recitations']!(), _sizes['320']!);
    await capture(tester, 'recitations-320');
    await pump(tester, const MoreScreen(), _sizes['320']!);
    await scrollToEnd(tester);
    await capture(tester, 'more-320-bottom');
  });
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/features/app_lock/app_lock_shield_screen.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_cubit.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:mosques_app/features/worship_hub/worship_hub_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// UI reorg (Ahmed 2027-01-02): Worship tab hub, More = settings
// only, simple Apple-template shield on Android, home fixed
// no-scroll canvas. Captures are golden renders (not a real
// device) in ~/workspace/your_files/masjedy-ui-reorg-2027-01-02/.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
  });

  final boundaryKey = GlobalKey();

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    Size size, {
    Locale locale = const Locale('ar'),
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('locale', locale.languageCode);
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: KeyedSubtree(
          key: UniqueKey(),
          child: wrapScreenshot(
            BlocProvider(
              create: (_) => ThemeCubit(),
              child: KeyedSubtree(key: UniqueKey(), child: screen),
            ),
            locale: locale,
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      if (i >= 4 && find.byType(Text).evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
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
        '/home/hatch/workspace/your_files/masjedy-ui-reorg-2027-01-02/$name.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Widget withNav(Widget body, int index) => Scaffold(
    extendBody: true,
    body: body,
    bottomNavigationBar: GlassNavBar(currentIndex: index, onTap: (_) {}),
  );

  Widget home() {
    final times = AladhanPrayerTimesModel(
      fajr: '05:17',
      sunrise: '06:42',
      dhuhr: '11:52',
      asr: '14:47',
      maghrib: '17:01',
      isha: '18:24',
      latitude: 29.3759,
      longitude: 47.9774,
      altitude: 0,
      date: DateTime(2027, 1, 2),
      countryCode: 'KW',
      methodName: 'Kuwait',
      methodId: 'kuwait',
      settingsKey: '',
      ianaTimezone: 'Asia/Kuwait',
      source: 'local',
    );
    return BlocProvider(
      create: (_) => TimeFormatCubit()..init(),
      child: withNav(
        LoadedView(
          prayerTimes: times,
          prayers: times.toHousePrayerModels('العشاء'),
        ),
        0,
      ),
    );
  }

  test('bottom nav has 5 tabs incl. Worship', () {
    final cubit = BottomNavCubit();
    cubit.changeTab(2);
    expect(cubit.currentIndex, 2);
    cubit.changeTab(4);
    expect(cubit.currentIndex, 4);
    cubit.changeTab(5);
    expect(cubit.currentIndex, 4);
  });

  test('Android shield is the simple Apple template, like iOS', () {
    final kt = File(
      'android/app/src/main/kotlin/com/masjedy/app/applock/AppLock.kt',
    ).readAsStringSync();
    expect(kt, isNot(contains('ShieldMosqueLineView')));
    expect(kt, isNot(contains('#030B18'))); // no gradient
    expect(kt, isNot(contains('#1B2739'))); // Close has no fill
    expect(kt, contains('"#00000000"')); // plain-text Close
    expect(kt, contains('dp(120)')); // plain logo, no box
    final dart = File(
      'lib/features/app_lock/app_lock_shield_screen.dart',
    ).readAsStringSync();
    expect(dart, isNot(contains('LinearGradient')));
    expect(dart, isNot(contains('CustomPaint')));
    expect(dart, contains('TextButton')); // plain-text Close
  });

  testWidgets('hub / more / home / shield screenshots + assertions',
      (tester) async {
    // Worship hub: all 8 features as cards, 5-tab nav.
    await pump(
      tester,
      withNav(WorshipHubScreen(seasonalNow: DateTime(2027, 1, 2)), 2),
      const Size(390, 844),
    );
    for (final t in ['المصحف', 'الأذكار', 'السبحة', 'القبلة']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('العبادة'), findsWidgets);
    await capture(tester, 'worship-hub-ar-390');
    await pump(
      tester,
      withNav(WorshipHubScreen(seasonalNow: DateTime(2027, 1, 2)), 2),
      const Size(320, 568),
    );
    await capture(tester, 'worship-hub-ar-320');
    await pump(
      tester,
      withNav(WorshipHubScreen(seasonalNow: DateTime(2027, 1, 2)), 2),
      const Size(390, 844),
      locale: const Locale('en'),
    );
    expect(find.text('Worship'), findsWidgets);
    await capture(tester, 'worship-hub-en-390');

    // More: settings only — no worship rows, licenses muted at
    // the end, dedication exact at the bottom.
    await pump(
      tester,
      withNav(MoreScreen(seasonalNow: DateTime(2027, 1, 2)), 4),
      const Size(390, 844),
    );
    expect(find.text('المصحف'), findsNothing);
    expect(find.text('الأذكار'), findsNothing);
    expect(find.text('صوت الأذان'), findsOneWidget);
    await capture(tester, 'more-ar-390');
    final scrollable = find.byType(Scrollable).first;
    final state = tester.state<ScrollableState>(scrollable);
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('التصاريح'), findsOneWidget);
    expect(
      find.text(
        'من أحمد علاء إلى أمه المغفور لها بإذن الله فاطمة أنور خليل، '
        'رحمها الله وغفر لها وجعل هذا العمل صدقة جارية في ميزان حسناتها.',
      ),
      findsOneWidget,
    );
    await capture(tester, 'more-ar-390-bottom');
    await pump(
      tester,
      withNav(MoreScreen(seasonalNow: DateTime(2027, 1, 2)), 4),
      const Size(390, 844),
      locale: const Locale('en'),
    );
    await capture(tester, 'more-en-390');

    // Home: fixed canvas, no scrollable, fits 320/390/large.
    for (final (name, size) in [
      ('home-ar-320', const Size(320, 568)),
      ('home-ar-390', const Size(390, 844)),
      ('home-ar-large', const Size(430, 932)),
    ]) {
      await pump(tester, home(), size);
      expect(find.byType(Scrollable), findsNothing, reason: name);
      expect(find.byType(FittedBox), findsWidgets, reason: name);
      final navTop = tester.getRect(find.byType(GlassNavBar)).top;
      expect(
        tester.getRect(find.byType(FittedBox).first).bottom,
        lessThanOrEqualTo(navTop + 1),
        reason: name,
      );
      await capture(tester, name);
    }

    // Shield: simple template, AR + EN (Android == iOS design).
    await pump(
      tester,
      const AppLockShieldScreen(),
      const Size(390, 844),
    );
    expect(find.text('دخول'), findsOneWidget);
    expect(find.text('إغلاق'), findsOneWidget);
    await capture(tester, 'shield-simple-ar-390');
    await pump(
      tester,
      const AppLockShieldScreen(),
      const Size(390, 844),
      locale: const Locale('en'),
    );
    expect(find.text('Enter'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    await capture(tester, 'shield-simple-en-390');
  });
}

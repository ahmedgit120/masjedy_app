import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Home reference redesign (Ahmed 2027-01-02): screenshot for his
// approval + no-scroll/fit assertions + iOS-only Liquid Glass nav.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
  });

  final boundaryKey = GlobalKey();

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
      child: Scaffold(
        extendBody: true,
        backgroundColor: const Color(0xFF050D1D),
        body: LoadedView(
          prayerTimes: times,
          prayers: times.toHousePrayerModels('العشاء'),
          // 01:00 Kuwait: current = Isha, next = Fajr (like Ahmed's
          // screenshot time of night).
          nowOverride: DateTime(2027, 1, 2, 1, 0, 7),
        ),
        bottomNavigationBar: GlassNavBar(currentIndex: 0, onTap: (_) {}),
      ),
    );
  }

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('locale', 'ar');
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: KeyedSubtree(
          key: UniqueKey(),
          child: wrapScreenshot(home(), locale: const Locale('ar')),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      if (i >= 3 && find.text('مسجدي').evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  }

  testWidgets('home reference: no scroll, fits, screenshot', (tester) async {
    await pump(tester, const Size(390, 844));
    expect(find.byType(Scrollable), findsNothing);
    for (final t in [
      'السلام عليكم',
      'مسجدي',
      'الصلاة الحالية',
      'العشاء',
      'مضى من الوقت',
      // Isha 18:24 -> 01:00:07 next day.
      '06:36:07',
      'الحالية',
      'القبلة',
      'القرآن الكريم',
      'الأذكار',
      'التقويم الهجري',
      'المزيد',
      'الرئيسية',
      'أذكار المساء',
      'أمسينا وأمسى الملك لله',
      'متابعة العبادة',
    ]) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    final navTop = tester.getRect(find.byType(GlassNavBar)).top;
    expect(
      tester.getRect(find.byType(FittedBox).first).bottom,
      lessThanOrEqualTo(navTop + 1),
    );
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/masjedy-home-reference-2027-01-02/home-ar-390.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });

    // Small + large phones: same fixed canvas, no scroll/overflow.
    for (final size in [const Size(320, 568), const Size(430, 932)]) {
      await pump(tester, size);
      expect(find.byType(Scrollable), findsNothing, reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });

  test('Liquid Glass nav is iOS-only', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(GlassNavBar.isLiquidGlass, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(GlassNavBar.isLiquidGlass, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}

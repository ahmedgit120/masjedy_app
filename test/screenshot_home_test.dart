import 'package:easy_localization/easy_localization.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_countdown_logic.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';

import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Home screenshot (golden rendering, not a real device).
// Run: flutter test --update-goldens test/screenshot_home_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // The countdown card resolves "now" at the prayer location and
    // silently falls back to device time without the tz database;
    // initialise it so the screenshot shows location time, as the
    // real app does at startup.
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });

  testWidgets('home screenshot', (tester) async {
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
      date: DateTime.now(),
      countryCode: 'EG',
      methodName: 'Egyptian General Authority of Survey',
      methodId: 'egypt',
      settingsKey: '',
      ianaTimezone: 'Africa/Cairo',
      source: 'local',
    );
    // Highlight must match the countdown card's current prayer, both
    // derived from "now" at the prayer location. Hardcoding a prayer
    // here previously produced a screenshot whose highlighted row
    // (Maghrib) disagreed with the current prayer (Isha).
    const nameKeys = ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha'];
    final snap = computePrayerCountdown(
      times: [
        times.fajr,
        times.sunrise,
        times.dhuhr,
        times.asr,
        times.maghrib,
        times.isha,
      ],
      now: TimezoneResolver.nowAt(times.ianaTimezone),
    );
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      wrapScreenshot(
        RepaintBoundary(
          key: boundaryKey,
          child: BlocProvider(
            create: (_) => TimeFormatCubit()..init(),
            child: Builder(
              builder: (context) => Scaffold(
                backgroundColor: AppColor.primaryColor,
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  title: Text(
                    'app_title'.tr(),
                    style: const TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      color: AppColor.appBarTextColor,
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  centerTitle: true,
                  backgroundColor: AppColor.appBarColor,
                  scrolledUnderElevation: 0,
                ),
                // Built inside Builder so .tr() runs after localization
                // loads; the highlighted row is asserted to be exactly
                // the countdown's current prayer.
                body: Builder(
                  builder: (context) {
                    final prayers = times.toHousePrayerModels(
                      nameKeys[snap.currentIndex].tr(),
                    );
                    expect(
                      prayers.where((p) => p.isHighlighted).single.name,
                      nameKeys[snap.currentIndex].tr(),
                    );
                    return LoadedView(prayerTimes: times, prayers: prayers);
                  },
                ),
                extendBody: true,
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
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    // Countdown depends on the current time, so this writes the PNG
    // directly instead of asserting a golden that changes every minute.
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('/home/hatch/workspace/your_files/masjedy-home.png');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

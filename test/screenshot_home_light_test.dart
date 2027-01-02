import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });
  testWidgets('home light screenshot', (tester) async {
    AppColor.isDark = false;
    addTearDown(() => AppColor.isDark = true);
    SharedPreferences.setMockInitialValues({'locale': 'ar'});
    final key = GlobalKey();
    final times = AladhanPrayerTimesModel(
      fajr: '05:17', sunrise: '06:42', dhuhr: '11:52', asr: '14:47',
      maghrib: '17:01', isha: '18:24', latitude: 29.3759,
      longitude: 47.9774, date: DateTime(2027, 1, 2), countryCode: 'KW',
      methodName: 'Kuwait', methodId: 'kuwait', settingsKey: '',
      ianaTimezone: 'Asia/Kuwait', source: 'local',
    );
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: wrapScreenshot(
        BlocProvider(
          create: (_) => TimeFormatCubit()..init(),
          child: Scaffold(
            extendBody: true,
            backgroundColor: const Color(0xFFF7F0DE),
            body: LoadedView(
              prayerTimes: times,
              prayers: times.toHousePrayerModels('العشاء'),
              nowOverride: DateTime(2027, 1, 2, 1, 0, 7),
            ),
            bottomNavigationBar: GlassNavBar(currentIndex: 0, onTap: (_) {}),
          ),
        ),
        locale: const Locale('ar'),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 150));
      if (i >= 3 && find.text('مسجدي').evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable), findsNothing);
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('/home/hatch/workspace/your_files/masjedy-home-reference-2027-01-02/home-light-ar-390.png');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

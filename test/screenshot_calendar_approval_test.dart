import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: Hijri calendar next in approval sequence,
// dark + light renders (not a real device).
const _kuwait = PrayerLocationSnapshot(
  latitude: 29.3759,
  longitude: 47.9774,
  countryCode: 'KW',
  ianaTimezone: 'Asia/Kuwait',
  cityNameEn: 'Kuwait City',
  cityNameAr: 'مدينة الكويت',
  countryNameEn: 'Kuwait',
  countryNameAr: 'الكويت',
  isManual: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shot(
    WidgetTester tester, {
    required bool dark,
    required String file,
  }) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        CalendarScreen(
          snapshotOverride: _kuwait,
          initialToday: DateTime.utc(2027, 1, 2),
          initialOffset: 0,
        ),
        locale: const Locale('ar'),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const ValueKey('calendar-today-hero')), findsOneWidget);
    expect(find.textContaining('رجب 1448'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-calendar-approval-2027-01-02/$file',
      ),
    );
  }

  testWidgets('calendar dark screenshot', (tester) async {
    await shot(tester, dark: true, file: 'calendar-ar-390.png');
  });

  testWidgets('calendar light screenshot', (tester) async {
    await shot(tester, dark: false, file: 'calendar-light-ar-390.png');
  });
}

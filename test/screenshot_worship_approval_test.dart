import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/worship/worship_store.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: worship tracking,
// prayers -> adhkar -> Quran. Each capture in its own invocation.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> shot(WidgetTester tester, {required bool dark}) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final now = DateTime(2027, 1, 2, 12);
    await tester.pumpWidget(
      wrapScreenshot(
        WorshipScreen(
          now: now,
          initialData: {
            worshipDayKey(now): {'fajr', 'dhuhr', 'morning_adhkar'},
          },
        ),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('الصلوات الخمس'), findsOneWidget);
    expect(find.text('الأذكار'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        dark
            ? 'goldens/masjedy-worship-dark.png'
            : 'goldens/masjedy-worship-light.png',
      ),
    );
  }

  testWidgets('worship dark approval', (tester) async {
    await shot(tester, dark: true);
  });
  testWidgets('worship light approval', (tester) async {
    await shot(tester, dark: false);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/seasonal/views/seasonal_screen.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: Ramadan/Friday/Kahf hub,
// dark + light. Each capture must run in its own invocation
// (second capture in one run renders transparent in this harness).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(setUpScreenshotHarness);

  Future<void> shot(WidgetTester tester, {required bool dark}) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        // Friday in Ramadan: all three cards in their live state.
        SeasonalScreen(now: DateTime(2026, 2, 20, 10), hijriOffset: 0),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('رمضان'), findsOneWidget);
    expect(find.text('يوم الجمعة'), findsOneWidget);
    expect(find.text('سورة الكهف'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        dark
            ? 'goldens/masjedy-seasonal-dark.png'
            : 'goldens/masjedy-seasonal-light.png',
      ),
    );
  }

  testWidgets('seasonal dark approval', (tester) async {
    await shot(tester, dark: true);
  });
  testWidgets('seasonal light approval', (tester) async {
    await shot(tester, dark: false);
  });
}

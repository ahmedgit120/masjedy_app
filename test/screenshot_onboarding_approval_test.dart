import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/onboarding/views/onboarding_screen.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: last approval screen — onboarding complete,
// dark + light, main + country picker + city picker.
// Each capture in its own invocation (harness transparency issue).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> pump(WidgetTester tester, {required bool dark}) async {
    AppColor.isDark = dark;
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        const OnboardingScreen(),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pickKuwait(WidgetTester tester) async {
    await tester.tap(find.text('اختر الدولة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'الكويت');
    await tester.pumpAndSettle();
    await tester.tap(find.text('الكويت').last);
    await tester.pumpAndSettle();
  }

  testWidgets('onboarding dark approval', (tester) async {
    await pump(tester, dark: true);
    expect(find.byKey(const ValueKey('onboarding-welcome-hero')), findsOneWidget);
    expect(find.text('مسجدي'), findsWidgets);
    expect(find.text('ابدأ الآن'), findsOneWidget);
    expect(find.text('استخدم موقعي الحالي'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-onboarding-dark.png'),
    );
  });
  testWidgets('onboarding light approval', (tester) async {
    await pump(tester, dark: false);
    expect(find.byKey(const ValueKey('onboarding-welcome-hero')), findsOneWidget);
    expect(find.text('ابدأ الآن'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-onboarding-light.png'),
    );
  });
  testWidgets('onboarding country dark approval', (tester) async {
    await pump(tester, dark: true);
    await tester.tap(find.text('اختر الدولة'));
    await tester.pumpAndSettle();
    expect(find.text('اختر الدولة'), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-onboarding-country-dark.png'),
    );
  });
  testWidgets('onboarding country light approval', (tester) async {
    await pump(tester, dark: false);
    await tester.tap(find.text('اختر الدولة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-onboarding-country-light.png'),
    );
  });
  testWidgets('onboarding city dark approval', (tester) async {
    await pump(tester, dark: true);
    await pickKuwait(tester);
    await tester.tap(find.text('اختر المدينة'));
    await tester.pumpAndSettle();
    expect(find.text('اختر المدينة'), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-onboarding-city-dark.png'),
    );
  });
  testWidgets('onboarding city light approval', (tester) async {
    await pump(tester, dark: false);
    await pickKuwait(tester);
    await tester.tap(find.text('اختر المدينة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-onboarding-city-light.png'),
    );
  });
}

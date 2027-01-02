import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/more/views/about_us_screen.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';
import 'package:mosques_app/features/more/views/privacy_policy_screen.dart';
import 'package:mosques_app/features/more/views/support_center_screen.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: support/about/privacy/licenses,
// dark. Each capture in its own invocation.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String golden,
    String expectText, {
    bool dark = true,
    bool scrollToBottom = false,
  }) async {
    AppColor.isDark = dark;
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        child,
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (scrollToBottom) {
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1400),
      );
      await tester.pumpAndSettle();
    }
    expect(find.textContaining(expectText), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  }

  testWidgets('support dark approval', (tester) async {
    await shot(
      tester,
      const SupportCenterScreen(),
      'goldens/masjedy-support-dark.png',
      'مركز الدعم',
    );
    expect(find.textContaining('ahmedalaa10204@gmail.com'), findsWidgets);
    expect(
      find.byKey(const ValueKey('support-hero-icon-option-3')),
      findsOneWidget,
    );
  });
  testWidgets('support light approval', (tester) async {
    await shot(
      tester,
      const SupportCenterScreen(),
      'goldens/masjedy-support-light.png',
      'مركز الدعم',
      dark: false,
    );
    expect(
      find.byKey(const ValueKey('support-hero-icon-option-3')),
      findsOneWidget,
    );
  });
  testWidgets('support dark bottom approval', (tester) async {
    await shot(
      tester,
      const SupportCenterScreen(),
      'goldens/masjedy-support-dark-bottom.png',
      'شكرًا إنك بتستخدم مسجدي',
      scrollToBottom: true,
    );
  });
  testWidgets('support light bottom approval', (tester) async {
    await shot(
      tester,
      const SupportCenterScreen(),
      'goldens/masjedy-support-light-bottom.png',
      'شكرًا إنك بتستخدم مسجدي',
      dark: false,
      scrollToBottom: true,
    );
  });
  testWidgets('about dark approval', (tester) async {
    await shot(
      tester,
      const AboutUsScreen(),
      'goldens/masjedy-about-dark.png',
      'عن مسجدي',
    );
  });
  testWidgets('privacy dark approval', (tester) async {
    await shot(
      tester,
      const PrivacyPolicyScreen(),
      'goldens/masjedy-privacy-dark.png',
      'سياسة الخصوصية',
    );
  });
  testWidgets('licenses dark approval', (tester) async {
    await shot(
      tester,
      const LicensesScreen(),
      'goldens/masjedy-licenses-dark.png',
      'التصاريح',
    );
  });
}

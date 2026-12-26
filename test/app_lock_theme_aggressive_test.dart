import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/app_lock/app_lock_theme_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Separate file on purpose: EasyLocalization locale state leaks
// between testWidgets in one file (a previous English test makes
// later Arabic tests render blank), so locale-switching app-lock
// tests are isolated per file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('aggressive: every theme renders small, large, ar, en', (
    tester,
  ) async {
    for (final locale in [const Locale('ar'), const Locale('en')]) {
      for (final theme in [...kAppLockThemes, 'unknown-theme']) {
        for (final size in [const Size(150, 260), const Size(320, 568)]) {
          tester.view.physicalSize = size * 2;
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            wrapScreenshot(
              MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: AppLockThemePreview(
                  theme: theme,
                  compact: size.width < 200,
                ),
              ),
              locale: locale,
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            tester.takeException(),
            isNull,
            reason: '$theme $locale $size',
          );
          // Emergency TEXT on EVERY theme (Ahmed 2026-12-26).
          // Key-based: EasyLocalization may keep the previous
          // locale's strings when switching inside one test.
          expect(
            find.byKey(const ValueKey('app-lock-emergency-text')),
            findsOneWidget,
            reason: 'emergency $theme $locale $size',
          );
          if (theme == 'tasbih') {
            // Lock tasbih is 3 only, never 33.
            expect(find.textContaining('×3'), findsOneWidget);
            expect(find.textContaining('33'), findsNothing);
          }
        }
      }
    }
  });
}

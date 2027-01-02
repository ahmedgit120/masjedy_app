import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/zakat/zakat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: zakat calculator, dark + light screenshots.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'zakat_cash': '5000',
      'zakat_gold_grams': '100',
      'zakat_gold_price': '20',
    }),
  );

  Future<void> shot(
    WidgetTester tester, {
    required bool dark,
    required String file,
    bool scrollToBottom = false,
  }) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        const ZakatScreen(),
        locale: const Locale('ar'),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    if (scrollToBottom) {
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }
    // Ahmed: the screen opens completely empty — no prefilled 100.
    expect(find.text('حاسبة الزكاة'), findsOneWidget);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller?.text, isEmpty);
    }
    expect(find.text('100'), findsNothing);
    if (!scrollToBottom) expect(find.text('0'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../your_files/masjedy-zakat-2027-01-02/$file'),
    );
  }

  testWidgets('zakat dark screenshot', (tester) async {
    await shot(tester, dark: true, file: 'zakat-dark-ar-390.png');
  });

  testWidgets('zakat dark bottom screenshot', (tester) async {
    await shot(
      tester,
      dark: true,
      file: 'zakat-dark-bottom-ar-390.png',
      scrollToBottom: true,
    );
  });

  testWidgets('zakat light screenshot', (tester) async {
    await shot(tester, dark: false, file: 'zakat-light-ar-390.png');
  });
}

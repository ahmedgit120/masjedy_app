import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/zakat/zakat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: zakat fields may be null / left empty — the
// screen must open clean, show 0 and a helpful hint, never crash
// or show the word "null".
// One sequential testWidgets: EasyLocalization state leaks between
// trees in this harness (same pattern as calendar_widget_test).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('null/empty/partial zakat fields', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    Future<void> scenario(Map<String, Object> prefs, Widget screen) async {
      SharedPreferences.setMockInitialValues(prefs);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        KeyedSubtree(key: UniqueKey(), child: wrapScreenshot(screen)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('null'), findsNothing);
    }

    // All fields empty: opens at zero and asks for the gram price.
    await scenario({}, const ZakatScreen());
    expect(find.text('0'), findsWidgets);
    expect(find.text('اكتب سعر الجرام'), findsWidgets);

    // Ahmed: opening must be completely empty. Even valid values
    // left by an older version (including gold = 100) are ignored.
    await scenario({
      'zakat_cash': '5000',
      'zakat_trade': '3000',
      'zakat_debts': '500',
      'zakat_gold_grams': '100',
      'zakat_gold_price': '20',
      'zakat_silver_grams': '500',
      'zakat_silver_price': '1',
      'zakat_basis': 'silver',
    }, const ZakatScreen());
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller?.text, isEmpty);
    }
    expect(find.text('100'), findsNothing);
    expect(find.text('0'), findsWidgets);

    // Stored "null" text and a wrong-type value are also ignored.
    await scenario({
      'zakat_cash': 'null',
      'zakat_gold_grams': 100.0, // wrong type on purpose
      'zakat_basis': 'null',
    }, const ZakatScreen());
    expect(find.text('0'), findsWidgets);

    // Grams typed by the user without a price asks for the price.
    await scenario({}, const ZakatScreen());
    await tester.enterText(find.byType(TextField).at(3), '100');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('اكتب سعر الجرام'), findsWidgets);

    // Clearing a filled field returns the result to zero.
    await scenario({}, const ZakatScreen());
    await tester.enterText(find.byType(TextField).at(0), '10000');
    await tester.enterText(find.byType(TextField).at(4), '20');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('250'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('250'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

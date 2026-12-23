import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';

import 'screenshot_mosque_harness.dart';

// Delete-my-data confirmation screenshot (rendering, not a real device).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('delete my data dialog screenshot', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrapScreenshot(const MoreScreen()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final row = find.text('حذف بياناتي من هذا الجهاز');
    await tester.ensureVisible(row);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('احذف كل شيء'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-delete-my-data.png'),
    );
  });
}

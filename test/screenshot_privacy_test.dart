import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/privacy_policy_screen.dart';

import 'screenshot_mosque_harness.dart';

// Privacy policy screenshot with the approved external-services
// disclosure (rendering, not a real device).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('privacy policy screenshot', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrapScreenshot(const PrivacyPolicyScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('الخدمات الخارجية'), findsOneWidget);
    expect(find.text('حقوقك'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-privacy.png'),
    );
  });
}

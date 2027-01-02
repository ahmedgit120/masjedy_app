import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('recitations approval screenshot', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        RecitationsScreen(
          previewPlayer: true,
          initialNowPlaying: (19, 12),
          initialTracks: RecitationsRepository().tracksFor(
            defaultReciters.first,
          ),
        ),
        locale: const Locale('ar'),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Ahmed 2027-01-02: no now-playing line in the hero card;
    // surah/verse only in the player card under the reciter name.
    expect(find.textContaining('شغال دلوقتي'), findsNothing);
    expect(find.text('مريم · الآية 12'), findsOneWidget);
    expect(find.textContaining('الآية 12'), findsOneWidget);
    expect(find.textContaining('تحميل الكل'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-recitations-approval-2027-01-02/recitations-ar-390.png',
      ),
    );
  });
}

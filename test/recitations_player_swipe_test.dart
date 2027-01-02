import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: swipe down on the player card closes it
// (same as the X); a short drag settles back and stays open.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('swipe down closes player, short drag does not', (
    tester,
  ) async {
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
    expect(find.text('مريم · الآية 12'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);

    // Short drag: settles back, player stays.
    await tester.drag(find.byIcon(Icons.close), const Offset(0, 30));
    await tester.pump();
    expect(find.text('مريم · الآية 12'), findsOneWidget);

    // Swipe down past the threshold: player closes.
    await tester.drag(find.byIcon(Icons.close), const Offset(0, 160));
    await tester.pump();
    expect(find.text('مريم · الآية 12'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

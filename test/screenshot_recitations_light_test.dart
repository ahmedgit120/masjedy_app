import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: recitations screen in light mode (dark stays
// the default theme; this only renders the light palette).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('recitations light screenshot', (tester) async {
    AppColor.isDark = false;
    addTearDown(() => AppColor.isDark = true);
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
        themeBuilder: () => AppTheme.lightTheme,
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(AppColor.isDark, isFalse);
    // No hero now-playing line; player card keeps surah/verse.
    expect(find.textContaining('شغال دلوقتي'), findsNothing);
    expect(find.text('مريم · الآية 12'), findsOneWidget);
    expect(find.textContaining('تحميل الكل'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-recitations-approval-2027-01-02/'
        'recitations-light-ar-390.png',
      ),
    );
  });
}

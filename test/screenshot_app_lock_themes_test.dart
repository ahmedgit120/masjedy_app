import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_theme_preview.dart';
import 'screenshot_mosque_harness.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  testWidgets('lock themes screenshots', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    for (final theme in const [
      'classic','lines','horizon','dua','tasbih','today',
      'mihrab','midnight','andalus',
    ]) {
      await tester.pumpWidget(wrapScreenshot(Scaffold(
        key: ValueKey(theme),
        body: AppLockThemePreview(
          theme: theme, prayer: 'asr', remaining: '12:34', progress: .18,
          prayerTimes: const {
            'fajr':'05:15','dhuhr':'11:48','asr':'14:38',
            'maghrib':'16:56','isha':'18:19',
          },
          onPrayed: () {}, onRemindLater: () {}, onEmergency: () {},
        ),
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Masjedy'), findsOneWidget, reason: theme);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/masjedy-lock-$theme.png'));
    }
  });
}

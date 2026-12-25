import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/adhan_sound_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Screenshots for Ahmed: user-chosen pre-prayer reminder minutes
/// + dedication at bottom of More. Rendering, not a device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('/home/hatch/workspace/your_files/$name');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('reminder minutes Arabic + English', (tester) async {
    for (final (locale, name) in [
      (const Locale('ar'), 'masjedy-reminder-ar.png'),
      (const Locale('en'), 'masjedy-reminder-en.png'),
    ]) {
      SharedPreferences.setMockInitialValues({'pre_alert_minutes_before': 30});
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: wrapScreenshot(
            const AdhanSoundSettingsScreen(),
            locale: locale,
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(ChoiceChip), findsWidgets);
      await capture(tester, key, name);
    }
  });
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/adhan_sound_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Screenshot evidence for Ahmed (Phase 8): adhan sound selection
/// + Fajr alarm settings, Arabic and English, alarm armed so the
/// minutes/sound/full-screen controls and the limits card show.
/// Rendering from code, not a device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => setUpScreenshotHarness());

  Future<void> shoot(WidgetTester tester, Locale locale, String prefix) async {
    SharedPreferences.setMockInitialValues({
      'adhan_sound_id': 'fajr_azan',
      'fajr_alarm_enabled': true,
      'fajr_alarm_minutes_before': 10,
      'fajr_alarm_sound_id': 'fajr_azan',
      'fajr_alarm_full_screen': true,
    });
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(const AdhanSoundSettingsScreen(), locale: locale),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    Future<void> capture(String fileName) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final out = File('/home/hatch/workspace/your_files/$fileName');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await capture('masjedy-phase8-$prefix-top.png');
    // Scroll to the Fajr alarm section + limits card.
    await tester.drag(find.byType(ListView), const Offset(0, -1400));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    // Alarm section + limits card are both in this frame.
    await capture('masjedy-phase8-$prefix-alarm.png');
  }

  testWidgets('phase8 Arabic screenshots', (tester) async {
    await shoot(tester, const Locale('ar'), 'ar');
  });

  testWidgets('phase8 English screenshots', (tester) async {
    await shoot(tester, const Locale('en'), 'en');
  });
}

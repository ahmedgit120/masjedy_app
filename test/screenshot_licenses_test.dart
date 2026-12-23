import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/about_us_screen.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';

import 'screenshot_mosque_harness.dart';

// Open Source Licenses lives inside About only, deliberately off
// the main More list (Ahmed, 2026-12-22). These tests prove there
// is no licenses row in More, that About carries the sole entry,
// and that tapping it reaches the licenses screen; they capture
// More/About/licenses as they now look (rendering from code, not
// a real device).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> capture(
    WidgetTester tester,
    GlobalKey boundaryKey,
    String fileName,
  ) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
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

  testWidgets('More has no licenses entry (Arabic screenshot)', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(const MoreScreen()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // Scroll to the bottom rows where the licenses entry used to sit
    // (between delete-my-data and privacy policy).
    await tester.scrollUntilVisible(
      find.text('سياسة الخصوصية'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تراخيص المصادر المفتوحة'), findsNothing);
    await capture(tester, boundaryKey, 'masjedy-more-no-licenses.png');
  });

  testWidgets('About has the sole licenses entry (English screenshot)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          const AboutUsScreen(),
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Open-source licenses'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
    await capture(tester, boundaryKey, 'masjedy-about-licenses-entry.png');
    // The About entry is the only door: tapping it reaches the
    // licenses screen with the ODbL attribution.
    await tester.tap(find.text('Open-source licenses'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    await capture(tester, boundaryKey, 'masjedy-licenses-tz-finder-en.png');
  });
}

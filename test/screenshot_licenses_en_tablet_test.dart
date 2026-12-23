import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';

import 'screenshot_mosque_harness.dart';

// Licenses attribution screenshot (en 1536x2048 physical, dpr 2). Separate file per
// size/locale: the EasyLocalization harness only settles reliably
// for the first pumped tree per file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('licenses attribution screenshot en-tablet', (tester) async {
    tester.view.physicalSize = const Size(1536, 2048);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          const LicensesScreen(),
          locale: const Locale('en'),
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find
          .textContaining('OpenStreetMap contributors')
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/'
        'masjedy-licenses-tz-finder-en-tablet.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

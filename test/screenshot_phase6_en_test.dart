import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';

import 'screenshot_mosque_harness.dart';

/// Phase 6 screenshot for Ahmed's review (English list).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('phase6 English screenshot', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          const MushafScreen(
            initialLastRead: MushafPosition(18, 10),
            initialBookmarks: [MushafPosition(36, 1), MushafPosition(2, 255)],
            initialKhatmahFurthest: 2148,
            initialKhatmahCompleted: 1,
          ),
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/home/hatch/workspace/your_files/masjedy-phase6-mushaf-list-en.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

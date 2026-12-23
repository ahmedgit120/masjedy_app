import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';

import 'screenshot_mosque_harness.dart';

/// Phase 6 screenshots for Ahmed's review (Arabic), written to
/// ~/workspace/your_files/masjedy-phase6-*.png. One testWidgets
/// with sequential pumps, like screenshot_phase3_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MushafVerse> kahfVerses;
  setUpAll(() async {
    await setUpScreenshotHarness();
    kahfVerses = await MushafRepository().loadSurah(18);
  });

  testWidgets('phase6 Arabic screenshots', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();

    Future<void> show(Widget child, String fileName) async {
      await tester.pumpWidget(
        RepaintBoundary(key: boundaryKey, child: wrapScreenshot(child)),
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
          '/home/hatch/workspace/your_files/$fileName',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await show(
      const MushafScreen(
        initialLastRead: MushafPosition(18, 10),
        initialBookmarks: [MushafPosition(36, 1), MushafPosition(2, 255)],
        initialKhatmahFurthest: 2148,
        initialKhatmahCompleted: 1,
      ),
      'masjedy-phase6-mushaf-list-ar.png',
    );
    await show(
      MushafReaderScreen(
        surah: 18,
        verses: kahfVerses,
        initialLastRead: const MushafPosition(18, 3),
        initialBookmarks: const [MushafPosition(18, 1)],
      ),
      'masjedy-phase6-mushaf-reader-ar.png',
    );
  });
}

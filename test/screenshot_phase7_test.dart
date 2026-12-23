import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';

import 'screenshot_mosque_harness.dart';

/// Phase 7 screenshots: disabled recitation card in the reader
/// (Arabic + English), ~/workspace/your_files/masjedy-phase7-*.png.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MushafVerse> verses;
  setUpAll(() async {
    await setUpScreenshotHarness();
    verses = await MushafRepository().loadSurah(18);
  });

  testWidgets('phase7 recitation screenshots', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();

    Future<void> show(Locale locale, String fileName) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: wrapScreenshot(
            MushafReaderScreen(
              surah: 18,
              verses: verses,
              initialLastRead: const MushafPosition(18, 3),
              initialBookmarks: const [MushafPosition(18, 1)],
            ),
            locale: locale,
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
          '/home/hatch/workspace/your_files/$fileName',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await show(const Locale('ar'), 'masjedy-phase7-recitation-ar.png');
  });
}

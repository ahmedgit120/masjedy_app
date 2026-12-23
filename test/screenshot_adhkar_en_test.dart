import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Screenshot evidence for Ahmed (Phase 2 adhkar, English):
/// home and morning chapter with transliteration + translation
/// shown by default in English. Rendering from code, not a device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    // Transliteration glyphs (ʿ ḥ ṣ) fall back to Noto Sans on
    // Android; register the system copy so screenshots show what
    // a device renders instead of tofu boxes.
    for (final name in ['NotoSans-Regular.ttf', 'NotoSans-Italic.ttf']) {
      final file = File('/usr/share/fonts/truetype/noto/$name');
      if (file.existsSync()) {
        final loader = FontLoader('Noto Sans')
          ..addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
        await loader.load();
      }
    }
  });

  testWidgets('adhkar English screenshots', (tester) async {
    final dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          AdhkarScreen(dataset: dataset),
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    Future<void> capture(String fileName) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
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

    await capture('masjedy-adhkar-home-en.png');
    await tester.tap(find.text('Morning adhkar').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await capture('masjedy-adhkar-morning-en.png');
  });
}

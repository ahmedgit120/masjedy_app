import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    final tracks = [
      for (final r in pocReciters)
        for (final s in pocSurahs)
          RecitationTrack(
            reciter: r,
            surah: s,
            url: 'https://example.invalid/$s.mp3',
            durationMs: s == 1 ? 52000 : 7540000,
          ),
    ];
    SharedPreferences.setMockInitialValues({
      'recitations_poc_catalogue_v1':
          jsonEncode(tracks.map((t) => t.toJson()).toList()),
    });
  });

  testWidgets('recitations PoC screenshot', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: wrapScreenshot(RecitationsScreen(initialTracks: [for (final r in pocReciters) for (final s in pocSurahs) RecitationTrack(reciter: r, surah: s, url: 'https://example.invalid/$s.mp3', durationMs: s == 1 ? 52000 : 7540000)]))),
    );
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/home/hatch/workspace/your_files/masjedy-recitations-poc.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

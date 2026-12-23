import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/worship/worship_store.dart';
import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  testWidgets('phase5 worship screenshot', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final today = DateTime(2026, 12, 23);
    final data = <String, Set<String>>{};
    for (var i = 0; i < 365; i += 3) {
      data[worshipDayKey(today.subtract(Duration(days: i)))] = {
        'fajr',
        'dhuhr',
        'asr',
        'maghrib',
        'isha',
        'morning_adhkar',
      };
    }
    data[worshipDayKey(today)] = {'fajr', 'dhuhr', 'morning_adhkar', 'quran'};
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(WorshipScreen(now: today, initialData: data)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/home/hatch/workspace/your_files/masjedy-phase5-worship-ar.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

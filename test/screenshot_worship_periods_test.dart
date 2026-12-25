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

  testWidgets('worship day week month screenshots', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final today = DateTime(2026, 12, 25);
    final data = <String, Set<String>>{};
    for (var i = 0; i < 365; i++) {
      final count = i < 30 ? (i * 3) % 9 : (i % 3 == 0 ? 6 : 2);
      data[worshipDayKey(today.subtract(Duration(days: i)))] = worshipTasks
          .take(count)
          .toSet();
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

    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '/home/hatch/workspace/your_files/masjedy-worship-$name-ar.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await capture('day');
    await tester.tap(find.byKey(const ValueKey('worship-period-week')));
    await tester.pumpAndSettle();
    await capture('week');
    await tester.tap(find.byKey(const ValueKey('worship-period-month')));
    await tester.pumpAndSettle();
    await capture('month');
  });
}

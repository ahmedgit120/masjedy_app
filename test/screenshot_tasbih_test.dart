import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/tasbih/tasbih_screen.dart';
import 'package:mosques_app/features/tasbih/tasbih_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
  });

  TasbihState state({int count = 13, int target = 33}) => TasbihState(
    count: count,
    target: target,
    roundsToday: 1,
    totalToday: 46,
    dateKey: tasbihDateKey(DateTime.now()),
  );

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String name, {
    Locale locale = const Locale('ar'),
    Future<void> Function(WidgetTester tester)? interact,
  }) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(
          KeyedSubtree(key: UniqueKey(), child: child),
          locale: locale,
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 10),
    );
    if (interact != null) {
      await interact(tester);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 10),
      );
    }
    expect(tester.takeException(), isNull, reason: name);
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/home/hatch/workspace/your_files/$name',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('tasbih main, sheet, complete, english', (tester) async {
    await shot(
      tester,
      TasbihScreen(initialState: state(), onSave: (_) async {}),
      'masjedy-tasbih-01-main.png',
    );
    expect(find.text('السبحة'), findsOneWidget);
    expect(find.text('1000'), findsOneWidget);
    expect(find.text('13'), findsOneWidget);

    // Tapping the circle counts.
    await tester.tap(find.text('13'));
    await tester.pump();
    expect(find.text('14'), findsOneWidget);

    await shot(
      tester,
      TasbihScreen(initialState: state(), onSave: (_) async {}),
      'masjedy-tasbih-02-sheet.png',
      interact: (tester) async {
        await tester.tap(find.text('سبحان الله').first);
      },
    );
    expect(find.text('اختر الذكر'), findsOneWidget);
    expect(find.text('ذكر مخصص'), findsOneWidget);

    await shot(
      tester,
      TasbihScreen(initialState: state(count: 33), onSave: (_) async {}),
      'masjedy-tasbih-03-complete.png',
    );
    expect(find.text('أكملت 33 مرة'), findsOneWidget);
    expect(find.text('الذكر التالي'), findsOneWidget);

    await shot(
      tester,
      TasbihScreen(initialState: state(), onSave: (_) async {}),
      'masjedy-tasbih-04-english.png',
      locale: const Locale('en'),
    );
    expect(find.text('Tasbih'), findsOneWidget);
    expect(find.text('1000'), findsOneWidget);
  });
}

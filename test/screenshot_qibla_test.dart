import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_compass_plus/flutter_compass_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/qibla/qibla_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Kuwait City: Qibla bearing 224.62°, distance ~1,204 km.
const _kuwait = QiblaLocation(
  latitude: 29.3759,
  longitude: 47.9774,
  source: QiblaLocationSource.gps,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String name, {
    Locale locale = const Locale('ar'),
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

  QiblaScreen screen(CompassEvent event) => QiblaScreen(
    locationLoader: () async => _kuwait,
    compassStream: Stream.value(event),
    declinationLoader: (_, _) async => 0,
    isAndroid: false,
  );

  testWidgets('qibla aligned (Kuwait, heading = bearing)', (tester) async {
    await shot(
      tester,
      screen(CompassEvent(heading: 224.62, accuracy: 5)),
      'masjedy-qibla-01-aligned.png',
    );
    expect(find.text('أنت الآن باتجاه القبلة'), findsOneWidget);

    await shot(
      tester,
      screen(CompassEvent(heading: 180, accuracy: 8)),
      'masjedy-qibla-02-turn.png',
    );
    expect(find.textContaining('لف يمين'), findsOneWidget);

    await shot(
      tester,
      screen(CompassEvent(heading: 200, accuracy: 45, needsCalibration: true)),
      'masjedy-qibla-03-calibration.png',
    );
    expect(find.textContaining('معايرة'), findsOneWidget);

    await shot(
      tester,
      screen(CompassEvent()),
      'masjedy-qibla-04-no-compass.png',
    );
    expect(find.textContaining('لا يحتوي على بوصلة'), findsOneWidget);

    await shot(
      tester,
      QiblaScreen(
        locationLoader: () async =>
            throw const QiblaLocationUnavailable('permission'),
        compassStream: const Stream.empty(),
        isAndroid: false,
      ),
      'masjedy-qibla-05-no-location.png',
    );
    expect(find.textContaining('نحتاج موقعك'), findsOneWidget);

    await shot(
      tester,
      screen(CompassEvent(heading: 359.6, accuracy: 5)),
      'masjedy-qibla-07-heading-zero.png',
    );
    expect(find.text('0°'), findsOneWidget);
    expect(find.text('360°'), findsNothing);

    await shot(
      tester,
      QiblaScreen(
        locationLoader: () async =>
            throw const QiblaLocationUnavailable('permission'),
        compassStream: const Stream.empty(),
        isAndroid: false,
      ),
      'masjedy-qibla-05-no-location.png',
    );
    expect(find.textContaining('اختر مدينتك يدويًا'), findsOneWidget);
    await shot(
      tester,
      QiblaScreen(
        locationLoader: () async => _kuwait,
        compassStream: Stream.value(CompassEvent(heading: 221, accuracy: 5)),
        declinationLoader: (_, _) async => null,
        isAndroid: true,
      ),
      'masjedy-qibla-08-magnetic-warning.png',
    );
    expect(find.textContaining('الشمال المغناطيسي'), findsOneWidget);
    expect(find.textContaining('محسوب من الشمال الحقيقي'), findsNothing);
  });

  testWidgets('qibla english aligned', (tester) async {
    await shot(
      tester,
      screen(CompassEvent(heading: 224.62, accuracy: 5)),
      'masjedy-qibla-06-english.png',
      locale: const Locale('en'),
    );
    expect(find.text('You are facing the Qibla'), findsOneWidget);
  });
}

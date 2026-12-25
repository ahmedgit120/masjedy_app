import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('dedication at bottom of More page Arabic screenshot',
      (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(wrapScreenshot(RepaintBoundary(
      key: key,
      child: Scaffold(
        body: const MoreScreen(),
        extendBody: true,
        bottomNavigationBar: GlassNavBar(currentIndex: 3, onTap: (_) {}),
      ),
    )));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('dedication_card')), findsOneWidget);
    expect(
        find.textContaining(
            'من أحمد علاء إلى أمه المغفور لها بإذن الله فاطمة أنور خليل'),
        findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('dedication_card')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/home/hatch/workspace/your_files/masjedy-more-dedication.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

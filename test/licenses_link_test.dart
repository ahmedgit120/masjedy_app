import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';

import 'screenshot_mosque_harness.dart';

/// License/source links must never fail silently: openLicenseLink
/// returns false (never throws) when launching is impossible, and
/// the screen shows a visible SnackBar in that case.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  group('openLicenseLink', () {
    test('canLaunch false -> false, launcher not called', () async {
      var launched = false;
      final ok = await openLicenseLink(
        'https://www.openstreetmap.org/copyright',
        canLaunch: (_) async => false,
        launch: (_) async {
          launched = true;
          return true;
        },
      );
      expect(ok, isFalse);
      expect(launched, isFalse);
    });

    test('launcher returns false -> false', () async {
      final ok = await openLicenseLink(
        'https://opendatacommons.org/licenses/odbl/1-0/',
        canLaunch: (_) async => true,
        launch: (_) async => false,
      );
      expect(ok, isFalse);
    });

    test('launcher throws -> false, never propagates', () async {
      final ok = await openLicenseLink(
        'https://github.com/evansiroky/timezone-boundary-builder',
        canLaunch: (_) async => true,
        launch: (_) async => throw StateError('no browser'),
      );
      expect(ok, isFalse);
    });

    test('canLaunch throws -> false', () async {
      final ok = await openLicenseLink(
        'https://www.openstreetmap.org/copyright',
        canLaunch: (_) async => throw StateError('platform gone'),
        launch: (_) async => true,
      );
      expect(ok, isFalse);
    });

    test('success -> true and receives the parsed URI', () async {
      Uri? seen;
      final ok = await openLicenseLink(
        'https://www.openstreetmap.org/copyright',
        canLaunch: (_) async => true,
        launch: (uri) async {
          seen = uri;
          return true;
        },
      );
      expect(ok, isTrue);
      expect(seen.toString(), 'https://www.openstreetmap.org/copyright');
    });
  });

  // One widget test for both outcomes: the EasyLocalization
  // harness only settles reliably for the first pumped tree per
  // file (same constraint as the licenses screenshot tests).
  testWidgets('failed link tap shows SnackBar; success shows none', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    var succeed = false;
    String? openedUrl;
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          LicensesScreen(
            linkOpener: (url) async {
              openedUrl = url;
              return succeed;
            },
          ),
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('OpenStreetMap'), findsOneWidget);
    await tester.tap(find.text('OpenStreetMap'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(openedUrl, 'https://www.openstreetmap.org/copyright');
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      find.text('Could not open this link on this device.'),
      findsOneWidget,
    );
    // Screenshot evidence for Ahmed (UI change: error feedback).
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/masjedy-licenses-link-error.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });

    // Dismiss the SnackBar, then a successful tap shows no error.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SnackBar), findsNothing);
    succeed = true;
    await tester.tap(find.text('ODbL'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(openedUrl, 'https://opendatacommons.org/licenses/odbl/1-0/');
    expect(find.byType(SnackBar), findsNothing);
  });
}

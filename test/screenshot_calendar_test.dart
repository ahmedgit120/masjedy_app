import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/core/calendar/share_export.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:mosques_app/features/calendar/views/widgets/share_card.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Calendar / month-times / share-preview screenshots (rendering from
// code, not a real device). Writes PNGs directly to
// ~/workspace/your_files/ because "today" moves. One sequential test:
// EasyLocalization asset loading in this harness only settles
// reliably for the first pumped tree per file.
// Run: flutter test test/screenshot_calendar_test.dart
const _cairo = PrayerLocationSnapshot(
  latitude: 30.0444,
  longitude: 31.2357,
  countryCode: 'EG',
  ianaTimezone: 'Africa/Cairo',
  cityNameEn: 'Cairo',
  cityNameAr: 'القاهرة',
  countryNameEn: 'Egypt',
  countryNameAr: 'مصر',
  isManual: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });

  testWidgets('calendar, month times and share preview screenshots', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();

    Future<void> pumpScreen(
      CalendarTab tab, {
      CalendarMode mode = CalendarMode.hijri,
    }) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: wrapScreenshot(
            CalendarScreen(
              key: UniqueKey(),
              snapshotOverride: _cairo,
              initialToday: DateTime.utc(2026, 12, 21),
              initialOffset: 0,
              initialTab: tab,
              initialMode: mode,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 700)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> capture(String fileName) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump(const Duration(milliseconds: 100));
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

    await pumpScreen(CalendarTab.calendar);
    await capture('masjedy-calendar.png');

    await pumpScreen(CalendarTab.calendar, mode: CalendarMode.gregorian);
    await capture('masjedy-calendar-gregorian.png');

    await pumpScreen(CalendarTab.monthTimes);
    await capture('masjedy-month-times.png');

    await pumpScreen(CalendarTab.monthTimes, mode: CalendarMode.gregorian);
    await capture('masjedy-month-times-gregorian.png');

    // Back to the Hijri month for the share preview + PDF below.
    await pumpScreen(CalendarTab.monthTimes);

    // Share preview dialog (inside the same boundary, so the dialog
    // itself is captured).
    await tester.scrollUntilVisible(
      find.text('مشاركة الشهر'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('مشاركة الشهر'));
    // Let the dialog fade/scale fully settle before capturing;
    // a single long pump captured it mid-animation, leaving the
    // month-times page ghosting through the dialog surface.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('معاينة المشاركة'), findsOneWidget);
    // Weekday beside the day number in the shared card (Ahmed:
    // «اظهر ايام الاسبوع علي اليمين»); 1 Rajab 1448 = Thursday.
    expect(find.text('الخميس 1'), findsOneWidget);
    expect(find.text('الجمعة 2'), findsOneWidget);
    await capture('masjedy-calendar-share.png');

    // Same preview with hide-location switched OFF (Ahmed asked to
    // see it): location name visible in the card. Harness-only tap;
    // the production default stays hidden.
    await tester.ensureVisible(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<Switch>(find.byType(Switch)).value,
      isFalse,
      reason: 'hide-location switch must be off for this capture',
    );
    expect(find.text('القاهرة، مصر'), findsWidgets);
    await capture('masjedy-calendar-share-location.png');

    // Back to hidden so the PDF capture below matches the
    // production default exactly as before.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    // Actual month-share PDF from app code: capture the ShareCard
    // exactly as the dialog does, then ShareExport.buildPdfFromPng.
    await tester.runAsync(() async {
      RenderRepaintBoundary? cardBoundary;
      tester.element(find.byType(ShareCard)).visitAncestorElements((element) {
        final renderObject = element.renderObject;
        if (renderObject is RenderRepaintBoundary) {
          cardBoundary = renderObject;
          return false;
        }
        return true;
      });
      expect(cardBoundary, isNotNull);
      final image = await cardBoundary!.toImage(pixelRatio: 3.0);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final pdf = await ShareExport.buildPdfFromPng(
        png!.buffer.asUint8List(),
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      final out = File(
        '/home/hatch/workspace/your_files/masjedy-month-times.pdf',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(pdf);
    });

    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 500));

    // Permission gate (no stored times behind it).
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          CalendarScreen(
            key: UniqueKey(),
            gateOverride: CalendarLocationGate.permissionDenied,
            initialToday: DateTime.utc(2026, 12, 21),
            initialOffset: 0,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('اقبل صلاحية الموقع'), findsOneWidget);
    await capture('masjedy-calendar-permission-gate.png');
  });
}

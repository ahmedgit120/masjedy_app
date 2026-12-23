import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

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

// Real goldens for calendar + month at text scale 1.0 and 2.0
// (defect 11), semantics + touch targets (defect 12), tablet
// max-width (defect 13; defect 14 is the light theme, see
// docs/calendar-fix-decisions.md). Review screenshots for Ahmed
// are written OUTSIDE the repo only on explicit request:
//   flutter test test/calendar_goldens_test.dart \
//     --dart-define=MASJEDY_SCREENSHOTS=true
// A plain test run writes nothing outside the repo.
// One sequential test: the EasyLocalization harness only settles
// reliably for the first pumped tree per file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });

  testWidgets('calendar/month goldens, semantics, screenshots', (tester) async {
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    final semantics = tester.ensureSemantics();

    Future<void> pump(
      Widget screen, {
      Size size = const Size(390, 844),
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: wrapScreenshot(
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: screen,
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }

    CalendarScreen calendar({
      CalendarTab tab = CalendarTab.calendar,
      CalendarLocationGate? gate,
    }) => CalendarScreen(
      key: UniqueKey(),
      snapshotOverride: gate == null ? _cairo : null,
      gateOverride: gate,
      initialToday: DateTime.utc(2026, 12, 21), // Monday, 12 Rajab 1448
      initialOffset: 0,
      initialTab: tab,
    );

    Future<void> golden(String name) async {
      await expectLater(
        find.byKey(boundaryKey),
        matchesGoldenFile('goldens/$name'),
      );
    }

    Future<void> screenshot(String fileName) async {
      if (!const bool.fromEnvironment('MASJEDY_SCREENSHOTS')) return;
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

    // ── Calendar 1.0 + semantics + touch targets ──────────────────
    await pump(calendar());
    await golden('masjedy-calendar-390.png');

    // Today cell: full Hijri+Gregorian date, today+selected state.
    final todayCell = find.bySemanticsLabel(
      RegExp(r'12 رجب 1448.*21 ديسمبر 2026.*اليوم.*محدد'),
    );
    expect(todayCell, findsOneWidget);
    final todayFlags = tester
        .getSemantics(todayCell)
        .getSemanticsData()
        .flagsCollection;
    expect(todayFlags.isButton, isTrue);
    expect(todayFlags.isSelected, ui.Tristate.isTrue);
    // A Friday cell announces Friday (25 Dec 2026 = 16 Rajab).
    expect(
      find.bySemanticsLabel(RegExp(r'16 رجب 1448.*الجمعة')),
      findsOneWidget,
    );
    // Tab toggle + mode chip expose selected state.
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('التقويم'))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      ui.Tristate.isTrue,
    );
    expect(
      tester
          .getSemantics(find.bySemanticsLabel(RegExp(r'هجري · أم القرى')))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      ui.Tristate.isTrue,
    );
    // Month arrows are named.
    expect(find.byTooltip('الشهر السابق'), findsOneWidget);
    expect(find.byTooltip('الشهر التالي'), findsOneWidget);
    // Touch targets >= 48dp where the layout allows it. Day-cell
    // width is the documented exception (7 columns on a phone);
    // its height is >= 48.
    expect(
      tester.getSize(find.byTooltip('الشهر السابق')).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.bySemanticsLabel('التقويم')).height,
      greaterThanOrEqualTo(48),
    );
    expect(tester.getSize(todayCell).height, greaterThanOrEqualTo(48));

    // ── Calendar 2.0 ──────────────────────────────────────────────
    await pump(calendar(), textScale: 2.0);
    await golden('masjedy-calendar-390-text2.png');
    // Numbers stay whole and full-size (no FittedBox shrink): the
    // grid scrolls horizontally at large text.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
      findsWidgets,
    );

    // ── Month 1.0 / 2.0 ───────────────────────────────────────────
    await pump(calendar(tab: CalendarTab.monthTimes));
    await golden('masjedy-month-390.png');
    // Month row is one semantic unit with all six times.
    expect(
      find.bySemanticsLabel(RegExp(r'12 رجب 1448.*الفجر.*العشاء')),
      findsOneWidget,
    );

    await pump(calendar(tab: CalendarTab.monthTimes), textScale: 2.0);
    await golden('masjedy-month-390-text2.png');
    await screenshot('masjedy-month-text2.png');

    // ── Tablet: centered max-width content ────────────────────────
    await pump(
      calendar(tab: CalendarTab.monthTimes),
      size: const Size(768, 1024),
    );
    await golden('masjedy-month-tablet.png');
    await screenshot('masjedy-calendar-tablet.png');
    final listWidth = tester.getSize(find.byType(ListView).first).width;
    expect(listWidth, lessThanOrEqualTo(720));

    // ── Gate: converter/offset visible behind permission gate ─────
    await pump(calendar(gate: CalendarLocationGate.permissionDenied));
    await tester.scrollUntilVisible(
      find.text('تحويل تاريخ'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تحويل تاريخ'), findsOneWidget);
    expect(find.text('اقبل صلاحية الموقع'), findsWidgets);
    await golden('masjedy-calendar-gate-converter.png');
    await screenshot('masjedy-calendar-gate-converter.png');

    // ── Share preview: place + method hidden by default ───────────
    await pump(calendar(tab: CalendarTab.monthTimes));
    await tester.scrollUntilVisible(
      find.text('مشاركة الشهر'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('مشاركة الشهر'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('إخفاء المكان وطريقة الحساب من المشاركة'), findsOneWidget);
    expect(find.textContaining('Egyptian'), findsNothing);
    // Let the dialog fade-in fully finish so the screenshot shows
    // the opaque sheet, not a mid-transition blend.
    await tester.pump(const Duration(seconds: 1));
    await screenshot('masjedy-share-hidden.png');

    semantics.dispose();
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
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

// One sequential test: EasyLocalization asset loading in this harness
// only settles reliably for the first pumped tree per file (same
// reason the existing screenshot tests are one per file).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });

  testWidgets('calendar + month times + share preview + no-location gate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    Future<void> pumpScreen({
      CalendarTab tab = CalendarTab.calendar,
      PrayerLocationSnapshot? snapshot = _cairo,
      int offset = 0,
      DateTime? today,
      CalendarLocationGate? gate,
    }) async {
      await tester.pumpWidget(
        wrapScreenshot(
          CalendarScreen(
            key: UniqueKey(),
            snapshotOverride: snapshot,
            gateOverride: gate,
            initialToday: today ?? DateTime.utc(2026, 12, 21),
            initialOffset: offset,
            initialTab: tab,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 700)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    // Hijri calendar: Rajab 1448, today 12 Rajab = 21 Dec 2026.
    await pumpScreen();
    expect(tester.takeException(), isNull);
    expect(find.text('رجب 1448 هـ'), findsOneWidget);
    expect(find.text('12 رجب 1448 هـ'), findsWidgets);
    expect(find.textContaining('21 ديسمبر 2026'), findsWidgets);
    expect(find.text('السبت'), findsOneWidget); // week starts Saturday

    // Toggle to Gregorian and navigate a month.
    await tester.tap(find.text('ميلادي'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ديسمبر 2026'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('يناير 2027'), findsOneWidget);

    // Offset + converter sections below the fold.
    await tester.scrollUntilVisible(
      find.text('إزاحة التاريخ الهجري'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('إزاحة التاريخ الهجري'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('تحويل تاريخ'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('تحويل تاريخ'), findsOneWidget);

    // Month times tab.
    await pumpScreen(tab: CalendarTab.monthTimes);
    expect(tester.takeException(), isNull);
    expect(find.text('القاهرة، مصر'), findsOneWidget);
    // Zone name is a clock setting, never displayed as a place label.
    expect(find.textContaining('Africa/Cairo'), findsNothing);
    expect(find.text('الفجر'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('مشاركة الشهر'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('حساب محلي'), findsWidgets);
    expect(find.text('مشاركة الشهر'), findsOneWidget);
    // Month share touch target >= 48dp (round-2 minor).
    expect(
      tester
          .getSize(
            find.ancestor(
              of: find.text('مشاركة الشهر'),
              matching: find.byType(OutlinedButton),
            ),
          )
          .height,
      greaterThanOrEqualTo(48),
    );

    // Share preview with hide-location option.
    await tester.tap(find.text('مشاركة الشهر'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('معاينة المشاركة'), findsOneWidget);
    // Share preview sheet: darker, opaque background (round-2 minor).
    // The share design is fixed dark navy regardless of app theme,
    // so the dialog matches the card (0xFF0B1528), not AppColor.
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(dialog.backgroundColor, const Color(0xFF0B1528));
    expect(dialog.surfaceTintColor, Colors.transparent);
    expect(find.text('إخفاء المكان وطريقة الحساب من المشاركة'), findsOneWidget);
    // Safe default: hidden, and the times-can-locate-you note shows.
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    expect(find.textContaining('قد تدل تقريبيًا'), findsOneWidget);
    // Card hides the place AND the calculation method (which names
    // the country) by default.
    expect(find.text('القاهرة، مصر'), findsNothing);
    expect(find.textContaining('Egyptian'), findsNothing);
    expect(find.text('مشاركة كصورة'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));

    // No saved location: month tab gates to the location picker,
    // calendar still works.
    await pumpScreen(tab: CalendarTab.monthTimes, snapshot: null);
    expect(find.textContaining('لم يُحفظ موقع بعد'), findsOneWidget);
    expect(find.text('اختيار الموقع'), findsOneWidget);

    // No location: NO share-day button at all — an empty date card
    // must never be shareable (round-2 gate leak).
    await pumpScreen(snapshot: null);
    await tester.scrollUntilVisible(
      find.text('إزاحة التاريخ الهجري'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('مشاركة اليوم'), findsNothing);
    expect(find.text('معاينة المشاركة'), findsNothing);

    // Offset disclosure: never a pure Umm al-Qura attribution.
    await pumpScreen(offset: 1);
    expect(find.textContaining('أم القرى مع إزاحة +1 يوم'), findsWidgets);
    expect(find.text('هجري · أم القرى'), findsNothing);

    // Permission gate blocks TIMES only: calendar grid, offset and
    // converter keep working, no stored times/share leak.
    await pumpScreen(gate: CalendarLocationGate.permissionDenied);
    expect(find.text('رجب 1448 هـ'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('اقبل صلاحية الموقع'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('اقبل صلاحية الموقع'), findsOneWidget);
    expect(find.text('السماح بالموقع'), findsOneWidget);
    expect(find.textContaining('القاهرة'), findsNothing);
    expect(find.text('مشاركة اليوم'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('إزاحة التاريخ الهجري'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('إزاحة التاريخ الهجري'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('تحويل تاريخ'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('تحويل تاريخ'), findsOneWidget);
    // Changing the offset still works behind the gate.
    await tester.scrollUntilVisible(
      find.text('+1'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('+1'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('أم القرى مع إزاحة +1 يوم'), findsWidgets);

    // Stale GPS gate: month tab shows the gate card, calendar works.
    await pumpScreen(
      tab: CalendarTab.monthTimes,
      gate: CalendarLocationGate.staleGps,
    );
    expect(find.text('حدّث موقعك لعرض المواقيت'), findsOneWidget);
    expect(find.text('استخدام موقعي الحالي'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('تحويل تاريخ'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('تحويل تاريخ'), findsOneWidget);

    // Gate-leak window (round 2): reload zeroes the snapshot/gate
    // BEFORE the async load completes, and an open share preview
    // is popped — stale times are never shown/shareable mid-load.
    var loadCalls = 0;
    Completer<CalendarLocationResult>? pendingLoad;
    Future<CalendarLocationResult> loader() {
      loadCalls++;
      if (loadCalls == 1) {
        return Future.value(
          const CalendarLocationResult(CalendarLocationGate.ready, _cairo),
        );
      }
      pendingLoad = Completer<CalendarLocationResult>();
      return pendingLoad!.future;
    }

    await tester.pumpWidget(
      wrapScreenshot(
        CalendarScreen(
          key: UniqueKey(),
          loadOverride: loader,
          initialToday: DateTime.utc(2026, 12, 21),
          initialOffset: 0,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.scrollUntilVisible(
      find.text('مشاركة اليوم'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('مشاركة اليوم'), findsOneWidget);
    // scrollUntilVisible can stop with the button still below the
    // viewport (cache extent); bring it fully on screen to tap.
    await tester.ensureVisible(find.text('مشاركة اليوم'));
    await tester.pump(const Duration(milliseconds: 300));
    // Open the share preview, then resume -> reload starts.
    await tester.tap(find.text('مشاركة اليوم'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('معاينة المشاركة'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 600));
    // Preview invalidated and old times/share zeroed while loading.
    expect(find.text('معاينة المشاركة'), findsNothing);
    expect(find.text('مشاركة اليوم'), findsNothing);
    expect(find.textContaining('القاهرة'), findsNothing);
    // Load resolves to the permission gate: still no share leak.
    pendingLoad!.complete(
      const CalendarLocationResult(CalendarLocationGate.permissionDenied),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('مشاركة اليوم'), findsNothing);
    expect(find.textContaining('القاهرة'), findsNothing);

    // Range edge + offset: stays Hijri, says out of range, and the
    // converter date picker opens without an assertion crash.
    await pumpScreen(today: DateTime.utc(2077, 11, 16), offset: 2);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('خارج نطاق أم القرى'), findsWidgets);
    expect(find.textContaining('ذو الحجة 1500'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('اختر تاريخًا ميلاديًا'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('اختر تاريخًا ميلاديًا'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('اختر تاريخًا ميلاديًا'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tapAt(const Offset(10, 10)); // dismiss picker
    await tester.pump(const Duration(milliseconds: 400));

    // Lower edge likewise.
    await pumpScreen(today: DateTime.utc(1937, 3, 13), offset: -2);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('خارج نطاق أم القرى'), findsWidgets);
    expect(find.textContaining('محرم 1356'), findsWidgets);
  });
}

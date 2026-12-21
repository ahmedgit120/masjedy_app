import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/calendar_location_context.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:timezone/data/latest.dart' as tz_data;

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
    expect(find.textContaining('Africa/Cairo'), findsOneWidget);
    expect(find.text('الفجر'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('مشاركة الشهر'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('حساب محلي'), findsWidgets);
    expect(find.text('مشاركة الشهر'), findsOneWidget);

    // Share preview with hide-location option.
    await tester.tap(find.text('مشاركة الشهر'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('معاينة المشاركة'), findsOneWidget);
    expect(find.text('إخفاء المكان من المشاركة'), findsOneWidget);
    // Safe default: hidden, and the times-can-locate-you note shows.
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    expect(find.textContaining('قد تدل تقريبيًا'), findsOneWidget);
    // Card hides the place (month header is scrolled off-screen).
    expect(find.text('القاهرة، مصر'), findsNothing);
    expect(find.text('مشاركة كصورة'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));

    // No saved location: month tab gates to the location picker,
    // calendar still works.
    await pumpScreen(tab: CalendarTab.monthTimes, snapshot: null);
    expect(find.textContaining('لم يُحفظ موقع بعد'), findsOneWidget);
    expect(find.text('اختيار الموقع'), findsOneWidget);

    // Share a day with no location: date card only, no empty
    // prayer-times box, no location switch.
    await pumpScreen(snapshot: null);
    await tester.scrollUntilVisible(
      find.text('مشاركة اليوم'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('مشاركة اليوم'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('معاينة المشاركة'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.textContaining('قد تدل تقريبيًا'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));

    // Offset disclosure: never a pure Umm al-Qura attribution.
    await pumpScreen(offset: 1);
    expect(find.textContaining('أم القرى مع إزاحة +1 يوم'), findsWidgets);
    expect(find.text('هجري · أم القرى'), findsNothing);

    // Permission gate: dedicated accept screen, no stored times.
    await pumpScreen(gate: CalendarLocationGate.permissionDenied);
    expect(find.text('اقبل صلاحية الموقع'), findsOneWidget);
    expect(find.text('السماح بالموقع'), findsOneWidget);
    expect(find.textContaining('القاهرة'), findsNothing);
    expect(find.text('مشاركة اليوم'), findsNothing);

    // Stale GPS gate.
    await pumpScreen(gate: CalendarLocationGate.staleGps);
    expect(find.text('حدّث موقعك لعرض المواقيت'), findsOneWidget);
    expect(find.text('استخدام موقعي الحالي (GPS)'), findsOneWidget);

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

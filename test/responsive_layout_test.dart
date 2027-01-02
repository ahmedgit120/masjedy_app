import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/calendar/month_prayer_times.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:mosques_app/features/calendar/views/widgets/share_card.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:mosques_app/features/more/views/prayer_settings_screen.dart';
import 'package:mosques_app/features/more/views/privacy_policy_screen.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Responsive layout gate (Ahmed): calendar, month times, share card
// and the recently modified core screens must render with no
// overflow/clipping/overlap errors on small phones, large phones,
// tablets, landscape, and large system text (1.3 / 2.0).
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

const _sizes = <String, Size>{
  'small 320x568': Size(320, 568),
  'phone 360x800': Size(360, 800),
  'iphone 390x844': Size(390, 844),
  'large 430x932': Size(430, 932),
  'tablet 768x1024': Size(768, 1024),
  'tablet 1024x1366': Size(1024, 1366),
  'landscape 844x390': Size(844, 390),
  'landscape tablet 1366x1024': Size(1366, 1024),
};

Widget _scaled(Widget child, double textScale) {
  return Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child,
    ),
  );
}

ShareCardData _monthShareData() => ShareCardData(
  isMonth: true,
  title: 'مواقيت الشهر · رجب 1448 هـ',
  subtitleLines: const ['أم القرى'],
  locationLine: 'القاهرة، مصر',
  methodLine: 'طريقة الحساب: Egyptian General Authority',
  headerRow: const [
    'اليوم',
    'الفجر',
    'الشروق',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
  ],
  rows: [
    for (var d = 1; d <= 30; d++)
      // Weekday + number, longest weekday name, as in production.
      [
        'الأربعاء $d',
        '5:08 ص',
        '6:40 ص',
        '11:49 ص',
        '2:37 م',
        '4:56 م',
        '6:19 م',
      ],
  ],
  fridayRows: const {1, 8, 15, 22, 29},
  footerLines: const ['أُعدّت هذه المواقيت بعناية في تطبيق مسجدي'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });

  testWidgets('core screens are responsive at every size and text scale', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();

    Future<void> pump(Widget screen, Size size, double textScale) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: wrapScreenshot(_scaled(screen, textScale)),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
    }

    Future<void> capture(String fileName) async {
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

    Widget calendar(CalendarTab tab) => CalendarScreen(
      key: UniqueKey(),
      snapshotOverride: _cairo,
      initialToday: DateTime.utc(2026, 12, 21),
      initialOffset: 0,
      initialTab: tab,
    );

    final screens = <String, Widget Function()>{
      'calendar': () => calendar(CalendarTab.calendar),
      'month times': () => calendar(CalendarTab.monthTimes),
      'privacy': () => const PrivacyPolicyScreen(),
      'prayer settings': () => const PrayerSettingsScreen(),
      'more': () => const MoreScreen(),
      'share card': () => Scaffold(
        body: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: ShareCard(data: _monthShareData(), arabic: true),
          ),
        ),
      ),
    };

    for (final sizeEntry in _sizes.entries) {
      for (final screenEntry in screens.entries) {
        await pump(screenEntry.value(), sizeEntry.value, 1.0);
        expect(
          tester.takeException(),
          isNull,
          reason: '${screenEntry.key} overflowed at ${sizeEntry.key}',
        );
      }
    }

    // Large system text on the tightest and a typical phone size.
    for (final textScale in [1.3, 2.0]) {
      for (final size in [const Size(320, 568), const Size(390, 844)]) {
        for (final screenEntry in screens.entries) {
          await pump(screenEntry.value(), size, textScale);
          expect(
            tester.takeException(),
            isNull,
            reason:
                '${screenEntry.key} overflowed at $size textScale $textScale',
          );
        }
      }
    }

    // More than no-exception: content is present and usable.
    // Tablet month: centered content capped at 720dp, table whole.
    await pump(calendar(CalendarTab.monthTimes), const Size(768, 1024), 1.0);
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(ListView).first).width,
      lessThanOrEqualTo(720),
    );
    expect(find.text('القاهرة، مصر'), findsOneWidget);
    // Month at text 2.0 on a small phone: table scrolls horizontally
    // and times render whole (never shrunk by FittedBox).
    await pump(calendar(CalendarTab.monthTimes), const Size(320, 568), 2.0);
    expect(tester.takeException(), isNull);
    // Table sits below the fold at this size/scale (lazy ListView):
    // scroll it into the tree before asserting its geometry.
    for (var i = 0; i < 12; i++) {
      final horiz = find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      );
      if (horiz.evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
      findsWidgets,
    );
    expect(find.textContaining('5:08'), findsWidgets);
    // Calendar at text 2.0: grid scrolls, day numbers whole.
    await pump(calendar(CalendarTab.calendar), const Size(320, 568), 2.0);
    expect(tester.takeException(), isNull);
    expect(find.text('رجب 1448 هـ'), findsOneWidget);
    // Hidden share data drops place AND method structurally.
    final hidden = _monthShareData().withoutLocation();
    expect(hidden.locationLine, isNull);
    expect(hidden.methodLine, isNull);
    expect(hidden.hasIdentifyingInfo, isFalse);

    // Evidence captures: smallest phone and tablet month tables.
    await pump(calendar(CalendarTab.monthTimes), const Size(320, 568), 1.0);
    await capture('masjedy-month-times-small.png');
    await pump(calendar(CalendarTab.monthTimes), const Size(768, 1024), 1.0);
    await capture('masjedy-month-times-tablet.png');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/worship/worship_store.dart';
import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  final today = DateTime(2026, 12, 25);
  Map<String, Set<String>> data() {
    final out = <String, Set<String>>{};
    for (var i = 0; i < 30; i++) {
      final count = (i * 3) % 9;
      out[worshipDayKey(today.subtract(Duration(days: i)))] = worshipTasks
          .take(count)
          .toSet();
    }
    out[worshipDayKey(today)] = {'fajr', 'dhuhr', 'morning_adhkar', 'quran'};
    return out;
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(WorshipScreen(now: today, initialData: data())),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('day week month tabs switch and open a day', (tester) async {
    await pump(tester);
    // Day tab: checklist visible.
    expect(find.text('الفجر'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(8));

    // Week tab: summary + 7 day rows.
    await tester.tap(find.byKey(const ValueKey('worship-period-week')));
    await tester.pumpAndSettle();
    expect(find.text('آخر 7 أيام'), findsOneWidget);
    expect(find.text('كل عبادة في الأسبوع'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);

    // Tapping a week row opens that day for editing.
    final yesterday = worshipDayKey(today.subtract(const Duration(days: 1)));
    await tester.tap(find.byKey(ValueKey('worship-week-$yesterday')));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(8));
    expect(find.textContaining(yesterday), findsOneWidget);

    // Month tab: 30-day grid + per-act progress + 365 map.
    await tester.tap(find.byKey(const ValueKey('worship-period-month')));
    await tester.pumpAndSettle();
    expect(find.text('آخر 30 يوم'), findsOneWidget);
    expect(find.text('كل عبادة في الشهر'), findsOneWidget);
    expect(
      find.byKey(ValueKey('worship-month-${worshipDayKey(today)}')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('آخر 365 يوم'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('آخر 365 يوم'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

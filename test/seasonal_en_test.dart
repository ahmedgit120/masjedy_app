import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/seasonal/kahf_repository.dart';
import 'package:mosques_app/features/seasonal/views/kahf_screen.dart';
import 'package:mosques_app/features/seasonal/views/ramadan_screen.dart';
import 'package:mosques_app/features/seasonal/views/seasonal_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// English Phase 3 screens. One testWidgets per file (like the
/// adhkar tests): EasyLocalization only loads translations
/// reliably for the first widget test in a file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('EN screens: hub small, ramadan times, kahf tablet', (
    tester,
  ) async {
    final dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
    final verses = KahfRepository.parse(
      File(kKahfAssetPath).readAsStringSync(),
    );

    Future<void> pumpAt(Widget child, Size size) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(
        wrapScreenshot(child, locale: const Locale('en')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }

    addTearDown(tester.view.reset);

    // Hub, small phone (320x568 logical), out of season.
    await pumpAt(
      SeasonalScreen(now: DateTime(2026, 12, 23), hijriOffset: 0),
      const Size(640, 1136),
    );
    expect(find.text('Ramadan & Friday'), findsWidgets);
    expect(find.textContaining('days until Ramadan'), findsOneWidget);
    expect(find.text('Friday in 2 days'), findsOneWidget);

    // Ramadan with iftar/imsak + countdown (Friday 3 Ramadan 1447).
    final times = RamadanTimes(
      fajrHhMm: '05:12',
      maghribHhMm: '18:02',
      fajrInstant: DateTime.utc(2026, 2, 20, 3, 12),
      maghribInstant: DateTime.utc(2026, 2, 20, 16, 2),
      fajrTomorrowInstant: DateTime.utc(2026, 2, 21, 3, 11),
      timezoneIsFallback: false,
    );
    await pumpAt(
      RamadanScreen(
        now: DateTime.utc(2026, 2, 20, 10),
        hijriOffset: 0,
        timesLoader: () async => times,
        dataset: dataset,
      ),
      const Size(780, 1688),
    );
    expect(find.text('Day 3 of Ramadan (30 days)'), findsOneWidget);
    expect(find.text('05:12'), findsOneWidget);
    expect(find.text('18:02'), findsOneWidget);
    expect(find.textContaining('Iftar in 6h 2m'), findsOneWidget);
    expect(find.text('Invocations for breaking the fast'), findsOneWidget);

    // Kahf reader, tablet width, EN chrome, verbatim Arabic text.
    await pumpAt(KahfScreen(verses: verses), const Size(1668, 2388));
    expect(find.text('Surah Al-Kahf'), findsWidgets);
    expect(find.text(verses.first.text), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('110'),
      1200,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('110'), findsOneWidget);
    // Tanzil attribution moved to More -> licenses (Ahmed
    // 2027-01-01: all licenses collect there); the reader itself
    // no longer carries the footer. Verbatim notice is pinned in
    // seasonal_test and shown on the licenses screen.
    expect(find.textContaining('CHANGING IT IS NOT ALLOWED'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/seasonal/kahf_repository.dart';
import 'package:mosques_app/features/seasonal/seasonal_logic.dart';
import 'package:mosques_app/features/seasonal/views/friday_screen.dart';
import 'package:mosques_app/features/seasonal/views/kahf_screen.dart';
import 'package:mosques_app/features/seasonal/views/ramadan_screen.dart';
import 'package:mosques_app/features/seasonal/views/seasonal_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  group('seasonal logic (Umm al-Qura, Ramadan 1447 = 2026-02-18..03-19)', () {
    test('day before Ramadan: countdown 1, not highlighted by Ramadan', () {
      final s = seasonalStateFor(DateTime.utc(2026, 2, 17));
      expect(s.isRamadan, isFalse);
      expect(s.daysUntilRamadan, 1);
      expect(s.nextRamadanStart, DateTime.utc(2026, 2, 18));
      expect(s.ramadanNear, isTrue);
    });

    test('first day of Ramadan', () {
      final s = seasonalStateFor(DateTime.utc(2026, 2, 18));
      expect(s.isRamadan, isTrue);
      expect(s.ramadanDay, 1);
      expect(s.ramadanLength, 30);
      expect(s.ramadanDaysRemaining, 30);
      expect(s.daysUntilRamadan, 0);
      expect(s.highlighted, isTrue);
      expect(s.isLastTenNights, isFalse);
    });

    test('mid Ramadan points countdown at next year', () {
      final s = seasonalStateFor(DateTime.utc(2026, 3, 1)); // 12 Ramadan
      expect(s.ramadanDay, 12);
      expect(s.daysUntilRamadan, greaterThan(300));
    });

    test('last ten / odd night flags', () {
      // 21 Ramadan 1447 = 2026-03-10, 22 = 03-11, 30 = 03-19.
      final d21 = seasonalStateFor(DateTime.utc(2026, 3, 10));
      expect(d21.ramadanDay, 21);
      expect(d21.isLastTenNights, isTrue);
      expect(d21.isOddLastTenNight, isTrue);
      final d22 = seasonalStateFor(DateTime.utc(2026, 3, 11));
      expect(d22.isOddLastTenNight, isFalse);
      final d30 = seasonalStateFor(DateTime.utc(2026, 3, 19));
      expect(d30.ramadanDaysRemaining, 1);
      final shawwal = seasonalStateFor(DateTime.utc(2026, 3, 20));
      expect(shawwal.isRamadan, isFalse);
    });

    test('display offset relabels the seasonal day', () {
      // 2026-02-17 +1 offset labels as 1 Ramadan.
      final s = seasonalStateFor(DateTime.utc(2026, 2, 17), hijriOffset: 1);
      expect(s.isRamadan, isTrue);
      expect(s.ramadanDay, 1);
    });

    test('Friday / Thursday visibility', () {
      final fri = seasonalStateFor(DateTime.utc(2026, 12, 25));
      expect(fri.isFriday, isTrue);
      expect(fri.daysUntilFriday, 0);
      expect(fri.kahfHighlighted, isTrue);
      expect(fri.highlighted, isTrue);
      final thu = seasonalStateFor(DateTime.utc(2026, 12, 24));
      expect(thu.isThursday, isTrue);
      expect(thu.daysUntilFriday, 1);
      expect(thu.kahfHighlighted, isTrue);
      final wed = seasonalStateFor(DateTime.utc(2026, 12, 23));
      expect(wed.daysUntilFriday, 2);
      expect(wed.kahfHighlighted, isFalse);
      final sat = seasonalStateFor(DateTime.utc(2026, 12, 26));
      expect(sat.daysUntilFriday, 6);
    });

    test('fridayOfWeek + checklist key are per-Friday', () {
      expect(
        fridayOfWeek(DateTime.utc(2026, 12, 23)),
        DateTime.utc(2026, 12, 25),
      );
      expect(
        fridayOfWeek(DateTime.utc(2026, 12, 25)),
        DateTime.utc(2026, 12, 25),
      );
      expect(
        fridayOfWeek(DateTime.utc(2026, 12, 26)),
        DateTime.utc(2027, 1, 1),
      );
      expect(
        fridayChecklistKey(DateTime.utc(2026, 12, 25)),
        'friday_sunan_2026-12-25',
      );
      expect(kFridaySunanIds.length, 8);
      expect(kFridaySunanIds.toSet().length, 8);
    });
  });

  group('next fasting event', () {
    final fajr = DateTime.utc(2026, 2, 20, 3);
    final maghrib = DateTime.utc(2026, 2, 20, 15, 30);
    final tomorrow = DateTime.utc(2026, 2, 21, 3);

    test('before fajr -> imsak today', () {
      final n = nextFastingEvent(
        now: DateTime.utc(2026, 2, 20, 1),
        fajrToday: fajr,
        maghribToday: maghrib,
        fajrTomorrow: tomorrow,
      )!;
      expect(n.event, FastingEvent.imsak);
      expect(n.isTomorrow, isFalse);
    });

    test('daytime -> iftar', () {
      final n = nextFastingEvent(
        now: DateTime.utc(2026, 2, 20, 10),
        fajrToday: fajr,
        maghribToday: maghrib,
        fajrTomorrow: tomorrow,
      )!;
      expect(n.event, FastingEvent.iftar);
      expect(
        n.remainingFrom(DateTime.utc(2026, 2, 20, 10)),
        const Duration(hours: 5, minutes: 30),
      );
    });

    test('after maghrib -> tomorrow imsak; null without tomorrow', () {
      final n = nextFastingEvent(
        now: DateTime.utc(2026, 2, 20, 18),
        fajrToday: fajr,
        maghribToday: maghrib,
        fajrTomorrow: tomorrow,
      )!;
      expect(n.event, FastingEvent.imsak);
      expect(n.isTomorrow, isTrue);
      expect(
        nextFastingEvent(
          now: DateTime.utc(2026, 2, 20, 18),
          fajrToday: fajr,
          maghribToday: maghrib,
        ),
        isNull,
      );
    });
  });

  group('Kahf Tanzil asset integrity', () {
    final raw = File(kKahfAssetPath).readAsStringSync();

    test('110 verses in order, verbatim hash pinned', () {
      final verses = KahfRepository.parse(raw);
      expect(verses.length, 110);
      expect(verses.first.number, 1);
      expect(verses.last.number, 110);
      // Byte length + FNV-1a hash + exact boundary verses pin
      // the verbatim asset (SHA-256 baec01bc...b150 recorded in
      // docs/content-licenses.md); any edit to the Quran text
      // (forbidden by Tanzil terms) breaks this test, including
      // a same-length edit to a middle verse.
      final bytes = utf8.encode(raw);
      expect(bytes.length, 28632);
      var hash = 0xcbf29ce484222325;
      for (final b in bytes) {
        hash ^= b;
        hash *= 0x100000001b3;
      }
      expect(hash, 0x93dab0ab6ff5126d);
      expect(raw.split('\n').first, startsWith('18|1|'));
      expect(
        verses.last.text,
        raw
            .split('\n')
            .firstWhere((l) => l.startsWith('18|110|'))
            .split('|')[2],
      );
    });

    test('copyright block kept in asset; attribution constant verbatim', () {
      expect(raw, contains('#  Tanzil Quran Text (Uthmani, Version 1.1)'));
      expect(raw, contains('Creative Commons Attribution 3.0'));
      expect(raw, contains('CHANGING IT IS NOT ALLOWED'));
      expect(
        kTanzilAttribution,
        contains('Copyright (C) 2007-2026 Tanzil Project'),
      );
      expect(kTanzilAttribution, contains('http://tanzil.net/updates/'));
    });

    test('parser rejects truncated / reordered assets', () {
      expect(() => KahfRepository.parse('18|1|x\n'), throwsFormatException);
      final lines = raw.split('\n');
      final swapped = [lines[1], lines[0], ...lines.skip(2)].join('\n');
      expect(() => KahfRepository.parse(swapped), throwsFormatException);
    });

    test('no network references in seasonal code', () {
      for (final path in [
        'lib/features/seasonal/kahf_repository.dart',
        'lib/features/seasonal/seasonal_logic.dart',
      ]) {
        final code = File(path).readAsStringSync();
        expect(code, isNot(contains('http://api')));
        expect(code, isNot(contains('Dio')));
      }
    });
  });

  group('translations parity for seasonal keys', () {
    test('ar/en key sets identical', () {
      final en =
          jsonDecode(File('assets/translations/en.json').readAsStringSync())
              as Map;
      final ar =
          jsonDecode(File('assets/translations/ar.json').readAsStringSync())
              as Map;
      expect(ar.keys.toSet(), en.keys.toSet());
      for (final id in kFridaySunanIds) {
        expect(en, contains('sunan_$id'));
        expect(ar, contains('sunan_$id'));
      }
    });
  });

  group('widgets', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(setUpScreenshotHarness);

    AdhkarDataset dataset() =>
        AdhkarRepository.parse(File(kAdhkarAssetPath).readAsStringSync());
    List<KahfVerse> verses() =>
        KahfRepository.parse(File(kKahfAssetPath).readAsStringSync());

    Future<void> pumpAt(
      WidgetTester tester,
      Widget child, {
      Locale locale = const Locale('ar'),
      Size size = const Size(780, 1688),
      Map<String, Object> prefs = const {},
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      // setMockInitialValues alone does not drop the cached
      // instance from an earlier pump in the same test.
      await (await SharedPreferences.getInstance()).reload();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapScreenshot(child, locale: locale));
      // EasyLocalization loads translations async; give it real time
      // (same pattern as the screenshot tests' capture()).
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }

    testWidgets('AR screens: hub, ramadan, friday, kahf', (tester) async {
      // Friday 3 Ramadan 1447.
      await pumpAt(
        tester,
        SeasonalScreen(now: DateTime(2026, 2, 20), hijriOffset: 0),
      );
      expect(find.text('رمضان والجمعة'), findsWidgets);
      expect(find.textContaining('اليوم 3 من رمضان'), findsOneWidget);
      expect(find.text('اليوم هو الجمعة'), findsOneWidget);
      expect(find.text('سورة الكهف'), findsOneWidget);

      await pumpAt(
        tester,
        RamadanScreen(
          now: DateTime(2026, 12, 23),
          hijriOffset: 0,
          timesLoader: () async => null,
          dataset: dataset(),
        ),
      );
      expect(find.textContaining('حدّد موقعك'), findsOneWidget);
      expect(find.text('الدعاء عند إفطار الصائم'), findsOneWidget);

      await pumpAt(
        tester,
        FridayScreen(
          now: DateTime(2026, 12, 25),
          dataset: dataset(),
          initialChecked: const {'ghusl'},
        ),
      );
      expect(find.text('اليوم هو الجمعة'), findsOneWidget);
      expect(find.textContaining('أُنجز 1 من 8'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sunan-kahf')));
      await tester.pumpAndSettle();
      expect(find.textContaining('أُنجز 2 من 8'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList('friday_sunan_2026-12-25'),
        containsAll(['ghusl', 'kahf']),
      );

      await pumpAt(tester, KahfScreen(verses: verses()));
      expect(find.text('سورة الكهف'), findsWidgets);
      expect(find.text(verses().first.text), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('110'),
        1200,
        maxScrolls: 100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('110'), findsOneWidget);

      // Continue-from-bookmark must reach a far verse that a
      // lazy list would not have built yet (regression: the
      // button silently did nothing for verse 100).
      // UniqueKey: a same-type pump would reuse the previous
      // KahfScreen state and never see initialLastVerse.
      await pumpAt(
        tester,
        KahfScreen(key: UniqueKey(), verses: verses(), initialLastVerse: 100),
      );
      expect(find.textContaining('أكمل من الآية 100'), findsOneWidget);
      await tester.tap(find.textContaining('أكمل من الآية 100'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final verse100 = find.text('100');
      expect(verse100, findsOneWidget);
      final top = tester.getTopLeft(verse100).dy;
      expect(top, greaterThanOrEqualTo(0));
      expect(top, lessThan(844)); // logical viewport height
      expect(tester.takeException(), isNull);
    });
  });
}

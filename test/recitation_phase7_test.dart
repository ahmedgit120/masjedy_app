import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/recitation/recitation_disabled_card.dart';
import 'package:mosques_app/features/mushaf/recitation/recitation_gate.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';

import 'screenshot_mosque_harness.dart';

/// Phase 7: recitation licensing gate stays closed — disabled
/// structure only, no audio URLs/network/cache anywhere in the
/// recitation feature.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MushafVerse> verses;
  setUpAll(() async {
    await setUpScreenshotHarness();
    verses = await MushafRepository().loadSurah(1);
  });

  test('gate is disabled with no bundled/network audio', () {
    expect(RecitationGate.isEnabled, isFalse);
    expect(
      RecitationGate.availability,
      RecitationAvailability.disabledLicensing,
    );
    expect(RecitationGate.hasBundledAudio, isFalse);
    expect(RecitationGate.hasNetworkAudio, isFalse);
  });

  test('recitation feature contains no URLs or network code', () {
    final dir = Directory('lib/features/mushaf/recitation');
    final files = dir.listSync().whereType<File>().toList();
    expect(files, isNotEmpty);
    for (final file in files) {
      final src = file.readAsStringSync();
      expect(src, isNot(contains('http://')), reason: file.path);
      expect(src, isNot(contains('https://')), reason: file.path);
      expect(src, isNot(contains('Dio')), reason: file.path);
      expect(src, isNot(contains('HttpClient')), reason: file.path);
      expect(src.toLowerCase(), isNot(contains('.mp3')), reason: file.path);
    }
  });

  testWidgets('reader shows disabled recitation card', (tester) async {
    await tester.pumpWidget(
      wrapScreenshot(
        MushafReaderScreen(
          surah: 1,
          verses: verses,
          initialLastRead: const MushafPosition(1, 1),
          initialBookmarks: const [],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(RecitationDisabledCard), findsOneWidget);
    final buttons = tester.widgetList<ButtonStyleButton>(
      find.descendant(
        of: find.byType(RecitationDisabledCard),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(buttons.length, 2);
    for (final b in buttons) {
      expect(b.onPressed, isNull, reason: 'controls must stay disabled');
    }
    expect(tester.takeException(), isNull);
  });
}

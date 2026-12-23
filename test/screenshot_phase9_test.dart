import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/services/home_widget_service.dart';

import 'screenshot_mosque_harness.dart';

/// Screenshot evidence for Ahmed (Phase 9): rendered preview of the
/// two home widgets (next prayer + countdown, today's times) in
/// Arabic and English, built from the same payload logic the
/// native widgets consume. This is a code-rendered preview, NOT a
/// device/launcher screenshot — Android launcher rendering and iOS
/// WidgetKit still need a real device / Mac (docs/phase9-widgets.md).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => setUpScreenshotHarness());

  // Fixed sample day (Cairo-like times) so the preview is stable.
  final base = DateTime(2026, 12, 24, 5, 12);
  Map<String, DateTime> sampleDay() => {
    'Fajr': base,
    'Sunrise': base.add(const Duration(hours: 1, minutes: 38)),
    'Dhuhr': base.add(const Duration(hours: 6, minutes: 42)),
    'Asr': base.add(const Duration(hours: 9, minutes: 47)),
    'Maghrib': base.add(const Duration(hours: 12, minutes: 5)),
    'Isha': base.add(const Duration(hours: 13, minutes: 28)),
  };

  String fmt(DateTime d, {bool arabic = false}) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    final suffix = arabic
        ? (d.hour >= 12 ? 'م' : 'ص')
        : (d.hour >= 12 ? 'PM' : 'AM');
    return '$h:$m $suffix';
  }

  Widget preview(String lang) {
    final arabic = lang == 'ar';
    final payload = HomeWidgetService.buildPayload(
      [sampleDay()],
      languageCode: lang,
      ianaTimezone: 'Africa/Cairo',
      updatedAt: base,
    )!;
    final now = base.add(const Duration(hours: 8)); // after Dhuhr
    final next = HomeWidgetService.nextPrayer(
      payload,
      now.millisecondsSinceEpoch,
    )!;
    final nextAt = DateTime.fromMillisecondsSinceEpoch(next.epochMs);
    final remaining = nextAt.difference(now);
    final countdown =
        '${remaining.inHours}:'
        '${(remaining.inMinutes % 60).toString().padLeft(2, '0')}:'
        '${(remaining.inSeconds % 60).toString().padLeft(2, '0')}';
    final day = sampleDay();

    BoxDecoration card() => BoxDecoration(
      color: AppColor.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColor.primaryContainer),
    );

    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Material(
        color: AppColor.surfaceDim,
        // Harness loads IBMPlexSansArabic; without naming it the
        // test font renders boxes.
        textStyle: const TextStyle(fontFamily: 'IBMPlexSansArabic'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                arabic ? 'ودجت الشاشة الرئيسية' : 'Home-screen widgets',
                style: const TextStyle(
                  color: AppColor.primaryColor1,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Next-prayer widget (2x2).
                  Container(
                    width: 170,
                    padding: const EdgeInsets.all(14),
                    decoration: card(),
                    child: Column(
                      children: [
                        Text(
                          arabic ? 'الصلاة التالية' : 'Next prayer',
                          style: const TextStyle(
                            color: AppColor.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          HomeWidgetService.localizedName(next.name, lang),
                          style: const TextStyle(
                            color: AppColor.primaryColor1,
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          fmt(nextAt, arabic: arabic),
                          style: const TextStyle(
                            color: AppColor.onSurface,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          countdown,
                          style: const TextStyle(
                            color: AppColor.secondaryColor,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      arabic
                          ? 'العدّاد يتحرك كل ثانية، والاسم والوقت يتحدثان مع كل إعادة جدولة.'
                          : 'Countdown ticks every second; name and time refresh on every reschedule.',
                      style: const TextStyle(
                        color: AppColor.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              // Prayer-times widget (4x3).
              Container(
                padding: const EdgeInsets.all(14),
                decoration: card(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      arabic ? 'مواقيت الصلاة' : 'Prayer times',
                      style: const TextStyle(
                        color: AppColor.primaryColor1,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final e in day.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                HomeWidgetService.localizedName(e.key, lang),
                                style: TextStyle(
                                  color: e.key == next.name
                                      ? AppColor.primaryColor1
                                      : AppColor.onSurface,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              fmt(e.value, arabic: arabic),
                              style: TextStyle(
                                color: e.key == next.name
                                    ? AppColor.primaryColor1
                                    : AppColor.onSurface,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Preview rendered from code — not a device screenshot.',
                style: TextStyle(color: AppColor.textSecondary, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> shoot(WidgetTester tester, String lang) async {
    tester.view.physicalSize = const Size(780, 1250);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: boundaryKey, child: preview(lang)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/masjedy-phase9-$lang-widgets.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('phase9 Arabic widget preview', (tester) async {
    await shoot(tester, 'ar');
  });

  testWidgets('phase9 English widget preview', (tester) async {
    await shoot(tester, 'en');
  });
}

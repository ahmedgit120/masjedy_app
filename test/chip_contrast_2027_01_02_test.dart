import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/theme/app_theme.dart';

// Ahmed 2027-01-02: selected «15 دقيقة» chip was grey with an
// unreadable label. Selected chips/segments must be solid gold with
// an explicit label colour at WCAG AA contrast (>= 4.5:1) in both
// themes, whichever mode AppColor currently points at.
double _contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final hi = math.max(lum(a), lum(b));
  final lo = math.min(lum(a), lum(b));
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // Themes use ScreenUtil `.r` radii, so build them inside a
  // ScreenUtilInit tree like the app does.
  Future<ThemeData> build(WidgetTester tester, bool dark) async {
    late ThemeData theme;
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, _) {
          theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
          return const SizedBox.shrink();
        },
      ),
    );
    return theme;
  }

  for (final (name, dark) in [('dark', true), ('light', false)]) {
    testWidgets('$name selected/unselected chip contrast', (tester) async {
      final theme = await build(tester, dark);
      final chip = theme.chipTheme;
      expect(chip.selectedColor, isNotNull);
      expect(chip.selectedColor!.a, 1.0, reason: 'selected chip is solid');
      expect(chip.secondaryLabelStyle?.color, isNotNull);
      expect(chip.checkmarkColor, chip.secondaryLabelStyle!.color);
      expect(
        _contrast(chip.secondaryLabelStyle!.color!, chip.selectedColor!),
        greaterThanOrEqualTo(4.5),
      );
      expect(chip.labelStyle?.color, isNotNull);
      expect(
        _contrast(chip.labelStyle!.color!, chip.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('$name segmented button selected contrast', (tester) async {
      final theme = await build(tester, dark);
      final style = theme.segmentedButtonTheme.style!;
      final bg = style.backgroundColor!.resolve({WidgetState.selected})!;
      final fg = style.foregroundColor!.resolve({WidgetState.selected})!;
      expect(bg.a, 1.0);
      expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5));
      final fgOff = style.foregroundColor!.resolve({});
      expect(fgOff, isNotNull);
      expect(
        _contrast(fgOff!, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}

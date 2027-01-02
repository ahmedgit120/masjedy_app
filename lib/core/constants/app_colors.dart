import 'package:flutter/material.dart';

/// App palette. Dark is the original navy/gold design; light is a
/// cream/white palette with darkened gold for contrast. Colours are
/// getters keyed by [isDark], which ThemeCubit/app set before build,
/// so the 600+ existing AppColor call sites follow the theme.
class AppColor {
  static bool isDark = true;

  static Color get primaryColor =>
      isDark ? const Color(0xFF0C1830) : const Color(0xFF16284A);
  static Color get primaryColor1 =>
      isDark ? const Color(0xFFD9B36A) : const Color(0xFF7A5C14);
  static Color get primaryContainer =>
      isDark ? const Color(0xFF8B7335) : const Color(0xFFE4D29A);
  static Color get onPrimary =>
      isDark ? const Color(0xFF3C2F00) : const Color(0xFFFFFFFF);
  static Color get secondaryColor =>
      isDark ? const Color(0xFFC9A355) : const Color(0xFF7A5C14);
  static Color get onSecondary =>
      isDark ? const Color(0xFF2A2000) : const Color(0xFFFFFFFF);
  static Color get badgeGold =>
      isDark ? const Color(0xFFF0D9A0) : const Color(0xFF7A5C14);
  static Color get surface =>
      isDark ? const Color(0xFF0C1830) : const Color(0xFFFFFBF2);
  static Color get surfaceDim =>
      isDark ? const Color(0xFF050D1D) : const Color(0xFFF7F1E3);
  static Color get surfaceContainer =>
      isDark ? const Color(0xFF101F3C) : const Color(0xFFFFFFFF);
  static Color get surfaceContainerHigh =>
      isDark ? const Color(0xFF16294E) : const Color(0xFFF1E8D2);
  static Color get surfaceContainerHighest =>
      isDark ? const Color(0xFF1D2E52) : const Color(0xFFE9DDBE);
  static Color get surfaceContainerLow =>
      isDark ? const Color(0xFF0A1730) : const Color(0xFFFFF8EA);
  static Color get surfaceBright =>
      isDark ? const Color(0xFF22345A) : const Color(0xFFEFE3C8);
  static Color get surfaceVariant =>
      isDark ? const Color(0xFF16294E) : const Color(0xFFF1E8D2);
  static Color get accentTeal =>
      isDark ? const Color(0xFFF0D9A0) : const Color(0xFF6E5410);
  static Color get textSecondary =>
      isDark ? const Color(0xFF9AA7BF) : const Color(0xFF4A5568);
  static Color get appBarColor =>
      isDark ? const Color(0xFF0C1830) : const Color(0xFFF7F1E3);
  static Color get backgroundColor1 =>
      isDark ? const Color(0xFF050D1D) : const Color(0xFFF7F1E3);
  static Color get mainNavColor =>
      isDark ? const Color(0xFF101F3C) : const Color(0xFFFFFFFF);
  static Color get appBarTextColor =>
      isDark ? const Color(0xFFD9B36A) : const Color(0xFF7A5C14);
  static Color get darkCard =>
      isDark ? const Color(0xFF101F3C) : const Color(0xFFFFFFFF);
  static Color get onSurface =>
      isDark ? const Color(0xFFEDE6D4) : const Color(0xFF162033);
  static Color get onSurfaceVariant =>
      isDark ? const Color(0xFFC0BAA8) : const Color(0xFF3D4657);
  static Color get outline =>
      isDark ? const Color(0xFF6B6A60) : const Color(0xFF6B7280);
  static Color get outlineVariant =>
      isDark ? const Color(0xFF22345A) : const Color(0xFFD8CFB8);
  static Color get errorColor =>
      isDark ? const Color(0xFFCF6679) : const Color(0xFFB3261E);
  static Color get backgroundColor =>
      isDark ? const Color(0xFFF5F0E6) : const Color(0xFFF7F1E3);
  static const Color white = Colors.white;
  static const Color black = Colors.black;
  static const Color grayColor = Colors.grey;
}

import 'package:flutter/material.dart';

/// App palette. Dark is the original navy/gold design; light is a
/// cream/white palette with darkened gold for contrast. Colours are
/// getters keyed by [isDark], which ThemeCubit/app set before build,
/// so the 600+ existing AppColor call sites follow the theme.
class AppColor {
  static bool isDark = true;

  static Color get primaryColor =>
      isDark ? const Color(0xFF0F1B33) : const Color(0xFF16284A);
  static Color get primaryColor1 =>
      isDark ? const Color(0xFFD4AF52) : const Color(0xFF7A5C14);
  static Color get primaryContainer =>
      isDark ? const Color(0xFF8B7335) : const Color(0xFFE4D29A);
  static Color get onPrimary =>
      isDark ? const Color(0xFF3C2F00) : const Color(0xFFFFFFFF);
  static Color get secondaryColor =>
      isDark ? const Color(0xFFC8A84E) : const Color(0xFF7A5C14);
  static Color get onSecondary =>
      isDark ? const Color(0xFF2A2000) : const Color(0xFFFFFFFF);
  static Color get badgeGold =>
      isDark ? const Color(0xFFDFC87C) : const Color(0xFF7A5C14);
  static Color get surface =>
      isDark ? const Color(0xFF0F1B33) : const Color(0xFFFFFBF2);
  static Color get surfaceDim =>
      isDark ? const Color(0xFF0B1528) : const Color(0xFFF7F1E3);
  static Color get surfaceContainer =>
      isDark ? const Color(0xFF162040) : const Color(0xFFFFFFFF);
  static Color get surfaceContainerHigh =>
      isDark ? const Color(0xFF1E2A4A) : const Color(0xFFF1E8D2);
  static Color get surfaceContainerHighest =>
      isDark ? const Color(0xFF243352) : const Color(0xFFE9DDBE);
  static Color get surfaceContainerLow =>
      isDark ? const Color(0xFF111C36) : const Color(0xFFFFF8EA);
  static Color get surfaceBright =>
      isDark ? const Color(0xFF2A3A5C) : const Color(0xFFEFE3C8);
  static Color get surfaceVariant =>
      isDark ? const Color(0xFF1E2A4A) : const Color(0xFFF1E8D2);
  static Color get accentTeal =>
      isDark ? const Color(0xFFE8D5A0) : const Color(0xFF6E5410);
  static Color get textSecondary =>
      isDark ? const Color(0xFF9AA4B8) : const Color(0xFF4A5568);
  static Color get appBarColor =>
      isDark ? const Color(0xFF0F1B33) : const Color(0xFFF7F1E3);
  static Color get backgroundColor1 =>
      isDark ? const Color(0xFF0B1528) : const Color(0xFFF7F1E3);
  static Color get mainNavColor =>
      isDark ? const Color(0xFF162040) : const Color(0xFFFFFFFF);
  static Color get appBarTextColor =>
      isDark ? const Color(0xFFD4AF52) : const Color(0xFF7A5C14);
  static Color get darkCard =>
      isDark ? const Color(0xFF162040) : const Color(0xFFFFFFFF);
  static Color get onSurface =>
      isDark ? const Color(0xFFE4E0D6) : const Color(0xFF162033);
  static Color get onSurfaceVariant =>
      isDark ? const Color(0xFFC0BAA8) : const Color(0xFF3D4657);
  static Color get outline =>
      isDark ? const Color(0xFF6B6A60) : const Color(0xFF6B7280);
  static Color get outlineVariant =>
      isDark ? const Color(0xFF3A3D4A) : const Color(0xFFD8CFB8);
  static Color get errorColor =>
      isDark ? const Color(0xFFCF6679) : const Color(0xFFB3261E);
  static Color get backgroundColor =>
      isDark ? const Color(0xFFF5F0E6) : const Color(0xFFF7F1E3);
  static const Color white = Colors.white;
  static const Color black = Colors.black;
  static const Color grayColor = Colors.grey;
}

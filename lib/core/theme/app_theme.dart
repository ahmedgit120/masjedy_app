import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../constants/app_colors.dart';

class AppTheme {
  // Explicit light values (matching AppColor's light palette) so
  // building both themes while dark is selected stays correct.
  static ThemeData get lightTheme => ThemeData(
    brightness: Brightness.light,
    primaryColor: const Color(0xFF7A5C14),
    scaffoldBackgroundColor: const Color(0xFFF7F1E3),
    fontFamily: 'IBMPlexSansArabic',
    colorScheme: const ColorScheme.light(
      primary: Color(0xFF7A5C14),
      onPrimary: Colors.white,
      secondary: Color(0xFF7A5C14),
      surface: Color(0xFFFFFBF2),
      onSurface: Color(0xFF162033),
      surfaceContainerHighest: Color(0xFFE9DDBE),
      surfaceContainerHigh: Color(0xFFF1E8D2),
      surfaceContainer: Colors.white,
      surfaceContainerLow: Color(0xFFFFF8EA),
      outline: Color(0xFF6B7280),
      outlineVariant: Color(0xFFD8CFB8),
      error: Color(0xFFB3261E),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFF7F1E3),
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: true,
      iconTheme: IconThemeData(color: Color(0xFF7A5C14)),
      titleTextStyle: TextStyle(
        fontFamily: 'IBMPlexSansArabic',
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: Color(0xFF162033),
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.r)),
    ),
  );

  static ThemeData get darkTheme => ThemeData(
    brightness: Brightness.dark,
    primaryColor: AppColor.primaryColor1,
    scaffoldBackgroundColor: AppColor.surfaceDim,
    fontFamily: 'IBMPlexSansArabic',
    colorScheme: ColorScheme.dark(
      primary: AppColor.primaryColor1,
      onPrimary: AppColor.onPrimary,
      secondary: AppColor.secondaryColor,
      surface: AppColor.surface,
      onSurface: AppColor.onSurface,
      surfaceContainerHighest: AppColor.surfaceContainerHighest,
      surfaceContainerHigh: AppColor.surfaceContainerHigh,
      surfaceContainer: AppColor.surfaceContainer,
      surfaceContainerLow: AppColor.surfaceContainerLow,
      outline: AppColor.outline,
      outlineVariant: AppColor.outlineVariant,
      error: AppColor.errorColor,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColor.surfaceDim,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: true,
      iconTheme: IconThemeData(color: AppColor.primaryColor1),
      titleTextStyle: TextStyle(
        fontFamily: 'IBMPlexSansArabic',
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: AppColor.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColor.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.r)),
    ),
  );
}

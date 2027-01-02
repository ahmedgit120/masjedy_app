import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../constants/app_colors.dart';

class AppTheme {
  // Selected chips/segments are solid gold with an explicit
  // high-contrast label + checkmark. The old dark theme only set a
  // translucent-gold selectedColor, so Material's default dark
  // selected-label colour sat on a muddy grey-gold chip and was
  // unreadable (Ahmed, 2027-01-02: the selected «15 دقيقة» chip);
  // the light theme had no chip theme at all. Colours are explicit
  // per theme (not AppColor getters) so building both themes while
  // either mode is selected stays correct.
  static ChipThemeData _chipTheme({
    required Color background,
    required Color selected,
    required Color label,
    required Color selectedLabel,
    required Color side,
  }) => ChipThemeData(
    backgroundColor: background,
    selectedColor: selected,
    checkmarkColor: selectedLabel,
    labelStyle: TextStyle(
      fontFamily: 'IBMPlexSansArabic',
      color: label,
      fontWeight: FontWeight.w600,
    ),
    secondaryLabelStyle: TextStyle(
      fontFamily: 'IBMPlexSansArabic',
      color: selectedLabel,
      fontWeight: FontWeight.bold,
    ),
    side: BorderSide(color: side),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.r)),
  );

  static SegmentedButtonThemeData _segmentedTheme({
    required Color selected,
    required Color label,
    required Color selectedLabel,
    required Color side,
  }) => SegmentedButtonThemeData(
    style: ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (st) =>
            st.contains(WidgetState.selected) ? selected : Colors.transparent,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (st) => st.contains(WidgetState.selected) ? selectedLabel : label,
      ),
      iconColor: WidgetStateProperty.resolveWith(
        (st) => st.contains(WidgetState.selected) ? selectedLabel : label,
      ),
      side: WidgetStatePropertyAll(BorderSide(color: side)),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: 'IBMPlexSansArabic', fontWeight: FontWeight.w600),
      ),
    ),
  );

  // Explicit per-theme switch colours. The light theme had no
  // switch theme at all (Material defaults: pale thumb on pale
  // track) and the dark one read AppColor getters, so building it
  // while light was selected baked in light colours. Thumb vs
  // track contrast >= 4.5:1 in both states, both themes.
  static SwitchThemeData _switchTheme({
    required Color selectedThumb,
    required Color selectedTrack,
    required Color thumb,
    required Color track,
    required Color trackOutline,
  }) => SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith(
      (st) => st.contains(WidgetState.selected) ? selectedThumb : thumb,
    ),
    trackColor: WidgetStateProperty.resolveWith(
      (st) => st.contains(WidgetState.selected) ? selectedTrack : track,
    ),
    trackOutlineColor: WidgetStateProperty.resolveWith(
      (st) => st.contains(WidgetState.selected) ? selectedTrack : trackOutline,
    ),
  );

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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20.r),
        side: BorderSide(color: const Color(0xFF7A5C14).withValues(alpha: .22)),
      ),
    ),
    chipTheme: _chipTheme(
      background: const Color(0xFFF1E8D2),
      selected: const Color(0xFF7A5C14),
      label: const Color(0xFF162033),
      selectedLabel: Colors.white,
      side: const Color(0xFF7A5C14),
    ),
    segmentedButtonTheme: _segmentedTheme(
      selected: const Color(0xFF7A5C14),
      label: const Color(0xFF162033),
      selectedLabel: Colors.white,
      side: const Color(0xFF7A5C14),
    ),
    switchTheme: _switchTheme(
      selectedThumb: Colors.white,
      selectedTrack: const Color(0xFF7A5C14),
      thumb: const Color(0xFF3D4657),
      track: const Color(0xFFE9DDBE),
      trackOutline: const Color(0xFF6B7280),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: const Color(0xFF7A5C14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20.r),
        side: BorderSide(color: const Color(0xFF7A5C14).withValues(alpha: .22)),
      ),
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20.r),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: .22)),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColor.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26.r)),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: .35)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColor.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24.r),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: .35)),
      ),
    ),
    chipTheme: _chipTheme(
      background: const Color(0xFF16294E),
      selected: const Color(0xFFD9B36A),
      label: const Color(0xFFEDE6D4),
      selectedLabel: const Color(0xFF3C2F00),
      side: const Color(0xFFD9B36A),
    ),
    segmentedButtonTheme: _segmentedTheme(
      selected: const Color(0xFFD9B36A),
      label: const Color(0xFFEDE6D4),
      selectedLabel: const Color(0xFF3C2F00),
      side: const Color(0xFFD9B36A),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColor.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16.r),
        borderSide: BorderSide(color: AppColor.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16.r),
        borderSide: BorderSide(color: AppColor.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16.r),
        borderSide: BorderSide(color: AppColor.primaryColor1, width: 1.4),
      ),
    ),
    switchTheme: _switchTheme(
      selectedThumb: const Color(0xFF3C2F00),
      selectedTrack: const Color(0xFFD9B36A),
      thumb: const Color(0xFFC0BAA8),
      track: const Color(0xFF1D2E52),
      trackOutline: const Color(0xFF9AA7BF),
    ),
    dividerTheme: DividerThemeData(
      color: AppColor.outlineVariant,
      thickness: .7,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: AppColor.primaryColor1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20.r),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: .22)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColor.primaryColor1,
      foregroundColor: AppColor.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18.r)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColor.surfaceContainerHigh,
      contentTextStyle: TextStyle(
        color: AppColor.onSurface,
        fontFamily: 'IBMPlexSansArabic',
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.r),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: .4)),
      ),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

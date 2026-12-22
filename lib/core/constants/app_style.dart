import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'app_colors.dart';

class AppStyle {
  static const String _font = 'IBMPlexSansArabic';

  // ── Bold (w700) ──
  static TextStyle get bold32 => TextStyle(
    fontFamily: _font,
    fontSize: 32.sp,
    fontWeight: FontWeight.w700,
    color: AppColor.onSurface,
  );
  static TextStyle get bold24 => TextStyle(
    fontFamily: _font,
    fontSize: 24.sp,
    fontWeight: FontWeight.w700,
    color: AppColor.onSurface,
  );
  static TextStyle get bold20 => TextStyle(
    fontFamily: _font,
    fontSize: 20.sp,
    fontWeight: FontWeight.w700,
    color: AppColor.onSurface,
  );
  static TextStyle get bold18 => TextStyle(
    fontFamily: _font,
    fontSize: 18.sp,
    fontWeight: FontWeight.w700,
    color: AppColor.onSurface,
  );
  static TextStyle get bold16 => TextStyle(
    fontFamily: _font,
    fontSize: 16.sp,
    fontWeight: FontWeight.w700,
    color: AppColor.onSurface,
  );

  // ── SemiBold (w600) ──
  static TextStyle get semiBold20 => TextStyle(
    fontFamily: _font,
    fontSize: 20.sp,
    fontWeight: FontWeight.w600,
    color: AppColor.onSurface,
  );
  static TextStyle get semiBold18 => TextStyle(
    fontFamily: _font,
    fontSize: 18.sp,
    fontWeight: FontWeight.w600,
    color: AppColor.onSurface,
  );
  static TextStyle get semiBold16 => TextStyle(
    fontFamily: _font,
    fontSize: 16.sp,
    fontWeight: FontWeight.w600,
    color: AppColor.onSurface,
  );
  static TextStyle get semiBold14 => TextStyle(
    fontFamily: _font,
    fontSize: 14.sp,
    fontWeight: FontWeight.w600,
    color: AppColor.onSurface,
  );

  // ── Medium (w500) ──
  static TextStyle get medium16 => TextStyle(
    fontFamily: _font,
    fontSize: 16.sp,
    fontWeight: FontWeight.w500,
    color: AppColor.onSurface,
  );
  static TextStyle get medium14 => TextStyle(
    fontFamily: _font,
    fontSize: 14.sp,
    fontWeight: FontWeight.w500,
    color: AppColor.onSurface,
  );
  static TextStyle get medium12 => TextStyle(
    fontFamily: _font,
    fontSize: 12.sp,
    fontWeight: FontWeight.w500,
    color: AppColor.onSurface,
  );

  // ── Regular (w400) ──
  static TextStyle get regular16 => TextStyle(
    fontFamily: _font,
    fontSize: 16.sp,
    fontWeight: FontWeight.w400,
    color: AppColor.onSurface,
  );
  static TextStyle get regular14 => TextStyle(
    fontFamily: _font,
    fontSize: 14.sp,
    fontWeight: FontWeight.w400,
    color: AppColor.onSurfaceVariant,
  );
  static TextStyle get regular12 => TextStyle(
    fontFamily: _font,
    fontSize: 12.sp,
    fontWeight: FontWeight.w400,
    color: AppColor.onSurfaceVariant,
  );
}

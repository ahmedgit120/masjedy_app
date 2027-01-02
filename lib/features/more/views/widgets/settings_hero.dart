import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';

/// Shared sub-settings hero (Ahmed 2027-01-02 approval sequence):
/// theme-aware gradient — navy/gold in dark, cream/gold in light,
/// never a navy block on the light theme — gold medallion, title,
/// subtitle and an optional status chip.
class SettingsHero extends StatelessWidget {
  const SettingsHero({
    super.key,
    this.icon,
    this.iconWidget,
    required this.title,
    this.subtitle,
    this.chip,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final String title;
  final String? subtitle;
  final String? chip;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: AppColor.isDark
              ? [AppColor.surfaceContainerHigh, AppColor.surfaceContainer]
              : [AppColor.surfaceContainer, AppColor.surfaceContainerHigh],
        ),
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 54.w,
            height: 54.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColor.primaryColor1.withValues(alpha: 0.16),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.45),
              ),
            ),
            // Center keeps a custom painter at its requested size;
            // without it the tight medallion constraints stretch the
            // painting edge-to-edge inside the circle.
            child: Center(
              child:
                  iconWidget ??
                  Icon(icon, color: AppColor.primaryColor1, size: 27.sp),
            ),
          ),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: AppColor.onSurface,
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null) ...[
                  SizedBox(height: 4.h),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      color: AppColor.textSecondary,
                      fontSize: 13.sp,
                      height: 1.45,
                    ),
                  ),
                ],
                if (chip != null) ...[
                  SizedBox(height: 8.h),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 3.h,
                    ),
                    decoration: BoxDecoration(
                      color: AppColor.primaryColor1.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999.r),
                      border: Border.all(
                        color: AppColor.primaryColor1.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      chip!,
                      style: TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        color: AppColor.primaryColor1,
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Gold-bordered section card with a gold-bar title, matching the
/// rest of the 2027-01-02 redesign.
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 16.h),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 4.w,
                height: 20.h,
                decoration: BoxDecoration(
                  color: AppColor.primaryColor1,
                  borderRadius: BorderRadius.circular(99.r),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: AppColor.onSurface,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            SizedBox(height: 6.h),
            Text(
              subtitle!,
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                color: AppColor.textSecondary,
                fontSize: 12.5.sp,
                height: 1.5,
              ),
            ),
          ],
          SizedBox(height: 12.h),
          child,
        ],
      ),
    );
  }
}

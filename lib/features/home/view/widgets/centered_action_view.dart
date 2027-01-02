import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';

class CenteredActionView extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final String? subtitle;
  final VoidCallback onRetry;
  final String retryLabel;
  final VoidCallback? onSecondary;
  final String? secondaryLabel;

  const CenteredActionView({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    this.subtitle,
    required this.onRetry,
    this.retryLabel = 'Retry',
    this.onSecondary,
    this.secondaryLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64.sp, color: iconColor),
            SizedBox(height: 24.h),
            Text(
              title,
              style: TextStyle(
                color: AppColor.onSurface,
                fontSize: 20.sp,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 12.h),
            Text(
              message,
              style: TextStyle(color: AppColor.textSecondary, fontSize: 14.sp),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null) ...[
              SizedBox(height: 8.h),
              Text(
                subtitle!,
                style: TextStyle(color: AppColor.errorColor, fontSize: 12.sp),
              ),
            ],
            SizedBox(height: 32.h),
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColor.accentTeal,
                padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 12.h),
              ),
              child: Text(
                retryLabel,
                style: TextStyle(
                  color: AppColor.onPrimary,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (onSecondary != null && secondaryLabel != null) ...[
              SizedBox(height: 12.h),
              TextButton(
                onPressed: onSecondary,
                child: Text(
                  secondaryLabel!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColor.textSecondary,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

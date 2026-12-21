import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_states.dart';

/// A city the user can pick manually when location permission is
/// unavailable; mosques load around its centre.
class ManualCity {
  final String nameAr;
  final String nameEn;
  final double lat;
  final double lng;
  const ManualCity(this.nameAr, this.nameEn, this.lat, this.lng);
}

const manualCities = <ManualCity>[
  ManualCity('القاهرة', 'Cairo', 30.0444, 31.2357),
  ManualCity('الإسكندرية', 'Alexandria', 31.2001, 29.9187),
  ManualCity('الرياض', 'Riyadh', 24.7136, 46.6753),
  ManualCity('جدة', 'Jeddah', 21.4858, 39.1925),
  ManualCity('مكة المكرمة', 'Makkah', 21.4225, 39.8262),
  ManualCity('المدينة المنورة', 'Madinah', 24.5247, 39.5692),
  ManualCity('دبي', 'Dubai', 25.2048, 55.2708),
  ManualCity('عمّان', 'Amman', 31.9454, 35.9284),
  ManualCity('الدوحة', 'Doha', 25.2854, 51.5310),
  ManualCity('الكويت', 'Kuwait City', 29.3759, 47.9774),
];

/// Explicit permission-denied state for the mosques tab: explains,
/// offers request/settings, and a manual-city fallback instead of
/// a blank screen.
class MosquePermissionView extends StatelessWidget {
  final MosquePermissionIssue issue;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final ValueChanged<ManualCity> onCityPicked;

  const MosquePermissionView({
    super.key,
    required this.issue,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onCityPicked,
  });

  String get _message => switch (issue) {
    MosquePermissionIssue.denied => 'location_permission_denied'.tr(),
    MosquePermissionIssue.permanentlyDenied =>
      'location_permission_permanently_denied'.tr(),
    MosquePermissionIssue.serviceDisabled => 'location_services_disabled'.tr(),
  };

  @override
  Widget build(BuildContext context) {
    final permanently = issue == MosquePermissionIssue.permanentlyDenied;
    final serviceDisabled = issue == MosquePermissionIssue.serviceDisabled;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 24.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.location_off_rounded,
              color: AppColor.primaryColor1,
              size: 56.sp,
            ),
            SizedBox(height: 16.h),
            Text(
              'permission_denied_title'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColor.onSurface,
                fontSize: 18.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              _message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColor.onSurfaceVariant,
                fontSize: 14.sp,
                height: 1.5,
              ),
            ),
            SizedBox(height: 24.h),
            if (!permanently && !serviceDisabled)
              _PrimaryButton(
                icon: Icons.my_location_rounded,
                label: 'permission_denied_action'.tr(),
                onTap: onRequestPermission,
              ),
            if (permanently || serviceDisabled)
              _PrimaryButton(
                icon: Icons.settings_rounded,
                label: 'permission_denied_open_settings'.tr(),
                onTap: onOpenSettings,
              ),
            SizedBox(height: 12.h),
            TextButton.icon(
              onPressed: () => _pickCity(context),
              icon: Icon(Icons.location_city_rounded, size: 18.sp),
              label: Text(
                'select_city'.tr(),
                style: TextStyle(fontSize: 14.sp),
              ),
              style: TextButton.styleFrom(
                foregroundColor: AppColor.primaryColor1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCity(BuildContext context) async {
    final isArabic = context.locale.languageCode == 'ar';
    final city = await showModalBottomSheet<ManualCity>(
      context: context,
      backgroundColor: AppColor.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.symmetric(vertical: 12.h),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
              child: Text(
                'select_city'.tr(),
                style: TextStyle(
                  color: AppColor.onSurface,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final city in manualCities)
              ListTile(
                leading: Icon(
                  Icons.location_city_rounded,
                  color: AppColor.primaryColor1,
                  size: 20.sp,
                ),
                title: Text(
                  isArabic ? city.nameAr : city.nameEn,
                  style: TextStyle(color: AppColor.onSurface, fontSize: 15.sp),
                ),
                onTap: () => Navigator.of(sheetContext).pop(city),
              ),
          ],
        ),
      ),
    );
    if (city != null) onCityPicked(city);
  }
}

class _PrimaryButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _PrimaryButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColor.secondaryColor,
      borderRadius: BorderRadius.circular(50.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(50.r),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 28.w, vertical: 14.h),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18.sp, color: AppColor.onSecondary),
              SizedBox(width: 8.w),
              Text(
                label,
                style: TextStyle(
                  color: AppColor.onSecondary,
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

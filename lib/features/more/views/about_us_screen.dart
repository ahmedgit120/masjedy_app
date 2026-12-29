import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';

class AboutUsScreen extends StatelessWidget {
  const AboutUsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text('about_app'.tr(), style: AppStyle.semiBold18),
        backgroundColor: AppColor.surfaceDim,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new,
            color: AppColor.primaryColor1,
            size: 20.sp,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24.w,
          24.w,
          24.w,
          scrollBottomPadding(context, extra: 24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 16.h),
            Center(
              child: Icon(
                Icons.mosque,
                color: AppColor.primaryColor1,
                size: 64.sp,
              ),
            ),
            SizedBox(height: 24.h),
            Center(
              child: Text(
                'app_title'.tr(),
                style: TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  fontSize: 28.sp,
                  fontWeight: FontWeight.w800,
                  color: AppColor.onSurface,
                  letterSpacing: -1,
                ),
              ),
            ),
            SizedBox(height: 8.h),
            Center(child: Text('version'.tr(), style: AppStyle.regular14)),
            SizedBox(height: 32.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: AppColor.surfaceContainer,
                borderRadius: BorderRadius.circular(16.r),
                border: Border.all(
                  color: AppColor.outlineVariant.withValues(alpha: 0.15),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('about'.tr(), style: AppStyle.bold18),
                  SizedBox(height: 12.h),
                  Text(
                    'about_description'.tr(),
                    style: AppStyle.regular14.copyWith(height: 1.7),
                  ),
                ],
              ),
            ),
            // Sole entry to Open Source Licenses: kept inside
            // About, off the main More list (Ahmed, 2026-12-22).
            SizedBox(height: 16.h),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColor.primaryColor1,
                  side: BorderSide(color: AppColor.primaryColor1),
                  padding: EdgeInsets.symmetric(vertical: 14.h),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const LicensesScreen(),
                  ),
                ),
                icon: const Icon(Icons.description_outlined),
                label: Text(
                  'open_source_licenses'.tr(),
                  style: const TextStyle(fontFamily: 'IBMPlexSansArabic'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VersionDisplay extends StatefulWidget {
  @override
  State<_VersionDisplay> createState() => _VersionDisplayState();
}

class _VersionDisplayState extends State<_VersionDisplay> {
  String _versionString = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (mounted) {
      setState(() {
        _versionString = 'v${packageInfo.version}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _versionString.isEmpty ? 'version'.tr() : _versionString,
      style: AppStyle.regular14,
    );
  }
}

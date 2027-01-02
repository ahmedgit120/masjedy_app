import 'package:flutter/material.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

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
            SettingsHero(
              icon: Icons.mosque,
              title: 'app_title'.tr(),
              subtitle: 'version'.tr(),
            ),
            SizedBox(height: 20.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: AppColor.surfaceContainer,
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.22),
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
                  AppPageRoute<void>(builder: (_) => const LicensesScreen()),
                ),
                icon: const Icon(Icons.description_outlined),
                label: Text(
                  'licenses_permits'.tr(),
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

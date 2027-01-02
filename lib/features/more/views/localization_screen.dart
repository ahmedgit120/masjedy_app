import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

class LocalizationScreen extends StatelessWidget {
  const LocalizationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text('language'.tr(), style: AppStyle.semiBold18),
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
          16.h,
          24.w,
          scrollBottomPadding(context, extra: 16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsHero(
              icon: Icons.language_rounded,
              title: 'language'.tr(),
              subtitle: 'select_language'.tr(),
              chip: context.locale.languageCode == 'ar' ? 'العربية' : 'English',
            ),
            SizedBox(height: 16.h),
            Container(
              decoration: BoxDecoration(
                color: AppColor.surfaceContainer,
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.25),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20.r),
                child: Column(
                  children: [
                    _LanguageOption(
                      nativeName: 'English',
                      code: 'en',
                      isSelected: context.locale.languageCode == 'en',
                      onTap: () {
                        context.setLocale(const Locale('en'));
                        Navigator.of(context).pushNamedAndRemoveUntil(
                          Routes.bottomNavScreen,
                          (route) => false,
                        );
                      },
                    ),
                    _DividerLine(),
                    _LanguageOption(
                      nativeName: 'العربية',
                      code: 'ar',
                      isSelected: context.locale.languageCode == 'ar',
                      onTap: () {
                        context.setLocale(const Locale('ar'));
                        Navigator.of(context).pushNamedAndRemoveUntil(
                          Routes.bottomNavScreen,
                          (route) => false,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageOption extends StatelessWidget {
  final String nativeName;
  final String code;
  final bool isSelected;
  final VoidCallback onTap;

  const _LanguageOption({
    required this.nativeName,
    required this.code,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
          color: isSelected
              ? AppColor.primaryContainer.withValues(alpha: 0.3)
              : Colors.transparent,
          child: Row(
            children: [
              Container(
                width: 42.w,
                height: 42.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColor.primaryColor1.withValues(alpha: 0.14),
                  border: Border.all(
                    color: AppColor.primaryColor1.withValues(alpha: 0.35),
                  ),
                ),
                child: Center(
                  child: Text(
                    code.toUpperCase(),
                    style: TextStyle(
                      color: AppColor.primaryColor1,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Text(
                  nativeName,
                  style: AppStyle.medium16.copyWith(
                    color: isSelected
                        ? AppColor.primaryColor1
                        : AppColor.onSurface,
                  ),
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle,
                  color: AppColor.primaryColor1,
                  size: 22.sp,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DividerLine extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Container(
        height: 1,
        color: AppColor.outlineVariant.withValues(alpha: 0.15),
      ),
    );
  }
}

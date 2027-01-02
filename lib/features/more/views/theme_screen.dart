import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/viewmodels/theme_state.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

/// Theme selector as a bottom sheet (Ahmed, 2027-01-02),
/// not a full screen.
Future<void> showThemeSelectorSheet(BuildContext context) {
  final cubit = context.read<ThemeCubit>();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) =>
        BlocProvider.value(value: cubit, child: const _ThemeSheet()),
  );
}

class _ThemeSheet extends StatelessWidget {
  const _ThemeSheet();
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: EdgeInsets.all(12.w),
        padding: EdgeInsets.fromLTRB(20.w, 10.h, 20.w, 20.h),
        decoration: BoxDecoration(
          color: AppColor.surfaceDim,
          borderRadius: BorderRadius.circular(26.r),
          border: Border.all(
            color: AppColor.primaryColor1.withValues(alpha: 0.4),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color: AppColor.onSurfaceVariant.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(99.r),
                ),
              ),
            ),
            SizedBox(height: 16.h),
            Text('theme_mode'.tr(), style: AppStyle.semiBold18),
            SizedBox(height: 14.h),
            const _ThemeOptions(closeOnSelect: true),
          ],
        ),
      ),
    );
  }
}

class _ThemeOptions extends StatelessWidget {
  const _ThemeOptions({this.closeOnSelect = false});
  final bool closeOnSelect;
  @override
  Widget build(BuildContext context) {
    void select(ThemeMode mode) {
      context.read<ThemeCubit>().setThemeMode(mode);
      if (closeOnSelect) Navigator.of(context).pop();
    }

    return BlocBuilder<ThemeCubit, ThemeState>(
      builder: (context, state) => Container(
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
              _ThemeOption(
                icon: Icons.light_mode,
                title: 'light_mode'.tr(),
                isSelected: state.themeMode == ThemeMode.light,
                onTap: () => select(ThemeMode.light),
              ),
              _ThemeDivider(),
              _ThemeOption(
                icon: Icons.dark_mode,
                title: 'dark_mode'.tr(),
                isSelected: state.themeMode == ThemeMode.dark,
                onTap: () => select(ThemeMode.dark),
              ),
              _ThemeDivider(),
              _ThemeOption(
                icon: Icons.brightness_auto,
                title: 'system_mode'.tr(),
                isSelected: state.themeMode == ThemeMode.system,
                onTap: () => select(ThemeMode.system),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ThemeScreen extends StatelessWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text('theme_mode'.tr(), style: AppStyle.semiBold18),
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
              icon: Icons.contrast_rounded,
              title: 'theme_mode'.tr(),
              subtitle: 'appearance'.tr(),
            ),
            SizedBox(height: 16.h),
            const _ThemeOptions(),
          ],
        ),
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  const _ThemeOption({
    required this.icon,
    required this.title,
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
                child: Icon(icon, color: AppColor.primaryColor1, size: 22.sp),
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Text(
                  title,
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

class _ThemeDivider extends StatelessWidget {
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

import 'package:flutter/material.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/features/more/viewmodels/azan_cubit.dart';
import 'package:mosques_app/features/more/viewmodels/azan_state.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_cubit.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/viewmodels/theme_state.dart';
import 'package:mosques_app/features/more/views/theme_screen.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_cubit.dart';
import 'package:mosques_app/features/more/views/widgets/delete_progress_dialog.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, this.seasonalNow});

  /// Test seam: pins the date driving the Ramadan/Friday badge so
  /// golden screenshots do not depend on the weekday they run on.
  /// Null in production (uses the real clock).
  @visibleForTesting
  final DateTime? seasonalNow;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AzanCubit(),
      child: Scaffold(
        backgroundColor: AppColor.surfaceDim,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(
            'app_title'.tr(),
            style: TextStyle(
              color: AppColor.primaryColor1,
              fontSize: 24.sp,
              fontWeight: FontWeight.w700,
              fontFamily: 'IBMPlexSansArabic',
            ),
          ),
          centerTitle: true,
          backgroundColor: AppColor.surfaceDim,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.3),
              radius: 1.2,
              colors: [AppColor.surfaceDim, AppColor.surfaceDim],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20.w,
                8.h,
                20.w,
                GlassNavBar.clearance(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HeaderSection(),
                  SizedBox(height: 18.h),
                  const _PrayerGroup(),
                  SizedBox(height: 18.h),
                  const _AppGroup(),
                  SizedBox(height: 18.h),
                  _HelpInfoGroup(),
                  SizedBox(height: 18.h),
                  const _DedicationCard(),
                  SizedBox(height: 18.h),
                  _VersionFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderSection extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 4.h),
        Text(
          'settings_and_more'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 22.sp,
            fontWeight: FontWeight.w800,
            color: AppColor.onSurface,
            height: 1.1,
          ),
        ),
        SizedBox(height: 6.h),
        Container(
          width: 44.w,
          height: 3.h,
          decoration: BoxDecoration(
            color: AppColor.primaryColor1,
            borderRadius: BorderRadius.circular(2.r),
          ),
        ),
        SizedBox(height: 8.h),
        Text(
          'settings_subtitle'.tr(),
          style: AppStyle.regular14.copyWith(height: 1.5),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String title;
  const _SectionLabel({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Text(
        title,
        style: TextStyle(
          color: AppColor.primaryColor1,
          fontSize: 12.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final List<Widget> children;
  const _SectionCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.14),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20.r),
        child: Column(children: children),
      ),
    );
  }
}

/// Chevron pointing the way rows open. Material icons
/// auto-mirror in RTL, so chevron_right renders pointing
/// left in Arabic and right in English.
Widget rowChevron(BuildContext context) =>
    Icon(Icons.chevron_right, color: AppColor.textSecondary, size: 20.sp);

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColor;
  final Widget trailing;
  final VoidCallback? onTap;

  const _SettingsRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconColor,
    required this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: AppColor.surfaceContainerHigh.withValues(alpha: 0.3),
        highlightColor: AppColor.surfaceContainerHigh.withValues(alpha: 0.3),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 13.h),
          child: Row(
            children: [
              Container(
                width: 40.w,
                height: 40.w,
                decoration: BoxDecoration(
                  color: (iconColor ?? AppColor.primaryColor1).withValues(
                    alpha: 0.13,
                  ),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(
                  icon,
                  color: iconColor ?? AppColor.primaryColor1,
                  size: 22.sp,
                ),
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppStyle.medium16.copyWith(
                        color: AppColor.onSurface,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppStyle.regular12.copyWith(
                          color: AppColor.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              trailing,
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

/// Prayer & alerts only. Worship features moved to their own
/// tab (WorshipHubScreen, Ahmed 2027-01-02) — More is settings.
class _PrayerGroup extends StatelessWidget {
  const _PrayerGroup();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(title: 'more_prayer_section'.tr()),
        SizedBox(height: 12.h),
        _SectionCard(
          children: [
            _LocationRow(),
            _DividerLine(),
            _PrayerSettingsRow(),
            _DividerLine(),
            _AzanToggleRow(),
            _DividerLine(),
            _AdhanSoundRow(),
          ],
        ),
      ],
    );
  }
}

class _AppGroup extends StatelessWidget {
  const _AppGroup();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(title: 'more_app_section'.tr()),
        SizedBox(height: 12.h),
        _SectionCard(children: [_LanguageRow(), _DividerLine(), _ThemeRow()]),
      ],
    );
  }
}

class _ThemeRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // ThemeCubit is provided at the app root; screenshot/test
    // harnesses may pump MoreScreen without it.
    ThemeCubit? cubit;
    try {
      cubit = context.read<ThemeCubit>();
    } catch (_) {
      cubit = null;
    }
    if (cubit == null) {
      return _SettingsRow(
        icon: Icons.dark_mode_outlined,
        title: 'theme_mode'.tr(),
        trailing: rowChevron(context),
      );
    }
    return BlocBuilder<ThemeCubit, ThemeState>(
      bloc: cubit,
      builder: (context, state) => _SettingsRow(
        icon: switch (state.themeMode) {
          ThemeMode.system => Icons.brightness_auto_outlined,
          ThemeMode.dark => Icons.dark_mode_outlined,
          ThemeMode.light => Icons.light_mode_outlined,
        },
        title: 'theme_mode'.tr(),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              switch (state.themeMode) {
                ThemeMode.system => 'theme_system',
                ThemeMode.dark => 'theme_dark',
                ThemeMode.light => 'theme_light',
              }.tr(),
              style: AppStyle.regular14.copyWith(
                color: AppColor.onSurfaceVariant,
              ),
            ),
            SizedBox(width: 4.w),
            rowChevron(context),
          ],
        ),
        onTap: () => showThemeSelectorSheet(context),
      ),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final langName = context.locale.languageCode == 'ar'
        ? 'arabic'.tr()
        : 'english'.tr();
    return _SettingsRow(
      icon: Icons.translate,
      title: 'language'.tr(),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            langName,
            style: AppStyle.regular14.copyWith(
              color: AppColor.onSurfaceVariant,
            ),
          ),
          SizedBox(width: 4.w),
          rowChevron(context),
        ],
      ),
      onTap: () => Navigator.of(
        context,
        rootNavigator: true,
      ).pushNamed(Routes.localization),
    );
  }
}

class _LocationRow extends StatefulWidget {
  @override
  State<_LocationRow> createState() => _LocationRowState();
}

class _LocationRowState extends State<_LocationRow> {
  String? _cityName;
  String? _cityNameAr;
  String? _countryName;
  String? _countryNameAr;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cityEn = await AppPreferences.getString(
      OnboardingCubit.kCachedCityName,
    );
    final cityAr = await AppPreferences.getString(
      OnboardingCubit.kCachedCityNameAr,
    );
    final countryEn = await AppPreferences.getString(
      OnboardingCubit.kCachedCountryName,
    );
    final countryAr = await AppPreferences.getString(
      OnboardingCubit.kCachedCountryNameAr,
    );
    if (mounted) {
      setState(() {
        _cityName = cityEn;
        _cityNameAr = cityAr;
        _countryName = countryEn;
        _countryNameAr = countryAr;
      });
    }
  }

  String _locationLabel(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    final city = isAr ? (_cityNameAr ?? _cityName) : _cityName;
    final country = isAr ? (_countryNameAr ?? _countryName) : _countryName;
    final separator = isAr ? '، ' : ', ';
    if (city != null && country != null) return '$city$separator$country';
    if (city != null) return city;
    return 'prayer_location_auto'.tr();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          final homeCubit = context.read<HomeCubit>();
          final changed = await Navigator.of(
            context,
            rootNavigator: true,
          ).pushNamed(Routes.changeLocation);
          if (changed == true && mounted) {
            _load();
            homeCubit.refreshAfterLocationChange();
          }
        },
        splashColor: AppColor.surfaceContainerHigh.withValues(alpha: 0.3),
        highlightColor: AppColor.surfaceContainerHigh.withValues(alpha: 0.3),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 13.h),
          child: Row(
            children: [
              Container(
                width: 40.w,
                height: 40.w,
                decoration: BoxDecoration(
                  color: AppColor.primaryColor1.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(
                  Icons.location_on_outlined,
                  color: AppColor.primaryColor1,
                  size: 22.sp,
                ),
              ),
              SizedBox(width: 14.w),
              Text(
                'prayer_location'.tr(),
                style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  _locationLabel(context),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  textAlign: TextAlign.end,
                  style: AppStyle.regular14.copyWith(
                    color: AppColor.onSurfaceVariant,
                  ),
                ),
              ),
              SizedBox(width: 4.w),
              rowChevron(context),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrayerSettingsRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    return _SettingsRow(
      icon: Icons.calculate_outlined,
      title: isAr ? 'إعدادات حساب الصلاة' : 'Prayer calculation',
      trailing: rowChevron(context),
      onTap: () async {
        final homeCubit = context.read<HomeCubit>();
        final changed = await Navigator.of(
          context,
          rootNavigator: true,
        ).pushNamed(Routes.prayerSettings);
        if (changed == true) {
          homeCubit.refreshPrayerTimes();
        }
      },
    );
  }
}

class _HelpInfoGroup extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(title: 'help_and_info'.tr()),
        SizedBox(height: 12.h),
        _SectionCard(
          children: [
            _SettingsRow(
              icon: Icons.help_center_outlined,
              title: 'support_center'.tr(),
              iconColor: AppColor.accentTeal,
              trailing: Icon(
                Icons.open_in_new,
                color: AppColor.outlineVariant,
                size: 20.sp,
              ),
              onTap: () => Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(Routes.supportCenter),
            ),
            _DividerLine(),
            _SettingsRow(
              icon: Icons.info_outline,
              title: 'about_app'.tr(),
              iconColor: AppColor.accentTeal,
              trailing: rowChevron(context),
              onTap: () => Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(Routes.aboutUs),
            ),
            _DividerLine(),
            _SettingsRow(
              icon: Icons.policy_outlined,
              title: 'privacy_policy'.tr(),
              iconColor: AppColor.accentTeal,
              trailing: rowChevron(context),
              onTap: () => Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(Routes.privacyPolicy),
            ),
            _DividerLine(),
            // Licenses & permits (Ahmed 2027-01-01): collected
            // at the end of More, deliberately muted/not
            // prominent; dedication stays at the very bottom.
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => Navigator.of(context, rootNavigator: true).push(
                  AppPageRoute<void>(builder: (_) => const LicensesScreen()),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 20.w,
                    vertical: 11.h,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 17.sp,
                        color: AppColor.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Text(
                          'licenses_permits'.tr(),
                          style: AppStyle.regular14.copyWith(
                            color: AppColor.onSurfaceVariant.withValues(
                              alpha: 0.85,
                            ),
                          ),
                        ),
                      ),
                      rowChevron(context),
                    ],
                  ),
                ),
              ),
            ),
            _DividerLine(),
            _SettingsRow(
              icon: Icons.delete_forever_outlined,
              title: 'delete_my_data'.tr(),
              iconColor: Colors.redAccent,
              trailing: rowChevron(context),
              onTap: () => _confirmDeleteMyData(context),
            ),
          ],
        ),
      ],
    );
  }
}

/// Dedication requested by Ahmed (2026-12-25): placed at the
/// bottom of the More page, below the help/info group and above
/// the version footer, per his choice after trying About and
/// the home screen.
class _DedicationCard extends StatelessWidget {
  const _DedicationCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('dedication_card'),
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 18.h),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.volunteer_activism_outlined,
            color: AppColor.primaryColor1,
            size: 26.sp,
          ),
          SizedBox(height: 8.h),
          Text('dedication_title'.tr(), style: AppStyle.bold18),
          SizedBox(height: 6.h),
          Text(
            'dedication_text'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular14.copyWith(height: 1.8),
          ),
        ],
      ),
    );
  }
}

class _VersionFooter extends StatefulWidget {
  @override
  State<_VersionFooter> createState() => _VersionFooterState();
}

class _VersionFooterState extends State<_VersionFooter> {
  String _versionString = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _versionString = 'v${packageInfo.version}';
        });
      }
    } catch (_) {
      // Version footer is cosmetic; never crash settings over it.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          _versionString.isEmpty ? 'version'.tr() : _versionString,
          style: TextStyle(
            color: AppColor.onSurfaceVariant.withValues(alpha: 0.6),
            fontSize: 11.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: 4.h),
        // Text(
        //   'tagline'.tr(),
        //   style: TextStyle(
        //     color: AppColor.onSurfaceVariant.withValues(alpha: 0.3),
        //     fontSize: 10.sp,
        //   ),
        // ),
      ],
    );
  }
}

class _AdhanSoundRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    return _SettingsRow(
      icon: Icons.alarm_outlined,
      title: isAr ? 'التنبيه وصوت الأذان' : 'Reminder & adhan sound',
      subtitle: isAr
          ? 'قبل الصلاة وبصوت من اختيارك'
          : 'Before prayer, your chosen sound',
      trailing: rowChevron(context),
      onTap: () async {
        final azanCubit = context.read<AzanCubit>();
        await Navigator.of(
          context,
          rootNavigator: true,
        ).pushNamed(Routes.adhanSoundSettings);
        // The picker may have synced the azan toggle.
        await azanCubit.reload();
      },
    );
  }
}

class _AzanToggleRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AzanCubit, AzanState>(
      builder: (context, state) {
        final on = state.isAzanEnabled;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            // Whole container toggles (Ahmed 2027-01-01), not
            // just the switch, and the state is written out.
            onTap: () => context.read<AzanCubit>().toggleAzan(),
            child: Container(
              decoration: BoxDecoration(
                color: on
                    ? AppColor.primaryColor1.withValues(alpha: 0.08)
                    : Colors.transparent,
              ),
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 13.h),
              child: Row(
                children: [
                  Container(
                    width: 40.w,
                    height: 40.w,
                    decoration: BoxDecoration(
                      color: AppColor.primaryColor1.withValues(
                        alpha: on ? 0.18 : 0.07,
                      ),
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                    child: Icon(
                      on
                          ? Icons.notifications_active
                          : Icons.notifications_off_outlined,
                      color: on
                          ? AppColor.primaryColor1
                          : AppColor.onSurfaceVariant,
                      size: 22.sp,
                    ),
                  ),
                  SizedBox(width: 14.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'azan_sound'.tr(),
                          style: AppStyle.medium16.copyWith(
                            color: AppColor.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: on
                                  ? AppColor.primaryColor1
                                  : AppColor.outlineVariant.withValues(
                                      alpha: 0.35,
                                    ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              (on ? 'azan_on' : 'azan_off').tr(),
                              style: AppStyle.regular12.copyWith(
                                color: on
                                    ? AppColor.surfaceDim
                                    : AppColor.onSurfaceVariant,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _AzanSwitch(
                    value: on,
                    onChanged: (_) => context.read<AzanCubit>().toggleAzan(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AzanSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _AzanSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    // Directional, like every Material Switch/SwitchListTile in the
    // app: OFF thumb at the start side, ON at the end side. In
    // Arabic (RTL) that is off=right/on=left; in English (LTR)
    // off=left/on=right. Hard-coding centerLeft/centerRight made
    // this switch move opposite to all other toggles in Arabic.
    return Semantics(
      button: true,
      toggled: value,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          width: 52.w,
          height: 28.h,
          decoration: BoxDecoration(
            color: value
                ? AppColor.primaryColor1
                : AppColor.outlineVariant.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(12.r),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            alignment: value
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: Container(
              width: 20.w,
              height: 20.h,
              margin: EdgeInsets.symmetric(horizontal: 4.w),
              decoration: BoxDecoration(
                color: value ? AppColor.surfaceDim : AppColor.onSurfaceVariant,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Guards the whole delete flow (confirm dialog + wipe): a second
/// tap while either is open must not stack a second confirm/progress
/// dialog or reset cubits twice. The service additionally shares
/// one in-flight wipe between concurrent callers.
bool _deleteFlowInProgress = false;

Future<void> _confirmDeleteMyData(BuildContext context) async {
  if (_deleteFlowInProgress) return;
  _deleteFlowInProgress = true;
  try {
    await _deleteMyDataFlow(context);
  } finally {
    _deleteFlowInProgress = false;
  }
}

Future<void> _deleteMyDataFlow(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('delete_my_data'.tr()),
      content: Text('delete_my_data_body'.tr()),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text('delete_my_data_confirm'.tr()),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  // Capture live cubits before any await: after the wipe they are
  // reset to first-run state so no loaded times, mosque list,
  // favorites or settings survive in memory.
  final homeCubit = context.read<HomeCubit>();
  final mosqueCubit = context.read<MosqueSearchCubit>();
  final favoriteCubit = context.read<FavoriteCubit>();
  final bottomNavCubit = context.read<BottomNavCubit>();
  final azanCubit = context.read<AzanCubit>();
  final themeCubit = context.read<ThemeCubit>();
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);

  // Block the UI for the whole wipe and reset live cubits BEFORE
  // deleting: no tap or in-flight screen can write data back
  // mid-delete, and no loaded place/settings stay on screen while
  // the wipe runs. The dialog is not dismissible (barrier, Android
  // back and gestures are all blocked; see DeleteProgressDialog).
  // The route itself is captured so closing it pops THIS dialog,
  // never whatever route happens to be on top afterwards.
  final progressRoute = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const DeleteProgressDialog(),
  );
  navigator.push(progressRoute);
  homeCubit.resetForDelete();
  mosqueCubit.resetForDelete();
  bottomNavCubit.resetForDelete();
  azanCubit.resetForDelete();
  themeCubit.resetForDelete();
  try {
    await favoriteCubit.resetForDelete();
  } catch (_) {
    // A reset failure must not strand the progress dialog or stop
    // the wipe itself.
  }

  final result = await DeleteMyDataService.deleteAll();

  // Close exactly the progress dialog route: pop it if it is
  // current, remove it if something was pushed above it, and do
  // nothing if it is already gone. Never a blind navigator.pop().
  if (progressRoute.isCurrent) {
    navigator.pop();
  } else if (progressRoute.isActive) {
    navigator.removeRoute(progressRoute);
  }
  if (!context.mounted) return;
  if (result.preferencesCleared) {
    // Back to first-run: onboarding, with the whole stack cleared
    // (any calendar/month screen holding a snapshot is gone too).
    navigator.pushNamedAndRemoveUntil(Routes.onboarding, (_) => false);
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        result.isComplete
            ? 'delete_my_data_done'.tr()
            : 'delete_my_data_partial'.tr(),
      ),
    ),
  );
}

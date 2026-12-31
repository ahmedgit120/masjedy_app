import 'package:flutter/material.dart';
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
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_cubit.dart';
import 'package:mosques_app/features/more/views/widgets/delete_progress_dialog.dart';
import 'package:mosques_app/core/calendar/hijri_calendar.dart';
import 'package:mosques_app/features/seasonal/seasonal_logic.dart';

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
                24.w,
                16.h,
                24.w,
                GlassNavBar.clearance(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _HeaderSection(),
                  SizedBox(height: 32.h),
                  _PreferencesGroup(seasonalNow: seasonalNow),
                  SizedBox(height: 24.h),
                  _HelpInfoGroup(),
                  SizedBox(height: 24.h),
                  const _DedicationCard(),
                  SizedBox(height: 24.h),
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
      children: [
        SizedBox(height: 8.h),
        Text(
          'settings_and_more'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 32.sp,
            fontWeight: FontWeight.w800,
            color: AppColor.onSurface,
            height: 1.1,
          ),
        ),
        SizedBox(height: 8.h),
        Text(
          'settings_subtitle'.tr(),
          textAlign: TextAlign.center,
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
          color: AppColor.secondaryColor,
          fontSize: 11.sp,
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
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: AppColor.outlineVariant.withValues(alpha: 0.15),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12.r),
        child: Column(children: children),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color? iconColor;
  final Widget trailing;
  final VoidCallback? onTap;

  const _SettingsRow({
    required this.icon,
    required this.title,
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
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
          child: Row(
            children: [
              Icon(
                icon,
                color: iconColor ?? AppColor.primaryColor1,
                size: 24.sp,
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: Text(
                  title,
                  style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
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

class _PreferencesGroup extends StatelessWidget {
  const _PreferencesGroup({this.seasonalNow});

  final DateTime? seasonalNow;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(title: 'preferences'.tr()),
        SizedBox(height: 12.h),
        _SectionCard(
          children: [
            _LanguageRow(),
            _DividerLine(),
            // _ThemeToggleRow(),
            _DividerLine(),
            _AzanToggleRow(),
            _DividerLine(),
            _AdhanSoundRow(),
            _DividerLine(),
            _LocationRow(),
            _DividerLine(),
            _PrayerSettingsRow(),
            _DividerLine(),
            _CalendarRow(),
            _DividerLine(),
            _AdhkarRow(),
            _DividerLine(),
            _MushafRow(),
            _DividerLine(),
            _QiblaRow(),
            _DividerLine(),
            _TasbihRow(),
            _DividerLine(),
            _AppLockRow(),
            _DividerLine(),
            _SeasonalRow(now: seasonalNow),
            _DividerLine(),
            _WorshipRow(),
          ],
        ),
      ],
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
          Icon(
            Icons.chevron_right,
            color: AppColor.outlineVariant,
            size: 20.sp,
          ),
        ],
      ),
      onTap: () => Navigator.of(
        context,
        rootNavigator: true,
      ).pushNamed(Routes.localization),
    );
  }
}

// class _ThemeToggleRow extends StatelessWidget {
//   @override
//   Widget build(BuildContext context) {
//     return Container(
//       width: double.infinity,
//       padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
//       child: Row(
//         children: [
//           Icon(Icons.dark_mode, color: AppColor.primaryColor1, size: 24.sp),
//           SizedBox(width: 16.w),
//           Expanded(
//             child: Text(
//               'theme_mode'.tr(),
//               style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
//             ),
//           ),
//           BlocBuilder<ThemeCubit, ThemeState>(
//             builder: (context, state) {
//               return _ThemeSwitch(
//                 value: state.isDark,
//                 onChanged: (_) => context.read<ThemeCubit>().toggleTheme(),
//               );
//             },
//           ),
//         ],
//       ),
//     );
//   }
// }

// class _ThemeSwitch extends StatelessWidget {
//   final bool value;
//   final ValueChanged<bool> onChanged;

//   const _ThemeSwitch({required this.value, required this.onChanged});

//   @override
//   Widget build(BuildContext context) {
//     return GestureDetector(
//       onTap: () => onChanged(!value),
//       child: AnimatedContainer(
//         duration: const Duration(milliseconds: 250),
//         curve: Curves.easeInOut,
//         width: 48.w,
//         height: 24.h,
//         decoration: BoxDecoration(
//           color: value ? AppColor.primaryContainer : AppColor.outlineVariant,
//           borderRadius: BorderRadius.circular(12.r),
//         ),
//         child: AnimatedAlign(
//           duration: const Duration(milliseconds: 250),
//           curve: Curves.easeInOut,
//           alignment: value ? Alignment.centerRight : Alignment.centerLeft,
//           child: Container(
//             width: 16.w,
//             height: 16.h,
//             margin: EdgeInsets.symmetric(horizontal: 4.w),
//             decoration: BoxDecoration(
//               color: AppColor.primaryColor1,
//               shape: BoxShape.circle,
//             ),
//           ),
//         ),
//       ),
//     );
//   }
// }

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
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
          child: Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                color: AppColor.primaryColor1,
                size: 24.sp,
              ),
              SizedBox(width: 16.w),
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
              Icon(
                Icons.chevron_right,
                color: AppColor.outlineVariant,
                size: 20.sp,
              ),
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
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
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

class _CalendarRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      icon: Icons.calendar_month_outlined,
      title: 'calendar_and_month'.tr(),
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.calendar),
    );
  }
}

class _AdhkarRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      icon: Icons.menu_book_outlined,
      title: 'adhkar'.tr(),
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.adhkar),
    );
  }
}

/// Phase 3 entry (Ramadan & Friday). Always visible; a badge
/// appears in Ramadan / on Thu–Fri (seasonal_logic.highlighted).
class _SeasonalRow extends StatefulWidget {
  const _SeasonalRow({this.now});

  /// Pinned date for tests; null uses the real clock.
  final DateTime? now;

  @override
  State<_SeasonalRow> createState() => _SeasonalRowState();
}

class _SeasonalRowState extends State<_SeasonalRow> {
  SeasonalState? _state;

  @override
  void initState() {
    super.initState();
    _state = seasonalStateFor(widget.now ?? DateTime.now());
    HijriOffsetService.load().then((offset) {
      if (mounted) {
        setState(
          () => _state = seasonalStateFor(
            widget.now ?? DateTime.now(),
            hijriOffset: offset,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final badge = state == null
        ? null
        : state.isRamadan
        ? 'seasonal_badge_ramadan'.tr()
        : state.kahfHighlighted
        ? 'seasonal_badge_friday'.tr()
        : null;
    return _SettingsRow(
      icon: Icons.nightlight_round_outlined,
      title: 'seasonal'.tr(),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (badge != null) ...[
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
              decoration: BoxDecoration(
                color: AppColor.primaryContainer.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(999.r),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                badge,
                style: AppStyle.medium12.copyWith(color: AppColor.badgeGold),
              ),
            ),
            SizedBox(width: 6.w),
          ],
          Icon(
            Icons.chevron_right,
            color: AppColor.outlineVariant,
            size: 20.sp,
          ),
        ],
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.seasonal),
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
              trailing: Icon(
                Icons.chevron_right,
                color: AppColor.outlineVariant,
                size: 20.sp,
              ),
              onTap: () => Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(Routes.aboutUs),
            ),
            _DividerLine(),
            _SettingsRow(
              icon: Icons.delete_forever_outlined,
              title: 'delete_my_data'.tr(),
              iconColor: Colors.redAccent,
              trailing: Icon(
                Icons.chevron_right,
                color: AppColor.outlineVariant,
                size: 20.sp,
              ),
              onTap: () => _confirmDeleteMyData(context),
            ),
            _DividerLine(),
            // No licenses row here by design: Open Source
            // Licenses lives inside About only (Ahmed, 2026-12-22).
            _SettingsRow(
              icon: Icons.policy_outlined,
              title: 'privacy_policy'.tr(),
              iconColor: AppColor.accentTeal,
              trailing: Icon(
                Icons.chevron_right,
                color: AppColor.outlineVariant,
                size: 20.sp,
              ),
              onTap: () => Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(Routes.privacyPolicy),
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
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () => Navigator.of(
        context,
        rootNavigator: true,
      ).pushNamed(Routes.adhanSoundSettings),
    );
  }
}

class _AzanToggleRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
      child: Row(
        children: [
          Icon(
            Icons.notifications_active,
            color: AppColor.primaryColor1,
            size: 24.sp,
          ),
          SizedBox(width: 16.w),
          Expanded(
            child: Text(
              'azan_sound'.tr(),
              style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
            ),
          ),
          BlocBuilder<AzanCubit, AzanState>(
            builder: (context, state) {
              return _AzanSwitch(
                value: state.isAzanEnabled,
                onChanged: (_) => context.read<AzanCubit>().toggleAzan(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AzanSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _AzanSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        width: 48.w,
        height: 24.h,
        decoration: BoxDecoration(
          color: value ? AppColor.primaryContainer : AppColor.outlineVariant,
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 16.w,
            height: 16.h,
            margin: EdgeInsets.symmetric(horizontal: 4.w),
            decoration: BoxDecoration(
              color: AppColor.primaryColor1,
              shape: BoxShape.circle,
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

class _WorshipRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ar = context.locale.languageCode == 'ar';
    return _SettingsRow(
      icon: Icons.track_changes_outlined,
      title: ar ? 'تتبع العبادة' : 'Worship tracking',
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.worship),
    );
  }
}

/// Phase 6 entry (full Mushaf reading, offline Tanzil text).
class _MushafRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      icon: Icons.auto_stories_outlined,
      title: 'mushaf'.tr(),
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.mushaf),
    );
  }
}

/// Qibla compass entry.
class _QiblaRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      icon: Icons.explore_outlined,
      title: 'qibla'.tr(),
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.qibla),
    );
  }
}

/// Digital tasbih entry.
class _TasbihRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      icon: Icons.radio_button_checked_outlined,
      title: 'tasbih'.tr(),
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.tasbih),
    );
  }
}

/// Prayer-time app locking entry.
class _AppLockRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _SettingsRow(
      icon: Icons.lock_clock_outlined,
      title: 'app_lock'.tr(),
      trailing: Icon(
        Icons.chevron_right,
        color: AppColor.outlineVariant,
        size: 20.sp,
      ),
      onTap: () =>
          Navigator.of(context, rootNavigator: true).pushNamed(Routes.appLock),
    );
  }
}

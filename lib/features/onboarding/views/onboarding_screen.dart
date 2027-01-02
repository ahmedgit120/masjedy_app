import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_cubit.dart';
import 'package:mosques_app/features/onboarding/viewmodels/onboarding_state.dart';

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(create: (_) => OnboardingCubit(), child: const _Body());
  }
}

class _Body extends StatelessWidget {
  const _Body();

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OnboardingCubit, OnboardingState>(
      listener: (context, state) {
        if (state is OnboardingDone) {
          // No permission request here: a manual-city user must not
          // be asked for location at all, and for GPS users the
          // HomeCubit permission gate is the single place that asks
          // (asking here too meant a duplicate prompt). Notification
          // init likewise belongs to app startup / first schedule,
          // and must never block navigation if it fails.
          Navigator.of(context).pushReplacementNamed(Routes.bottomNavScreen);
        }
      },
      builder: (context, state) {
        context.locale;
        final cubit = context.read<OnboardingCubit>();

        final CountryModel? country = switch (state) {
          OnboardingCountryPicked(:final country) => country,
          OnboardingCityPicked(:final country) => country,
          _ => null,
        };
        final CityModel? city = state is OnboardingCityPicked
            ? state.city
            : null;
        final isSaving = state is OnboardingSaving;

        return Scaffold(
          backgroundColor: AppColor.surfaceDim,
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20.w),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: 16.h),

                        // ── Language toggle ──────────────────────────────────────────
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: const _LanguageToggle(),
                        ),
                        SizedBox(height: 18.h),
                        const _WelcomeHero(),
                        SizedBox(height: 22.h),

                        // ── Country selector ────────────────────────────────────────
                        _SelectorTile(
                          icon: Icons.public_rounded,
                          placeholder: 'select_country'.tr(),
                          value: country?.name,
                          valueAr: country?.nameAr,
                          enabled: !isSaving,
                          onTap: () async {
                            final picked = await _showSearchSheet<CountryModel>(
                              context: context,
                              title: 'select_country'.tr(),
                              hint: 'search_country'.tr(),
                              items: kCountries,
                              labelOf: (c) => c.name,
                              labelArOf: (c) => c.nameAr,
                            );
                            if (picked != null && context.mounted) {
                              cubit.pickCountry(picked);
                            }
                          },
                        ),
                        SizedBox(height: 12.h),

                        // ── City selector ────────────────────────────────────────────
                        _SelectorTile(
                          icon: Icons.location_city_rounded,
                          placeholder: 'select_city'.tr(),
                          value: city?.name,
                          valueAr: city?.nameAr,
                          enabled: country != null && !isSaving,
                          onTap: country == null
                              ? null
                              : () async {
                                  final picked =
                                      await _showSearchSheet<CityModel>(
                                        context: context,
                                        title: 'select_city'.tr(),
                                        hint: 'search_city'.tr(),
                                        items: country.cities,
                                        labelOf: (c) => c.name,
                                        labelArOf: (c) => c.nameAr,
                                      );
                                  if (picked != null && context.mounted) {
                                    cubit.pickCity(picked);
                                  }
                                },
                        ),

                        // Capped flexible gap: buttons stay near the
                        // selectors instead of a huge empty void on
                        // tall screens (and the page scrolls on short
                        // screens / large text instead of overflowing).
                        SizedBox(
                          height: (constraints.maxHeight * 0.08).clamp(
                            24.0,
                            72.0,
                          ),
                        ),

                        // ── GPS note ────────────────────────────────────────────────
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.gps_fixed_rounded,
                              color: AppColor.textSecondary,
                              size: 14.sp,
                            ),
                            SizedBox(width: 6.w),
                            Flexible(
                              child: Text(
                                'onboarding_gps_note'.tr(),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColor.textSecondary,
                                  fontSize: 12.sp,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 16.h),

                        // ── Get Started ─────────────────────────────────────────────
                        ElevatedButton(
                          onPressed: city != null && !isSaving
                              ? () => cubit.confirm()
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColor.primaryColor1,
                            disabledBackgroundColor:
                                AppColor.surfaceContainerHigh,
                            foregroundColor: AppColor.onPrimary,
                            disabledForegroundColor: AppColor.textSecondary,
                            padding: EdgeInsets.symmetric(vertical: 16.h),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18.r),
                            ),
                            elevation: 0,
                          ),
                          child: isSaving
                              ? const _AnimatedSavingText()
                              : Text(
                                  'get_started'.tr(),
                                  style: TextStyle(
                                    fontFamily: 'IBMPlexSansArabic',
                                    fontSize: 16.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                        SizedBox(height: 8.h),

                        // ── Skip / GPS fallback ──────────────────────────────────────
                        TextButton(
                          onPressed: isSaving
                              ? null
                              : () => cubit.skipWithGps(),
                          child: Text(
                            'use_gps_instead'.tr(),
                            style: TextStyle(
                              fontFamily: 'IBMPlexSansArabic',
                              color: AppColor.primaryColor1,
                              fontSize: 17.sp,
                            ),
                          ),
                        ),
                        SizedBox(height: 24.h),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Generic bottom-sheet search picker. Returns the selected item or null if
  /// the user dismisses without selecting.
  Future<T?> _showSearchSheet<T>({
    required BuildContext context,
    required String title,
    required String hint,
    required List<T> items,
    required String Function(T) labelOf,
    required String Function(T) labelArOf,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SearchSheet<T>(
        title: title,
        hint: hint,
        items: items,
        labelOf: labelOf,
        labelArOf: labelArOf,
      ),
    );
  }
}

class _WelcomeHero extends StatelessWidget {
  const _WelcomeHero();
  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('onboarding-welcome-hero'),
      padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 20.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: AppColor.isDark
              ? [AppColor.surfaceContainerHigh, AppColor.surfaceContainer]
              : [AppColor.surfaceContainer, AppColor.surfaceContainerHigh],
        ),
        borderRadius: BorderRadius.circular(28.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.38),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColor.primaryColor1.withValues(
              alpha: AppColor.isDark ? 0.10 : 0.14,
            ),
            blurRadius: 20,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 92.r,
            height: 92.r,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColor.primaryColor1.withValues(alpha: 0.10),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.45),
              ),
            ),
            padding: EdgeInsets.all(12.r),
            child: Image.asset('assets/images/slogo.png', fit: BoxFit.contain),
          ),
          SizedBox(height: 14.h),
          Text(
            'app_title'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              color: AppColor.onSurface,
              fontSize: 34.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 6.h),
          Container(
            width: 54.w,
            height: 3.h,
            decoration: BoxDecoration(
              color: AppColor.primaryColor1,
              borderRadius: BorderRadius.circular(99.r),
            ),
          ),
          SizedBox(height: 10.h),
          Text(
            'onboarding_subtitle'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              color: AppColor.textSecondary,
              fontSize: 14.sp,
              height: 1.55,
            ),
          ),
          SizedBox(height: 16.h),
          Row(
            children: [
              _Feature(
                icon: Icons.schedule_rounded,
                label: 'prayer_times'.tr(),
              ),
              _Feature(
                icon: Icons.mosque_rounded,
                label: 'nearby_sanctuaries'.tr(),
              ),
              _Feature(icon: Icons.auto_stories_rounded, label: 'adhkar'.tr()),
            ],
          ),
        ],
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Icon(icon, color: AppColor.primaryColor1, size: 21.sp),
        SizedBox(height: 5.h),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            color: AppColor.onSurface,
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// _SelectorTile
// ─────────────────────────────────────────────────────────────────────────────
class _SelectorTile extends StatelessWidget {
  final IconData icon;
  final String placeholder;
  final String? value;
  final String? valueAr;
  final bool enabled;
  final VoidCallback? onTap;

  const _SelectorTile({
    required this.icon,
    required this.placeholder,
    required this.enabled,
    this.value,
    this.valueAr,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLocaleAr = context.locale.languageCode == 'ar';
    final displayValue = isLocaleAr ? (valueAr ?? value) : value;
    final hasValue = value != null;

    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1.0 : 0.4,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 17.h),
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: hasValue
                  ? AppColor.primaryColor1.withValues(alpha: 0.65)
                  : AppColor.primaryColor1.withValues(alpha: 0.22),
              width: 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 42.r,
                height: 42.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColor.primaryColor1.withValues(alpha: 0.12),
                  border: Border.all(
                    color: AppColor.primaryColor1.withValues(alpha: 0.35),
                  ),
                ),
                child: Icon(icon, color: AppColor.primaryColor1, size: 20.sp),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  displayValue ?? placeholder,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: hasValue
                        ? AppColor.onSurface
                        : AppColor.textSecondary,
                    fontSize: 15.sp,
                    fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: AppColor.textSecondary,
                size: 20.sp,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _AnimatedSavingText — cycles through dot counts to show save progress
// ─────────────────────────────────────────────────────────────────────────────
class _AnimatedSavingText extends StatefulWidget {
  const _AnimatedSavingText();

  @override
  State<_AnimatedSavingText> createState() => _AnimatedSavingTextState();
}

class _AnimatedSavingTextState extends State<_AnimatedSavingText> {
  int _dots = 1;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (mounted) setState(() => _dots = (_dots % 3) + 1);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      '${'saving'.tr()}${'.' * _dots}',
      style: TextStyle(
        fontFamily: 'IBMPlexSansArabic',
        fontSize: 16.sp,
        fontWeight: FontWeight.w700,
        color: AppColor.onPrimary,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _LanguageToggle — EN / عربي segmented pill
// ─────────────────────────────────────────────────────────────────────────────
class _LanguageToggle extends StatefulWidget {
  const _LanguageToggle();

  @override
  State<_LanguageToggle> createState() => _LanguageToggleState();
}

class _LanguageToggleState extends State<_LanguageToggle> {
  bool _switching = false;

  @override
  Widget build(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    return Tooltip(
      message: 'onboarding_language_tooltip'.tr(),
      child: GestureDetector(
        onTap: _switching
            ? null
            : () {
                setState(() => _switching = true);
                final newLocale = isAr
                    ? const Locale('en')
                    : const Locale('ar');
                context.setLocale(newLocale);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    setState(() => _switching = false);
                  }
                });
              },
        child: Container(
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(
              color: AppColor.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          padding: EdgeInsets.all(3.r),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _LangChip(label: 'EN', active: !isAr),
              SizedBox(width: 2.w),
              _LangChip(label: 'عربي', active: isAr),
            ],
          ),
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  final String label;
  final bool active;

  const _LangChip({required this.label, required this.active});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: active ? AppColor.primaryColor1 : Colors.transparent,
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          color: active ? AppColor.onPrimary : AppColor.textSecondary,
          fontSize: 13.sp,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _SearchSheet — modal bottom sheet with live search
// ─────────────────────────────────────────────────────────────────────────────
class _SearchSheet<T> extends StatefulWidget {
  final String title;
  final String hint;
  final List<T> items;
  final String Function(T) labelOf;
  final String Function(T) labelArOf;

  const _SearchSheet({
    required this.title,
    required this.hint,
    required this.items,
    required this.labelOf,
    required this.labelArOf,
  });

  @override
  State<_SearchSheet<T>> createState() => _SearchSheetState<T>();
}

class _SearchSheetState<T> extends State<_SearchSheet<T>> {
  late List<T> _filtered;
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _filtered = widget.items;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onQuery(String q) {
    final query = q.trim().toLowerCase();
    setState(() {
      _filtered = query.isEmpty
          ? widget.items
          : widget.items.where((item) {
              return widget.labelOf(item).toLowerCase().contains(query) ||
                  widget.labelArOf(item).contains(query);
            }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppColor.surfaceDim,
            border: Border(
              top: BorderSide(
                color: AppColor.primaryColor1.withValues(alpha: 0.35),
              ),
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
          ),
          child: Column(
            children: [
              // ── Drag handle ───────────────────────────────────────────────
              SizedBox(height: 12.h),
              Center(
                child: Container(
                  width: 40.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: AppColor.outlineVariant,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
              ),
              SizedBox(height: 16.h),

              // ── Sheet title ───────────────────────────────────────────────
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.w),
                child: Text(
                  widget.title,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: AppColor.onSurface,
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(height: 12.h),

              // ── Search field ──────────────────────────────────────────────
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.w),
                child: TextField(
                  controller: _controller,
                  onChanged: _onQuery,
                  autofocus: true,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: AppColor.onSurface,
                    fontSize: 15.sp,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintStyle: TextStyle(
                      color: AppColor.textSecondary,
                      fontSize: 14.sp,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: AppColor.textSecondary,
                      size: 20.sp,
                    ),
                    filled: true,
                    fillColor: AppColor.surfaceContainerHigh,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16.r),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: EdgeInsets.symmetric(vertical: 12.h),
                  ),
                ),
              ),
              SizedBox(height: 8.h),

              // ── Results list ──────────────────────────────────────────────
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 20.h),
                  itemCount: _filtered.length,
                  itemBuilder: (_, i) {
                    final item = _filtered[i];
                    final isAr = context.locale.languageCode == 'ar';
                    return Padding(
                      padding: EdgeInsets.only(bottom: 8.h),
                      child: ListTile(
                        tileColor: AppColor.surfaceContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14.r),
                          side: BorderSide(
                            color: AppColor.primaryColor1.withValues(
                              alpha: 0.16,
                            ),
                          ),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 20.w,
                          vertical: 2.h,
                        ),
                        title: Text(
                          isAr ? widget.labelArOf(item) : widget.labelOf(item),
                          style: TextStyle(
                            fontFamily: 'IBMPlexSansArabic',
                            color: AppColor.onSurface,
                            fontSize: 15.sp,
                          ),
                        ),
                        subtitle: isAr
                            ? null
                            : Text(
                                widget.labelArOf(item),
                                style: TextStyle(
                                  color: AppColor.textSecondary,
                                  fontSize: 12.sp,
                                ),
                              ),
                        onTap: () => Navigator.of(context).pop(item),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

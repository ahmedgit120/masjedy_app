import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_style.dart';
import '../../core/motion/app_motion.dart';
import '../../core/services/data_epoch.dart';
import 'app_lock_service.dart';
import 'app_lock_theme_preview.dart';
import 'app_lock_state.dart';

/// "Lock distracting apps at prayer time" settings.
///
/// The user chooses everything: which apps lock (all installed
/// apps are listed on Android; the system Screen Time picker on
/// iOS), which prayers, and the lock duration (15 minutes by
/// default, changeable). Apps not chosen stay usable.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({
    super.key,
    this.initialSettings,
    this.initialStatus,
    this.service,
    this.onSave,
  });

  /// Injectable for tests/screenshots.
  final AppLockSettings? initialSettings;
  final AppLockStatus? initialStatus;
  final AppLockService? service;
  final Future<void> Function(AppLockSettings settings)? onSave;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen>
    with WidgetsBindingObserver {
  AppLockSettings? _settings;
  AppLockStatus _status = const AppLockStatus();

  AppLockService get _service => widget.service ?? AppLockService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _status = widget.initialStatus ?? const AppLockStatus();
    final initial = widget.initialSettings;
    if (initial != null) {
      _settings = initial;
    } else {
      AppLockStore.load().then((settings) {
        if (mounted) setState(() => _settings = settings);
      });
    }
    if (widget.initialStatus == null) _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from system permission settings: re-check.
    if (state == AppLifecycleState.resumed && widget.initialStatus == null) {
      _refreshStatus();
    }
  }

  Future<AppLockStatus> _refreshStatus() async {
    // Capture the settings version BEFORE any await: if the user
    // changes settings (e.g. disables the lock) while the grant
    // check is in flight, this sync is stale and must be dropped
    // instead of re-enabling the lock over the newer setting.
    final settingsVersion = AppLockSettingsVersion.current;
    final wasReady = _status.ready;
    final wasExactAlarm = _status.exactAlarm;
    final status = await _service.status();
    if (mounted) setState(() => _status = status);
    // Authorization granted while we were in system Settings
    // (Android usage/overlay, iOS Screen Time): full sync now,
    // or an already-enabled lock stays unarmed until the next
    // prayer-time reload.
    final settings = _settings;
    // Exact-alarm grant/revoke also re-arms: alarms armed while
    // denied are inexact, and revoking cancels exact alarms
    // outright — either change needs a fresh sync, not just
    // the not-ready -> ready transition.
    if ((!wasReady || wasExactAlarm != status.exactAlarm) &&
        status.ready &&
        settings != null &&
        settings.enabled) {
      await AppLockService.syncFullFromCache(
        settings,
        service: _service,
        settingsVersion: settingsVersion,
      );
    }
    return status;
  }

  void _update(AppLockSettings settings, {bool fullSync = false}) {
    // Claim the settings version synchronously, in tap order,
    // before any await/enqueue: last user setting wins, and a
    // stale grant/picker/full sync prepared earlier is dropped.
    final settingsVersion = AppLockSettingsVersion.claim();
    setState(() => _settings = settings);
    final epoch = DataEpoch.current;
    if (widget.onSave != null) {
      widget.onSave!(settings);
    } else {
      AppLockStore.save(
        settings,
        epoch: epoch,
        settingsVersion: settingsVersion,
      );
    }
    if (fullSync) {
      // Phase 2 performance: let the toggle animation paint
      // before the heavy full-window rebuild runs.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        AppLockService.syncFullFromCache(
          settings,
          service: _service,
          epoch: epoch,
          settingsVersion: settingsVersion,
        );
      });
    } else {
      // Settings-only sync (windows: null): native rebuilds
      // its stored windows and re-arms immediately.
      _service.syncSchedule(
        settings: settings,
        windows: null,
        epoch: epoch,
        settingsVersion: settingsVersion,
      );
    }
  }

  /// QA-C17: enabling or testing with nothing configured used to
  /// be a silent no-op — the user believed they were protected.
  /// Surface exactly what is missing.
  List<AppLockConfigIssue> _configIssues(AppLockSettings settings) =>
      appLockConfigIssues(
        selectedCount: _status.isIos
            ? _status.selectedCount
            : settings.selectedPackages.length,
        includedPrayers: settings.includedPrayers,
        platformReady: _status.ready,
      );

  void _showIssues(List<AppLockConfigIssue> issues) {
    final key = switch (issues.first) {
      AppLockConfigIssue.noAppsSelected => 'app_lock_missing_apps',
      AppLockConfigIssue.noPrayersIncluded => 'app_lock_missing_prayers',
      AppLockConfigIssue.noPermission => 'app_lock_missing_permission',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(key.tr()), behavior: SnackBarBehavior.floating),
    );
  }

  void _onEnableChanged(AppLockSettings settings, bool value) {
    _update(settings.copyWith(enabled: value), fullSync: value);
    if (!value) return;
    final issues = _configIssues(settings);
    if (issues.isNotEmpty) _showIssues(issues);
  }

  Future<void> _onTestLock(AppLockSettings settings) async {
    final issues = _configIssues(settings);
    if (issues.isNotEmpty) {
      _showIssues(issues);
      return;
    }
    final started = await _service.startTestLock(1);
    await _refreshStatus();
    if (!mounted) return;
    // Honest message (B3): never claim the test started when
    // native refused/failed to start it.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          (started ? 'app_lock_test_started' : 'app_lock_test_failed').tr(),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _chooseAppsAndroid() async {
    final settings = _settings;
    if (settings == null) return;
    final appsFuture = _service.listApps();
    final selected = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColor.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (_) => _AppPickerSheet(
        appsFuture: appsFuture,
        initialSelected: settings.selectedPackages,
      ),
    );
    if (selected != null) {
      // Picker save: full sync so added apps lock (and removed
      // apps unlock) in a currently active window too.
      _update(settings.copyWith(selectedPackages: selected), fullSync: true);
    }
  }

  Future<void> _chooseAppsIos() async {
    // Version captured before the picker/grant awaits: a user
    // change made meanwhile (disable) must not be overridden by
    // this picker's sync landing afterwards.
    final settingsVersion = AppLockSettingsVersion.current;
    if (!_status.screenTimeAuthorized) {
      final granted = await _service.requestScreenTimeAuthorization();
      await _refreshStatus();
      if (!granted) return;
    }
    await _service.presentAppPicker();
    await _refreshStatus();
    // Picker changes must reach the shield immediately (added
    // apps lock, removed apps unlock, even mid-window): the
    // iOS path previously never synced after the picker.
    final settings = _settings;
    if (settings != null && settings.enabled) {
      await AppLockService.syncFullFromCache(
        settings,
        service: _service,
        settingsVersion: settingsVersion,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'app_lock'.tr(),
            style: TextStyle(
              color: AppColor.primaryColor1,
              fontSize: 21.sp,
              fontWeight: FontWeight.w800,
              fontFamily: 'IBMPlexSansArabic',
            ),
          ),
        ),
        centerTitle: true,
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: AppColor.onSurface),
      ),
      body: settings == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                const Positioned.fill(child: _AppLockBackdrop()),
                SafeArea(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 42.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StaggeredAppear(child: _heroCard(settings)),
                        // Coverage claim only when the lock can
                        // actually enforce (B2/B3): enabled but
                        // unconfigured/unpermitted must not read
                        // as protected for 60 days.
                        if (settings.enabled &&
                            _configIssues(settings).isEmpty) ...[
                          SizedBox(height: 14.h),
                          StaggeredAppear(index: 1, child: _coverageCard()),
                        ],
                        SizedBox(height: 28.h),
                        StaggeredAppear(
                          index: 2,
                          child: _sectionHeader(
                            Icons.tune_rounded,
                            'app_lock_duration'.tr(),
                          ),
                        ),
                        SizedBox(height: 12.h),
                        StaggeredAppear(
                          index: 3,
                          child: _panel(child: _durationPicker(settings)),
                        ),
                        SizedBox(height: 26.h),
                        StaggeredAppear(
                          index: 4,
                          child: _sectionHeader(
                            Icons.mosque_rounded,
                            'app_lock_prayers'.tr(),
                          ),
                        ),
                        SizedBox(height: 12.h),
                        StaggeredAppear(
                          index: 5,
                          child: _panel(child: _prayerPicker(settings)),
                        ),
                        SizedBox(height: 26.h),
                        StaggeredAppear(
                          index: 6,
                          child: _sectionHeader(
                            Icons.grid_view_rounded,
                            'app_lock_apps'.tr(),
                          ),
                        ),
                        SizedBox(height: 12.h),
                        StaggeredAppear(index: 7, child: _appsCard(settings)),
                        SizedBox(height: 26.h),
                        _sectionHeader(
                          Icons.auto_awesome_rounded,
                          'app_lock_theme'.tr(),
                        ),
                        SizedBox(height: 12.h),
                        _themePicker(settings),
                        SizedBox(height: 26.h),
                        _sectionHeader(
                          Icons.verified_user_rounded,
                          'app_lock_permissions'.tr(),
                        ),
                        SizedBox(height: 12.h),
                        _permissionsPanel(),
                        SizedBox(height: 22.h),
                        _testLockButton(settings),
                        if (_status.isAndroid && !_status.exactAlarm) ...[
                          SizedBox(height: 12.h),
                          _permissionRow(
                            icon: Icons.alarm_rounded,
                            granted: false,
                            title: 'app_lock_exact_alarm'.tr(),
                            hint: 'app_lock_error_exact_alarm_denied'.tr(),
                            onTap: _service.openExactAlarmSettings,
                          ),
                        ],
                        if (_status.lastError != null &&
                            _status.lastError != 'exact_alarm_denied' &&
                            // B8: internal padding, not a user error
                            // (also normalized in fromChannel).
                            _status.lastError != 'interval_too_short') ...[
                          SizedBox(height: 16.h),
                          Text(
                            'app_lock_error_${_status.lastError}'.tr(),
                            textAlign: TextAlign.center,
                            style: AppStyle.regular14.copyWith(
                              color: AppColor.errorColor,
                              height: 1.5,
                            ),
                          ),
                        ],
                        SizedBox(height: 18.h),
                        Row(
                          children: [
                            Expanded(child: _hairline()),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10.w),
                              child: Icon(
                                Icons.lock_outline_rounded,
                                size: 16.sp,
                                color: AppColor.primaryColor1,
                              ),
                            ),
                            Expanded(child: _hairline()),
                          ],
                        ),
                        SizedBox(height: 12.h),
                        Text(
                          'app_lock_note'.tr(),
                          textAlign: TextAlign.center,
                          style: AppStyle.regular14.copyWith(
                            color: AppColor.onSurfaceVariant,
                            height: 1.55,
                            fontSize: 12.5.sp,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _hairline() => Container(
    height: 1,
    color: AppColor.primaryColor1.withValues(alpha: 0.28),
  );

  String _formatCoverageDate(DateTime date) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  Widget _coverageCard() => Container(
    padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 13.h),
    decoration: BoxDecoration(
      color: AppColor.primaryColor1.withValues(
        alpha: AppColor.isDark ? 0.09 : 0.13,
      ),
      borderRadius: BorderRadius.circular(18.r),
      border: Border.all(color: AppColor.primaryColor1.withValues(alpha: 0.28)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          color: AppColor.primaryColor1,
          size: 20.sp,
        ),
        SizedBox(width: 10.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_status.coverageUntil != null &&
                  _status.coverageRemaining()! > Duration.zero) ...[
                Text(
                  'app_lock_coverage_armed_until'.tr(
                    namedArgs: {
                      'date': _formatCoverageDate(_status.coverageUntil!),
                      'days': '${_status.coverageRemaining()!.inDays}',
                    },
                  ),
                  style: AppStyle.regular14.copyWith(
                    color: AppColor.onSurface,
                    height: 1.4,
                  ),
                ),
                SizedBox(height: 5.h),
              ],
              Text(
                'app_lock_coverage_best_effort'.tr(
                  namedArgs: {'days': '${AppLockService.horizonDays}'},
                ),
                style: AppStyle.regular14.copyWith(
                  color: AppColor.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// Premium, theme-aware hero: a concentric lock medallion over a
  /// mihrab arch, live state, and the three settings that matter at
  /// a glance. Light stays cream/gold; dark stays navy/gold.
  Widget _heroCard(AppLockSettings settings) {
    final selectedCount = _status.isIos
        ? _status.selectedCount
        : settings.selectedPackages.length;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: AppColor.isDark
              ? const [Color(0xFF1A2E55), Color(0xFF0B1831)]
              : const [Color(0xFFFFF9EA), Color(0xFFF2E4C3)],
        ),
        borderRadius: BorderRadius.circular(32.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.48),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColor.primaryColor1.withValues(
              alpha: AppColor.isDark ? 0.16 : 0.22,
            ),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: _HeroArchPainterWidget()),
          Padding(
            padding: EdgeInsets.fromLTRB(20.w, 18.h, 20.w, 20.h),
            child: Column(
              children: [
                Row(
                  children: [
                    _statusPill(settings.enabled),
                    const Spacer(),
                    Semantics(
                      label: 'app_lock_enable'.tr(),
                      child: Switch(
                        value: settings.enabled,
                        activeThumbColor: AppColor.onPrimary,
                        activeTrackColor: AppColor.primaryColor1,
                        onChanged: (value) => _onEnableChanged(settings, value),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8.h),
                _lockMedallion(settings.enabled),
                SizedBox(height: 16.h),
                Text(
                  'app_lock_enable'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColor.onSurface,
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'IBMPlexSansArabic',
                  ),
                ),
                SizedBox(height: 8.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8.w),
                  child: Text(
                    'app_lock_hint'.tr(),
                    textAlign: TextAlign.center,
                    style: AppStyle.regular14.copyWith(
                      color: AppColor.onSurfaceVariant,
                      height: 1.55,
                    ),
                  ),
                ),
                SizedBox(height: 20.h),
                Container(
                  padding: EdgeInsets.symmetric(vertical: 14.h),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceDim.withValues(
                      alpha: AppColor.isDark ? 0.34 : 0.42,
                    ),
                    borderRadius: BorderRadius.circular(20.r),
                    border: Border.all(
                      color: AppColor.primaryColor1.withValues(alpha: 0.24),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _heroStat(
                          Icons.apps_rounded,
                          'app_lock_selected_count'.tr(
                            namedArgs: {'count': '$selectedCount'},
                          ),
                        ),
                      ),
                      _statDivider(),
                      Expanded(
                        child: _heroStat(
                          Icons.timer_outlined,
                          'app_lock_minutes'.tr(
                            namedArgs: {
                              'minutes': '${settings.durationMinutes}',
                            },
                          ),
                        ),
                      ),
                      _statDivider(),
                      Expanded(
                        child: _heroStat(
                          Icons.mosque_rounded,
                          '${settings.includedPrayers.length}/5',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(bool enabled) => Container(
    padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
    decoration: BoxDecoration(
      color: AppColor.primaryColor1.withValues(alpha: enabled ? 0.2 : 0.08),
      borderRadius: BorderRadius.circular(999.r),
      border: Border.all(
        color: AppColor.primaryColor1.withValues(alpha: enabled ? 0.62 : 0.3),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7.w,
          height: 7.w,
          decoration: BoxDecoration(
            color: enabled ? AppColor.primaryColor1 : AppColor.onSurfaceVariant,
            shape: BoxShape.circle,
          ),
        ),
        SizedBox(width: 7.w),
        Text(
          (enabled ? 'app_lock_on' : 'app_lock_off').tr(),
          style: TextStyle(
            color: AppColor.primaryColor1,
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w800,
            fontFamily: 'IBMPlexSansArabic',
          ),
        ),
      ],
    ),
  );

  Widget _lockMedallion(bool enabled) => SizedBox(
    width: 116.w,
    height: 116.w,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColor.primaryColor1.withValues(alpha: 0.24),
              width: 1.4,
            ),
          ),
        ),
        Container(
          width: 94.w,
          height: 94.w,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColor.primaryColor1.withValues(alpha: 0.42),
            ),
          ),
        ),
        Container(
          width: 72.w,
          height: 72.w,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColor.badgeGold,
                AppColor.primaryColor1,
                AppColor.primaryContainer,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColor.primaryColor1.withValues(alpha: 0.42),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Icon(
            enabled ? Icons.lock_rounded : Icons.lock_open_rounded,
            color: AppColor.isDark ? const Color(0xFF2A2000) : Colors.white,
            size: 34.sp,
          ),
        ),
        PositionedDirectional(
          top: 7.h,
          end: 12.w,
          child: Icon(
            Icons.nightlight_round,
            size: 17.sp,
            color: AppColor.primaryColor1,
          ),
        ),
      ],
    ),
  );

  Widget _heroStat(IconData icon, String label) => Column(
    children: [
      Icon(icon, color: AppColor.primaryColor1, size: 19.sp),
      SizedBox(height: 6.h),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: AppColor.onSurface,
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              fontFamily: 'IBMPlexSansArabic',
            ),
          ),
        ),
      ),
    ],
  );

  Widget _statDivider() => Container(
    width: 1,
    height: 38.h,
    color: AppColor.primaryColor1.withValues(alpha: 0.24),
  );

  Widget _sectionHeader(IconData icon, String title) => Row(
    children: [
      Container(
        width: 38.w,
        height: 38.w,
        decoration: BoxDecoration(
          color: AppColor.primaryColor1.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(13.r),
          border: Border.all(
            color: AppColor.primaryColor1.withValues(alpha: 0.3),
          ),
        ),
        child: Icon(icon, color: AppColor.primaryColor1, size: 20.sp),
      ),
      SizedBox(width: 11.w),
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            color: AppColor.onSurface,
            fontSize: 17.sp,
            fontWeight: FontWeight.w800,
            fontFamily: 'IBMPlexSansArabic',
          ),
        ),
      ),
      SizedBox(width: 34.w, child: _hairline()),
    ],
  );

  Widget _panel({required Widget child, EdgeInsets? padding}) => Container(
    padding: padding ?? EdgeInsets.all(16.w),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [AppColor.surfaceContainer, AppColor.surfaceContainerLow],
      ),
      borderRadius: BorderRadius.circular(24.r),
      border: Border.all(color: AppColor.primaryColor1.withValues(alpha: 0.24)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: AppColor.isDark ? 0.18 : 0.05),
          blurRadius: 18,
          offset: const Offset(0, 7),
        ),
      ],
    ),
    child: child,
  );

  Widget _durationPicker(AppLockSettings settings) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth > 620 ? 7 : 4;
      const spacing = 9.0;
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final minutes in kAppLockDurations)
            SizedBox(width: width, child: _durationTile(settings, minutes)),
        ],
      );
    },
  );

  Widget _durationTile(AppLockSettings settings, int minutes) {
    final selected = settings.durationMinutes == minutes;
    final label = 'app_lock_minutes'.tr(namedArgs: {'minutes': '$minutes'});
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: () => _update(
          settings.copyWith(durationMinutes: minutes),
          fullSync: true,
        ),
        borderRadius: BorderRadius.circular(18.r),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(vertical: 12.h),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppColor.badgeGold, AppColor.primaryColor1],
                  )
                : null,
            color: selected ? null : AppColor.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: AppColor.primaryColor1.withValues(
                alpha: selected ? 1 : 0.28,
              ),
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColor.primaryColor1.withValues(alpha: 0.3),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: [
              Text(
                '$minutes',
                style: TextStyle(
                  color: selected ? AppColor.onPrimary : AppColor.onSurface,
                  fontSize: 20.sp,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'IBMPlexSansArabic',
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                label.replaceFirst('$minutes', '').trim(),
                maxLines: 1,
                style: TextStyle(
                  color: selected
                      ? AppColor.onPrimary.withValues(alpha: 0.82)
                      : AppColor.onSurfaceVariant,
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'IBMPlexSansArabic',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _prayerPicker(AppLockSettings settings) => Row(
    children: [
      for (var i = 0; i < kAppLockPrayers.length; i++) ...[
        if (i > 0) SizedBox(width: 8.w),
        Expanded(child: _prayerTile(settings, kAppLockPrayers[i])),
      ],
    ],
  );

  Widget _prayerTile(AppLockSettings settings, String prayer) {
    final selected = settings.includedPrayers.contains(prayer);
    final icon = switch (prayer) {
      'fajr' => Icons.nightlight_round,
      'dhuhr' => Icons.wb_sunny_rounded,
      'asr' => Icons.wb_twilight_rounded,
      'maghrib' => Icons.sunny_snowing,
      _ => Icons.dark_mode_rounded,
    };
    return Semantics(
      button: true,
      selected: selected,
      label: prayer.tr(),
      child: InkWell(
        onTap: () {
          final next = {...settings.includedPrayers};
          if (!next.remove(prayer)) next.add(prayer);
          _update(settings.copyWith(includedPrayers: next), fullSync: true);
        },
        borderRadius: BorderRadius.circular(18.r),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(vertical: 13.h, horizontal: 3.w),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppColor.badgeGold, AppColor.primaryColor1],
                  )
                : null,
            color: selected ? null : AppColor.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: AppColor.primaryColor1.withValues(
                alpha: selected ? 1 : 0.28,
              ),
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 21.sp,
                color: selected ? AppColor.onPrimary : AppColor.primaryColor1,
              ),
              SizedBox(height: 7.h),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  prayer.tr(),
                  maxLines: 1,
                  style: TextStyle(
                    color: selected ? AppColor.onPrimary : AppColor.onSurface,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'IBMPlexSansArabic',
                  ),
                ),
              ),
              SizedBox(height: 7.h),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 15.sp,
                color: selected
                    ? AppColor.onPrimary.withValues(alpha: 0.85)
                    : AppColor.onSurfaceVariant.withValues(alpha: 0.55),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _appsCard(AppLockSettings settings) {
    final count = _status.isIos
        ? _status.selectedCount
        : settings.selectedPackages.length;
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 58.w,
                height: 58.w,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColor.badgeGold, AppColor.primaryColor1],
                  ),
                  borderRadius: BorderRadius.circular(19.r),
                ),
                child: Icon(
                  Icons.apps_rounded,
                  color: AppColor.onPrimary,
                  size: 29.sp,
                ),
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'app_lock_selected_count'.tr(
                        namedArgs: {'count': '$count'},
                      ),
                      style: TextStyle(
                        color: AppColor.onSurface,
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'IBMPlexSansArabic',
                      ),
                    ),
                    SizedBox(height: 5.h),
                    Text(
                      'app_lock_apps_hint'.tr(),
                      style: AppStyle.regular14.copyWith(
                        color: AppColor.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 17.h),
          FilledButton.icon(
            onPressed: _status.isIos ? _chooseAppsIos : _chooseAppsAndroid,
            icon: const Icon(Icons.apps_outlined),
            label: Text('app_lock_choose_apps'.tr()),
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.primaryColor1,
              foregroundColor: AppColor.onPrimary,
              textStyle: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                fontFamily: 'IBMPlexSansArabic',
              ),
              padding: EdgeInsets.symmetric(vertical: 16.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(17.r),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _themePicker(AppLockSettings settings) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth > 700 ? 3 : 2;
      const spacing = 13.0;
      final cardWidth =
          (constraints.maxWidth - spacing * (columns - 1)) / columns;
      final cardHeight = cardWidth * 840 / 390 + 48;
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final theme in kAppLockThemes)
            SizedBox(
              width: cardWidth,
              height: cardHeight,
              child: _themeCard(settings, theme),
            ),
        ],
      );
    },
  );

  Widget _themeCard(AppLockSettings settings, String theme) {
    final selected = settings.theme == theme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'app_lock_theme_$theme'.tr(),
      child: InkWell(
        key: ValueKey('app-lock-theme-$theme'),
        onTap: () => _update(settings.copyWith(theme: theme)),
        borderRadius: BorderRadius.circular(24.r),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(24.r),
            border: Border.all(
              color: selected
                  ? AppColor.primaryColor1
                  : AppColor.outlineVariant,
              width: selected ? 2.6 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColor.primaryColor1.withValues(alpha: 0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22.r),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: RepaintBoundary(
                        child: AppLockThemePreview(theme: theme, compact: true),
                      ),
                    ),
                    SizedBox(
                      height: 48,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12.w),
                        child: Row(
                          children: [
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  'app_lock_theme_$theme'.tr(),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: AppStyle.medium16.copyWith(
                                    color: AppColor.onSurface,
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 6.w),
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              color: selected
                                  ? AppColor.primaryColor1
                                  : AppColor.onSurfaceVariant,
                              size: 21.sp,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (selected)
                  PositionedDirectional(
                    top: 10.h,
                    end: 10.w,
                    child: Container(
                      width: 30.w,
                      height: 30.w,
                      decoration: BoxDecoration(
                        color: AppColor.primaryColor1,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColor.surfaceContainer,
                          width: 2,
                        ),
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        color: AppColor.onPrimary,
                        size: 18.sp,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _permissionsPanel() {
    if (_status.isUnsupportedOs) {
      return _panel(child: _permissionMessage('app_lock_unsupported_ios'.tr()));
    }
    if (_status.isAndroid) {
      return _panel(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
        child: Column(
          children: [
            _permissionRow(
              icon: Icons.data_usage_rounded,
              granted: _status.usageAccess,
              title: 'app_lock_usage_access'.tr(),
              hint: 'app_lock_usage_access_hint'.tr(),
              onTap: _service.openUsageAccessSettings,
              grouped: true,
            ),
            Divider(
              height: 1,
              color: AppColor.primaryColor1.withValues(alpha: 0.18),
            ),
            _permissionRow(
              icon: Icons.layers_rounded,
              granted: _status.overlay,
              title: 'app_lock_overlay'.tr(),
              hint: 'app_lock_overlay_hint'.tr(),
              onTap: _service.openOverlaySettings,
              grouped: true,
            ),
          ],
        ),
      );
    }
    if (_status.isIos) {
      return _panel(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
        child: _permissionRow(
          icon: Icons.hourglass_top_rounded,
          granted: _status.screenTimeAuthorized,
          title: 'app_lock_screen_time'.tr(),
          hint: 'app_lock_screen_time_hint'.tr(),
          onTap: () async {
            final granted = await _service.requestScreenTimeAuthorization();
            if (!granted) await _service.openScreenTimeSettings();
            await _refreshStatus();
          },
          grouped: true,
        ),
      );
    }
    return _panel(child: _permissionMessage('app_lock_unsupported'.tr()));
  }

  Widget _permissionMessage(String text) => Text(
    text,
    style: AppStyle.regular14.copyWith(
      color: AppColor.onSurfaceVariant,
      height: 1.45,
    ),
  );

  Widget _testLockButton(AppLockSettings settings) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20.r),
      border: Border.all(color: AppColor.primaryColor1.withValues(alpha: 0.65)),
      gradient: LinearGradient(
        colors: [
          AppColor.primaryColor1.withValues(alpha: 0.16),
          AppColor.primaryColor1.withValues(alpha: 0.05),
        ],
      ),
    ),
    child: OutlinedButton.icon(
      onPressed: () => _onTestLock(settings),
      icon: const Icon(Icons.play_circle_fill_rounded),
      label: Text('app_lock_test'.tr()),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColor.primaryColor1,
        side: BorderSide.none,
        textStyle: TextStyle(
          fontSize: 15.sp,
          fontWeight: FontWeight.w800,
          fontFamily: 'IBMPlexSansArabic',
        ),
        padding: EdgeInsets.symmetric(vertical: 17.h),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
        ),
      ),
    ),
  );

  Widget _goldIcon(IconData icon) => Container(
    width: 48.w,
    height: 48.w,
    decoration: BoxDecoration(
      color: AppColor.primaryColor1.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(16.r),
      border: Border.all(color: AppColor.primaryColor1.withValues(alpha: 0.28)),
    ),
    child: Icon(icon, color: AppColor.primaryColor1, size: 24.sp),
  );

  Widget _permissionRow({
    required IconData icon,
    required bool granted,
    required String title,
    required String hint,
    required VoidCallback onTap,
    bool grouped = false,
  }) {
    final row = InkWell(
      onTap: granted ? null : onTap,
      borderRadius: BorderRadius.circular(18.r),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: grouped ? 14.h : 0),
        child: Row(
          children: [
            _goldIcon(icon),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppStyle.medium16.copyWith(
                      color: AppColor.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    hint,
                    style: AppStyle.regular14.copyWith(
                      color: AppColor.onSurfaceVariant,
                      height: 1.38,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 10.w),
            Semantics(
              label: granted
                  ? 'app_lock_permission_granted'.tr()
                  : 'app_lock_permission_missing'.tr(),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 7.h),
                decoration: BoxDecoration(
                  color:
                      (granted ? AppColor.primaryColor1 : AppColor.errorColor)
                          .withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(999.r),
                  border: Border.all(
                    color:
                        (granted ? AppColor.primaryColor1 : AppColor.errorColor)
                            .withValues(alpha: 0.38),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      granted
                          ? Icons.check_rounded
                          : Icons.error_outline_rounded,
                      color: granted
                          ? AppColor.primaryColor1
                          : AppColor.errorColor,
                      size: 16.sp,
                    ),
                    if (!granted) ...[
                      SizedBox(width: 5.w),
                      Text(
                        'app_lock_grant'.tr(),
                        style: TextStyle(
                          color: AppColor.errorColor,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'IBMPlexSansArabic',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return grouped ? row : _panel(child: row);
  }
}

class _AppLockBackdrop extends StatelessWidget {
  const _AppLockBackdrop();

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _BackdropPainter(
      color: AppColor.primaryColor1.withValues(
        alpha: AppColor.isDark ? 0.055 : 0.09,
      ),
    ),
  );
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var i = 0; i < 4; i++) {
      final inset = 34.0 + i * 34;
      final path = Path()
        ..moveTo(-40, size.height * 0.34)
        ..quadraticBezierTo(
          size.width * 0.5,
          -inset,
          size.width + 40,
          size.height * 0.34,
        );
      canvas.drawPath(path, paint);
    }
    canvas.drawCircle(Offset(size.width * 0.88, 92), 74, paint);
    canvas.drawCircle(Offset(size.width * 0.08, size.height * 0.72), 96, paint);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _HeroArchPainterWidget extends StatelessWidget {
  const _HeroArchPainterWidget();

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _HeroArchPainter(
      color: AppColor.primaryColor1.withValues(
        alpha: AppColor.isDark ? 0.14 : 0.2,
      ),
    ),
  );
}

class _HeroArchPainter extends CustomPainter {
  const _HeroArchPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    for (var i = 0; i < 3; i++) {
      final inset = 28.0 + i * 25;
      final path = Path()
        ..moveTo(inset, size.height)
        ..lineTo(inset, size.height * 0.42)
        ..quadraticBezierTo(
          size.width / 2,
          -inset * 0.55,
          size.width - inset,
          size.height * 0.42,
        )
        ..lineTo(size.width - inset, size.height);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HeroArchPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Android app picker: every launchable installed app, searchable,
/// with a checkbox each. Checked = locks at prayer time; unchecked
/// stays usable. Masjedy itself and the dialer are never listed
/// (excluded natively).
class _AppPickerSheet extends StatefulWidget {
  const _AppPickerSheet({
    required this.appsFuture,
    required this.initialSelected,
  });

  final Future<List<LockableApp>> appsFuture;
  final Set<String> initialSelected;

  @override
  State<_AppPickerSheet> createState() => _AppPickerSheetState();
}

class _AppPickerSheetState extends State<_AppPickerSheet> {
  late final Set<String> _selected = {...widget.initialSelected};
  String _query = '';
  List<LockableApp>? _apps;

  @override
  void initState() {
    super.initState();
    widget.appsFuture.then(
      (apps) {
        if (!mounted) return;
        // Prune selections for apps no longer installed (only on
        // a non-empty list: an empty/failed load must not wipe
        // the user's selection). Otherwise the count includes
        // ghosts and deselect-all can never clear them.
        if (apps.isNotEmpty) {
          final installed = apps.map((a) => a.packageName).toSet();
          _selected.removeWhere((pkg) => !installed.contains(pkg));
        }
        // Sort once (selected first); rows must not jump while toggling.
        final sorted = [...apps]
          ..sort((a, b) {
            final sa = widget.initialSelected.contains(a.packageName) ? 0 : 1;
            final sb = widget.initialSelected.contains(b.packageName) ? 0 : 1;
            return sa != sb
                ? sa - sb
                : a.label.toLowerCase().compareTo(b.label.toLowerCase());
          });
        setState(() => _apps = sorted);
      },
      onError: (_) {
        // Never leave the sheet spinning on a failed load.
        if (mounted) setState(() => _apps = const []);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final query = _query.trim().toLowerCase();
    final visible = apps == null
        ? const <LockableApp>[]
        : query.isEmpty
        ? apps
        : apps
              .where(
                (app) =>
                    app.label.toLowerCase().contains(query) ||
                    app.packageName.toLowerCase().contains(query),
              )
              .toList();
    final sorted = visible;
    // «تحديد الكل» means every app, not just the search-filtered
    // subset: with a query active the old visible-only toggle
    // flipped to «إلغاء تحديد الكل» while most apps were still
    // unselected. Search only filters what is shown.
    final allSelected =
        apps != null &&
        apps.isNotEmpty &&
        apps.every((a) => _selected.contains(a.packageName));
    // B5: an empty/failed list must still let the user clear a
    // stale selection by hand (it is never auto-wiped above,
    // but deselect-all used to be a no-op here, trapping ghost
    // selections in the count and in Save).
    final clearStaleSelection =
        apps != null && apps.isEmpty && _selected.isNotEmpty;
    // Shrink for the keyboard so search results and Save stay
    // visible above it instead of being covered.
    final screenHeight = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final sheetHeight = (screenHeight * 0.85)
        .clamp(0.0, (screenHeight - keyboard - 24).clamp(280.0, screenHeight))
        .toDouble();
    return SafeArea(
      child: SizedBox(
        height: sheetHeight,
        child: Column(
          children: [
            SizedBox(height: 12.h),
            Container(
              width: 44.w,
              height: 5.h,
              decoration: BoxDecoration(
                color: AppColor.outlineVariant,
                borderRadius: BorderRadius.circular(3.r),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 8.h),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'app_lock_choose_apps'.tr(),
                      style: AppStyle.medium16.copyWith(
                        color: AppColor.onSurface,
                        fontSize: 18.sp,
                      ),
                    ),
                  ),
                  Text(
                    'app_lock_selected_count'.tr(
                      namedArgs: {'count': '${_selected.length}'},
                    ),
                    style: AppStyle.regular14.copyWith(
                      color: AppColor.primaryColor1,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'app_lock_search_apps'.tr(),
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: AppColor.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 0),
              child: Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey('app-lock-select-all'),
                    onPressed: apps == null
                        ? null
                        : () => setState(() {
                            if (clearStaleSelection) {
                              _selected.clear();
                            } else if (allSelected) {
                              _selected.removeAll(
                                apps.map((a) => a.packageName),
                              );
                            } else {
                              _selected.addAll(apps.map((a) => a.packageName));
                            }
                          }),
                    icon: Icon(
                      allSelected || clearStaleSelection
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                    ),
                    label: Text(
                      (allSelected || clearStaleSelection
                              ? 'app_lock_deselect_all'
                              : 'app_lock_select_all')
                          .tr(),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: apps == null
                  ? const Center(child: CircularProgressIndicator())
                  : sorted.isEmpty
                  ? Center(
                      child: Text(
                        'app_lock_no_apps'.tr(),
                        style: AppStyle.regular14.copyWith(
                          color: AppColor.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: sorted.length,
                      itemBuilder: (context, index) {
                        final app = sorted[index];
                        final checked = _selected.contains(app.packageName);
                        return Container(
                          margin: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 2.h,
                          ),
                          decoration: BoxDecoration(
                            color: checked
                                ? AppColor.primaryColor1.withValues(alpha: .14)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14.r),
                            border: checked
                                ? Border.all(
                                    color: AppColor.primaryColor1.withValues(
                                      alpha: .55,
                                    ),
                                  )
                                : null,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14.r),
                            onTap: () => setState(() {
                              if (checked) {
                                _selected.remove(app.packageName);
                              } else {
                                _selected.add(app.packageName);
                              }
                            }),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 14.w,
                                vertical: 8.h,
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10.r),
                                    child: app.iconBytes != null
                                        ? Image.memory(
                                            app.iconBytes!,
                                            width: 42.w,
                                            height: 42.w,
                                            fit: BoxFit.cover,
                                            cacheWidth: 96,
                                            errorBuilder: (_, _, _) =>
                                                _fallbackIcon(),
                                          )
                                        : _fallbackIcon(),
                                  ),
                                  SizedBox(width: 12.w),
                                  Expanded(
                                    child: Text(
                                      app.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppStyle.medium16.copyWith(
                                        color: AppColor.onSurface,
                                        fontWeight: checked
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  Checkbox(
                                    value: checked,
                                    activeColor: AppColor.primaryColor1,
                                    onChanged: (value) => setState(() {
                                      if (value == true) {
                                        _selected.add(app.packageName);
                                      } else {
                                        _selected.remove(app.packageName);
                                      }
                                    }),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: EdgeInsets.all(20.w),
              child: FilledButton(
                // Disabled until the list loads: saving mid-load
                // would return the unpruned initial selection.
                onPressed: apps == null
                    ? null
                    : () => Navigator.of(context).pop(_selected),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.primaryColor1,
                  foregroundColor: AppColor.onPrimary,
                  minimumSize: Size(double.infinity, 52.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
                child: Text('app_lock_save'.tr()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackIcon() => Container(
    width: 42.w,
    height: 42.w,
    color: AppColor.surfaceContainerHigh,
    child: Icon(Icons.apps_rounded, color: AppColor.primaryColor1),
  );
}

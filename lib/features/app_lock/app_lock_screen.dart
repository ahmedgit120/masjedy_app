import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_style.dart';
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
    final status = await _service.status();
    if (mounted) setState(() => _status = status);
    // Authorization granted while we were in system Settings
    // (Android usage/overlay, iOS Screen Time): full sync now,
    // or an already-enabled lock stays unarmed until the next
    // prayer-time reload.
    final settings = _settings;
    if (!wasReady && status.ready && settings != null && settings.enabled) {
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
      // Enable / re-enable / picker save / duration / prayer
      // selection: rebuild and send the full window set. A
      // settings-only sync early-returns natively when no
      // windows are stored yet (first enable), leaving the UI
      // enabled with nothing armed.
      AppLockService.syncFullFromCache(
        settings,
        service: _service,
        epoch: epoch,
        settingsVersion: settingsVersion,
      );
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
    await _service.startTestLock(1);
    await _refreshStatus();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('app_lock_test_started'.tr()),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _chooseAppsAndroid() async {
    final settings = _settings;
    if (settings == null) return;
    final apps = await _service.listApps();
    if (!mounted) return;
    final selected = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColor.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (_) => _AppPickerSheet(
        apps: apps,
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
              fontSize: 20.sp,
              fontWeight: FontWeight.w700,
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
          : SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _card(
                      child: Row(
                        children: [
                          _goldIcon(Icons.lock_clock_outlined),
                          SizedBox(width: 14.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'app_lock_enable'.tr(),
                                  style: AppStyle.medium16.copyWith(
                                    color: AppColor.onSurface,
                                  ),
                                ),
                                SizedBox(height: 4.h),
                                Text(
                                  'app_lock_hint'.tr(),
                                  style: AppStyle.regular14.copyWith(
                                    color: AppColor.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Semantics(
                            label: 'app_lock_enable'.tr(),
                            child: Switch(
                              value: settings.enabled,
                              activeThumbColor: AppColor.primaryColor1,
                              onChanged: (value) =>
                                  _onEnableChanged(settings, value),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (settings.enabled) ...[
                      SizedBox(height: 12.h),
                      _card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_status.armedUntil != null &&
                                _status.coverageRemaining()! >
                                    Duration.zero) ...[
                              Text(
                                'app_lock_coverage_armed_until'.tr(
                                  namedArgs: {
                                    'date': _formatCoverageDate(
                                      _status.armedUntil!,
                                    ),
                                    'days':
                                        '${_status.coverageRemaining()!.inDays}',
                                  },
                                ),
                                style: AppStyle.regular14.copyWith(
                                  color: AppColor.onSurfaceVariant,
                                  height: 1.4,
                                ),
                              ),
                              SizedBox(height: 6.h),
                            ],
                            // Honest limits: background renewal is
                            // best-effort (iOS decides when it
                            // runs; no 6-hour guarantee), and
                            // beyond the 8-day horizon without
                            // opening Masjedy, locking/adhan may
                            // stop until the app is opened again.
                            Text(
                              'app_lock_coverage_best_effort'.tr(
                                namedArgs: {
                                  'days': '${AppLockService.horizonDays}',
                                },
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
                    SizedBox(height: 20.h),
                    _label('app_lock_duration'.tr()),
                    SizedBox(height: 10.h),
                    Wrap(
                      spacing: 8.w,
                      runSpacing: 8.h,
                      children: [
                        for (final minutes in kAppLockDurations)
                          _chip(
                            label: 'app_lock_minutes'.tr(
                              namedArgs: {'minutes': '$minutes'},
                            ),
                            selected: settings.durationMinutes == minutes,
                            onTap: () => _update(
                              settings.copyWith(durationMinutes: minutes),
                              fullSync: true,
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: 20.h),
                    _label('app_lock_prayers'.tr()),
                    SizedBox(height: 10.h),
                    Wrap(
                      spacing: 8.w,
                      runSpacing: 8.h,
                      children: [
                        for (final prayer in kAppLockPrayers)
                          _chip(
                            label: prayer.tr(),
                            selected: settings.includedPrayers.contains(prayer),
                            onTap: () {
                              final next = {...settings.includedPrayers};
                              if (!next.remove(prayer)) next.add(prayer);
                              _update(
                                settings.copyWith(includedPrayers: next),
                                fullSync: true,
                              );
                            },
                          ),
                      ],
                    ),
                    SizedBox(height: 20.h),
                    _label('app_lock_theme'.tr()),
                    SizedBox(height: 10.h),
                    // Theme cards: aspect matched to the compact
                    // preview design (390x840 + label row) so the
                    // preview fills the card with no letterbox
                    // sides or clipped top. Wrap (centred) instead
                    // of a grid so the 9th theme (Andalus) sits
                    // centred on its row instead of as a lone
                    // half-row card stuck to one side.
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth > 700 ? 3 : 2;
                        const spacing = 12.0;
                        final cardWidth =
                            (constraints.maxWidth - spacing * (columns - 1)) /
                            columns;
                        // Preview 390:840 plus a ~44px label row.
                        final cardHeight = cardWidth * 840 / 390 + 44;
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
                    ),
                    SizedBox(height: 20.h),
                    _label('app_lock_apps'.tr()),
                    SizedBox(height: 10.h),
                    _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _status.isIos
                                ? 'app_lock_selected_count'.tr(
                                    namedArgs: {
                                      'count': '${_status.selectedCount}',
                                    },
                                  )
                                : 'app_lock_selected_count'.tr(
                                    namedArgs: {
                                      'count':
                                          '${settings.selectedPackages.length}',
                                    },
                                  ),
                            style: AppStyle.medium16.copyWith(
                              color: AppColor.onSurface,
                            ),
                          ),
                          SizedBox(height: 6.h),
                          Text(
                            'app_lock_apps_hint'.tr(),
                            style: AppStyle.regular14.copyWith(
                              color: AppColor.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                          SizedBox(height: 14.h),
                          FilledButton.icon(
                            onPressed: _status.isIos
                                ? _chooseAppsIos
                                : _chooseAppsAndroid,
                            icon: const Icon(Icons.apps_outlined),
                            label: Text('app_lock_choose_apps'.tr()),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColor.primaryColor1,
                              foregroundColor: AppColor.onPrimary,
                              padding: EdgeInsets.symmetric(vertical: 14.h),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12.r),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 20.h),
                    _label('app_lock_permissions'.tr()),
                    SizedBox(height: 10.h),
                    if (_status.isUnsupportedOs)
                      _card(
                        child: Text(
                          'app_lock_unsupported_ios'.tr(),
                          style: AppStyle.regular14.copyWith(
                            color: AppColor.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      )
                    else if (_status.isAndroid) ...[
                      _permissionRow(
                        granted: _status.usageAccess,
                        title: 'app_lock_usage_access'.tr(),
                        hint: 'app_lock_usage_access_hint'.tr(),
                        onTap: _service.openUsageAccessSettings,
                      ),
                      SizedBox(height: 10.h),
                      _permissionRow(
                        granted: _status.overlay,
                        title: 'app_lock_overlay'.tr(),
                        hint: 'app_lock_overlay_hint'.tr(),
                        onTap: _service.openOverlaySettings,
                      ),
                    ] else if (_status.isIos)
                      _permissionRow(
                        granted: _status.screenTimeAuthorized,
                        title: 'app_lock_screen_time'.tr(),
                        hint: 'app_lock_screen_time_hint'.tr(),
                        onTap: () async {
                          await _service.requestScreenTimeAuthorization();
                          await _refreshStatus();
                        },
                      )
                    else
                      _card(
                        child: Text(
                          'app_lock_unsupported'.tr(),
                          style: AppStyle.regular14.copyWith(
                            color: AppColor.onSurfaceVariant,
                          ),
                        ),
                      ),
                    SizedBox(height: 24.h),
                    OutlinedButton.icon(
                      onPressed: () => _onTestLock(settings),
                      icon: const Icon(Icons.play_circle_outline),
                      label: Text('app_lock_test'.tr()),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColor.primaryColor1,
                        side: BorderSide(color: AppColor.primaryColor1),
                        padding: EdgeInsets.symmetric(vertical: 14.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                    ),
                    if (_status.isAndroid && !_status.exactAlarm) ...[
                      SizedBox(height: 16.h),
                      Text(
                        'app_lock_error_exact_alarm_denied'.tr(),
                        textAlign: TextAlign.center,
                        style: AppStyle.regular14.copyWith(
                          color: AppColor.errorColor,
                          height: 1.5,
                        ),
                      ),
                    ],
                    if (_status.lastError != null &&
                        _status.lastError != 'exact_alarm_denied') ...[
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
                    SizedBox(height: 16.h),
                    Text(
                      'app_lock_note'.tr(),
                      textAlign: TextAlign.center,
                      style: AppStyle.regular14.copyWith(
                        color: AppColor.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  String _formatCoverageDate(DateTime date) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  Widget _themeCard(AppLockSettings settings, String theme) {
    final selected = settings.theme == theme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'app_lock_theme_$theme'.tr(),
      child: InkWell(
        key: ValueKey('app-lock-theme-$theme'),
        onTap: () => _update(settings.copyWith(theme: theme)),
        borderRadius: BorderRadius.circular(16.r),
        child: Container(
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: selected
                  ? AppColor.primaryColor1
                  : AppColor.outlineVariant,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15.r),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: AppLockThemePreview(theme: theme, compact: true),
                ),
                SizedBox(
                  height: 44,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10.w),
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
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Icon(
                          selected ? Icons.check_circle : Icons.circle_outlined,
                          color: selected
                              ? AppColor.primaryColor1
                              : AppColor.onSurfaceVariant,
                          size: 20.sp,
                        ),
                      ],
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

  Widget _label(String text) => Text(
    text,
    style: TextStyle(
      color: AppColor.secondaryColor,
      fontSize: 12.sp,
      fontWeight: FontWeight.w700,
      fontFamily: 'IBMPlexSansArabic',
    ),
  );

  Widget _card({required Widget child}) => Container(
    padding: EdgeInsets.all(18.w),
    decoration: BoxDecoration(
      color: AppColor.surfaceContainer,
      borderRadius: BorderRadius.circular(16.r),
      border: Border.all(color: AppColor.primaryColor1.withValues(alpha: 0.25)),
    ),
    child: child,
  );

  Widget _goldIcon(IconData icon) => Container(
    width: 46.w,
    height: 46.w,
    decoration: BoxDecoration(
      color: AppColor.primaryColor1.withValues(alpha: 0.15),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, color: AppColor.primaryColor1, size: 24.sp),
  );

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24.r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: selected ? AppColor.primaryColor1 : AppColor.surfaceContainer,
          borderRadius: BorderRadius.circular(24.r),
          border: Border.all(
            color: AppColor.primaryColor1.withValues(
              alpha: selected ? 1 : 0.35,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColor.onPrimary : AppColor.onSurface,
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
            fontFamily: 'IBMPlexSansArabic',
          ),
        ),
      ),
    ),
  );

  Widget _permissionRow({
    required bool granted,
    required String title,
    required String hint,
    required VoidCallback onTap,
  }) => _card(
    child: Row(
      children: [
        Semantics(
          label: granted
              ? 'app_lock_permission_granted'.tr()
              : 'app_lock_permission_missing'.tr(),
          child: Icon(
            granted ? Icons.check_circle : Icons.error_outline,
            color: granted ? AppColor.primaryColor1 : AppColor.errorColor,
            size: 26.sp,
          ),
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
              ),
              SizedBox(height: 3.h),
              Text(
                hint,
                style: AppStyle.regular14.copyWith(
                  color: AppColor.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        if (!granted)
          TextButton(onPressed: onTap, child: Text('app_lock_grant'.tr())),
      ],
    ),
  );
}

/// Android app picker: every launchable installed app, searchable,
/// with a checkbox each. Checked = locks at prayer time; unchecked
/// stays usable. Masjedy itself and the dialer are never listed
/// (excluded natively).
class _AppPickerSheet extends StatefulWidget {
  const _AppPickerSheet({required this.apps, required this.initialSelected});

  final List<LockableApp> apps;
  final Set<String> initialSelected;

  @override
  State<_AppPickerSheet> createState() => _AppPickerSheetState();
}

class _AppPickerSheetState extends State<_AppPickerSheet> {
  late final Set<String> _selected = {...widget.initialSelected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final visible = query.isEmpty
        ? widget.apps
        : widget.apps
              .where(
                (app) =>
                    app.label.toLowerCase().contains(query) ||
                    app.packageName.toLowerCase().contains(query),
              )
              .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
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
            SizedBox(height: 8.h),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        'app_lock_no_apps'.tr(),
                        style: AppStyle.regular14.copyWith(
                          color: AppColor.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final app = visible[index];
                        final checked = _selected.contains(app.packageName);
                        return CheckboxListTile(
                          value: checked,
                          activeColor: AppColor.primaryColor1,
                          title: Text(
                            app.label,
                            style: AppStyle.medium16.copyWith(
                              color: AppColor.onSurface,
                            ),
                          ),
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _selected.add(app.packageName);
                            } else {
                              _selected.remove(app.packageName);
                            }
                          }),
                        );
                      },
                    ),
            ),
            Padding(
              padding: EdgeInsets.all(20.w),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_selected),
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
}

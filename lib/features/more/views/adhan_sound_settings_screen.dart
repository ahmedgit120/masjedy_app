import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:mosques_app/core/widgets/tablet_width.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

/// Phase 8 settings: adhan sound selection (the ten bundled
/// sounds) + Fajr alarm. Every change saves immediately and
/// reschedules through the unified path. The limits card is
/// deliberately blunt: no silent-mode guarantee is made,
/// because neither platform grants one to a notification.
class AdhanSoundSettingsScreen extends StatefulWidget {
  const AdhanSoundSettingsScreen({
    super.key,
    this.canUseFullScreenIntentOverride,
    this.onOpenFullScreenSettings,
  });

  /// Test seams for the Android 14+ full-screen grant state
  /// (the platform check reports granted off-Android, so the
  /// grant row would otherwise never render in tests/screenshots).
  final Future<bool> Function()? canUseFullScreenIntentOverride;
  final Future<void> Function()? onOpenFullScreenSettings;

  @override
  State<AdhanSoundSettingsScreen> createState() =>
      _AdhanSoundSettingsScreenState();
}

class _AdhanSoundSettingsScreenState extends State<AdhanSoundSettingsScreen>
    with WidgetsBindingObserver {
  AdhanSoundSettings _settings = const AdhanSoundSettings();
  bool _loaded = false;

  /// Null until checked; false only when Android actually denies
  /// the full-screen grant (14+ manual grant not yet given).
  bool? _canFullScreen;

  /// Sound currently previewing (tap again to stop), and its
  /// auto-dismiss timer mirroring the notification's.
  String? _previewingId;
  Timer? _previewTimer;

  /// Serializes setting updates: rapid taps save + reschedule in
  /// tap order, so an older reschedule can never land after (and
  /// overwrite) a newer one.
  Future<void> _updateQueue = Future<void>.value();

  bool get _isAr => context.locale.languageCode == 'ar';
  String _t(String ar, String en) => _isAr ? ar : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshFullScreenGrant();
    AdhanSoundSettings.load()
        .then((s) {
          if (mounted) {
            setState(() {
              _settings = s;
              _loaded = true;
            });
          }
        })
        .catchError((Object _) {
          if (mounted) setState(() => _loaded = true);
        });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _previewTimer?.cancel();
    // Leaving the screen stops a sounding preview.
    NotificationService.instance.cancelPreview().ignore();
    super.dispose();
  }

  Future<void> _togglePreview(AdhanSound sound) async {
    if (_previewingId == sound.id) {
      _previewTimer?.cancel();
      setState(() => _previewingId = null);
      await NotificationService.instance.cancelPreview();
      return;
    }
    setState(() => _previewingId = sound.id);
    final shown = await NotificationService.instance.previewAdhanSound(
      sound,
      displayName: _soundLabel(sound),
    );
    if (!mounted) return;
    if (!shown) {
      setState(() => _previewingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'الإشعارات معطّلة؛ فعّلها من إعدادات النظام لسماع المعاينة',
              'Notifications are off; enable them in system settings to hear the preview',
            ),
          ),
        ),
      );
      return;
    }
    _previewTimer?.cancel();
    _previewTimer = Timer(NotificationService.previewDismissAfter(sound), () {
      if (mounted) setState(() => _previewingId = null);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from the system grant page: re-check so the
    // grant row disappears as soon as the user allows it.
    if (state == AppLifecycleState.resumed) _refreshFullScreenGrant();
  }

  Future<void> _refreshFullScreenGrant() async {
    final can =
        await (widget.canUseFullScreenIntentOverride ??
            NotificationService.instance.canUseFullScreenIntent)();
    if (mounted) setState(() => _canFullScreen = can);
  }

  Future<void> _update(AdhanSoundSettings next) {
    final selectionChanged = next.soundId != _settings.soundId;
    setState(() => _settings = next);
    final run = _updateQueue.then(
      (_) => _updateNow(next, selectionChanged: selectionChanged),
    );
    _updateQueue = run.catchError((Object _) {});
    return run;
  }

  Future<void> _updateNow(
    AdhanSoundSettings next, {
    bool selectionChanged = false,
  }) async {
    try {
      await next.save();
      if (selectionChanged) {
        // Keep the More-screen azan toggle in sync with the
        // picker: choosing a voice turns the adhan on, choosing
        // "Sound only" turns it off. Without this, the toggle
        // (default off) would silently override a picked voice.
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('azan_enabled', next.soundId != null);
      }
      if (next.fajrAlarmEnabled) {
        // Arming the alarm is the explicit moment to fix a
        // denied notification permission / exact-alarm grant,
        // same pattern as enabling azan.
        var enabled = await NotificationService.instance
            .areNotificationsEnabled();
        if (!enabled) {
          enabled = await NotificationService.instance
              .requestNotificationPermissionOrOpenSettings();
        }
        if (enabled &&
            !await NotificationService.instance.canScheduleExactAlarms()) {
          await NotificationService.instance.openExactAlarmSettings();
        }
      }
      final ok = await BackgroundRescheduleService.rescheduleNow();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(
                'تم الحفظ، لكن تعذّرت إعادة الجدولة الآن؛ ستُحدّث عند فتح التطبيق',
                'Saved, but rescheduling failed now; it will update when the app opens',
              ),
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'تعذّر حفظ الإعدادات، حاول مرة أخرى',
              'Could not save settings, please retry',
            ),
          ),
        ),
      );
    }
  }

  String _soundLabel(AdhanSound s) {
    if (s.nameAr != null) return _isAr ? s.nameAr! : s.nameEn!;
    const ar = {
      'Fajr': 'الفجر',
      'Dhuhr': 'الظهر',
      'Asr': 'العصر',
      'Maghrib': 'المغرب',
      'Isha': 'العشاء',
    };
    if (_isAr) {
      return s.isFullAdhan ? 'أذان ${ar[s.prayerName]}' : 'تنبيه قصير';
    }
    return s.isFullAdhan ? '${s.prayerName} adhan' : 'Short call';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('التنبيه وصوت الأذان', 'Reminder & adhan sound')),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : TabletWidth(
              maxWidth: 720,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  scrollBottomPadding(context),
                ),
                children: [
                  SettingsSectionCard(
                    title: _t('التنبيه قبل الصلاة', 'Reminder before prayer'),
                    subtitle: _t(
                      'اختر قبل الصلاة بكم دقيقة يصلك التنبيه، أو أوقفه.',
                      'Choose how many minutes before each prayer you are reminded, or turn it off.',
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in AdhanSoundSettings.kPreAlertChoices)
                          ChoiceChip(
                            label: Text(
                              m == 0
                                  ? _t('إيقاف', 'Off')
                                  : _t('$m دقيقة', '$m min'),
                            ),
                            selected: _settings.preAlertMinutesBefore == m,
                            onSelected: (_) => _update(
                              _settings.copyWith(preAlertMinutesBefore: m),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsSectionCard(
                    title: _t('اختر صوت الأذان', 'Choose the adhan sound'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        RadioGroup<String?>(
                          groupValue: _settings.soundId,
                          onChanged: (v) => _update(
                            v == null
                                ? _settings.copyWith(clearSound: true)
                                : _settings.copyWith(soundId: v),
                          ),
                          child: Column(
                            children: [
                              RadioListTile<String?>(
                                value: null,
                                title: Text(_t('صوت فقط', 'Sound only')),
                              ),

                              for (final s in kAdhanVoices)
                                RadioListTile<String?>(
                                  value: s.id,
                                  title: Text(_soundLabel(s)),
                                  secondary: IconButton(
                                    icon: Icon(
                                      _previewingId == s.id
                                          ? Icons.stop_circle_rounded
                                          : Icons.play_circle_rounded,
                                      color: AppColor.primaryColor1,
                                      size: 30,
                                    ),
                                    tooltip: _previewingId == s.id
                                        ? _t('إيقاف المعاينة', 'Stop preview')
                                        : _t('معاينة', 'Preview'),
                                    onPressed: () => _togglePreview(s),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsSectionCard(
                    title: _t('منبه الفجر', 'Fajr alarm'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          value: _settings.fajrAlarmEnabled,
                          title: Text(
                            _t('منبه الفجر', 'Fajr alarm'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          subtitle: Text(
                            _t(
                              'تنبيه بأسلوب المنبه بصوت مرتفع',
                              'Alarm-style wake-up with a loud sound',
                            ),
                          ),
                          onChanged: (v) =>
                              _update(_settings.copyWith(fajrAlarmEnabled: v)),
                        ),
                        if (_settings.fajrAlarmEnabled) ...[
                          const SizedBox(height: 8),
                          Text(_t('قبل الفجر بـ', 'Before Fajr by')),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final m
                                  in AdhanSoundSettings.kMinutesChoices)
                                ChoiceChip(
                                  label: Text(
                                    m == 0
                                        ? _t('عند الفجر', 'At Fajr')
                                        : _t('$m دقيقة', '$m min'),
                                  ),
                                  selected:
                                      _settings.fajrAlarmMinutesBefore == m,
                                  onSelected: (_) => _update(
                                    _settings.copyWith(
                                      fajrAlarmMinutesBefore: m,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            initialValue: _settings.fajrAlarmSoundId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: _t('صوت المنبه', 'Alarm sound'),
                            ),
                            items: [
                              for (final s in [
                                ...kAdhanVoices,
                                ...kAdhanSounds.where(
                                  (s) => s.isFullAdhan && s.nameAr == null,
                                ),
                              ])
                                DropdownMenuItem(
                                  value: s.id,
                                  child: Text(_soundLabel(s)),
                                ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                _update(
                                  _settings.copyWith(fajrAlarmSoundId: v),
                                );
                              }
                            },
                          ),
                          SwitchListTile(
                            value: _settings.fajrFullScreen,
                            title: Text(
                              _t(
                                'ملء الشاشة عند المنبه',
                                'Full screen on alarm',
                              ),
                            ),
                            onChanged: (v) =>
                                _update(_settings.copyWith(fajrFullScreen: v)),
                          ),
                          if (_settings.fajrFullScreen &&
                              _canFullScreen == false)
                            ListTile(
                              leading: const Icon(Icons.fullscreen),
                              title: Text(
                                _t('فعّل ملء الشاشة', 'Turn on full screen'),
                              ),
                              trailing: Icon(
                                Icons.chevron_right,
                                color: AppColor.textSecondary,
                              ),
                              onTap: () async {
                                await (widget.onOpenFullScreenSettings ??
                                    NotificationService
                                        .instance
                                        .openFullScreenIntentSettings)();
                              },
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

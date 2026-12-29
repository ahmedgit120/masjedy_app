import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:mosques_app/core/widgets/tablet_width.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';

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
    final shown = await NotificationService.instance.previewAdhanSound(sound);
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
    setState(() => _settings = next);
    final run = _updateQueue.then((_) => _updateNow(next));
    _updateQueue = run.catchError((Object _) {});
    return run;
  }

  Future<void> _updateNow(AdhanSoundSettings next) async {
    try {
      await next.save();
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
    const ar = {
      'Fajr': 'الفجر',
      'Dhuhr': 'الظهر',
      'Asr': 'العصر',
      'Maghrib': 'المغرب',
      'Isha': 'العشاء',
    };
    if (_isAr) {
      return s.isFullAdhan
          ? 'أذان ${ar[s.prayerName]} الكامل'
          : 'تنبيه ${ar[s.prayerName]} القصير';
    }
    return s.isFullAdhan
        ? '${s.prayerName} full adhan'
        : '${s.prayerName} short call';
  }

  String _durationLabel(AdhanSound s) => s.isFullAdhan
      ? _t(
          'أندرويد: كاملًا (~169 ثانية) • آيفون: أول 29 ثانية (حدّ النظام)',
          'Android: full (~169s) • iPhone: first 29s (system limit)',
        )
      : _t('~3 ثوانٍ', '~3 seconds');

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
                  Text(
                    _t('التنبيه قبل الصلاة', 'Reminder before prayer'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t(
                      'اختر قبل الصلاة بكم دقيقة يصلك التنبيه، أو أوقفه.',
                      'Choose how many minutes before each prayer you are reminded, or turn it off.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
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
                  const Divider(height: 40),
                  Text(
                    _t(
                      'صوت الأذان عند دخول الوقت',
                      'Adhan sound at prayer time',
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t(
                      'اختيار صوت محدد يجعله صوت كل الصلوات الخمس، متجاوزًا مفتاح الأذان الكامل/التنبيه القصير. الشروق يبقى تنبيهًا قصيرًا دائمًا.',
                      'Choosing a specific sound makes it the sound for all five prayers, overriding the full-adhan/short-call switch. Sunrise always stays a short call.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
                          title: Text(
                            _t(
                              'افتراضي: صوت كل صلاة على حدة',
                              'Default: each prayer its own sound',
                            ),
                          ),
                          subtitle: Text(
                            _t(
                              'يتبع مفتاح «صوت الأذان» في الإعدادات',
                              'Follows the adhan switch in settings',
                            ),
                          ),
                        ),

                        for (final s in kAdhanSounds)
                          RadioListTile<String?>(
                            value: s.id,
                            title: Text(_soundLabel(s)),
                            subtitle: Text(_durationLabel(s)),
                            secondary: IconButton(
                              icon: Icon(
                                _previewingId == s.id
                                    ? Icons.stop_circle_outlined
                                    : Icons.play_circle_outline,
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
                  Text(
                    _t(
                      'المعاينة إشعار حقيقي على قناة معاينة مخصصة بصوت المنبه (أندرويد): لا يسكتها مفتاح الصامت عادةً، لكن مستوى صوت المنبه و«عدم الإزعاج» قد يسكتها. تختفي تلقائيًا بعد انتهاء الصوت، أو اضغط مرة أخرى للإيقاف.',
                      'Preview is a real notification on a dedicated preview channel using the alarm stream (Android): the ringer switch normally does not silence it, but alarm volume / Do Not Disturb can. It dismisses itself when the sound ends, or tap again to stop.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Divider(height: 40),
                  SwitchListTile(
                    value: _settings.fajrAlarmEnabled,
                    title: Text(
                      _t('منبه الفجر', 'Fajr alarm'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    subtitle: Text(
                      _t(
                        'تنبيه بأسلوب المنبه بصوت مرتفع على قناة المنبه (أندرويد) / حساس للوقت (آيفون)',
                        'Alarm-style wake-up: alarm stream (Android) / Time Sensitive (iPhone)',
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
                        for (final m in AdhanSoundSettings.kMinutesChoices)
                          ChoiceChip(
                            label: Text(
                              m == 0
                                  ? _t('عند الفجر', 'At Fajr')
                                  : _t('$m دقيقة', '$m min'),
                            ),
                            selected: _settings.fajrAlarmMinutesBefore == m,
                            onSelected: (_) => _update(
                              _settings.copyWith(fajrAlarmMinutesBefore: m),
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
                        for (final s in kAdhanSounds)
                          DropdownMenuItem(
                            value: s.id,
                            child: Text(_soundLabel(s)),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          _update(_settings.copyWith(fajrAlarmSoundId: v));
                        }
                      },
                    ),
                    SwitchListTile(
                      value: _settings.fajrFullScreen,
                      title: Text(
                        _t(
                          'ملء الشاشة عند المنبه (أندرويد)',
                          'Full screen on alarm (Android)',
                        ),
                      ),
                      subtitle: Text(
                        _t(
                          'يظهر فقط إذا منح النظام الإذن؛ أندرويد 14+ يقيّده وقد يتطلب تفعيلًا يدويًا من إعدادات النظام',
                          'Only if the system grants it; Android 14+ restricts it and may need a manual grant in system settings',
                        ),
                      ),
                      onChanged: (v) =>
                          _update(_settings.copyWith(fajrFullScreen: v)),
                    ),
                    if (_settings.fajrFullScreen && _canFullScreen == false)
                      ListTile(
                        leading: const Icon(Icons.fullscreen),
                        title: Text(
                          _t(
                            'امنح إذن ملء الشاشة من إعدادات النظام',
                            'Grant full-screen permission in system settings',
                          ),
                        ),
                        subtitle: Text(
                          _t(
                            'أندرويد 14+ لم يمنحه بعد؛ بدونه يظهر المنبه كإشعار عادي فقط',
                            'Android 14+ has not granted it yet; without it the alarm is only a heads-up notification',
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await (widget.onOpenFullScreenSettings ??
                              NotificationService
                                  .instance
                                  .openFullScreenIntentSettings)();
                        },
                      ),
                  ],
                  const SizedBox(height: 24),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _t(
                              'حدود حقيقية — اقرأها قبل الاعتماد عليه',
                              'Real limits — read before relying on it',
                            ),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _t(
                              '• لا يوجد ضمان لكسر وضع الصامت في أي منصة.\n'
                                  '• أندرويد: المنبه على قناة صوت المنبه، فلا يسكته مفتاح الصامت عادةً، لكنه يصمت إذا كان مستوى صوت المنبه صفرًا أو قيّدته إعدادات «عدم الإزعاج» أو الشركة المصنّعة.\n'
                                  '• آيفون: التنبيه «حساس للوقت» فيخترق أوضاع التركيز، لكنه لا يخترق مفتاح الصامت ولا مستوى الصوت. اختراق الصامت يتطلب إذنًا خاصًا من Apple لم يُطلب بعد.\n'
                                  '• تأكد من مستوى صوت المنبه، وجرّب المنبه مرة قبل الاعتماد عليه للفجر.',
                              '• No platform guarantees breaking silent mode.\n'
                                  '• Android: the alarm uses the alarm stream, so the ringer switch normally does not silence it — but alarm volume at zero, custom Do Not Disturb, or OEM restrictions still can.\n'
                                  '• iPhone: Time Sensitive breaks through Focus, not the silent switch or volume. Breaking silent needs a special Apple approval not yet requested.\n'
                                  '• Check your alarm volume and test the alarm once before relying on it for Fajr.',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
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

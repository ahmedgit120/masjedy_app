import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:mosques_app/core/widgets/tablet_width.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

/// Prayer calculation settings: method, madhab, high-latitude rule,
/// per-prayer minute adjustments. Silent API verification is always on
/// (no toggle) and swaps in API times when they differ (never Asr).
/// Saving reschedules notifications immediately; the home screen picks
/// the change up on resume via its settings-key check.
class PrayerSettingsScreen extends StatefulWidget {
  const PrayerSettingsScreen({super.key});

  @override
  State<PrayerSettingsScreen> createState() => _PrayerSettingsScreenState();
}

class _PrayerSettingsScreenState extends State<PrayerSettingsScreen> {
  PrayerSettings _settings = const PrayerSettings();
  bool _loaded = false;
  bool _saving = false;

  bool get _isAr => context.locale.languageCode == 'ar';
  String _t(String ar, String en) => _isAr ? ar : en;

  @override
  void initState() {
    super.initState();
    PrayerSettingsService.load(forceReload: true)
        .then((s) {
          if (mounted) {
            setState(() {
              _settings = s;
              _loaded = true;
            });
          }
        })
        .catchError((Object _) {
          // Never spin forever: fall back to defaults, still editable.
          if (mounted) setState(() => _loaded = true);
        });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    var rescheduled = false;
    try {
      await PrayerSettingsService.save(_settings);
      rescheduled = await BackgroundRescheduleService.rescheduleNow();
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
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          rescheduled
              ? _t('تم حفظ إعدادات حساب الصلاة', 'Prayer settings saved')
              : _t(
                  'تم الحفظ، لكن تعذّرت إعادة جدولة الإشعارات؛ ستُحدّث عند فتح التطبيق',
                  'Saved, but notifications could not be rescheduled; they will update when the app opens',
                ),
        ),
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('إعدادات حساب الصلاة', 'Prayer calculation')),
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
                  SettingsHero(
                    icon: Icons.calculate_rounded,
                    title: _t('إعدادات حساب الصلاة', 'Prayer calculation'),
                    subtitle: _t(
                      'الطريقة والمذهب وتعديل الدقائق لمطابقة مسجدك',
                      'Method, madhab and minute adjustments to match your mosque',
                    ),
                  ),
                  const SizedBox(height: 16),
                  SettingsSectionCard(
                    title: _t('طريقة الحساب', 'Calculation method'),
                    child: DropdownButtonFormField<String?>(
                      initialValue: _settings.methodId,
                      isExpanded: true,
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            _t('تلقائي حسب الدولة', 'Automatic by country'),
                          ),
                        ),
                        for (final o in PrayerMethodMapper.options)
                          DropdownMenuItem<String?>(
                            value: o.id,
                            child: Text(o.name),
                          ),
                      ],
                      onChanged: (v) => setState(
                        () => _settings = v == null
                            ? _settings.copyWith(clearMethod: true)
                            : _settings.copyWith(methodId: v),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsSectionCard(
                    title: _t('المذهب (وقت العصر)', 'Madhab (Asr time)'),
                    child: SegmentedButton<String>(
                      segments: [
                        ButtonSegment(
                          value: 'auto',
                          label: Text(_t('تلقائي', 'Auto')),
                        ),
                        ButtonSegment(
                          value: 'shafi',
                          label: Text(_t('شافعي', 'Shafi')),
                        ),
                        ButtonSegment(
                          value: 'hanafi',
                          label: Text(_t('حنفي', 'Hanafi')),
                        ),
                      ],
                      selected: {_settings.madhab},
                      onSelectionChanged: (sel) => setState(
                        () => _settings = _settings.copyWith(madhab: sel.first),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsSectionCard(
                    title: _t('قاعدة خطوط العرض العالية', 'High-latitude rule'),
                    child: DropdownButtonFormField<String>(
                      initialValue: _settings.highLatitudeRule,
                      isExpanded: true,
                      items: [
                        DropdownMenuItem(
                          value: 'auto',
                          child: Text(_t('تلقائي حسب خط العرض', 'Automatic')),
                        ),
                        DropdownMenuItem(
                          value: 'middle',
                          child: Text(_t('منتصف الليل', 'Middle of the night')),
                        ),
                        DropdownMenuItem(
                          value: 'seventh',
                          child: Text(_t('سُبع الليل', 'Seventh of the night')),
                        ),
                        DropdownMenuItem(
                          value: 'twilight',
                          child: Text(_t('زاوية الشفق', 'Twilight angle')),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(
                            () => _settings = _settings.copyWith(
                              highLatitudeRule: v,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsSectionCard(
                    title: _t(
                      'تعديل الدقائق لكل صلاة',
                      'Minute adjustments per prayer',
                    ),
                    subtitle: _t(
                      'لمطابقة مواقيت مسجدك بالدقيقة',
                      'To match your mosque to the minute',
                    ),
                    child: Column(
                      children: [
                        for (final key in PrayerSettings.prayerKeys)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(_prayerLabel(key)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    Icons.remove_circle_outline,
                                    color: AppColor.primaryColor1,
                                  ),
                                  onPressed: () => _adjust(key, -1),
                                ),
                                SizedBox(
                                  width: 44,
                                  child: Text(
                                    '${_settings.adjustmentFor(key)}',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.add_circle_outline,
                                    color: AppColor.primaryColor1,
                                  ),
                                  onPressed: () => _adjust(key, 1),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_t('حفظ', 'Save')),
                  ),
                ],
              ),
            ),
    );
  }

  void _adjust(String key, int delta) {
    final next = Map<String, int>.from(_settings.adjustments);
    final value = (_settings.adjustmentFor(key) + delta).clamp(-30, 30);
    if (value == 0) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    setState(() => _settings = _settings.copyWith(adjustments: next));
  }

  String _prayerLabel(String key) {
    const ar = {
      'fajr': 'الفجر',
      'sunrise': 'الشروق',
      'dhuhr': 'الظهر',
      'asr': 'العصر',
      'maghrib': 'المغرب',
      'isha': 'العشاء',
    };
    const en = {
      'fajr': 'Fajr',
      'sunrise': 'Sunrise',
      'dhuhr': 'Dhuhr',
      'asr': 'Asr',
      'maghrib': 'Maghrib',
      'isha': 'Isha',
    };
    return _isAr ? ar[key]! : en[key]!;
  }
}

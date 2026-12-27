import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_style.dart';
import 'tasbih_state.dart';

/// Digital tasbih: tap the big circle to count, gold ring shows
/// progress to the chosen target (33/100/500/1000/free). State is
/// saved on-device after every change so closing the app resumes
/// exactly where the user left off.
class TasbihScreen extends StatefulWidget {
  const TasbihScreen({super.key, this.initialState, this.onSave});

  /// Injectable for tests/screenshots; defaults load from storage.
  final TasbihState? initialState;
  final Future<void> Function(TasbihState state)? onSave;

  @override
  State<TasbihScreen> createState() => _TasbihScreenState();
}

class _TasbihScreenState extends State<TasbihScreen> {
  TasbihState? _state;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialState;
    if (initial != null) {
      _state = rollOverDay(initial, DateTime.now());
    } else {
      TasbihStore.load().then((state) {
        if (mounted) setState(() => _state = state);
      });
    }
  }

  void _update(TasbihState state) {
    setState(() => _state = state);
    (widget.onSave ?? TasbihStore.save)(state);
  }

  String _dhikrName(TasbihState state) =>
      state.isCustom ? state.customText : 'tasbih_dhikr_${state.dhikrId}'.tr();

  void _tap() {
    final state = _state;
    if (state == null || state.isComplete) return;
    final result = tasbihIncrement(state, DateTime.now());
    if (result.completedNow) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.lightImpact();
    }
    _update(result.state);
  }

  Future<void> _pickDhikr() async {
    final state = _state;
    if (state == null) return;
    final picked = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: AppColor.surfaceContainer,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: 0.35)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: AppColor.textSecondary,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
                SizedBox(height: 16.h),
                Text('tasbih_choose_dhikr'.tr(), style: AppStyle.bold20),
                SizedBox(height: 16.h),
                for (final dhikr in kTasbihPresets) ...[
                  _sheetRow(
                    title: 'tasbih_dhikr_${dhikr.id}'.tr(),
                    trailing: state.dhikrId == dhikr.id
                        ? Icon(Icons.check, color: AppColor.primaryColor1)
                        : Text(
                            'tasbih_times'.tr(
                              namedArgs: {'count': '${dhikr.suggestedTarget}'},
                            ),
                            style: AppStyle.regular14.copyWith(
                              color: AppColor.onSurfaceVariant,
                            ),
                          ),
                    selected: state.dhikrId == dhikr.id,
                    onTap: () => Navigator.of(sheetContext).pop(dhikr),
                  ),
                  SizedBox(height: 10.h),
                ],
                _sheetRow(
                  title: 'tasbih_custom'.tr(),
                  trailing: Text(
                    'tasbih_custom_hint'.tr(),
                    style: AppStyle.regular14.copyWith(
                      color: AppColor.onSurfaceVariant,
                    ),
                  ),
                  selected: state.isCustom,
                  onTap: () => Navigator.of(sheetContext).pop('custom'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || picked == null) return;
    if (picked is TasbihDhikr) {
      _update(tasbihSelectDhikr(_state!, picked));
    } else if (picked == 'custom') {
      final text = await _askCustomText();
      if (text != null && text.trim().isNotEmpty && mounted) {
        _update(tasbihSelectCustom(_state!, text));
      }
    }
  }

  Widget _sheetRow({
    required String title,
    required Widget trailing,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected
          ? AppColor.surfaceContainerHighest
          : AppColor.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(16.r),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: selected
                  ? AppColor.primaryColor1
                  : AppColor.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            children: [
              Expanded(child: Text(title, style: AppStyle.semiBold16)),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askCustomText() {
    final controller = TextEditingController(text: _state?.customText ?? '');
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColor.surfaceContainer,
        title: Text('tasbih_custom'.tr(), style: AppStyle.bold18),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          style: AppStyle.regular16,
          decoration: InputDecoration(hintText: 'tasbih_custom_hint'.tr()),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('tasbih_cancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.primaryColor1,
              foregroundColor: AppColor.onPrimary,
            ),
            child: Text('tasbih_save'.tr()),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmReset() async {
    final state = _state;
    if (state == null || state.count == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColor.surfaceContainer,
        title: Text('tasbih_reset'.tr(), style: AppStyle.bold18),
        content: Text('tasbih_reset_confirm'.tr(), style: AppStyle.regular16),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('tasbih_cancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.primaryColor1,
              foregroundColor: AppColor.onPrimary,
            ),
            child: Text('tasbih_reset'.tr()),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _update(_state!.copyWith(count: 0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppColor.primaryColor1),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'tasbih'.tr(),
          style: TextStyle(
            color: AppColor.primaryColor1,
            fontSize: 22.sp,
            fontWeight: FontWeight.w700,
            fontFamily: 'IBMPlexSansArabic',
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: state == null
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 24.h),
                    child: state.isComplete
                        ? _buildComplete(state)
                        : _buildCounter(state),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildCounter(TasbihState state) {
    return Column(
      children: [
        Text(
          'tasbih_hint'.tr(),
          textAlign: TextAlign.center,
          style: AppStyle.regular14.copyWith(color: AppColor.onSurfaceVariant),
        ),
        SizedBox(height: 16.h),
        _dhikrCard(state),
        SizedBox(height: 14.h),
        _targetRow(state),
        SizedBox(height: 16.h),
        _countCircle(state),
        SizedBox(height: 16.h),
        _statsRow(state),
        SizedBox(height: 14.h),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: state.count == 0 ? null : _confirmReset,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.symmetric(vertical: 16.h),
                  side: BorderSide(
                    color: AppColor.primaryColor1.withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.r),
                  ),
                ),
                child: Text('tasbih_reset'.tr(), style: AppStyle.semiBold16),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: FilledButton(
                onPressed: state.count == 0
                    ? null
                    : () => _update(tasbihFinishRound(state)),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.primaryContainer,
                  foregroundColor: AppColor.onSurface,
                  padding: EdgeInsets.symmetric(vertical: 16.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.r),
                  ),
                ),
                child: Text(
                  'tasbih_finish_round'.tr(),
                  style: AppStyle.semiBold16,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 8.h),
        _autoNextRow(state),
        Text(
          'tasbih_haptic_note'.tr(),
          textAlign: TextAlign.center,
          style: AppStyle.regular14.copyWith(color: AppColor.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _dhikrCard(TasbihState state) {
    return Material(
      color: AppColor.surfaceContainer,
      borderRadius: BorderRadius.circular(18.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(18.r),
        onTap: _pickDhikr,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 14.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: AppColor.primaryColor1.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dhikrName(state),
                      style: AppStyle.bold20,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      'tasbih_tap_to_change'.tr(),
                      style: AppStyle.regular14.copyWith(
                        color: AppColor.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              CircleAvatar(
                radius: 20.r,
                backgroundColor: AppColor.surfaceContainerHighest,
                child: Icon(
                  Icons.keyboard_arrow_down,
                  color: AppColor.primaryColor1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _targetRow(TasbihState state) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6.w,
      runSpacing: 8.h,
      children: [
        for (final target in kTasbihTargets)
          ChoiceChip(
            label: Text(
              target == 0 ? 'tasbih_free'.tr() : '$target',
              style: AppStyle.semiBold14.copyWith(
                color: state.target == target
                    ? AppColor.onPrimary
                    : AppColor.onSurface,
              ),
            ),
            selected: state.target == target,
            showCheckmark: false,
            selectedColor: AppColor.primaryColor1,
            backgroundColor: AppColor.surfaceContainer,
            side: BorderSide(
              color: AppColor.primaryColor1.withValues(alpha: 0.35),
            ),
            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _update(tasbihSelectTarget(state, target)),
          ),
      ],
    );
  }

  Widget _countCircle(TasbihState state) {
    final size = math.min(MediaQuery.sizeOf(context).width * 0.66, 320.0);
    return Semantics(
      button: true,
      label: 'tasbih_count_label'.tr(namedArgs: {'count': '${state.count}'}),
      child: GestureDetector(
        onTap: _tap,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: state.isFree ? 0 : state.progress,
                  strokeWidth: 16,
                  backgroundColor: AppColor.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(AppColor.primaryColor1),
                ),
              ),
              Container(
                width: size - 44,
                height: size - 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColor.surfaceContainer,
                  border: Border.all(
                    color: AppColor.primaryColor1.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${state.count}',
                      style: TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 72.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColor.onSurface,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      state.isFree
                          ? 'tasbih_free'.tr()
                          : 'tasbih_of_target'.tr(
                              namedArgs: {'target': '${state.target}'},
                            ),
                      style: AppStyle.regular16.copyWith(
                        color: AppColor.onSurfaceVariant,
                      ),
                    ),
                    SizedBox(height: 6.h),
                    Text(
                      'tasbih_tap_to_count'.tr(),
                      style: AppStyle.semiBold14.copyWith(
                        color: AppColor.primaryColor1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statsRow(TasbihState state) {
    Widget card(int value, String label) => Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 14.h),
        decoration: BoxDecoration(
          color: AppColor.surfaceContainer,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(
            color: AppColor.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: AppStyle.bold20.copyWith(color: AppColor.primaryColor1),
            ),
            SizedBox(height: 2.h),
            Text(
              label,
              style: AppStyle.regular14.copyWith(
                color: AppColor.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        card(state.totalToday, 'tasbih_today_total'.tr()),
        SizedBox(width: 12.w),
        card(state.roundsToday, 'tasbih_today_rounds'.tr()),
      ],
    );
  }

  Widget _autoNextRow(TasbihState state) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('tasbih_auto_next'.tr(), style: AppStyle.regular14),
      value: state.autoNext,
      activeThumbColor: AppColor.primaryColor1,
      onChanged: (value) => _update(state.copyWith(autoNext: value)),
    );
  }

  Widget _buildComplete(TasbihState state) {
    final next = tasbihNextDhikr(state);
    return Column(
      children: [
        SizedBox(height: 24.h),
        CircleAvatar(
          radius: 44.r,
          backgroundColor: AppColor.primaryContainer,
          child: Icon(Icons.check, size: 48.sp, color: AppColor.primaryColor1),
        ),
        SizedBox(height: 20.h),
        Text(
          'tasbih_completed'.tr(namedArgs: {'target': '${state.target}'}),
          textAlign: TextAlign.center,
          style: AppStyle.bold24,
        ),
        SizedBox(height: 8.h),
        Text(
          _dhikrName(state),
          textAlign: TextAlign.center,
          style: AppStyle.bold20.copyWith(color: AppColor.primaryColor1),
        ),
        SizedBox(height: 24.h),
        _statsRow(state),
        SizedBox(height: 16.h),
        Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: AppColor.primaryColor1.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            children: [
              Text(
                'tasbih_next_in_sequence'.tr(),
                style: AppStyle.regular14.copyWith(
                  color: AppColor.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                _dhikrName(next),
                style: AppStyle.bold20.copyWith(color: AppColor.primaryColor1),
              ),
            ],
          ),
        ),
        SizedBox(height: 16.h),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _update(state.copyWith(count: 0)),
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.symmetric(vertical: 16.h),
                  side: BorderSide(
                    color: AppColor.primaryColor1.withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.r),
                  ),
                ),
                child: Text(
                  'tasbih_repeat_same'.tr(),
                  style: AppStyle.semiBold16,
                ),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: FilledButton(
                onPressed: () => _update(next),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.primaryContainer,
                  foregroundColor: AppColor.onSurface,
                  padding: EdgeInsets.symmetric(vertical: 16.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.r),
                  ),
                ),
                child: Text(
                  'tasbih_next_dhikr'.tr(),
                  style: AppStyle.semiBold16,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 8.h),
        _autoNextRow(state),
      ],
    );
  }
}

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/home/view/widgets/centered_action_view.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ErrorView
//
// Shown when HomeCubit emits HomeError.
// Delegates all layout to CenteredActionView. The raw failure
// message / status code are technical detail: they stay in logs
// (HomeCubit) and never reach the user, who gets one plain,
// localized explanation plus retry / change-city.
// ─────────────────────────────────────────────────────────────────────────────
class ErrorView extends StatelessWidget {
  final String message;
  final int? statusCode;
  final VoidCallback onRetry;

  /// Manual-city failure: offer change-city as a second explicit
  /// option next to retry (never a silent GPS fallback).
  final VoidCallback? onChangeCity;

  const ErrorView({
    super.key,
    required this.message,
    required this.statusCode,
    required this.onRetry,
    this.onChangeCity,
  });

  @override
  Widget build(BuildContext context) {
    return CenteredActionView(
      icon: Icons.error_outline,
      iconColor: AppColor.errorColor,
      title: 'prayer_times_error'.tr(),
      message: 'prayer_times_error_hint'.tr(),
      onRetry: onRetry,
      retryLabel: 'retry'.tr(),
      onSecondary: onChangeCity,
      secondaryLabel: onChangeCity == null ? null : 'change_location'.tr(),
    );
  }
}

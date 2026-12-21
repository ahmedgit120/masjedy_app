import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/home/view/widgets/centered_action_view.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PermissionDeniedView
//
// Shown when HomeCubit emits HomePermissionDenied. Tells the user plainly
// to allow location permission to see prayer times. The button re-requests
// the permission, or opens app settings when it is permanently denied.
// ─────────────────────────────────────────────────────────────────────────────
class PermissionDeniedView extends StatelessWidget {
  final String message;
  final bool permanentlyDenied;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;
  final VoidCallback? onPickCity;

  const PermissionDeniedView({
    super.key,
    required this.message,
    this.permanentlyDenied = false,
    required this.onRetry,
    required this.onOpenSettings,
    this.onPickCity,
  });

  @override
  Widget build(BuildContext context) {
    return CenteredActionView(
      icon: Icons.location_off,
      iconColor: AppColor.textSecondary,
      title: 'permission_denied_title'.tr(),
      message: message,
      onRetry: permanentlyDenied ? onOpenSettings : onRetry,
      retryLabel: permanentlyDenied
          ? 'permission_denied_open_settings'.tr()
          : 'permission_denied_action'.tr(),
      onSecondary: onPickCity,
      secondaryLabel: 'pick_city_manually'.tr(),
    );
  }
}

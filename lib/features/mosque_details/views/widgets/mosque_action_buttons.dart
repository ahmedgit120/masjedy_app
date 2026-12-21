import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/directions_launcher.dart';
import '../../../mosque_search/models/osm_links.dart';
import '../../models/mosque_detail_model.dart';

class MosqueActionButtons extends StatefulWidget {
  final MosqueDetailModel mosque;

  const MosqueActionButtons({super.key, required this.mosque});

  @override
  State<MosqueActionButtons> createState() => _MosqueActionButtonsState();
}

class _MosqueActionButtonsState extends State<MosqueActionButtons> {
  bool _launching = false;

  /// Runs [action] once at a time so double-taps cannot launch
  /// maps / dialer / browser twice.
  Future<void> _guarded(Future<void> Function() action) async {
    if (_launching) return;
    _launching = true;
    try {
      await action();
    } finally {
      _launching = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mosque = widget.mosque;
    // OSM tags are untrusted: only a sanitized tel:/https URI is
    // ever shown or launched.
    final telUri = OsmLinks.telUri(mosque.phoneNumber);
    final websiteUri = OsmLinks.sanitizeWebsite(mosque.website);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Row(
        children: [
          // Primary CTA: Directions (gold gradient)
          Expanded(
            flex: 3,
            child: _PrimaryActionButton(
              icon: Icons.directions_rounded,
              label: 'directions'.tr(),
              onTap: () => _guarded(() => _openDirections(context)),
            ),
          ),
          SizedBox(width: 10.w),
          if (telUri != null) ...[
            Expanded(
              flex: 2,
              child: _SecondaryActionButton(
                icon: Icons.call_rounded,
                label: 'call'.tr(),
                onTap: () => _guarded(
                  () => launchUrl(telUri, mode: LaunchMode.externalApplication),
                ),
              ),
            ),
            SizedBox(width: 10.w),
          ],
          if (websiteUri != null)
            Expanded(
              flex: 2,
              child: _SecondaryActionButton(
                icon: Icons.language_rounded,
                label: 'website'.tr(),
                onTap: () => _guarded(
                  () => launchUrl(
                    websiteUri,
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openDirections(BuildContext context) async {
    // Deep links only: Google Maps app, then web, then system maps.
    // No API and no key involved.
    final launched = await DirectionsLauncher.open(
      latitude: widget.mosque.latitude,
      longitude: widget.mosque.longitude,
      name: widget.mosque.name,
      platform: Theme.of(context).platform,
    );
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('open_maps_error'.tr())));
    }
  }
}

class _PrimaryActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PrimaryActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(50.r),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(50.r),
        splashColor: AppColor.onPrimary.withValues(alpha: 0.10),
        highlightColor: AppColor.onPrimary.withValues(alpha: 0.05),
        child: Ink(
          height: 50.h,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColor.primaryContainer, AppColor.primaryColor1],
            ),
            borderRadius: BorderRadius.circular(50.r),
            boxShadow: [
              BoxShadow(
                color: AppColor.primaryColor.withValues(alpha: 0.25),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18.sp, color: AppColor.onPrimary),
              SizedBox(width: 8.w),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                  color: AppColor.onPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondaryActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SecondaryActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(50.r),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(50.r),
        splashColor: AppColor.primaryColor1.withValues(alpha: 0.10),
        highlightColor: AppColor.primaryColor1.withValues(alpha: 0.05),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(50.r),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              height: 50.h,
              decoration: BoxDecoration(
                color: AppColor.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(50.r),
                border: Border.all(
                  color: AppColor.outlineVariant.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18.sp, color: AppColor.primaryColor1),
                  SizedBox(height: 2.h),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w500,
                      color: AppColor.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

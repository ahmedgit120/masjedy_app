import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../../core/constants/app_colors.dart';
import '../../models/mosque_detail_model.dart';

class MosqueInfoSection extends StatelessWidget {
  final MosqueDetailModel mosque;

  const MosqueInfoSection({super.key, required this.mosque});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 20.h),
          // Always: distance + direction. Extra chips only when OSM
          // actually has that data for this mosque.
          _StatChipsRow(mosque: mosque),
          if (mosque.openingHours != null || mosque.amenities.isNotEmpty) ...[
            SizedBox(height: 14.h),
            _ExtraChipsRow(mosque: mosque),
          ],
        ],
      ),
    );
  }
}

class _ExtraChipsRow extends StatelessWidget {
  final MosqueDetailModel mosque;
  const _ExtraChipsRow({required this.mosque});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10.w,
      runSpacing: 8.h,
      children: [
        if (mosque.openingHours != null)
          _GlassBadge(
            label: mosque.openingHours!,
            color: AppColor.primaryColor1,
          ),
        for (final amenity in mosque.amenities)
          _GlassBadge(label: amenity.tr(), color: AppColor.onSurfaceVariant),
      ],
    );
  }
}

class _StatChipsRow extends StatelessWidget {
  final MosqueDetailModel mosque;
  const _StatChipsRow({required this.mosque});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _StatChip(
          icon: Icons.location_on_rounded,
          label: mosque.distanceKm < 1
              ? '\u2066${(mosque.distanceKm * 1000).round()} '
                    '${context.locale.languageCode == 'ar' ? 'م' : 'm'}\u2069'
              : '\u2066${mosque.distanceKm.toStringAsFixed(1)} '
                    '${'km'.tr()}\u2069',
        ),
        SizedBox(width: 10.w),
        _StatChip(
          icon: Icons.explore_rounded,
          label: _bearingKey(mosque.bearingDegrees).tr(),
        ),
      ],
    );
  }

  String _bearingKey(double degrees) {
    const keys = [
      'direction_north',
      'direction_northeast',
      'direction_east',
      'direction_southeast',
      'direction_south',
      'direction_southwest',
      'direction_west',
      'direction_northwest',
    ];
    return keys[((degrees % 360) / 45).round() % 8];
  }
}

class _GlassBadge extends StatelessWidget {
  final String label;
  final Color color;
  const _GlassBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(50.r),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(50.r),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6.w,
                height: 6.w,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
              SizedBox(width: 6.w),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _StatChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(50.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14.sp, color: AppColor.primaryColor1),
          SizedBox(width: 5.w),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w500,
              color: AppColor.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

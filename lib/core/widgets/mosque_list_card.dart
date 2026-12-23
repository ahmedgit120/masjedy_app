import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';

class MosqueListCard extends StatefulWidget {
  final String name;
  final String distanceLabel;
  final String? statusLabel;
  final Color? statusColor;
  final String? subtitle;
  final List<String> amenities;
  final String? imageUrl;

  /// Visible Wikimedia credit for [imageUrl] when its licence
  /// requires attribution (CC BY / CC BY-SA).
  final String? imageCredit;

  /// Test/preview hook overriding network loading of [imageUrl].
  final ImageProvider? imageProvider;
  final VoidCallback? onTap;
  final Widget? trailing;

  const MosqueListCard({
    super.key,
    required this.name,
    required this.distanceLabel,
    this.statusLabel,
    this.statusColor,
    this.subtitle,
    required this.amenities,
    this.onTap,
    this.imageUrl,
    this.imageCredit,
    this.imageProvider,
    this.trailing,
  });

  @override
  State<MosqueListCard> createState() => _MosqueListCardState();
}

class _MosqueListCardState extends State<MosqueListCard> {
  DateTime? _lastTap;

  void _handleTap() {
    // Guard against double-taps pushing the details route twice.
    final now = DateTime.now();
    if (_lastTap != null &&
        now.difference(_lastTap!) < const Duration(milliseconds: 800)) {
      return;
    }
    _lastTap = now;
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap == null ? null : _handleTap,
        splashColor: AppColor.primaryColor1.withValues(alpha: 0.08),
        highlightColor: AppColor.primaryColor1.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(20.r),
        child: Ink(
          padding: EdgeInsets.all(12.w),
          decoration: BoxDecoration(
            color: AppColor.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(20.r),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MosqueIconBox(
                imageUrl: widget.imageUrl,
                imageProvider: widget.imageProvider,
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: _MosqueInfo(
                  name: widget.name,
                  distanceLabel: widget.distanceLabel,
                  statusLabel: widget.statusLabel,
                  statusColor: widget.statusColor ?? AppColor.onSurfaceVariant,
                  subtitle: widget.subtitle,
                  amenities: widget.amenities,
                  imageCredit: widget.imageCredit,
                ),
              ),
              if (widget.trailing != null) ...[
                SizedBox(width: 8.w),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MosqueIconBox extends StatelessWidget {
  final String? imageUrl;
  final ImageProvider? imageProvider;

  const _MosqueIconBox({this.imageUrl, this.imageProvider});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14.r),
      child: Container(
        width: 76.w,
        height: 76.w,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColor.primaryContainer, AppColor.surfaceContainer],
          ),
          borderRadius: BorderRadius.circular(14.r),
        ),
        child: imageProvider != null
            ? Image(
                image: imageProvider!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _fallbackIcon(),
              )
            : MosqueImage.isAllowedImageUrl(imageUrl)
            ? CachedNetworkImage(
                imageUrl: imageUrl!,
                memCacheWidth: 228,
                maxWidthDiskCache: 228,
                // Wikimedia requires a descriptive User-Agent;
                // generic clients can be throttled/rejected.
                httpHeaders: const {
                  'User-Agent':
                      'Masjedy/1.0 (Flutter prayer app; mosque photos)',
                },
                fit: BoxFit.cover,
                placeholder: (context, url) => _fallbackIcon(),
                errorWidget: (context, url, error) => _fallbackIcon(),
              )
            : _fallbackIcon(),
      ),
    );
  }

  Widget _fallbackIcon() => Center(
    child: Icon(
      Icons.mosque_rounded,
      color: AppColor.primaryColor1,
      size: 36.sp,
    ),
  );
}

class _MosqueInfo extends StatelessWidget {
  final String name;
  final String distanceLabel;
  final String? statusLabel;
  final Color? statusColor;
  final String? subtitle;
  final List<String> amenities;
  final String? imageCredit;

  const _MosqueInfo({
    required this.name,
    required this.distanceLabel,
    this.statusLabel,
    this.statusColor,
    this.subtitle,
    required this.amenities,
    this.imageCredit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 2.h),
        Text(
          name,
          style: TextStyle(
            color: AppColor.onSurface,
            fontSize: 15.sp,
            fontWeight: FontWeight.w700,
            height: 1.3,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        SizedBox(height: 6.h),
        Row(
          children: [
            Icon(
              Icons.near_me_rounded,
              color: AppColor.onSurfaceVariant,
              size: 13.sp,
            ),
            SizedBox(width: 4.w),
            Text(
              distanceLabel,
              style: TextStyle(
                color: AppColor.onSurfaceVariant,
                fontSize: 12.sp,
              ),
            ),
          ],
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          SizedBox(height: 4.h),
          Text(
            subtitle!,
            style: TextStyle(color: AppColor.onSurfaceVariant, fontSize: 11.sp),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        SizedBox(height: 8.h),
        _StatusRow(
          statusLabel: statusLabel,
          statusColor: statusColor ?? AppColor.onSurfaceVariant,
          amenities: amenities,
        ),
        if (imageCredit != null && imageCredit!.isNotEmpty) ...[
          SizedBox(height: 6.h),
          Text(
            imageCredit!,
            style: TextStyle(
              color: AppColor.textSecondary,
              fontSize: 9.sp,
              height: 1.3,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }
}

class _StatusRow extends StatelessWidget {
  final String? statusLabel;
  final Color? statusColor;
  final List<String> amenities;

  const _StatusRow({
    this.statusLabel,
    this.statusColor,
    required this.amenities,
  });

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[
      if (statusLabel != null)
        _Chip(
          label: statusLabel!.tr(),
          color: statusColor ?? AppColor.onSurfaceVariant,
        ),
    ];

    for (final amenity in amenities) {
      badges.add(_Chip(label: amenity.tr(), color: AppColor.onSurfaceVariant));
    }

    if (badges.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6.w, runSpacing: 4.h, children: badges);
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final Color color;

  const _Chip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1),
        borderRadius: BorderRadius.circular(6.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.sp,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

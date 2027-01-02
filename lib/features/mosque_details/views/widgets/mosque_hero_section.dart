import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../mosque_search/models/mosque_image.dart';
import '../../models/mosque_detail_model.dart';

class MosqueHeroSection extends StatelessWidget {
  final MosqueDetailModel mosque;
  final bool isFavorite;
  final VoidCallback onFavoriteToggle;
  final double expandedHeight;

  /// Test/preview hook overriding network loading of the photo.
  final ImageProvider? imageProvider;

  const MosqueHeroSection({
    super.key,
    required this.mosque,
    required this.isFavorite,
    required this.onFavoriteToggle,
    this.expandedHeight = 280,
    this.imageProvider,
  });

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      expandedHeight: expandedHeight.h,
      pinned: true,
      stretch: true,
      backgroundColor: AppColor.surfaceContainerLow,
      leading: _GlassCircleButton(
        icon: Icons.arrow_back_ios_new_rounded,
        onTap: () => Navigator.of(context).pop(),
      ),
      actions: [
        _GlassCircleButton(
          icon: isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          iconColor: isFavorite ? AppColor.secondaryColor : AppColor.onSurface,
          onTap: onFavoriteToggle,
        ),
        SizedBox(width: 8.w),
      ],
      flexibleSpace: FlexibleSpaceBar(
        stretchModes: const [
          StretchMode.zoomBackground,
          StretchMode.blurBackground,
        ],
        background: _HeroBackground(
          mosque: mosque,
          imageProvider: imageProvider,
        ),
      ),
    );
  }
}

class _HeroBackground extends StatelessWidget {
  final MosqueDetailModel mosque;
  final ImageProvider? imageProvider;
  const _HeroBackground({required this.mosque, this.imageProvider});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Mosque image or gradient placeholder with error handling
        if (imageProvider != null)
          Image(
            image: imageProvider!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _MosquePlaceholderArt(),
          )
        else if (MosqueImage.isAllowedImageUrl(mosque.imageUrl))
          CachedNetworkImage(
            imageUrl: mosque.imageUrl!,
            memCacheWidth: 1080,
            maxWidthDiskCache: 1080,
            // Wikimedia requires a descriptive User-Agent; generic
            // clients can be throttled/rejected.
            httpHeaders: const {
              'User-Agent': 'Masjedy/1.0 (Flutter prayer app; mosque photos)',
            },
            fit: BoxFit.cover,
            fadeInDuration: AppMotion.duration,
            fadeInCurve: Curves.easeOut,
            placeholderFadeInDuration: AppMotion.duration,
            placeholder: (context, url) => _MosquePlaceholderArt(),
            errorWidget: (context, url, error) => _MosquePlaceholderArt(),
          )
        else
          _MosquePlaceholderArt(),
        // Bottom gradient for text legibility: always dark, in
        // both themes, so the white name stays readable on a
        // bright photo and in light mode alike.
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 150.h,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.82),
                  Colors.black.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
        // Mosque name once (never duplicated): the Arabic name is
        // shown only when it actually differs from the main name,
        // and the address line only when it is not the name again.
        Positioned(
          bottom: 16.h,
          left: 20.w,
          right: 20.w,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_distinctArabicName(mosque) != null)
                Text(
                  _distinctArabicName(mosque)!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFF0D9A0),
                  ),
                ),
              Text(
                mosque.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                  color: Colors.white,
                ),
              ),
              if (_distinctAddress(mosque) != null) ...[
                SizedBox(height: 4.h),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_rounded,
                      size: 14.sp,
                      color: const Color(0xFFF0D9A0),
                    ),
                    SizedBox(width: 4.w),
                    Expanded(
                      child: Text(
                        _distinctAddress(mosque)!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.sp,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        // Photo credit stays hidden per Ahmed's decision:
        // 98% transparent, non-tappable info icon, no popup.
        // Attribution data is kept in the model and licenses
        // remain in Settings -> About.
        if (mosque.image != null)
          Positioned(
            top: 12.h,
            left: 12.w,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.02,
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 18.sp,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Normalized comparison so «الجامع الأزهر» vs «الجامع الازهر »
/// (diacritics/alef forms/spacing) still counts as the same name.
String _normalizeName(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[ً-ٰٟ]'), '')
    .replaceAll(RegExp(r'[إأآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll(RegExp(r'\s+'), ' ');

String? _distinctArabicName(MosqueDetailModel mosque) {
  final arabic = mosque.arabicName?.trim();
  if (arabic == null || arabic.isEmpty) return null;
  return _normalizeName(arabic) == _normalizeName(mosque.name) ? null : arabic;
}

String? _distinctAddress(MosqueDetailModel mosque) {
  final address = mosque.address.trim();
  if (address.isEmpty) return null;
  return _normalizeName(address) == _normalizeName(mosque.name)
      ? null
      : address;
}

class _MosquePlaceholderArt extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColor.surface,
            AppColor.primaryContainer,
            AppColor.surfaceContainer,
          ],
        ),
      ),
      child: Stack(
        children: [
          // Decorative geometric rings
          Center(
            child: SizedBox(
              width: 200.w,
              height: 200.w,
              child: CustomPaint(painter: _GeometricRingsPainter()),
            ),
          ),
          Center(
            child: Icon(
              Icons.mosque_rounded,
              size: 72.sp,
              color: AppColor.primaryColor1.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassCircleButton extends StatefulWidget {
  final IconData icon;
  final Color? iconColor;
  final VoidCallback onTap;

  const _GlassCircleButton({
    required this.icon,
    required this.onTap,
    this.iconColor,
  });

  @override
  State<_GlassCircleButton> createState() => _GlassCircleButtonState();
}

class _GlassCircleButtonState extends State<_GlassCircleButton> {
  DateTime? _lastTap;

  void _handleTap() {
    // Guard against double-taps (e.g. popping two routes, or
    // toggling favorite twice back to the original state).
    final now = DateTime.now();
    if (_lastTap != null &&
        now.difference(_lastTap!) < const Duration(milliseconds: 600)) {
      return;
    }
    _lastTap = now;
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(8.w),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _handleTap,
          customBorder: const CircleBorder(),
          splashColor: AppColor.primaryColor1.withValues(alpha: 0.10),
          highlightColor: AppColor.primaryColor1.withValues(alpha: 0.05),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(50.r),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                width: 38.w,
                height: 38.w,
                decoration: BoxDecoration(
                  color: AppColor.surfaceVariant.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColor.outlineVariant.withValues(alpha: 0.2),
                  ),
                ),
                child: Icon(
                  widget.icon,
                  size: 18.sp,
                  color: widget.iconColor ?? AppColor.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GeometricRingsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final center = Offset(size.width / 2, size.height / 2);
    final radii = [40.0, 65.0, 88.0, 100.0];

    for (int i = 0; i < radii.length; i++) {
      paint.color = Color.fromRGBO(132, 213, 197, 0.08 + i * 0.04);
      canvas.drawCircle(center, radii[i], paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

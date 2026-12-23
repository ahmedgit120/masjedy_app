import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';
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
            placeholder: (context, url) => _MosquePlaceholderArt(),
            errorWidget: (context, url, error) => _MosquePlaceholderArt(),
          )
        else
          _MosquePlaceholderArt(),
        // Bottom gradient for text legibility
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 120.h,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  AppColor.surface,
                  AppColor.surface.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
        // Mosque names at the bottom of the hero
        Positioned(
          bottom: 16.h,
          left: 20.w,
          right: 20.w,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (mosque.arabicName != null)
                Text(
                  mosque.arabicName!,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 14.sp,
                    color: const Color(0xFFDFC87C),
                  ),
                ),
              Text(
                mosque.name,
                style: TextStyle(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        // Visible photo credit (CC BY / CC BY-SA require it).
        // Tapping opens the Commons source page when available.
        if (mosque.image != null && mosque.image!.requiresAttribution)
          Positioned(
            top: 12.h,
            left: 12.w,
            right: 72.w,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                button: mosque.image!.sourcePageUrl != null,
                label: mosque.image!.creditLabel,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(999.r),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999.r),
                    onTap: mosque.image!.sourcePageUrl == null
                        ? null
                        : () => launchUrl(
                            Uri.parse(mosque.image!.sourcePageUrl!),
                            mode: LaunchMode.externalApplication,
                          ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 5.h,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.photo_camera_outlined,
                            size: 12.sp,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5.w),
                          Flexible(
                            child: Text(
                              mosque.image!.creditLabel,
                              style: TextStyle(
                                fontSize: 10.sp,
                                color: Colors.white,
                                height: 1.25,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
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

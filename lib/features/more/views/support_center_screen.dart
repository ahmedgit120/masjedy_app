// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

class SupportCenterScreen extends StatelessWidget {
  const SupportCenterScreen({super.key});

  Future<void> _launchEmail(String email, {String? subject}) async {
    try {
      final Map<String, String>? qp = subject != null
          ? {'subject': subject}
          : null;
      final Uri emailUri = Uri(
        scheme: 'mailto',
        path: email,
        queryParameters: qp,
      );
      if (await canLaunchUrl(emailUri)) {
        await launchUrl(emailUri);
      } else {
        AppLogger.log('Could not launch email');
      }
    } catch (e) {
      AppLogger.log('Error launching email: $e');
    }
  }

  Future<String> _getAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      return 'v${packageInfo.version}';
    } catch (e) {
      return 'v1.0.0';
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (didPop) return;
        Navigator.of(context, rootNavigator: true).pop();
      },
      child: Scaffold(
        backgroundColor: AppColor.surfaceDim,
        appBar: AppBar(
          title: Text('support_center'.tr(), style: AppStyle.semiBold18),
          backgroundColor: AppColor.surfaceDim,
          elevation: 0,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back_ios_new,
              color: AppColor.primaryColor1,
              size: 20.sp,
            ),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24.w,
            24.w,
            24.w,
            scrollBottomPadding(context, extra: 24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsHero(
                // Ahmed chose option 3 («أنا موجود») on 2027-01-02:
                // a person with a small chat bubble, matching the
                // first-person support copy.
                iconWidget: CustomPaint(
                  key: const ValueKey('support-hero-icon-option-3'),
                  size: Size(34.sp, 34.sp),
                  painter: _SupportPersonPainter(
                    color: AppColor.primaryColor1,
                    dotColor: AppColor.surfaceContainerHigh,
                  ),
                ),
                title: 'support_center'.tr(),
                subtitle: 'support_subtitle'.tr(),
              ),
              SizedBox(height: 20.h),

              // Contact Information Section
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(20.w),
                decoration: BoxDecoration(
                  color: AppColor.surfaceContainer,
                  borderRadius: BorderRadius.circular(20.r),
                  border: Border.all(
                    color: AppColor.primaryColor1.withValues(alpha: 0.22),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'support_contact_title'.tr(),
                      style: AppStyle.bold18.copyWith(
                        color: AppColor.primaryColor1,
                      ),
                    ),
                    SizedBox(height: 24.h),

                    // Support Email
                    _EmailTile(
                      icon: Icons.support,
                      label: 'support_email_label'.tr(),
                      email: 'ahmedalaa10204@gmail.com',
                      description: 'support_email_desc'.tr(),
                      onTap: () async {
                        final version = await _getAppVersion();
                        _launchEmail(
                          'ahmedalaa10204@gmail.com',
                          subject: 'Mosques App Support - $version',
                        );
                      },
                    ),
                  ],
                ),
              ),
              SizedBox(height: 24.h),

              // How to Report Bugs
              _InfoCard(
                icon: Icons.bug_report,
                title: 'support_report_bugs_title'.tr(),
                content: 'support_report_bugs_content'.tr(),
              ),
              SizedBox(height: 16.h),

              // How to Suggest Features
              _InfoCard(
                icon: Icons.lightbulb,
                title: 'support_suggest_features_title'.tr(),
                content: 'support_suggest_features_content'.tr(),
              ),
              SizedBox(height: 16.h),

              // Response Time
              _InfoCard(
                icon: Icons.schedule,
                title: 'support_response_time_title'.tr(),
                content: 'support_response_time_content'.tr(),
              ),
              SizedBox(height: 32.h),

              // Thank You Message
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(16.w),
                decoration: BoxDecoration(
                  color: AppColor.primaryContainer.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(
                    color: AppColor.primaryColor1.withValues(alpha: 0.2),
                    width: 1,
                  ),
                ),
                child: Text(
                  'support_thank_you'.tr(),
                  textAlign: TextAlign.center,
                  style: AppStyle.regular12.copyWith(
                    color: AppColor.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ),
              SizedBox(height: 16.h),

              // Response Time

              // Thank You Message
            ],
          ),
        ),
      ),
    );
  }
}

/// Option 3 from Ahmed's support-icon choices: an outlined person
/// with a filled chat bubble at the upper right.
class _SupportPersonPainter extends CustomPainter {
  const _SupportPersonPainter({required this.color, required this.dotColor});

  final Color color;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.075
      ..strokeCap = StrokeCap.round;

    // Head, kept clear of the bubble so both read at small size.
    canvas.drawCircle(
      Offset(size.width * 0.40, size.height * 0.36),
      size.width * 0.155,
      stroke,
    );

    // Shoulders, inset from every edge of the medallion.
    final shoulders = Path()
      ..moveTo(size.width * 0.14, size.height * 0.86)
      ..cubicTo(
        size.width * 0.18,
        size.height * 0.66,
        size.width * 0.29,
        size.height * 0.58,
        size.width * 0.40,
        size.height * 0.58,
      )
      ..cubicTo(
        size.width * 0.51,
        size.height * 0.58,
        size.width * 0.62,
        size.height * 0.66,
        size.width * 0.66,
        size.height * 0.86,
      );
    canvas.drawPath(shoulders, stroke);

    // Chat bubble, smaller than before and fully inside the circle.
    final bubble = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.58,
        size.height * 0.10,
        size.width * 0.34,
        size.height * 0.26,
      ),
      Radius.circular(size.width * 0.13),
    );
    canvas.drawRRect(bubble, Paint()..color = color);
    final tail = Path()
      ..moveTo(size.width * 0.65, size.height * 0.34)
      ..lineTo(size.width * 0.61, size.height * 0.45)
      ..lineTo(size.width * 0.74, size.height * 0.35)
      ..close();
    canvas.drawPath(tail, Paint()..color = color);

    final dotPaint = Paint()..color = dotColor;
    for (final x in [0.67, 0.75, 0.83]) {
      canvas.drawCircle(
        Offset(size.width * x, size.height * 0.23),
        size.width * 0.03,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SupportPersonPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dotColor != dotColor;
}

class _EmailTile extends StatefulWidget {
  final IconData icon;
  final String label;
  final String email;
  final String description;
  final VoidCallback onTap;

  const _EmailTile({
    required this.icon,
    required this.label,
    required this.email,
    required this.description,
    required this.onTap,
  });

  @override
  State<_EmailTile> createState() => _EmailTileState();
}

class _EmailTileState extends State<_EmailTile> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        splashColor: AppColor.primaryColor1.withValues(alpha: 0.1),
        highlightColor: AppColor.primaryColor1.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12.r),
        child: Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            color: _isPressed
                ? AppColor.surfaceContainerHigh.withValues(alpha: 0.5)
                : AppColor.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(
              color: AppColor.primaryColor1.withValues(alpha: 0.22),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(12.w),
                    decoration: BoxDecoration(
                      color: AppColor.primaryColor1.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8.r),
                    ),
                    child: Icon(
                      widget.icon,
                      color: AppColor.primaryColor1,
                      size: 20.sp,
                    ),
                  ),
                  SizedBox(width: 16.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.label,
                          style: AppStyle.semiBold14.copyWith(
                            color: AppColor.onSurface,
                          ),
                        ),
                        SizedBox(height: 4.h),
                        Text(
                          widget.email,
                          style: AppStyle.regular12.copyWith(
                            color: AppColor.primaryColor1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_outward,
                    color: AppColor.primaryColor1,
                    size: 18.sp,
                  ),
                ],
              ),
              SizedBox(height: 12.h),
              Text(
                widget.description,
                style: AppStyle.regular12.copyWith(
                  color: AppColor.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String content;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColor.primaryColor1, size: 24.sp),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  title,
                  style: AppStyle.bold16.copyWith(color: AppColor.onSurface),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Text(
            content,
            style: AppStyle.regular14.copyWith(
              color: AppColor.onSurfaceVariant,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

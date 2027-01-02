import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:mosques_app/core/calendar/hijri_calendar.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/seasonal/seasonal_logic.dart';

/// Worship hub — premium navy/gold redesign matching Home
/// (Ahmed, 2027-01-02: redo it entirely). One fixed screen,
/// no scroll: featured Mushaf, six worship cards, App Lock strip.
class WorshipHubScreen extends StatefulWidget {
  const WorshipHubScreen({super.key, this.seasonalNow});
  @visibleForTesting
  final DateTime? seasonalNow;
  @override
  State<WorshipHubScreen> createState() => _WorshipHubScreenState();
}

class _WorshipHubScreenState extends State<WorshipHubScreen> {
  SeasonalState? _seasonal;
  @override
  void initState() {
    super.initState();
    _seasonal = seasonalStateFor(widget.seasonalNow ?? DateTime.now());
    HijriOffsetService.load().then((offset) {
      if (mounted) {
        setState(
          () => _seasonal = seasonalStateFor(
            widget.seasonalNow ?? DateTime.now(),
            hijriOffset: offset,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.locale.languageCode == 'ar';
    final badge = _seasonal == null
        ? null
        : _seasonal!.isRamadan
        ? 'seasonal_badge_ramadan'.tr()
        : _seasonal!.kahfHighlighted
        ? 'seasonal_badge_friday'.tr()
        : null;
    final grid = <_HubCard>[
      _HubCard(
        Icons.menu_book_rounded,
        'adhkar'.tr(),
        'hub_adhkar_sub'.tr(),
        Routes.adhkar,
      ),
      _HubCard(
        Icons.radio_button_checked_rounded,
        'tasbih'.tr(),
        'hub_tasbih_sub'.tr(),
        Routes.tasbih,
      ),
      _HubCard(
        Icons.explore_rounded,
        'qibla'.tr(),
        'hub_qibla_sub'.tr(),
        Routes.qibla,
      ),
      _HubCard(
        Icons.calendar_month_rounded,
        'calendar_and_month'.tr(),
        'hub_calendar_sub'.tr(),
        Routes.calendar,
      ),
      _HubCard(
        Icons.nightlight_round_rounded,
        'seasonal'.tr(),
        'hub_seasonal_sub'.tr(),
        Routes.seasonal,
        badge: badge,
      ),
      _HubCard(
        Icons.track_changes_rounded,
        ar ? 'تتبع العبادة' : 'Worship tracking',
        'hub_tracking_sub'.tr(),
        Routes.worship,
      ),
    ];
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      body: Stack(
        children: [
          const Positioned.fill(child: _Backdrop()),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                8,
                18,
                GlassNavBar.clearance(context),
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final s = (box.maxWidth / 354)
                      .clamp(0.62, 1.15)
                      .clamp(0.62, (box.maxHeight / 690).clamp(0.62, 1.15));
                  return Column(
                    children: [
                      _Header(scale: s),
                      SizedBox(height: 14 * s),
                      Expanded(
                        flex: 20,
                        child: _FeaturedCard(
                          scale: s,
                          card: _HubCard(
                            Icons.auto_stories_rounded,
                            'mushaf'.tr(),
                            'hub_mushaf_sub'.tr(),
                            Routes.mushaf,
                          ),
                        ),
                      ),
                      SizedBox(height: 12 * s),
                      Expanded(
                        flex: 64,
                        child: LayoutBuilder(
                          builder: (context, gridBox) {
                            final spacing = 12 * s;
                            final tileW = (gridBox.maxWidth - spacing) / 2;
                            final tileH = (gridBox.maxHeight - spacing * 2) / 3;
                            return GridView.builder(
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: grid.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: spacing,
                                    crossAxisSpacing: spacing,
                                    childAspectRatio: tileW / tileH,
                                  ),
                              itemBuilder: (_, i) => StaggeredAppear(
                                index: i + 1,
                                child: _CardView(card: grid[i], scale: s),
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(height: 4 * s),
                      Expanded(
                        flex: 14,
                        child: Row(
                          children: [
                            Expanded(
                              child: _StripCard(
                                scale: s,
                                card: _HubCard(
                                  Icons.volunteer_activism_rounded,
                                  'zakat_title'.tr(),
                                  'hub_zakat_sub'.tr(),
                                  Routes.zakat,
                                ),
                              ),
                            ),
                            SizedBox(width: 12 * s),
                            Expanded(
                              child: _StripCard(
                                scale: s,
                                card: _HubCard(
                                  Icons.lock_clock_rounded,
                                  'app_lock'.tr(),
                                  'hub_applock_sub'.tr(),
                                  Routes.appLock,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();
  @override
  Widget build(BuildContext context) {
    final dark = AppColor.isDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF0D1B36), Color(0xFF081126), Color(0xFF050B1A)]
              : const [Color(0xFFFFFBF2), Color(0xFFF7EED8), Color(0xFFF3E7CB)],
        ),
      ),
      child: CustomPaint(painter: _ArchPainter(dark)),
    );
  }
}

class _ArchPainter extends CustomPainter {
  _ArchPainter(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppColor.primaryColor1.withValues(alpha: dark ? 0.10 : 0.16);
    for (var i = 0; i < 3; i++) {
      final inset = 34.0 + i * 22;
      final path = Path()
        ..moveTo(inset, size.height)
        ..lineTo(inset, size.height * 0.30)
        ..quadraticBezierTo(
          size.width / 2,
          -size.height * 0.08,
          size.width - inset,
          size.height * 0.30,
        )
        ..lineTo(size.width - inset, size.height);
      canvas.drawPath(path, paint);
    }
    final dot = Paint()..color = AppColor.primaryColor1.withValues(alpha: 0.35);
    for (final o in const [
      Offset(0.16, 0.10),
      Offset(0.84, 0.07),
      Offset(0.72, 0.16),
      Offset(0.28, 0.18),
    ]) {
      canvas.drawCircle(
        Offset(size.width * o.dx, size.height * o.dy),
        1.6,
        dot,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ArchPainter old) => old.dark != dark;
}

class _Header extends StatelessWidget {
  const _Header({required this.scale});
  final double scale;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'app_title'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 15 * scale,
            fontWeight: FontWeight.w600,
            color: AppColor.onSurfaceVariant,
          ),
        ),
        Text(
          'worship_hub_title'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 34 * scale,
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: AppColor.primaryColor1,
          ),
        ),
        SizedBox(height: 5 * scale),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _rule(scale),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 8 * scale),
              child: Transform.rotate(
                angle: 0.785,
                child: Container(
                  width: 7 * scale,
                  height: 7 * scale,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: AppColor.primaryColor1,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
            _rule(scale),
          ],
        ),
        SizedBox(height: 6 * scale),
        Text(
          'worship_hub_subtitle'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 13.5 * scale,
            color: AppColor.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _rule(double s) => Container(
    width: 64 * s,
    height: 1,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          AppColor.primaryColor1.withValues(alpha: 0),
          AppColor.primaryColor1,
        ],
      ),
    ),
  );
}

class _HubCard {
  const _HubCard(
    this.icon,
    this.title,
    this.subtitle,
    this.route, {
    this.badge,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final String? badge;
}

BoxDecoration _cardDecoration({bool featured = false}) {
  final dark = AppColor.isDark;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(22),
    gradient: LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: featured
          ? (dark
                ? const [
                    Color(0xFF2A2410),
                    Color(0xFF17264A),
                    Color(0xFF0E1B38),
                  ]
                : const [
                    Color(0xFFE9D29A),
                    Color(0xFFFFFBF2),
                    Color(0xFFF7EED8),
                  ])
          : (dark
                ? const [Color(0xFF1B2B52), Color(0xFF101E3E)]
                : const [Color(0xFFFFFFFF), Color(0xFFF8F0DC)]),
    ),
    border: Border.all(
      color: AppColor.primaryColor1.withValues(alpha: featured ? 0.75 : 0.34),
      width: featured ? 1.3 : 1,
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.28 : 0.08),
        blurRadius: 16,
        offset: const Offset(0, 7),
      ),
    ],
  );
}

Widget _medallion(IconData icon, double scale, {bool big = false}) {
  final size = (big ? 60 : 36) * scale;
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          AppColor.primaryColor1.withValues(alpha: 0.34),
          AppColor.primaryColor1.withValues(alpha: 0.08),
        ],
      ),
      border: Border.all(color: AppColor.primaryColor1.withValues(alpha: 0.65)),
    ),
    child: Icon(
      icon,
      color: AppColor.primaryColor1,
      size: (big ? 32 : 21) * scale,
    ),
  );
}

void _open(BuildContext context, _HubCard card) =>
    Navigator.of(context, rootNavigator: true).pushNamed(card.route);

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({required this.card, required this.scale});
  final _HubCard card;
  final double scale;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: card.title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _open(context, card),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: 20 * scale,
              vertical: 14 * scale,
            ),
            decoration: _cardDecoration(featured: true),
            child: Row(
              children: [
                _medallion(card.icon, scale, big: true),
                SizedBox(width: 16 * scale),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          fontSize: 25 * scale,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: AppColor.onSurface,
                        ),
                      ),
                      Text(
                        card.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          fontSize: 14 * scale,
                          color: AppColor.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: AppColor.primaryColor1,
                  size: 20 * scale,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardView extends StatelessWidget {
  const _CardView({required this.card, required this.scale});
  final _HubCard card;
  final double scale;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: card.title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _open(context, card),
          child: Container(
            padding: EdgeInsets.all(10 * scale),
            decoration: _cardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _medallion(card.icon, scale),
                    const Spacer(),
                    if (card.badge != null)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8 * scale,
                          vertical: 3 * scale,
                        ),
                        decoration: BoxDecoration(
                          color: AppColor.primaryColor1.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppColor.primaryColor1.withValues(
                              alpha: 0.6,
                            ),
                          ),
                        ),
                        child: Text(
                          card.badge!,
                          style: TextStyle(
                            fontFamily: 'IBMPlexSansArabic',
                            fontSize: 11 * scale,
                            fontWeight: FontWeight.w700,
                            color: AppColor.badgeGold,
                          ),
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                Text(
                  card.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 14.5 * scale,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: AppColor.onSurface,
                  ),
                ),
                SizedBox(height: 2 * scale),
                Text(
                  card.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 12 * scale,
                    color: AppColor.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StripCard extends StatelessWidget {
  const _StripCard({required this.card, required this.scale});
  final _HubCard card;
  final double scale;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: card.title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _open(context, card),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: 16 * scale,
              vertical: 10 * scale,
            ),
            decoration: _cardDecoration(),
            child: Row(
              children: [
                _medallion(card.icon, scale),
                SizedBox(width: 13 * scale),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          fontSize: 16.5 * scale,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: AppColor.onSurface,
                        ),
                      ),
                      Text(
                        card.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          fontSize: 12 * scale,
                          color: AppColor.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: AppColor.primaryColor1,
                  size: 18 * scale,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

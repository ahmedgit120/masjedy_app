import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mosques_app/core/constants/app_colors.dart';

class NavItem {
  final IconData icon;
  final String label;
  const NavItem({required this.icon, required this.label});
}

class GlassNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const GlassNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  /// Fixed bar height (logical px, never `.h`-scaled: a scaled
  /// spacer under a fixed bar is what slid tab content under the
  /// nav on short screens).
  static const double barHeight = 72;

  /// Gap between the bar and the system bottom inset.
  static const double bottomMargin = 12;

  /// Scroll bottom padding tab screens need so their last row
  /// clears the floating bar entirely, on every screen height.
  static double clearance(BuildContext context) {
    // The bar grows past [barHeight] at large system text so the
    // labels are never clipped; clearance grows with it.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final grown = barHeight + (scale > 1 ? (scale - 1) * 18 : 0);
    // Inside the tab Scaffold (extendBody) the body MediaQuery
    // has viewPadding zeroed but padding.bottom set to the nav's
    // total height incl. system inset — trust whichever is
    // larger so the inset is never lost.
    final fromFormula =
        grown + bottomMargin + MediaQuery.viewPaddingOf(context).bottom;
    final fromScaffold = MediaQuery.paddingOf(context).bottom;
    return (fromFormula > fromScaffold ? fromFormula : fromScaffold) + 16;
  }

  static const _items = [
    NavItem(icon: Icons.home_rounded, label: 'nav_home'),
    NavItem(icon: Icons.search_rounded, label: 'nav_search'),
    NavItem(icon: Icons.auto_stories_rounded, label: 'nav_worship'),
    NavItem(icon: Icons.favorite_rounded, label: 'nav_favorites'),
    NavItem(icon: Icons.more_horiz_rounded, label: 'nav_more'),
  ];

  /// Liquid Glass treatment is iOS-only (Ahmed 2027-01-02);
  /// Android/other platforms keep the existing bar unchanged.
  static bool get isLiquidGlass => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final liquid = isLiquidGlass;
    return Align(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16.w,
            0,
            16.w,
            bottomMargin + MediaQuery.viewPaddingOf(context).bottom,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(liquid ? 34 : 28.r),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: liquid ? 32 : 20,
                sigmaY: liquid ? 32 : 20,
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: barHeight),
                decoration: liquid
                    ? BoxDecoration(
                        // Liquid Glass: translucent gradient, bright
                        // specular rim, soft drop shadow.
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: 0.22),
                            Colors.white.withValues(alpha: 0.06),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(34),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.38),
                          width: 1.1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      )
                    : BoxDecoration(
                        color: AppColor.surfaceContainer.withValues(
                          alpha: 0.85,
                        ),
                        borderRadius: BorderRadius.circular(28.r),
                        border: Border.all(
                          color: AppColor.outlineVariant.withValues(
                            alpha: 0.15,
                          ),
                          width: 1,
                        ),
                      ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: List.generate(
                    _items.length,
                    (i) => Expanded(
                      child: NavItemWidget(
                        item: _items[i],
                        isActive: currentIndex == i,
                        onTap: () => onTap(i),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NavItemWidget extends StatelessWidget {
  final NavItem item;
  final bool isActive;
  final VoidCallback onTap;

  const NavItemWidget({
    super.key,
    required this.item,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = item.label.tr();
    return Semantics(
      button: true,
      selected: isActive,
      label: label,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20.r),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                decoration: BoxDecoration(
                  color: isActive
                      ? (GlassNavBar.isLiquidGlass
                            ? Colors.white.withValues(alpha: 0.20)
                            : AppColor.primaryColor1.withValues(alpha: 0.15))
                      : Colors.transparent,
                  border: isActive && GlassNavBar.isLiquidGlass
                      ? Border.all(color: Colors.white.withValues(alpha: 0.35))
                      : null,
                  borderRadius: BorderRadius.circular(20.r),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        item.icon,
                        key: ValueKey(isActive),
                        size: 24,
                        color: isActive
                            ? AppColor.primaryColor1
                            : AppColor.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 12,
                        fontWeight: isActive
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: isActive
                            ? AppColor.primaryColor1
                            : AppColor.onSurfaceVariant,
                      ),
                      child: Text(
                        item.label.tr(),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

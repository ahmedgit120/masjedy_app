import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared motion language (Ahmed, 2027-01-02, from reference video):
/// content starts appearing after 0.1s, while the screen is still
/// moving, with an ease-out curve and a small stagger between items.
/// Everything collapses to instant when the platform asks for
/// reduced motion (MediaQuery.disableAnimations).
abstract final class AppMotion {
  /// Delay before content starts appearing.
  static const Duration delay = Duration(milliseconds: 100);

  /// Extra delay per staggered item.
  static const Duration staggerStep = Duration(milliseconds: 45);

  /// Cap so long lists never keep late items hidden.
  static const int maxStaggerItems = 8;

  static const Duration duration = Duration(milliseconds: 420);
  static const Duration routeDuration = Duration(milliseconds: 460);
  static const Curve curve = Curves.easeOutCubic;

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration delayFor(int index) =>
      delay + staggerStep * math.min(index, maxStaggerItems);
}

/// Fades/slides [child] in after [AppMotion.delay] (+ stagger),
/// ease-out. Instant under reduced motion.
class StaggeredAppear extends StatefulWidget {
  const StaggeredAppear({super.key, this.index = 0, required this.child});

  final int index;
  final Widget child;

  @override
  State<StaggeredAppear> createState() => _StaggeredAppearState();
}

class _StaggeredAppearState extends State<StaggeredAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.duration,
  );
  Timer? _timer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.reduced(context) || widget.index >= AppMotion.maxStaggerItems) {
      _controller.value = 1;
      return;
    }
    _timer = Timer(AppMotion.delayFor(widget.index), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _controller, curve: AppMotion.curve);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.035),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

/// Page transition: screen slides/fades ease-out while its content
/// (via [StaggeredAppear]) starts appearing at 0.1s, mid-move.
/// Reduced motion: no transition at all.
class AppPageRoute<T> extends PageRouteBuilder<T> {
  AppPageRoute({
    required WidgetBuilder builder,
    super.settings,
    super.fullscreenDialog,
  }) : super(
         transitionDuration: AppMotion.routeDuration,
         reverseTransitionDuration: const Duration(milliseconds: 320),
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         transitionsBuilder: (context, animation, secondaryAnimation, child) {
           if (AppMotion.reduced(context)) return child;
           final rtl = Directionality.of(context) == TextDirection.rtl;
           final curved = CurvedAnimation(
             parent: animation,
             curve: AppMotion.curve,
             reverseCurve: Curves.easeInCubic,
           );
           return FadeTransition(
             opacity: Tween<double>(begin: 0.35, end: 1).animate(
               CurvedAnimation(
                 parent: animation,
                 curve: const Interval(0, 0.75, curve: Curves.easeOut),
               ),
             ),
             child: SlideTransition(
               position: Tween<Offset>(
                 begin: Offset(rtl ? -0.055 : 0.055, 0.012),
                 end: Offset.zero,
               ).animate(curved),
               child: child,
             ),
           );
         },
       );
}

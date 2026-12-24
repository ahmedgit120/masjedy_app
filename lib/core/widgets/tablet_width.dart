import 'package:flutter/material.dart';

/// Caps content width on tablets / landscape and centers it, so
/// lists and forms do not stretch edge to edge on a 1024dp-wide
/// screen. Phones (below [maxWidth]) are unaffected.
class TabletWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const TabletWidth({super.key, required this.child, this.maxWidth = 840});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

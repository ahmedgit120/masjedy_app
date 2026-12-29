import 'package:flutter/material.dart';

/// Bottom padding for a pushed screen's scrollable content.
///
/// Fixed logical pixels (never ScreenUtil `.h`, which shrinks on
/// short screens) plus the system bottom inset, so the last row
/// is never clipped by the home indicator / gesture bar.
double scrollBottomPadding(BuildContext context, {double extra = 32}) =>
    extra + MediaQuery.viewPaddingOf(context).bottom;

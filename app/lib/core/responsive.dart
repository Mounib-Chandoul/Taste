import 'package:flutter/widgets.dart';

import 'theme/app_style.dart';

/// Shared breakpoints so every screen agrees on what counts as a phone,
/// tablet or desktop. Keeping these in one place prevents the "offset" look
/// caused by different widgets switching layouts at different widths.
abstract final class Breakpoints {
  static const double phone = 600;
  static const double tablet = 1024;

  /// Width at which the navigation rail replaces the bottom navigation bar.
  static const double rail = 700;
}

double screenWidth(BuildContext context) => MediaQuery.sizeOf(context).width;

bool isPhone(BuildContext context) => screenWidth(context) < Breakpoints.phone;

bool isTablet(BuildContext context) {
  final w = screenWidth(context);
  return w >= Breakpoints.phone && w < Breakpoints.tablet;
}

bool isDesktop(BuildContext context) =>
    screenWidth(context) >= Breakpoints.tablet;

/// A phone on its side: wide enough for a rail, but too short for the tall
/// portrait bento stacks. Used to switch to two scrollable columns instead.
bool isShortLandscape(BuildContext context) {
  final mq = MediaQuery.of(context);
  return mq.orientation == Orientation.landscape && mq.size.height < 560;
}

/// Horizontal padding for full-page scroll views.
double pagePadding(BuildContext context) {
  final w = screenWidth(context);
  final base = w < 360
      ? 10.0
      : w < Breakpoints.phone
          ? 14.0
          : w < Breakpoints.tablet
              ? 18.0
              : 24.0;
  return base * context.style.spacing;
}

/// Inner padding for cards on small screens.
double cardPadding(BuildContext context) =>
    (isPhone(context) ? 12.0 : 14.0) * context.style.spacing;

/// Shrinks a fixed design size proportionally on narrow phones, but never
/// below [minFactor] of the original. Use for button rows and artwork that
/// otherwise overflow a 320-360dp screen.
double fitOnPhone(
  BuildContext context,
  double value, {
  double designWidth = 390,
  double minFactor = 0.72,
}) {
  final w = screenWidth(context);
  if (w >= designWidth) return value;
  return (value * (w / designWidth)).clamp(value * minFactor, value);
}

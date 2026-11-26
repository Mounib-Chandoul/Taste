import 'package:flutter/material.dart';

import 'theme_config.dart';

/// Shape, depth and background settings exposed as a [ThemeExtension].
///
/// Existing widgets pass their *design* radius/width/shadow; this extension
/// scales those values so one setting changes the whole app coherently while
/// preserving the differences between a tiny chip and a large card.
@immutable
class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle({
    this.radiusScale = 1,
    this.outlineScale = 1,
    this.depth = 1,
    this.spacing = 1,
    this.background = BackgroundStyle.grid,
    this.font = FontChoice.pixel,
  });

  final double radiusScale;
  final double outlineScale;
  final double depth;
  final double spacing;
  final BackgroundStyle background;
  final FontChoice font;

  double radius(double designRadius) =>
      (designRadius * radiusScale).clamp(0.0, 48.0);

  double outline(double designWidth) =>
      (designWidth * outlineScale).clamp(0.0, 6.0);

  Offset shadow(Offset designOffset) => Offset(
        designOffset.dx * depth,
        designOffset.dy * depth,
      );

  /// Scale explicit paddings so denser/roomier layouts affect real widgets.
  EdgeInsets insets(EdgeInsetsGeometry? value) {
    final padding = value ?? EdgeInsets.zero;
    if (padding is! EdgeInsets) return EdgeInsets.zero;
    return EdgeInsets.only(
      left: padding.left * spacing,
      top: padding.top * spacing,
      right: padding.right * spacing,
      bottom: padding.bottom * spacing,
    );
  }

  static AppStyle fromConfig(ThemeConfig config) => AppStyle(
        radiusScale: config.radius / 16,
        outlineScale: config.outline / 2.5,
        depth: config.depth,
        spacing: config.spacing,
        background: config.background,
        font: config.font,
      );

  @override
  AppStyle copyWith({
    double? radiusScale,
    double? outlineScale,
    double? depth,
    double? spacing,
    BackgroundStyle? background,
    FontChoice? font,
  }) {
    return AppStyle(
      radiusScale: radiusScale ?? this.radiusScale,
      outlineScale: outlineScale ?? this.outlineScale,
      depth: depth ?? this.depth,
      spacing: spacing ?? this.spacing,
      background: background ?? this.background,
      font: font ?? this.font,
    );
  }

  @override
  AppStyle lerp(ThemeExtension<AppStyle>? other, double t) {
    if (other is! AppStyle) return this;
    double l(double a, double b) => a + (b - a) * t;
    return AppStyle(
      radiusScale: l(radiusScale, other.radiusScale),
      outlineScale: l(outlineScale, other.outlineScale),
      depth: l(depth, other.depth),
      spacing: l(spacing, other.spacing),
      background: t < 0.5 ? background : other.background,
      font: t < 0.5 ? font : other.font,
    );
  }
}

/// Handy accessor: `context.style`.
extension AppStyleContext on BuildContext {
  AppStyle get style =>
      Theme.of(this).extension<AppStyle>() ?? const AppStyle();
}

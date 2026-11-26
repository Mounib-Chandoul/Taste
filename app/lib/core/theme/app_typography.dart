import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'theme_config.dart';

/// Typography for the Rice/Tokyo Night Pixel design system.
///
/// - Headings / titles / big labels: Silkscreen (pixel font).
/// - Body / metadata / timestamps: JetBrains Mono.
///
/// Both typefaces are bundled in `assets/fonts`, so the look is identical
/// online and offline. No runtime Google Fonts fetch is involved.
class AppTypography {
  const AppTypography._();

  static const String pixelFamily = 'Silkscreen';
  static const String monoFamily = 'JetBrainsMono';

  // Static helpers are used in ~200 places, often without a BuildContext.
  // The active palette/font are installed once per theme build so all of them
  // follow the user's custom colors instead of the hard-coded Tokyo Night ones.
  static AppColors _palette = AppColors.dark;
  static FontChoice _font = FontChoice.pixel;

  static void configure(AppColors palette, FontChoice font) {
    _palette = palette;
    _font = font;
  }

  static String get _headingFamily =>
      _font == FontChoice.mono ? monoFamily : pixelFamily;

  static String get _bodyFamily =>
      _font == FontChoice.pixelAll ? pixelFamily : monoFamily;

  static TextStyle pixel({
    double size = 12,
    Color? color,
    double? height,
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      fontFamily: _headingFamily,
      fontSize: size,
      color: color ?? _palette.textPrimary,
      height: height,
      fontWeight: weight,
    );
  }

  static TextStyle mono({
    double size = 13,
    Color? color,
    double? height,
    FontWeight weight = FontWeight.w400,
    FontStyle fontStyle = FontStyle.normal,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: _bodyFamily,
      fontSize: size,
      color: color ?? _palette.textSecondary,
      height: height,
      fontWeight: weight,
      fontStyle: fontStyle,
      letterSpacing: letterSpacing,
    );
  }

  /// Large clock / hero pixel display.
  static TextStyle display({Color? color}) =>
      pixel(size: 28, color: color, height: 1.1);

  /// Section/card titles.
  static TextStyle title({Color? color}) =>
      pixel(size: 14, color: color, height: 1.25);

  /// Smaller pixel labels (buttons, chips).
  static TextStyle label({Color? color}) =>
      pixel(size: 10, color: color, height: 1.2);

  /// Primary body/metadata.
  static TextStyle body({Color? color}) =>
      mono(size: 13, color: color ?? _palette.textPrimary, height: 1.4);

  /// Secondary/meta/timestamps.
  static TextStyle caption({Color? color}) =>
      mono(size: 11, color: color ?? _palette.textSecondary, height: 1.35);

  /// Terminal prompt decorative header, e.g. `user@aesthetic ~ $ now_playing`.
  static TextStyle prompt({Color? color}) => mono(
        size: 11,
        color: color ?? _palette.green,
        height: 1.3,
        letterSpacing: 0.2,
      );
}

/// Pixel-styled text widget with common defaults.
class PixelText extends StatelessWidget {
  const PixelText(
    this.text, {
    super.key,
    this.style,
    this.size,
    this.color,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final double? size;
  final Color? color;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final base = style ?? AppTypography.title(color: color);
    return Text(
      text,
      style: size != null ? base.copyWith(fontSize: size) : base,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

/// Monospaced text widget for metadata/body.
class MonoText extends StatelessWidget {
  const MonoText(
    this.text, {
    super.key,
    this.style,
    this.size,
    this.color,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final double? size;
  final Color? color;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final base = style ?? AppTypography.body(color: color);
    return Text(
      text,
      style: size != null ? base.copyWith(fontSize: size) : base,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

import 'package:flutter/material.dart';

import 'app_style.dart';
import 'app_typography.dart';
import 'theme_config.dart';

/// Builds the "Rice Desktop / Tokyo Night Pixel" [ThemeData] from everything
/// the user can customize in Settings.
///
/// Material 3 is disabled in favor of the custom design system; we still use
/// Flutter's base theming for text/scroll defaults and widget fallbacks.
class AppTheme {
  const AppTheme._();

  static ThemeData build(ThemeConfig config) {
    final colors = config.colors;
    final style = AppStyle.fromConfig(config);

    // Static typography helpers are used all over the app, often without a
    // context. Install the active palette/font so they follow custom colors.
    AppTypography.configure(colors, config.font);

    final heading = config.font == FontChoice.mono
        ? AppTypography.monoFamily
        : AppTypography.pixelFamily;
    final body = config.font == FontChoice.pixelAll
        ? AppTypography.pixelFamily
        : AppTypography.monoFamily;

    final baseText = ThemeData.dark().textTheme.apply(
          fontFamily: body,
          bodyColor: colors.textPrimary,
          displayColor: colors.textPrimary,
        );

    TextStyle headingStyle(double size, {double height = 1.2}) => TextStyle(
          fontFamily: heading,
          fontSize: size,
          color: colors.textPrimary,
          height: height,
        );

    TextStyle bodyStyle(double size, {Color? color, double height = 1.4}) =>
        TextStyle(
          fontFamily: body,
          fontSize: size,
          color: color ?? colors.textPrimary,
          height: height,
        );

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(style.radius(12)),
      side: BorderSide(color: colors.border, width: style.outline(1)),
    );

    return ThemeData(
      useMaterial3: false,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: colors.background,
      primaryColor: colors.accent,
      canvasColor: colors.card,
      cardColor: colors.card,
      dividerColor: colors.border,
      shadowColor: colors.hardShadow,
      splashFactory: InkSparkle.splashFactory,
      // Both extensions rebuild every screen that reads `context.colors` or
      // `context.style` the moment a setting changes.
      extensions: <ThemeExtension<dynamic>>[colors, style],
      colorScheme: ColorScheme.dark(
        brightness: Brightness.dark,
        primary: colors.accent,
        onPrimary: colors.card,
        secondary: colors.purple,
        onSecondary: colors.card,
        surface: colors.card,
        onSurface: colors.textPrimary,
        error: colors.red,
        onError: colors.card,
      ),
      textTheme: baseText.copyWith(
        headlineLarge: headingStyle(28, height: 1.1),
        headlineMedium: headingStyle(20),
        titleLarge: headingStyle(16, height: 1.25),
        titleMedium: headingStyle(13, height: 1.25),
        titleSmall: headingStyle(10),
        bodyLarge: bodyStyle(14),
        bodyMedium: bodyStyle(13),
        bodySmall: bodyStyle(11, color: colors.textSecondary, height: 1.35),
        labelLarge: bodyStyle(12).copyWith(fontWeight: FontWeight.w600),
        labelSmall: headingStyle(9).copyWith(color: colors.textSecondary),
      ),
      iconTheme: IconThemeData(color: colors.textPrimary, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: colors.textPrimary,
        titleTextStyle: headingStyle(14),
      ),
      cardTheme: CardThemeData(
        color: colors.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: cardShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.card,
        shape: cardShape,
        titleTextStyle: headingStyle(16),
        contentTextStyle: bodyStyle(13),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(style.radius(18)),
          ),
          side: BorderSide(color: colors.border, width: style.outline(1)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.cardElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(style.radius(10)),
          borderSide: BorderSide(color: colors.border, width: style.outline(1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(style.radius(10)),
          borderSide: BorderSide(color: colors.border, width: style.outline(1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(style.radius(10)),
          borderSide:
              BorderSide(color: colors.accent, width: style.outline(1.5)),
        ),
        hintStyle: bodyStyle(12, color: colors.textSecondary),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.accent,
        inactiveTrackColor: colors.border,
        thumbColor: colors.accent,
        overlayColor: colors.accent.withValues(alpha: 0.2),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(colors.border),
        thickness: const WidgetStatePropertyAll(6),
        radius: Radius.circular(style.radius(8)),
      ),
    );
  }
}

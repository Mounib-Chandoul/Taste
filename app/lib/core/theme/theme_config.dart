import 'package:flutter/material.dart';

import 'app_colors.dart';

/// How the canvas behind the cards is drawn.
enum BackgroundStyle { grid, dots, flat }

extension BackgroundStyleX on BackgroundStyle {
  String get label => switch (this) {
        BackgroundStyle.grid => 'GRID',
        BackgroundStyle.dots => 'DOTS',
        BackgroundStyle.flat => 'FLAT',
      };
}

/// Which bundled typeface family leads the UI.
///
/// Both families ship with the app, so this never downloads anything.
enum FontChoice { pixel, mono, pixelAll }

extension FontChoiceX on FontChoice {
  String get label => switch (this) {
        FontChoice.pixel => 'PIXEL',
        FontChoice.mono => 'MONO',
        FontChoice.pixelAll => 'ALL PIXEL',
      };
}

/// The individual colors a user can repaint on top of a preset.
enum ThemeColorKey {
  background,
  grid,
  card,
  elevated,
  border,
  text,
  secondary,
  shadow;
}

extension ThemeColorKeyX on ThemeColorKey {
  String get label => switch (this) {
        ThemeColorKey.background => 'Background',
        ThemeColorKey.grid => 'Grid / dots',
        ThemeColorKey.card => 'Card surface',
        ThemeColorKey.elevated => 'Elevated',
        ThemeColorKey.border => 'Borders',
        ThemeColorKey.text => 'Main text',
        ThemeColorKey.secondary => 'Muted text',
        ThemeColorKey.shadow => 'Hard shadow',
      };

  Color valueIn(AppColors palette) => switch (this) {
        ThemeColorKey.background => palette.background,
        ThemeColorKey.grid => palette.gridLine,
        ThemeColorKey.card => palette.card,
        ThemeColorKey.elevated => palette.cardElevated,
        ThemeColorKey.border => palette.border,
        ThemeColorKey.text => palette.textPrimary,
        ThemeColorKey.secondary => palette.textSecondary,
        ThemeColorKey.shadow => palette.hardShadow,
      };

  AppColors applyTo(AppColors palette, Color value) => switch (this) {
        ThemeColorKey.background => palette.copyWith(background: value),
        ThemeColorKey.grid => palette.copyWith(gridLine: value),
        ThemeColorKey.card => palette.copyWith(card: value),
        ThemeColorKey.elevated => palette.copyWith(cardElevated: value),
        ThemeColorKey.border => palette.copyWith(border: value),
        ThemeColorKey.text => palette.copyWith(textPrimary: value),
        ThemeColorKey.secondary => palette.copyWith(textSecondary: value),
        ThemeColorKey.shadow => palette.copyWith(hardShadow: value),
      };
}

/// Everything the user can change about the look, in one immutable value.
///
/// Kept in `core` (not in Riverpod) so the theme builder and the settings UI
/// can share it without depending on each other.
@immutable
class ThemeConfig {
  const ThemeConfig({
    this.preset = ThemePreset.tokyo,
    this.accent = AppColors.defaultAccent,
    this.background = BackgroundStyle.grid,
    this.radius = 16,
    this.outline = 2.5,
    this.depth = 1.0,
    this.spacing = 1.0,
    this.textScale = 1.0,
    this.font = FontChoice.pixel,
    this.overrides = const <ThemeColorKey, Color>{},
  });

  /// The one true default; also used by RESET in Settings.
  static const ThemeConfig defaults = ThemeConfig();

  final ThemePreset preset;
  final Color accent;
  final BackgroundStyle background;

  /// Corner radius of a standard card. 0 = hard pixel corners.
  final double radius;

  /// Border width of a standard control.
  final double outline;

  /// Multiplier for the hard offset shadow. 0 = entirely flat.
  final double depth;

  /// Multiplier for page/card padding. <1 denser, >1 roomier.
  final double spacing;

  /// Multiplier for all text, applied through MediaQuery's text scaler.
  final double textScale;

  final FontChoice font;

  /// Per-color repaints layered on top of [preset].
  final Map<ThemeColorKey, Color> overrides;

  /// Preset + user colors + accent, resolved into a single palette.
  AppColors get colors {
    var result = preset.palette.copyWith(accent: accent);
    for (final entry in overrides.entries) {
      result = entry.key.applyTo(result, entry.value);
    }
    return result;
  }

  Color color(ThemeColorKey key) =>
      overrides[key] ?? key.valueIn(preset.palette);

  ThemeConfig copyWith({
    ThemePreset? preset,
    Color? accent,
    BackgroundStyle? background,
    double? radius,
    double? outline,
    double? depth,
    double? spacing,
    double? textScale,
    FontChoice? font,
    Map<ThemeColorKey, Color>? overrides,
  }) {
    return ThemeConfig(
      preset: preset ?? this.preset,
      accent: accent ?? this.accent,
      background: background ?? this.background,
      radius: radius ?? this.radius,
      outline: outline ?? this.outline,
      depth: depth ?? this.depth,
      spacing: spacing ?? this.spacing,
      textScale: textScale ?? this.textScale,
      font: font ?? this.font,
      overrides: overrides ?? this.overrides,
    );
  }

  ThemeConfig withOverride(ThemeColorKey key, Color value) {
    final next = Map<ThemeColorKey, Color>.from(overrides)..[key] = value;
    return copyWith(overrides: next);
  }

  ThemeConfig withoutOverride(ThemeColorKey key) {
    if (!overrides.containsKey(key)) return this;
    final next = Map<ThemeColorKey, Color>.from(overrides)..remove(key);
    return copyWith(overrides: next);
  }
}

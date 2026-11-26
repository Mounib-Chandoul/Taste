import 'package:flutter/material.dart';

/// "Rice Desktop / Tokyo Night Pixel" palette.
///
/// Defined as a [ThemeExtension] so colors can be accessed via
/// `Theme.of(context).extension<AppColors>()!` and swapped at runtime from
/// Settings. Every preset is a complete dark palette: canvas, grid, surfaces,
/// text and the accent family all change together.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    this.background = const Color(0xFF0E1018),
    this.gridLine = const Color(0xFF1B1E2D),
    this.card = const Color(0xFF171928),
    this.cardElevated = const Color(0xFF23263D),
    this.border = const Color(0xFF343850),
    this.hardShadow = const Color(0xFF05060C),
    this.textPrimary = const Color(0xFFC0CAF5),
    this.textSecondary = const Color(0xFF7C86AC),
    this.cyan = const Color(0xFF7DCFFF),
    this.purple = const Color(0xFFBB9AF7),
    this.blue = const Color(0xFF7AA2F7),
    this.green = const Color(0xFF9ECE6A),
    this.yellow = const Color(0xFFE0AF68),
    this.red = const Color(0xFFF7768E),
    this.orange = const Color(0xFFF5A97F),
    this.teal = const Color(0xFF5FD4C4),
    this.pink = const Color(0xFFFF8CBD),
    this.lime = const Color(0xFFB8E994),
    this.accent = const Color(0xFF7DCFFF),
  });

  /// Dark canvas behind the bento grid (replaces the old lavender).
  final Color background;

  /// Slightly lighter line used for the sketched grid overlay.
  final Color gridLine;

  /// Primary dark card surface.
  final Color card;

  /// Elevated/inner card surface.
  final Color cardElevated;

  /// Thick card and control border.
  final Color border;

  /// Opaque offset shadow color (no blur) for the neo-brutalist depth.
  final Color hardShadow;

  final Color textPrimary;
  final Color textSecondary;

  /// Accent family.
  final Color cyan;
  final Color purple;
  final Color blue;
  final Color green;
  final Color yellow;
  final Color red;
  final Color orange;
  final Color teal;
  final Color pink;
  final Color lime;

  /// Active accent (switchable at runtime from settings).
  final Color accent;

  /// Default palette instance (Tokyo Night).
  static const AppColors dark = tokyo;

  static const AppColors tokyo = AppColors();

  static const AppColors midnight = AppColors(
    background: Color(0xFF080D1A),
    gridLine: Color(0xFF121B30),
    card: Color(0xFF10182C),
    cardElevated: Color(0xFF18233D),
    border: Color(0xFF253454),
    hardShadow: Color(0xFF03060E),
    textPrimary: Color(0xFFD6E4FF),
    textSecondary: Color(0xFF8496BC),
    cyan: Color(0xFF67E8F9),
    purple: Color(0xFFA78BFA),
    blue: Color(0xFF60A5FA),
    green: Color(0xFF34D399),
    yellow: Color(0xFFFBBF24),
    red: Color(0xFFFB7185),
    orange: Color(0xFFFB923C),
    teal: Color(0xFF2DD4BF),
    pink: Color(0xFFF472B6),
    lime: Color(0xFFA3E635),
    accent: Color(0xFF60A5FA),
  );

  static const AppColors dracula = AppColors(
    background: Color(0xFF171421),
    gridLine: Color(0xFF2A2338),
    card: Color(0xFF211C32),
    cardElevated: Color(0xFF302844),
    border: Color(0xFF44405F),
    hardShadow: Color(0xFF0B0910),
    textPrimary: Color(0xFFF8F8F2),
    textSecondary: Color(0xFFA9A3C2),
    cyan: Color(0xFF8BE9FD),
    purple: Color(0xFFBD93F9),
    blue: Color(0xFF6272A4),
    green: Color(0xFF50FA7B),
    yellow: Color(0xFFF1FA8C),
    red: Color(0xFFFF5555),
    orange: Color(0xFFFFB86C),
    teal: Color(0xFF4DD0A7),
    pink: Color(0xFFFF79C6),
    lime: Color(0xFFC3E88D),
    accent: Color(0xFFBD93F9),
  );

  static const AppColors nord = AppColors(
    background: Color(0xFF242933),
    gridLine: Color(0xFF333A47),
    card: Color(0xFF2E3440),
    cardElevated: Color(0xFF3B4252),
    border: Color(0xFF4C566A),
    hardShadow: Color(0xFF171A21),
    textPrimary: Color(0xFFECEFF4),
    textSecondary: Color(0xFFA9B4C4),
    cyan: Color(0xFF88C0D0),
    purple: Color(0xFFB48EAD),
    blue: Color(0xFF81A1C1),
    green: Color(0xFFA3BE8C),
    yellow: Color(0xFFEBCB8B),
    red: Color(0xFFBF616A),
    orange: Color(0xFFD08770),
    teal: Color(0xFF8FBCBB),
    pink: Color(0xFFB48EAD),
    lime: Color(0xFFA3BE8C),
    accent: Color(0xFF8FBCBB),
  );

  static const AppColors gruvbox = AppColors(
    background: Color(0xFF1D2021),
    gridLine: Color(0xFF32302F),
    card: Color(0xFF282828),
    cardElevated: Color(0xFF3C3836),
    border: Color(0xFF504945),
    hardShadow: Color(0xFF0D0D0D),
    textPrimary: Color(0xFFEBDBB2),
    textSecondary: Color(0xFFA89984),
    cyan: Color(0xFF83A598),
    purple: Color(0xFFD3869B),
    blue: Color(0xFF83A598),
    green: Color(0xFFB8BB26),
    yellow: Color(0xFFFABD2F),
    red: Color(0xFFFB4934),
    orange: Color(0xFFFE8019),
    teal: Color(0xFF8EC07C),
    pink: Color(0xFFD3869B),
    lime: Color(0xFFB8BB26),
    accent: Color(0xFFFE8019),
  );

  static const AppColors matrix = AppColors(
    background: Color(0xFF06120C),
    gridLine: Color(0xFF0E2417),
    card: Color(0xFF0D1F14),
    cardElevated: Color(0xFF15301F),
    border: Color(0xFF245737),
    hardShadow: Color(0xFF020805),
    textPrimary: Color(0xFFC8FFD0),
    textSecondary: Color(0xFF73A985),
    cyan: Color(0xFF38F8A0),
    purple: Color(0xFF9EFFB0),
    blue: Color(0xFF4ADE80),
    green: Color(0xFF22C55E),
    yellow: Color(0xFFBEF264),
    red: Color(0xFFFF6B6B),
    orange: Color(0xFFFDBA74),
    teal: Color(0xFF34D399),
    pink: Color(0xFF86EFAC),
    lime: Color(0xFFA3E635),
    accent: Color(0xFF22C55E),
  );

  /// Accent choices offered in Settings (all readable on dark surfaces).
  /// These are explicit constants because instance fields cannot be read from
  /// a const list initializer.
  static const List<Color> accentChoices = <Color>[
    Color(0xFF7DCFFF), // cyan
    Color(0xFFBB9AF7), // purple
    Color(0xFF7AA2F7), // blue
    Color(0xFF9ECE6A), // green
    Color(0xFFE0AF68), // yellow
    Color(0xFFF7768E), // red
    Color(0xFFF5A97F), // orange
    Color(0xFF5FD4C4), // teal
    Color(0xFFFF8CBD), // pink
    Color(0xFFB8E994), // lime
  ];

  static const Color defaultAccent = Color(0xFF7DCFFF);

  /// Colors used for the small accent dots in navigation.
  List<Color> get accentCycle => accentChoices;

  AppColors copyWithAccent(Color newAccent) => copyWith(accent: newAccent);

  @override
  AppColors copyWith({
    Color? background,
    Color? gridLine,
    Color? card,
    Color? cardElevated,
    Color? border,
    Color? hardShadow,
    Color? textPrimary,
    Color? textSecondary,
    Color? cyan,
    Color? purple,
    Color? blue,
    Color? green,
    Color? yellow,
    Color? red,
    Color? orange,
    Color? teal,
    Color? pink,
    Color? lime,
    Color? accent,
  }) {
    return AppColors(
      background: background ?? this.background,
      gridLine: gridLine ?? this.gridLine,
      card: card ?? this.card,
      cardElevated: cardElevated ?? this.cardElevated,
      border: border ?? this.border,
      hardShadow: hardShadow ?? this.hardShadow,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      cyan: cyan ?? this.cyan,
      purple: purple ?? this.purple,
      blue: blue ?? this.blue,
      green: green ?? this.green,
      yellow: yellow ?? this.yellow,
      red: red ?? this.red,
      orange: orange ?? this.orange,
      teal: teal ?? this.teal,
      pink: pink ?? this.pink,
      lime: lime ?? this.lime,
      accent: accent ?? this.accent,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      background: l(background, other.background),
      gridLine: l(gridLine, other.gridLine),
      card: l(card, other.card),
      cardElevated: l(cardElevated, other.cardElevated),
      border: l(border, other.border),
      hardShadow: l(hardShadow, other.hardShadow),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      cyan: l(cyan, other.cyan),
      purple: l(purple, other.purple),
      blue: l(blue, other.blue),
      green: l(green, other.green),
      yellow: l(yellow, other.yellow),
      red: l(red, other.red),
      orange: l(orange, other.orange),
      teal: l(teal, other.teal),
      pink: l(pink, other.pink),
      lime: l(lime, other.lime),
      accent: l(accent, other.accent),
    );
  }
}

/// Complete dark palettes that can be chosen in Settings.
enum ThemePreset { tokyo, midnight, dracula, nord, gruvbox, matrix }

extension ThemePresetX on ThemePreset {
  String get label => switch (this) {
        ThemePreset.tokyo => 'Tokyo Night',
        ThemePreset.midnight => 'Midnight',
        ThemePreset.dracula => 'Dracula',
        ThemePreset.nord => 'Nord',
        ThemePreset.gruvbox => 'Gruvbox',
        ThemePreset.matrix => 'Matrix',
      };

  AppColors get palette => switch (this) {
        ThemePreset.tokyo => AppColors.tokyo,
        ThemePreset.midnight => AppColors.midnight,
        ThemePreset.dracula => AppColors.dracula,
        ThemePreset.nord => AppColors.nord,
        ThemePreset.gruvbox => AppColors.gruvbox,
        ThemePreset.matrix => AppColors.matrix,
      };
}

/// Handy accessor: `context.colors`.
extension AppColorsContext on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.dark;
}

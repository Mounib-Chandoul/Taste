import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/core.dart';
import '../providers/app_providers.dart';
import 'color_picker_sheet.dart';

/// Full appearance editor. Everything here is local to the device and takes
/// effect immediately through the theme provider — no restart, no relogin.
class ThemeEditor extends ConsumerWidget {
  const ThemeEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = ref.watch(themeControllerProvider);
    final themeRef = ref.read(themeControllerProvider.notifier);

    Future<void> pickInitial(
        Color initial, String label, Future<void> Function(Color) apply) async {
      final picked = await showColorPicker(
        context: context,
        initial: initial,
        title: label,
      );
      if (picked != null) await apply(picked);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Caption('Base palette'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in ThemePreset.values)
              _Choice(
                label: preset.label,
                color: preset.palette.accent,
                selected: theme.preset == preset,
                onTap: () => themeRef.setPreset(preset),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const _Caption('Accent color'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final swatch in AppColors.accentChoices)
              _Swatch(
                color: swatch,
                selected: swatch.toARGB32() == theme.accent.toARGB32(),
                onTap: () => themeRef.setAccent(swatch),
              ),
            _Swatch(
              color: theme.accent,
              selected: !AppColors.accentChoices
                  .any((c) => c.toARGB32() == theme.accent.toARGB32()),
              onTap: () => pickInitial(
                theme.accent,
                'ACCENT',
                themeRef.setAccent,
              ),
              custom: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        const _Caption('Repaint individual colors'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final key in ThemeColorKey.values)
              _ColorTile(
                label: key.label,
                color: theme.color(key),
                overridden: theme.overrides.containsKey(key),
                onPick: () => pickInitial(
                  theme.color(key),
                  key.label.toUpperCase(),
                  (color) => themeRef.setColor(key, color),
                ),
                onReset: () => themeRef.clearColor(key),
              ),
          ],
        ),
        if (theme.overrides.isNotEmpty) ...[
          const SizedBox(height: 10),
          PixelButton.label(
            label: 'CLEAR CUSTOM COLORS',
            onTap: themeRef.clearCustomColors,
          ),
        ],
        const SizedBox(height: 16),
        const _Caption('Background'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in BackgroundStyle.values)
              _Choice(
                label: option.label,
                color: colors.accent,
                selected: theme.background == option,
                onTap: () => themeRef.setBackground(option),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const _Caption('Typeface'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in FontChoice.values)
              _Choice(
                label: option.label,
                color: colors.purple,
                selected: theme.font == option,
                onTap: () => themeRef.setFont(option),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _Slider(
          label: 'CORNER RADIUS',
          value: theme.radius,
          min: 0,
          max: 28,
          display: '${theme.radius.round()}px',
          onChanged: themeRef.setRadius,
        ),
        _Slider(
          label: 'BORDER WEIGHT',
          value: theme.outline,
          min: 0,
          max: 5,
          display: '${theme.outline.toStringAsFixed(1)}px',
          onChanged: themeRef.setOutline,
        ),
        _Slider(
          label: 'SHADOW DEPTH',
          value: theme.depth,
          min: 0,
          max: 1.5,
          display: '${(theme.depth * 100).round()}%',
          onChanged: themeRef.setDepth,
        ),
        _Slider(
          label: 'SPACING',
          value: theme.spacing,
          min: 0.8,
          max: 1.3,
          display: '${(theme.spacing * 100).round()}%',
          onChanged: themeRef.setSpacing,
        ),
        _Slider(
          label: 'TEXT SIZE',
          value: theme.textScale,
          min: 0.85,
          max: 1.35,
          display: '${(theme.textScale * 100).round()}%',
          onChanged: themeRef.setTextScale,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                'saved on this device · applies live',
                style: AppTypography.caption(color: colors.textSecondary),
              ),
            ),
            PixelButton.label(
              label: 'RESET ALL',
              color: colors.cardElevated,
              onTap: themeRef.reset,
            ),
          ],
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: AppTypography.label(color: context.colors.textSecondary),
      );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? colors.cardElevated : colors.card,
          borderRadius: BorderRadius.circular(context.style.radius(10)),
          border: Border.all(
            color: selected ? color : colors.border,
            width: selected ? 2.5 : 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: AppTypography.caption(
                color: selected ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
    this.custom = false,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final bool custom;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.cardElevated,
          borderRadius: BorderRadius.circular(context.style.radius(9)),
          border: Border.all(
            color: selected ? colors.textPrimary : colors.border,
            width: selected ? 2.5 : 1.5,
          ),
        ),
        child: custom
            ? Icon(Icons.colorize, color: color, size: 20)
            : Center(
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius:
                        BorderRadius.circular(context.style.radius(6)),
                  ),
                  child: selected
                      ? Icon(Icons.check, size: 16, color: colors.card)
                      : null,
                ),
              ),
      ),
    );
  }
}

class _ColorTile extends StatelessWidget {
  const _ColorTile({
    required this.label,
    required this.color,
    required this.overridden,
    required this.onPick,
    required this.onReset,
  });

  final String label;
  final Color color;
  final bool overridden;
  final VoidCallback onPick;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: 116,
      child: PixelCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        radius: 9,
        shadowOffset: const Offset(2, 2),
        borderColor: overridden ? colors.accent : colors.border,
        onTap: onPick,
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: colors.border),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption(
                    color:
                        overridden ? colors.textPrimary : colors.textSecondary),
              ),
            ),
            if (overridden)
              GestureDetector(
                onTap: onReset,
                child: Icon(Icons.close, size: 14, color: colors.red),
              ),
          ],
        ),
      ),
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String display;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: AppTypography.caption()),
            Text(display, style: AppTypography.caption(color: colors.accent)),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max == min ? min + 1 : max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

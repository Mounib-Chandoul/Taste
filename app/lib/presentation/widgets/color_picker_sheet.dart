import 'package:flutter/material.dart';

import '../../core/core.dart';

/// Returns the chosen color, or null when the sheet is dismissed/cancelled.
Future<Color?> showColorPicker({
  required BuildContext context,
  required Color initial,
  required String title,
}) {
  final colors = context.colors;
  return showModalBottomSheet<Color>(
    context: context,
    isScrollControlled: true,
    backgroundColor: colors.card,
    builder: (_) => ColorPickerSheet(initial: initial, title: title),
  );
}

/// A dependency-free HSV + hex picker so custom colors work offline.
class ColorPickerSheet extends StatefulWidget {
  const ColorPickerSheet({
    super.key,
    required this.initial,
    required this.title,
  });

  final Color initial;
  final String title;

  @override
  State<ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<ColorPickerSheet> {
  late HSVColor _hsv;
  late final TextEditingController _hex;
  String? _error;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hex = TextEditingController(text: _hexOf(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  static String _hexOf(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  void _fromHex(String raw) {
    final text = raw.trim().replaceFirst('#', '');
    if (text.length != 6 || int.tryParse(text, radix: 16) == null) {
      setState(() => _error = 'Use 6 hex digits, e.g. 7DCFFF');
      return;
    }
    final value = int.parse(text, radix: 16);
    setState(() {
      _error = null;
      _hsv = HSVColor.fromColor(Color(0xFF000000 | value));
    });
  }

  void _change({double? hue, double? saturation, double? value}) {
    setState(() {
      _error = null;
      _hsv = _hsv.withHue(hue ?? _hsv.hue);
      _hsv = _hsv.withSaturation(saturation ?? _hsv.saturation);
      _hsv = _hsv.withValue(value ?? _hsv.value);
      _hex.text = _hexOf(_hsv.toColor());
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = _hsv.toColor();
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 12,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('pick --color ${widget.title.toLowerCase()}',
                style: AppTypography.prompt(color: colors.cyan)),
            const SizedBox(height: 4),
            Text(widget.title, style: AppTypography.title()),
            const SizedBox(height: 14),
            Container(
              height: 72,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(context.style.radius(12)),
                border: Border.all(color: colors.border, width: 2),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _hex,
              onChanged: _fromHex,
              textCapitalization: TextCapitalization.characters,
              style: AppTypography.mono(size: 15, color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: 'HEX COLOR',
                errorText: _error,
                prefixIcon: Icon(Icons.colorize, color: colors.accent),
              ),
            ),
            const SizedBox(height: 10),
            _HueStrip(hue: _hsv.hue, onChanged: (v) => _change(hue: v)),
            const SizedBox(height: 6),
            Slider(
              value: _hsv.saturation,
              onChanged: (v) => _change(saturation: v),
              label: 'SAT',
            ),
            Slider(
              value: _hsv.value,
              onChanged: (v) => _change(value: v),
              label: 'VAL',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final swatch in AppColors.accentChoices)
                  GestureDetector(
                    onTap: () => setState(() {
                      _hsv = HSVColor.fromColor(swatch);
                      _hex.text = _hexOf(swatch);
                      _error = null;
                    }),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: swatch,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: colors.border, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: PixelButton.label(
                    label: 'CANCEL',
                    onTap: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PixelButton.label(
                    label: 'USE COLOR',
                    color: color,
                    textColor: colors.card,
                    onTap: () => Navigator.pop(context, color),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Rainbow slider drawn with a shader so it costs no image assets.
class _HueStrip extends StatelessWidget {
  const _HueStrip({required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: colors.accent,
        inactiveTrackColor: colors.border,
      ),
      child: Slider(
        min: 0,
        max: 360,
        value: hue,
        onChanged: onChanged,
        label: 'HUE',
      ),
    );
  }
}

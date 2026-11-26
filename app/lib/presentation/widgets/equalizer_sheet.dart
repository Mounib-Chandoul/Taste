import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show AndroidEqualizerParameters;
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/core.dart';
import '../../domain/audio/equalizer_service.dart';

/// Opens the native Android equalizer as a pixel-styled bottom sheet.
/// No-op with a short explanation on platforms without audio effects.
Future<void> showEqualizerSheet(
  BuildContext context,
  EqualizerService service,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _EqualizerSheet(service: service),
  );
}

class _EqPreset {
  const _EqPreset(this.name, this.curve);
  final String name;
  final List<double> curve;
}

const _presets = <_EqPreset>[
  _EqPreset('Flat', [0, 0, 0, 0, 0]),
  _EqPreset('Bass', [6, 4, 1, 0, 0]),
  _EqPreset('Treble', [0, 0, 1, 4, 6]),
  _EqPreset('Vocal', [-2, 1, 3, 2, -1]),
  _EqPreset('Rock', [4, 2, -2, 2, 4]),
  _EqPreset('Electronic', [5, 2, -1, 2, 4]),
];

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet({required this.service});
  final EqualizerService service;

  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  late final Future<_EqData?> _load = _loadData();

  Future<_EqData?> _loadData() async {
    if (!widget.service.equalizerAvailable) return null;
    final params = await widget.service.equalizerParameters();
    if (params == null) return null;
    final saved = await widget.service.loadEqualizer();
    final gains = [
      for (var i = 0; i < params.bands.length; i++)
        (saved != null && i < saved.gains.length
                ? saved.gains[i]
                : params.bands[i].gain)
            .clamp(params.minDecibels, params.maxDecibels)
            .toDouble(),
    ];
    return _EqData(params: params, gains: gains, boost: saved?.boostDb ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: PixelCard(
        radius: 18,
        shadowOffset: const Offset(5, 5),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        child: FutureBuilder<_EqData?>(
          future: _load,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (data == null) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Equalizer needs Android audio effects. Start a song, then '
                  'open this panel again.',
                  style: AppTypography.body(),
                  textAlign: TextAlign.center,
                ),
              );
            }
            return _EqControls(data: data, service: widget.service);
          },
        ),
      ),
    );
  }
}

class _EqData {
  const _EqData({
    required this.params,
    required this.gains,
    required this.boost,
  });

  final AndroidEqualizerParameters params;
  final List<double> gains;
  final double boost;
}

class _EqControls extends StatefulWidget {
  const _EqControls({required this.data, required this.service});
  final _EqData data;
  final EqualizerService service;

  @override
  State<_EqControls> createState() => _EqControlsState();
}

class _EqControlsState extends State<_EqControls> {
  late List<double> _gains;
  late double _boost;
  late bool _enabled;

  @override
  void initState() {
    super.initState();
    _gains = List<double>.from(widget.data.gains);
    _boost = widget.data.boost.clamp(-10, 10).toDouble();
    _enabled = widget.service.equalizerEnabled;
    // Persist the current curve; enabling is an explicit toggle so a user who
    // turned the EQ off is not surprised by sound returning mid-session.
    widget.service.saveEqualizer(gains: _gains, boostDb: _boost);
  }

  double _curveAt(List<double> curve, double t) {
    final pos = t * (curve.length - 1);
    final lo = pos.floor();
    final hi = pos.ceil();
    if (lo >= curve.length) return curve.last;
    if (lo == hi) return curve[lo];
    return curve[lo] + (curve[hi] - curve[lo]) * (pos - lo);
  }

  Future<void> _applyPreset(_EqPreset preset) async {
    final params = _params;
    final next = <double>[];
    for (var i = 0; i < _gains.length; i++) {
      final t = _gains.length == 1 ? 0.0 : i / (_gains.length - 1);
      final gain = _curveAt(preset.curve, t)
          .clamp(params.minDecibels, params.maxDecibels)
          .toDouble();
      next.add(gain);
      await params.bands[i].setGain(gain);
    }
    setState(() => _gains = next);
    await widget.service.saveEqualizer(gains: next, boostDb: _boost);
  }

  String _label(double hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(1)}k' : '${hz.round()}Hz';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final params = _params;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(PhosphorIconsBold.equalizer, size: 18, color: colors.accent),
            const SizedBox(width: 8),
            Text('EQUALIZER',
                style: AppTypography.label(color: colors.textPrimary)),
            const Spacer(),
            PixelButton.label(
              label: _enabled ? 'ON' : 'OFF',
              selected: _enabled,
              color: _enabled ? colors.cardElevated : colors.card,
              borderColor: _enabled ? colors.accent : colors.border,
              textColor: _enabled ? colors.accent : colors.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onTap: () async {
                await widget.service.setEqualizerEnabled(!_enabled);
                if (!mounted) return;
                setState(() => _enabled = !_enabled);
              },
            ),
            const SizedBox(width: 6),
            PixelButton.label(
              label: 'CLOSE',
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 34,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, i) {
              final preset = _presets[i];
              return PixelButton.label(
                label: preset.name.toUpperCase(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                onTap: () => _applyPreset(preset),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: colors.accent,
            inactiveTrackColor: colors.border,
            thumbColor: colors.accent,
            overlayColor: colors.accent.withValues(alpha: 0.16),
            valueIndicatorColor: colors.accent,
          ),
          child: Column(
            children: [
              for (var i = 0; i < _gains.length; i++)
                _EqSlider(
                  label: _label(params.bands[i].centerFrequency),
                  value: _gains[i],
                  min: params.minDecibels,
                  max: params.maxDecibels,
                  onChanged: (v) {
                    setState(() => _gains[i] = v);
                    params.bands[i].setGain(v);
                  },
                  onDone: () => widget.service.saveEqualizer(
                    gains: _gains,
                    boostDb: _boost,
                  ),
                ),
              _EqSlider(
                label: 'BOOST',
                value: _boost,
                min: -10,
                max: 10,
                onChanged: (v) {
                  setState(() => _boost = v);
                  widget.service.loudnessEnhancer?.setTargetGain(v);
                },
                onDone: () => widget.service.saveEqualizer(
                  gains: _gains,
                  boostDb: _boost,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  AndroidEqualizerParameters get _params => widget.data.params;
}

class _EqSlider extends StatelessWidget {
  const _EqSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onDone,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 46,
          child: Text(label, style: AppTypography.caption()),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: ((max - min) * 2).round(),
            label: '${value.toStringAsFixed(1)} dB',
            onChanged: onChanged,
            onChangeEnd: (_) => onDone(),
          ),
        ),
      ],
    );
  }
}

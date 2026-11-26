import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Pixel-style blocky equalizer bars in accent colors.
///
/// Animates while [active] is true. Pausing eases the bars down to rest over
/// [settleDuration] instead of snapping, and resuming eases them back up, so
/// the player never feels like it jumps.
class EqualizerBars extends StatefulWidget {
  const EqualizerBars({
    super.key,
    this.active = true,
    this.barCount = 5,
    this.width = 28,
    this.height = 20,
    this.gap = 2,
    this.colors,
  });

  final bool active;
  final int barCount;
  final double width;
  final double height;
  final double gap;
  final List<Color>? colors;

  static const settleDuration = Duration(milliseconds: 450);

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars>
    with TickerProviderStateMixin {
  late final AnimationController _phase;
  late final AnimationController _settle;
  late final Animation<double> _activity;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _settle = AnimationController(
      vsync: this,
      duration: EqualizerBars.settleDuration,
      value: widget.active ? 1 : 0,
    );
    _activity = CurvedAnimation(
      parent: _settle,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    if (widget.active) _phase.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant EqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      if (!_phase.isAnimating) _phase.repeat(reverse: true);
      _settle.forward();
    } else {
      _settle.reverse().whenComplete(() {
        // Stop the phase only after the bars have actually reached rest. If
        // playback resumed mid-settle, `widget.active` keeps them running.
        if (mounted && !widget.active) _phase.stop();
      });
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.colors ??
        [
          context.colors.cyan,
          context.colors.purple,
          context.colors.green,
          context.colors.yellow,
          context.colors.red,
        ];
    return RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: Listenable.merge([_phase, _settle]),
          builder: (context, _) {
            return CustomPaint(
              painter: _BarsPainter(
                t: _phase.value,
                strength: _activity.value,
                barCount: widget.barCount,
                gap: widget.gap,
                colors: palette,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.t,
    required this.strength,
    required this.barCount,
    required this.gap,
    required this.colors,
  });

  final double t;
  final double strength;
  final int barCount;
  final double gap;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final totalGap = gap * (barCount - 1);
    final barW = ((size.width - totalGap) / barCount).clamp(2.0, size.width);
    const step = 3.0; // blocky "pixel" steps
    const rest = 0.18;

    for (var i = 0; i < barCount; i++) {
      final phase = (t * 2 * math.pi) + i * 1.3;
      final wave = (math.sin(phase) + 1) / 2; // 0..1
      final wave2 = (math.sin(phase * 1.7 + 0.8) + 1) / 2;
      final moving = 0.25 + 0.75 * (0.6 * wave + 0.4 * wave2);
      // Blend the moving wave into the resting height. `strength` is animated,
      // so pausing glides down instead of cutting to a flat line.
      final raw = rest + (moving - rest) * strength;
      final stepped = (raw * (size.height / step)).round() * step;
      final h = stepped.clamp(step, size.height);
      final x = i * (barW + gap);
      final y = size.height - h;
      final rect = Rect.fromLTWH(x, y, barW, h);
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.fill;
      canvas.drawRect(rect, paint);
      // pixel highlight cap
      canvas.drawRect(
        Rect.fromLTWH(x, y, barW, step.clamp(1.0, h)),
        Paint()..color = Colors.white.withValues(alpha: 0.18),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) {
    return old.t != t ||
        old.strength != strength ||
        old.barCount != barCount ||
        old.gap != gap;
  }
}

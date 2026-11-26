import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_style.dart';

/// A quiet animated skeleton used while a provider is still loading.
///
/// It uses the current theme colors and repeats slowly so loading feels alive
/// without pulling attention away from the content that is about to appear.
class ShimmerBlock extends StatefulWidget {
  const ShimmerBlock({
    super.key,
    this.width,
    this.height = 16,
    this.radius = 6,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<ShimmerBlock> createState() => _ShimmerBlockState();
}

class _ShimmerBlockState extends State<ShimmerBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = context.style;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final shift = (_controller.value * 2 - 1).clamp(-1.0, 1.0);
          return Container(
            width: widget.width ?? double.infinity,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(style.radius(widget.radius)),
              border: Border.all(color: colors.border, width: 1.5),
              gradient: LinearGradient(
                begin: Alignment(shift, 0),
                end: Alignment(shift + 0.8, 0),
                colors: [
                  colors.card,
                  colors.cardElevated,
                  colors.card,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A short column of skeleton rows, for list loading states.
class ShimmerList extends StatelessWidget {
  const ShimmerList({super.key, this.rows = 4, this.art = true});

  final int rows;
  final bool art;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (var i = 0; i < rows; i++) ...[
            Row(
              children: [
                if (art) ...[
                  const ShimmerBlock(width: 48, height: 48, radius: 8),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShimmerBlock(width: 120 + (i % 3) * 40.0, height: 12),
                      const SizedBox(height: 8),
                      ShimmerBlock(width: 80 + (i % 2) * 50.0, height: 10),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}

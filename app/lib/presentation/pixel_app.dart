import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core.dart';
import 'app_router.dart';
import 'providers/app_providers.dart';

class PixelApp extends ConsumerWidget {
  const PixelApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeControllerProvider);
    final router = appRouter;
    return MaterialApp.router(
      title: 'Music Lab — Pixel',
      debugShowCheckedModeBanner: false,
      theme:
          AppTheme.build(palette: theme.preset.palette, accent: theme.accent),
      routerConfig: router,
      // Phones often apply a large system font scale. The dense pixel layout
      // uses fixed-size rows, so cap the scale to keep it aligned on both a
      // phone and a wide monitor.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final factor = (mq.textScaler.scale(16) / 16).clamp(1.0, 1.15);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(factor)),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

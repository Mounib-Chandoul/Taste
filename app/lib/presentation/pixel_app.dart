import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core.dart';
import 'app_router.dart';
import 'providers/app_providers.dart';

class PixelApp extends ConsumerStatefulWidget {
  const PixelApp({super.key});

  @override
  ConsumerState<PixelApp> createState() => _PixelAppState();
}

class _PixelAppState extends ConsumerState<PixelApp> {
  @override
  void initState() {
    super.initState();
    // Mirror auth into a ValueListenable so GoRouter can redirect on login,
    // 401 logout and guest entry without rebuilding the whole MaterialApp.
    routerAuth.value = ref.read(pixelAuthProvider);
    ref.listen(pixelAuthProvider, (_, signedIn) {
      if (signedIn != routerAuth.value) routerAuth.value = signedIn;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeControllerProvider);
    final router = appRouter;
    return MaterialApp.router(
      title: 'Music Lab — Pixel',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(theme),
      routerConfig: router,
      // The user's text-size setting multiplies the system scale. Applying it
      // through MediaQuery scales every Text in the app, including the many
      // fixed-size pixel labels, without touching a single screen.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final system = mq.textScaler.scale(16) / 16;
        final factor = (system * theme.textScale).clamp(0.75, 1.6);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(factor)),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

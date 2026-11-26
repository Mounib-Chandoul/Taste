import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:permission_handler/permission_handler.dart';

import 'presentation/pixel_app.dart';
import 'presentation/providers/app_providers.dart';

/// Entry point for the "Rice Desktop / Tokyo Night Pixel" front end.
///
/// This is now the default app (see [lib/main.dart]). It uses Riverpod,
/// go_router, the custom design system, and a repository/service layer that
/// can switch between mock data and the real Music Lab backend.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Restore appearance before the background service is configured so the
  // media notification uses the user's accent, not the default pixel blue.
  // The same state seeds the provider below, so the first frame matches too.
  final initialTheme = await ThemeController.restore();

  // Android 13+ requires runtime consent before a media notification can be
  // posted. Without it the background service starts but the controls never
  // appear in the shade. Ask once here; a first-play nudge covers denials.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      final status = await Permission.notification.status;
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.provisional) {
        await Permission.notification.request();
      }
    } catch (_) {}
  }

  // Background audio notification/control on Android. Web/desktop have no
  // media notification service, so failures here are safe to ignore.
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: "com.salty.musiclab.audio",
      androidNotificationChannelName: "Music Lab",
      androidNotificationChannelDescription:
          'Play and control Music Lab from the notification shade.',
      notificationColor: initialTheme.colors.accent,
      androidNotificationIcon: 'drawable/ic_stat_musiclab',
      androidNotificationOngoing: true,
      androidShowNotificationBadge: true,
      // Keep the shade widget visible while paused so playback can be resumed
      // after leaving the app; stopping foreground on pause removes it.
      androidStopForegroundOnPause: false,
      artDownscaleWidth: 256,
      artDownscaleHeight: 256,
      preloadArtwork: true,
    );
  } catch (e) {
    // Do not swallow this silently: if AudioService fails to configure,
    // just_audio_background's late `audioHandler` stays uninitialized and
    // every play attempt fails with LateInitializationError.
    debugPrint('JustAudioBackground.init failed: $e');
  }

  runApp(
    ProviderScope(
      overrides: [
        themeControllerProvider.overrideWith(
          () => ThemeController(initialTheme),
        ),
      ],
      child: const PixelApp(),
    ),
  );
}

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme/app_colors.dart';
import 'presentation/pixel_app.dart';
import 'presentation/providers/app_providers.dart';

/// Entry point for the "Rice Desktop / Tokyo Night Pixel" front end.
///
/// This is now the default app (see [lib/main.dart]). It uses Riverpod,
/// go_router, the custom design system, and a repository/service layer that
/// can switch between mock data and the real Music Lab backend.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Android 13+ requires runtime consent before a media notification can be
  // posted. Without it the background service starts but the controls never
  // appear in the shade.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Permission.notification.request();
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
      notificationColor: AppColors.defaultAccent,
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

  // Restore appearance before the first frame so the dark palette never
  // flashes the default; provider overrides seed the controller.
  ThemeState initialTheme = const ThemeState(
    preset: ThemePreset.tokyo,
    accent: AppColors.defaultAccent,
  );
  try {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(ThemeController.presetKey);
    final preset = ThemePreset.values.firstWhere(
      (p) => p.name == name,
      orElse: () => ThemePreset.tokyo,
    );
    final savedAccent = prefs.getInt(ThemeController.accentKey);
    initialTheme = ThemeState(
      preset: preset,
      accent: savedAccent == null ? preset.palette.accent : Color(savedAccent),
    );
  } catch (_) {}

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

# Music Lab — Flutter client

Pixel-styled client for the Music Lab server. Runs on web, Android and desktop;
talks to the FastAPI backend over your LAN and caches the library locally.

## Highlights

- Responsive Pixel UI: bottom navigation on phones, compact rail on landscape
  phones, and a full navigation rail on wide screens.
- Six persisted dark palettes (Tokyo Night, Midnight, Dracula, Nord, Gruvbox,
  Matrix) with ten accent colors; themes apply live from Settings.
- Library browsing with four display modes (grid, list, compact, cards), shared
  sorting and filtering, richer list/artist detail cards, and lazy rendering.
- On-device MediaStore library, finished-download playback, and authenticated
  server streaming from one player.
- Native Android equalizer with presets, per-band gain, loudness boost and a
  saved on/off state; playback speed lives in Settings.
- Sleep timer with a saved deadline: it keeps counting across app/device restarts
  and an Android alarm pauses playback even when the app is closed.
- Playlists with add/remove/reorder, shuffle and repeat.
- Queue-first Now Playing screen with a live spectrum monitor, elapsed/remaining
  time tiles and a live clock. No cover photos or spinning artwork.
- Background playback with a persistent Android notification-shade media
  controller (play/pause, skip, reopen) and lock-screen controls.
- Full-file offline downloads on Android; offline copies take priority over network.
- Wi-Fi-only auto-download: pick playlists in Settings or on a playlist page;
  new tracks are cached automatically when the app opens on Wi-Fi.
- Session restore, 401 handling and logout. Blank Server field = demo/mock mode.

## Setup

```powershell
cd app
flutter pub get
flutter run                   # server must be running
flutter build web --release   # output in build/web
flutter build apk             # output in build/app/outputs/flutter-apk
```

On first launch, enter `http://<pc-ip>:4533` and the credentials from
`server/.env`. For phone testing over plain HTTP, the Android manifest already
enables cleartext traffic and the required foreground-service permissions.

## Notes

- `lib/main.dart` starts the Pixel app (`lib/pixel_main.dart`). The older
  Provider-based UI is preserved at `lib/legacy_main.dart`.
- `third_party/phosphor_flutter` is a patched local copy: upstream 2.1.0 subclasses
  `IconData`, which became final in Flutter 3.50. `pubspec.yaml` overrides the
  dependency with this copy.
- Fonts (Silkscreen, JetBrains Mono) are bundled — no runtime font downloads.
- Android 13+ needs Notification permission for the shade controller. Settings
  has a **Media controls** card that checks the permission and opens Android's
  notification settings if it was denied.
- Audio is streamed as the original file format. Web playback requires a server
  that accepts `?token=` on media URLs; the app sends both that and the bearer header.
- Auto-download runs on a best-effort Wi-Fi check (active network interface names)
  and skips anything already cached. It is sequential and runs when the app is
  open; it is not a background sync service.
- The sleep timer stores its deadline in SharedPreferences; a native
  `AlarmManager` alarm restores after boot and pauses media via a media key at
  the deadline. Exact alarms fall back to inexact when permission is unavailable.

## Checks

```powershell
flutter test
flutter analyze --no-fatal-infos
flutter build web --release
```

See the [root README](../README.md) for server setup and [music tagging tips](../server/MUSIC_SETUP.md).

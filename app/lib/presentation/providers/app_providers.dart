import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, immutable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/models.dart';
import '../../data/repositories/backend_music_repository.dart';
import '../../data/repositories/mock_music_repository.dart';
import '../../data/repositories/music_repository.dart';
import '../../data/services/auto_download_service.dart';
import '../../data/services/download_service.dart';
import '../../data/services/local_music_service.dart';
import '../../data/services/sleep_alarm_service.dart';
import '../../domain/audio/audio_player_service.dart';
import '../../domain/audio/equalizer_service.dart';
import '../../domain/audio/just_audio_player_service.dart';
import '../../domain/audio/playback_source.dart';
import '../../store.dart';

class BackendSession {
  const BackendSession({
    required this.api,
    required this.repository,
    required this.username,
    required this.account,
  });
  final ServerApi api;
  final BackendMusicRepository repository;
  final String username;
  final ServerAccount account;

  BackendSession copyWith({ServerAccount? account}) => BackendSession(
        api: api,
        repository: repository,
        username: username,
        account: account ?? this.account,
      );
}

/// Real backend session (null = mock/offline demo mode).
final backendSessionProvider = StateProvider<BackendSession?>((ref) => null);

/// True only for an active admin account. Gates the user-management screen.
final isAdminProvider = Provider<bool>((ref) {
  return ref.watch(backendSessionProvider)?.account.isAdmin ?? false;
});

/// Platform cache for `/api/library` and the offline manifest.
final libraryStoreProvider = Provider<Store>((ref) => createStore());

/// Offline download manager. Null in demo mode (no server to download from).
final downloadServiceProvider = Provider<DownloadService?>((ref) {
  final session = ref.watch(backendSessionProvider);
  if (session == null) return null;
  return DownloadService(session.api, ref.watch(libraryStoreProvider));
});

/// Finished offline downloads, mapped for the Library screen.
final downloadsProvider = FutureProvider<List<DownloadedTrack>>((ref) async {
  final service = ref.watch(downloadServiceProvider);
  if (service == null) return const [];
  final items = await service.load();
  return items.values.toList()
    ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
});

/// Uses [BackendMusicRepository] when a backend session is active, else mock.
final musicRepositoryProvider = Provider<MusicRepository>((ref) {
  final session = ref.watch(backendSessionProvider);
  return session?.repository ?? const MockMusicRepository();
});

/// Reads the phone's own downloaded music. A backend session is NOT required
/// for this — see the "On this device" tab in the Library.
final localMusicServiceProvider = Provider<LocalMusicService>((ref) {
  return LocalMusicService();
});

final localSongsProvider = FutureProvider<List<LocalSong>>((ref) async {
  final service = ref.watch(localMusicServiceProvider);
  return service.loadSongs();
});

/// Cached embedded cover for one MediaStore song, used by the grid and the
/// Android notification.
final localArtworkProvider = FutureProvider.family<Uri?, int>((ref, mediaId) {
  return ref.watch(localMusicServiceProvider).artworkUri(mediaId);
});

/// Device songs mapped onto the same [Track] model the player already uses.
final localTracksProvider = Provider<List<Track>>((ref) {
  final songs =
      ref.watch(localSongsProvider).asData?.value ?? const <LocalSong>[];
  return songs.map((s) => s.toTrack()).toList(growable: false);
});

/// One real player for both server streams and on-device files.
///
/// Resolution order: local file from this phone -> finished offline download
/// -> authenticated server stream. In demo mode (no server) local files still
/// play; server-only demo tracks are simply unavailable.
final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final session = ref.watch(backendSessionProvider);
  final service = JustAudioPlayerService(
    sourceResolver: (track) async {
      // 1. Music already on the phone.
      if (track.id.startsWith('local:')) {
        final songs = ref.read(localSongsProvider).asData?.value ?? const [];
        for (final song in songs) {
          if (song.pixelId != track.id) continue;
          final artUri = await ref
              .read(localMusicServiceProvider)
              .artworkUri(song.mediaId);
          final contentUri = Uri.tryParse(song.uri ?? '');
          final useContentUri = contentUri?.scheme == 'content';
          return PlaybackSource(
            uri: useContentUri ? contentUri! : Uri.file(song.path),
            // filePath wins inside the player. Leave it unset for MediaStore
            // content URIs, which Android 11+ can read but raw paths cannot.
            filePath: useContentUri ? null : song.path,
            artUri: artUri,
            title: song.title,
            artist: song.artist,
            album: song.album,
            duration: track.duration,
          );
        }
        return null;
      }

      if (session == null) return null;

      // 2. A finished offline download always wins over the network stream.
      final downloads = ref.read(downloadServiceProvider);
      final realId = session.repository.realIdForPixelTrack(track.id);
      if (downloads != null && realId != null) {
        try {
          final localPath = await downloads.localPath(realId);
          if (localPath != null) {
            return PlaybackSource(
              uri: Uri.file(localPath),
              filePath: localPath,
              artUri: Uri.tryParse(
                session.repository.coverUrlForPixelTrack(track.id),
              ),
              title: track.title,
              artist: track.artist,
              album: track.album,
              duration: track.duration,
            );
          }
        } catch (_) {}
      }
      return session.repository.playbackSourceForPixelTrack(track.id);
    },
  );
  ref.onDispose(() => service.dispose());
  return service;
});

final audioSnapshotProvider = StreamProvider<AudioPlayerSnapshot>((ref) {
  final audio = ref.watch(audioPlayerServiceProvider);
  return audio.stream;
});

/// Android 13+ hides the media notification until the user grants POST_NOTIFICATIONS.
/// Settings uses this to explain why the shade controls may be missing.
final mediaNotificationPermissionProvider =
    FutureProvider<PermissionStatus>((ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return PermissionStatus.granted;
  }
  return Permission.notification.status;
});

/// Wi-Fi-only offline sync for playlists selected in Settings or on a
/// playlist's detail page. Null when there is no server/download manager.
final autoDownloadServiceProvider = Provider<AutoDownloadService?>((ref) {
  final session = ref.watch(backendSessionProvider);
  final downloads = ref.watch(downloadServiceProvider);
  if (session == null || downloads == null) return null;
  return AutoDownloadService(
    downloads: downloads,
    repository: session.repository,
  );
});

/// Persisted set of playlist IDs with auto-download enabled.
final autoDownloadPlaylistsProvider =
    NotifierProvider<AutoDownloadPlaylistsController, Set<String>>(
        AutoDownloadPlaylistsController.new);

class AutoDownloadPlaylistsController extends Notifier<Set<String>> {
  late Future<void> _ready;

  @override
  Set<String> build() {
    _ready = _load();
    return const <String>{};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved =
          prefs.getStringList(AutoDownloadService.enabledPlaylistsKey) ??
              const <String>[];
      state = Set<String>.unmodifiable(saved.toSet());
    } catch (_) {}
  }

  Future<void> setEnabled(String playlistId, bool enabled) async {
    await _ready;
    final next = Set<String>.from(state);
    if (enabled) {
      next.add(playlistId);
    } else {
      next.remove(playlistId);
    }
    state = Set<String>.unmodifiable(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          AutoDownloadService.enabledPlaylistsKey, next.toList());
    } catch (_) {}
  }
}

final sleepAlarmServiceProvider = Provider<SleepAlarmService>((ref) {
  return SleepAlarmService();
});

@immutable
class SleepTimerState {
  const SleepTimerState({
    this.deadline,
    this.remainingSeconds = 0,
    this.durationMinutes,
  });

  final DateTime? deadline;
  final int remainingSeconds;

  /// Original length picked by the user, kept so Settings can highlight it.
  final int? durationMinutes;

  bool get active => deadline != null;
}

/// Restores the saved deadline on startup, counts down while the app is open,
/// and asks Android to pause media at the deadline even if Flutter is closed.
final sleepTimerControllerProvider =
    NotifierProvider<SleepTimerController, SleepTimerState>(
        SleepTimerController.new);

class SleepTimerController extends Notifier<SleepTimerState> {
  Timer? _tick;
  late Future<void> _ready;

  @override
  SleepTimerState build() {
    _ready = _restore();
    ref.onDispose(() => _tick?.cancel());
    return const SleepTimerState();
  }

  Future<void> _restore() async {
    final deadline = await ref.read(sleepAlarmServiceProvider).loadDeadline();
    if (deadline == null) return;
    if (!deadline.isAfter(DateTime.now())) {
      await _clearAndCancel();
      return;
    }
    final secondsLeft = deadline.difference(DateTime.now()).inSeconds;
    _arm(deadline, (secondsLeft / 60).ceil());
  }

  void _arm(DateTime deadline, int minutes) {
    _tick?.cancel();
    state = SleepTimerState(
      deadline: deadline,
      remainingSeconds: deadline.difference(DateTime.now()).inSeconds,
      durationMinutes: minutes,
    );
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = deadline.difference(DateTime.now()).inSeconds;
      if (left <= 0) {
        _tick?.cancel();
        state = const SleepTimerState();
        ref.read(audioPlayerServiceProvider).pause();
        unawaited(ref.read(sleepAlarmServiceProvider).cancel());
        return;
      }
      state = SleepTimerState(
        deadline: deadline,
        remainingSeconds: left,
        durationMinutes: minutes,
      );
    });
  }

  Future<void> _clearAndCancel() async {
    _tick?.cancel();
    state = const SleepTimerState();
    await ref.read(sleepAlarmServiceProvider).cancel();
  }

  Future<void> schedule(Duration duration) async {
    await _ready;
    final deadline = DateTime.now().add(duration);
    await ref.read(sleepAlarmServiceProvider).schedule(deadline);
    _arm(deadline, duration.inMinutes);
  }

  Future<void> cancel() async {
    await _ready;
    await _clearAndCancel();
  }
}

/// Saved native EQ curve, used by the Settings summary panel.
final equalizerSettingsProvider = FutureProvider<EqualizerSettings?>((ref) {
  final audio = ref.watch(audioPlayerServiceProvider);
  final EqualizerService? eq =
      audio is EqualizerService ? audio as EqualizerService : null;
  if (eq == null) return null;
  return eq.loadEqualizer();
});

final currentUserProvider = FutureProvider<UserProfile>((ref) {
  return ref.watch(musicRepositoryProvider).getCurrentUser();
});

final artistsProvider = FutureProvider<List<Artist>>((ref) {
  return ref.watch(musicRepositoryProvider).getArtists();
});

final tracksProvider = FutureProvider<List<Track>>((ref) {
  return ref.watch(musicRepositoryProvider).getTracks();
});

final playlistsProvider = FutureProvider<List<Playlist>>((ref) {
  return ref.watch(musicRepositoryProvider).getPlaylists();
});

final recentlyPlayedProvider = FutureProvider<List<Track>>((ref) {
  return ref.watch(musicRepositoryProvider).getRecentlyPlayed();
});

final madeForYouProvider = FutureProvider<List<Playlist>>((ref) {
  return ref.watch(musicRepositoryProvider).getMadeForYou();
});

/// Debounced ranked search. Backend sessions use `/api/search` (FTS5 trigram
/// + BM25); demo mode filters the bundled mock catalogue locally.
final searchResultsProvider =
    FutureProvider.family<LibrarySearchResults, String>((ref, query) async {
  final q = query.trim();
  if (q.isEmpty) return LibrarySearchResults.empty;
  final repo = ref.watch(musicRepositoryProvider);
  var cancelled = false;
  ref.onDispose(() => cancelled = true);
  await Future<void>.delayed(const Duration(milliseconds: 180));
  if (cancelled) return LibrarySearchResults.empty;
  return repo.search(q);
});

/// Genres actually present in the connected library (empty in demo mode
/// unless the mock repository supplies them).
final genresProvider = FutureProvider<List<String>>((ref) async {
  return ref.watch(musicRepositoryProvider).genres();
});

/// A server-side random mix, used by the Home screen.
final randomTracksProvider =
    FutureProvider.family<List<Track>, int>((ref, limit) async {
  return ref.watch(musicRepositoryProvider).randomTracks(limit: limit);
});

/// Persisted appearance state: one complete palette plus an accent on top.
class ThemeState {
  const ThemeState({required this.preset, required this.accent});

  final ThemePreset preset;
  final Color accent;
}

/// Owns theme changes and writes them through to SharedPreferences so the
/// choice survives a restart. [main] seeds it with the saved values.
class ThemeController extends Notifier<ThemeState> {
  ThemeController([this._initial]);

  static const presetKey = 'musiclab.theme.preset';
  static const accentKey = 'musiclab.theme.accent';

  final ThemeState? _initial;

  @override
  ThemeState build() =>
      _initial ??
      ThemeState(preset: ThemePreset.tokyo, accent: AppColors.dark.cyan);

  Future<void> setPreset(ThemePreset preset) async {
    state = ThemeState(preset: preset, accent: preset.palette.accent);
    await _persist();
  }

  Future<void> setAccent(Color accent) async {
    state = ThemeState(preset: state.preset, accent: accent);
    await _persist();
  }

  Future<void> reset() => setPreset(ThemePreset.tokyo);

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(presetKey, state.preset.name);
      await prefs.setInt(accentKey, state.accent.toARGB32());
    } catch (_) {
      //Appearance still applies live when preferences are unavailable.
    }
  }
}

final themeControllerProvider =
    NotifierProvider<ThemeController, ThemeState>(() => ThemeController());

/// Convenience for widgets that only care about the active accent.
final accentColorProvider = Provider<Color>((ref) {
  return ref.watch(themeControllerProvider).accent;
});

/// Shell tab index (Home/Search/Library/Settings in full app; Home-focused now).
final shellTabProvider = StateProvider<int>((ref) => 0);

/// Search screen query (terminal input).
final searchQueryProvider = StateProvider<String>((ref) => '');

/// Mock auth state for the Pixel UI flow (splash/login -> shell).
final pixelAuthProvider = StateProvider<bool>((ref) => false);

/// Mock signed-in display name.
final pixelUsernameProvider = StateProvider<String>((ref) => 'listener');

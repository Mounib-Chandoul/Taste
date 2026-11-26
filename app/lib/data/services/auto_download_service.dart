import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../repositories/music_repository.dart';
import 'connectivity/stub.dart' if (dart.library.io) 'connectivity/io.dart';
import 'download_service.dart';

/// Keeps selected server playlists available offline, but only on Wi-Fi.
///
/// This is intentionally simple and sequential: it is for a personal library,
/// not a background download manager with parallel workers. Already-cached
/// tracks are skipped, and a failed file never removes an existing download.
class AutoDownloadService {
  AutoDownloadService({
    required this.downloads,
    required this.repository,
  });

  static const enabledPlaylistsKey = 'musiclab.autodownload.playlists';

  final DownloadService downloads;
  final MusicRepository repository;

  bool _running = false;

  Future<Set<String>> enabledPlaylists() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(enabledPlaylistsKey) ?? const <String>[])
          .toSet();
    } catch (_) {
      return const <String>{};
    }
  }

  Future<AutoDownloadResult> run() async {
    if (_running) {
      return const AutoDownloadResult(
          message: 'Auto-download is already running.');
    }
    if (!downloads.supportsDownloads) {
      return const AutoDownloadResult(
          message: 'Downloads are not supported here.');
    }

    _running = true;
    try {
      if (!await hasWifiConnection()) {
        return const AutoDownloadResult(
          message: 'Skipped: waiting for Wi-Fi.',
        );
      }

      final enabled = await enabledPlaylists();
      if (enabled.isEmpty) {
        return const AutoDownloadResult(
          message: 'Select playlists in Settings to auto-download.',
        );
      }

      final playlists = await repository.getPlaylists();
      final tracks = await repository.getTracks();
      final byId = <String, Track>{for (final t in tracks) t.id: t};

      var found = 0;
      var downloaded = 0;
      var skipped = 0;
      var failed = 0;

      for (final playlist in playlists) {
        if (!enabled.contains(playlist.id)) continue;
        found++;
        for (final pixelId in playlist.trackIds) {
          final realId = int.tryParse(pixelId);
          final track = byId[pixelId];
          if (realId == null || track == null) continue;

          if (await downloads.isDownloaded(realId)) {
            skipped++;
            continue;
          }

          try {
            await downloads.download(
              trackId: realId,
              title: track.title,
              artist: track.artist,
              album: track.album,
              artUrl: track.albumArtUrl,
              duration: track.duration,
              ext: track.ext,
            );
            downloaded++;
          } catch (_) {
            failed++;
          }
        }
      }

      if (found == 0) {
        return const AutoDownloadResult(
          message: 'No saved playlists are available from the server.',
        );
      }

      return AutoDownloadResult(
        playlists: found,
        downloaded: downloaded,
        skipped: skipped,
        failed: failed,
      );
    } finally {
      _running = false;
    }
  }
}

class AutoDownloadResult {
  const AutoDownloadResult({
    this.playlists = 0,
    this.downloaded = 0,
    this.skipped = 0,
    this.failed = 0,
    this.message = '',
  });

  final int playlists;
  final int downloaded;
  final int skipped;
  final int failed;
  final String message;

  @override
  String toString() {
    if (message.isNotEmpty) return message;
    final parts = <String>[
      if (playlists > 0) '$playlists lists',
      '$downloaded downloaded',
      '$skipped already cached',
    ];
    if (failed > 0) parts.add('$failed failed');
    return parts.join(' · ');
  }
}

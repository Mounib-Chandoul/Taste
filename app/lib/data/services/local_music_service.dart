import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';

/// One audio file from the phone's own MediaStore library.
class LocalSong {
  const LocalSong({
    required this.mediaId,
    required this.path,
    this.uri,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.ext,
  });

  final int mediaId;
  final String path;

  /// MediaStore content URI. Preferred for playback on Android 11+ where a
  /// raw file path is not always readable by another app.
  final String? uri;

  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String ext;

  /// Namespace local IDs so they can never collide with server track IDs.
  String get pixelId => 'local:$mediaId';

  Track toTrack() => Track(
        id: pixelId,
        title: title,
        artist: artist,
        artistId: 'local-artist',
        album: album,
        albumArtUrl: '',
        duration: Duration(milliseconds: durationMs < 0 ? 0 : durationMs),
        ext: ext,
      );
}

/// Reads (and plays) music already downloaded on the device.
///
/// The server is optional here: this service talks straight to Android's
/// MediaStore via `on_audio_query`, so the app works as a normal offline
/// music player even when the PC is switched off.
class LocalMusicService {
  final OnAudioQuery _query = OnAudioQuery();
  final Map<int, Uri> _artUris = {};

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Requests storage/media access once. Returns true when songs may be read.
  Future<bool> ensurePermission() async {
    if (!supported) return false;
    try {
      if (await _query.permissionsStatus()) return true;
      return await _query.permissionsRequest();
    } catch (_) {
      return false;
    }
  }

  Future<List<LocalSong>> loadSongs() async {
    if (!supported) return const [];
    if (!await ensurePermission()) return const [];

    final rows = await _query.querySongs(
      sortType: SongSortType.TITLE,
      orderType: OrderType.ASC_OR_SMALLER,
    );
    final songs = <LocalSong>[];
    for (final row in rows) {
      final path = row.data;
      if (path.isEmpty) continue;
      // MediaStore can contain podcasts/ringtones with no duration.
      final duration = row.duration ?? 0;
      if (duration <= 0) continue;
      songs.add(
        LocalSong(
          mediaId: row.id,
          path: path,
          uri: row.uri,
          title: row.title.trim().isEmpty
              ? row.displayNameWOExt
              : row.title.trim(),
          artist: (row.artist ?? '').trim().isEmpty
              ? 'Unknown artist'
              : row.artist!.trim(),
          album: (row.album ?? '').trim().isEmpty
              ? 'Unknown album'
              : row.album!.trim(),
          durationMs: duration,
          ext: row.fileExtension,
        ),
      );
    }
    return songs;
  }

  /// Cached on-disk artwork URI for the Android media notification and the
  /// library grid. Returns null when this track has no embedded cover.
  Future<Uri?> artworkUri(int mediaId) async {
    final cached = _artUris[mediaId];
    if (cached != null) return cached;
    if (!supported) return null;

    try {
      final bytes = await _query.queryArtwork(
        mediaId,
        ArtworkType.AUDIO,
        format: ArtworkFormat.JPEG,
        size: 200,
      );
      if (bytes == null || bytes.isEmpty) return null;
      final dir = await getTemporaryDirectory();
      final artDir =
          Directory('${dir.path}${Platform.pathSeparator}musiclab_art');
      if (!await artDir.exists()) await artDir.create(recursive: true);
      final file = File('${artDir.path}${Platform.pathSeparator}$mediaId.jpg');
      await file.writeAsBytes(bytes, flush: false);
      final uri = Uri.file(file.path);
      _artUris[mediaId] = uri;
      return uri;
    } catch (_) {
      return null;
    }
  }
}

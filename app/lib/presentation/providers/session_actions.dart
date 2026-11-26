import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api.dart';
import '../../data/models/models.dart';
import '../../data/repositories/backend_music_repository.dart';
import '../app_router.dart';
import 'app_providers.dart';

const _serverKey = 'pixel_server';
const _tokenKey = 'pixel_token';
const _usernameKey = 'pixel_username';
const _accountKey = 'pixel_account';

/// The bearer token lives in the Android Keystore / iOS Keychain, never in a
/// plain SharedPreferences XML file. Desktop/web fall back to the plugin's
/// platform implementation; all failures degrade to a signed-out session.
const _secureStorage = FlutterSecureStorage(
  // v11 defaults to AES-GCM + RSA key wrapping in the Android keystore.
  aOptions: AndroidOptions(),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);

Future<String?> _readToken() async {
  try {
    final secure = await _secureStorage.read(key: _tokenKey);
    if (secure != null && secure.isNotEmpty) return secure;
    // One-time migration from the old plain-text preference.
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(_tokenKey);
    if (legacy != null && legacy.isNotEmpty) {
      await _secureStorage.write(key: _tokenKey, value: legacy);
      await prefs.remove(_tokenKey);
      return legacy;
    }
  } catch (_) {}
  return null;
}

Future<void> _writeToken(String token) async {
  if (token.isEmpty) return;
  try {
    await _secureStorage.write(key: _tokenKey, value: token);
  } catch (_) {}
}

Future<void> _deleteToken() async {
  try {
    await _secureStorage.delete(key: _tokenKey);
  } catch (_) {}
}

ServerAccount _fallbackAccount(String username) => ServerAccount(
      id: 0,
      username: username,
      role: 'user',
      isAdmin: false,
      active: true,
    );

String? _etagFrom(Map<String, dynamic>? library) {
  final version = library?['version'];
  if (version == null) return null;
  return version.toString();
}

Future<void> _clearPrefs() async {
  await _deleteToken();
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_serverKey);
    await prefs.remove(_tokenKey); // legacy location, if still present
    await prefs.remove(_usernameKey);
    await prefs.remove(_accountKey);
  } catch (_) {}
}

void _invalidateLibrary(WidgetRef ref) {
  ref.invalidate(currentUserProvider);
  ref.invalidate(artistsProvider);
  ref.invalidate(tracksProvider);
  ref.invalidate(playlistsProvider);
  ref.invalidate(recentlyPlayedProvider);
}

BackendSession _installSession(
  WidgetRef ref, {
  required ServerApi api,
  required String username,
  required ServerAccount account,
  required Map<String, dynamic> library,
  required List<Map<String, dynamic>> playlists,
}) {
  api.onUnauthorized = () => forceLogout(ref);
  final repository = BackendMusicRepository(
    api: api,
    library: library,
    username: username,
    playlists: playlists,
  );
  final session = BackendSession(
    api: api,
    repository: repository,
    username: username,
    account: account,
  );
  ref.read(backendSessionProvider.notifier).state = session;
  ref.read(pixelUsernameProvider.notifier).state = username;
  ref.read(pixelAuthProvider.notifier).state = true;
  _invalidateLibrary(ref);
  return session;
}

/// Loads the queue and position the user left on another device. It never
/// starts playback automatically; the user presses play when ready.
Future<void> _restorePlayback(WidgetRef ref) async {
  final session = ref.read(backendSessionProvider);
  if (session == null) return;
  try {
    final playback = await session.api.playback();
    final ids = (playback['queue'] as List<dynamic>? ?? [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toList();
    if (ids.isEmpty) return;
    // The cached library may predate tracks added on the other device. Refresh
    // once, otherwise a saved queue would silently lose those songs.
    if (ids.any((id) => session.repository.pixelTrackForRealId(id) == null)) {
      final fresh = await session.api.library();
      session.repository.updateLibrary(fresh);
      try {
        await ref.read(libraryStoreProvider).saveLibrary(fresh);
      } catch (_) {}
      _invalidateLibrary(ref);
    }
    final tracks = <Track>[];
    final originalPositions = <int>[];
    for (var i = 0; i < ids.length; i++) {
      final track = session.repository.pixelTrackForRealId(ids[i]);
      if (track == null) continue;
      tracks.add(track);
      originalPositions.add(i);
    }
    if (tracks.isEmpty) return;
    final savedIndex = (playback['index'] as num?)?.toInt() ?? 0;
    var restoredIndex = originalPositions.indexWhere((p) => p >= savedIndex);
    if (restoredIndex < 0) restoredIndex = tracks.length - 1;
    final position = Duration(
      milliseconds: (playback['position_ms'] as num?)?.toInt() ?? 0,
    );
    await ref.read(audioPlayerServiceProvider).restoreQueue(
          tracks,
          index: restoredIndex,
          position: position,
        );
  } catch (_) {}
}

/// Persists a freshly authenticated session and primes the offline cache.
Future<BackendSession> saveSession(
  WidgetRef ref, {
  required ServerApi api,
  required String username,
  required ServerAccount account,
  required Map<String, dynamic> library,
  required List<Map<String, dynamic>> playlists,
}) async {
  // Prime the scoped media token before any player/cover URL is built, so a
  // full account token never has to be placed in a query string.
  try {
    await api.ensureMediaToken();
  } catch (_) {}
  final session = _installSession(
    ref,
    api: api,
    username: username,
    account: account,
    library: library,
    playlists: playlists,
  );
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverKey, api.base);
    await _writeToken(api.token ?? '');
    await prefs.setString(_usernameKey, username);
    await prefs.setString(_accountKey, jsonEncode(account.toJson()));
  } catch (_) {}
  try {
    await ref.read(libraryStoreProvider).saveLibrary(library);
  } catch (_) {}
  unawaited(_restorePlayback(ref));
  return session;
}

/// Restores a saved session, validating the token with a conditional library
/// fetch. Falls back to the cached library when the LAN server is unreachable.
Future<BackendSession?> restoreSession(WidgetRef ref) async {
  final prefs = await SharedPreferences.getInstance();
  final server = prefs.getString(_serverKey);
  final token = await _readToken();
  final username = prefs.getString(_usernameKey) ?? 'listener';
  if (server == null || server.isEmpty || token == null || token.isEmpty) {
    return null;
  }

  var storedAccount = _fallbackAccount(username);
  final rawAccount = prefs.getString(_accountKey);
  if (rawAccount != null && rawAccount.isNotEmpty) {
    try {
      storedAccount = ServerAccount.fromJson(
        jsonDecode(rawAccount) as Map<String, dynamic>,
      );
    } catch (_) {}
  }

  final api = ServerApi(server)..token = token;
  api.onUnauthorized = () => forceLogout(ref);
  final store = ref.read(libraryStoreProvider);
  Map<String, dynamic>? cached;
  try {
    cached = await store.loadLibrary();
  } catch (_) {}

  try {
    final result = await api.libraryFetch(etag: _etagFrom(cached));
    final library = result.notModified ? cached : result.data;
    if (library == null) return null;

    List<Map<String, dynamic>> playlists = const [];
    try {
      playlists = await api.playlists();
    } catch (_) {}

    // Refresh the role in case an admin changed it while we were away.
    var account = storedAccount;
    try {
      account = await api.me();
      await prefs.setString(_accountKey, jsonEncode(account.toJson()));
    } catch (_) {}
    // Player/cover URLs need a fresh scoped token after every app start.
    await api.ensureMediaToken();

    await store.saveLibrary(library);
    final restored = _installSession(
      ref,
      api: api,
      username: username,
      account: account,
      library: library,
      playlists: playlists,
    );
    unawaited(_restorePlayback(ref));
    return restored;
  } on AuthException {
    await _clearPrefs();
    return null;
  } catch (_) {
    if (cached == null) return null;
    // Offline start: the cached library is still usable for browsing/playback.
    return _installSession(
      ref,
      api: api,
      username: username,
      account: storedAccount,
      library: cached,
      playlists: const [],
    );
  }
}

/// Revalidates the library in the background (304 is essentially free).
Future<void> syncLibrary(WidgetRef ref) async {
  final session = ref.read(backendSessionProvider);
  if (session == null) return;
  final store = ref.read(libraryStoreProvider);
  Map<String, dynamic>? cached;
  try {
    cached = await store.loadLibrary();
  } catch (_) {}
  try {
    final result = await session.api.libraryFetch(etag: _etagFrom(cached));
    // The scoped media token may have expired while the app was offline;
    // refresh it even when the library itself did not change (304).
    try {
      await session.api.ensureMediaToken();
    } catch (_) {}
    if (result.notModified || result.data == null) return;
    session.repository.updateLibrary(result.data!);
    await store.saveLibrary(result.data!);
    _invalidateLibrary(ref);
  } on AuthException {
    // onUnauthorized already cleared the session; nothing else to do.
  } catch (_) {}
}

/// Removes only the saved credentials, without touching in-memory state.
Future<void> clearPersistedSession() => _clearPrefs();

/// Drops the local session. Used by both explicit logout and 401 responses.
/// Several API calls can hit 401 at once, so this is idempotent.
bool _loggingOut = false;
Future<void> forceLogout(WidgetRef ref) async {
  if (_loggingOut) return;
  _loggingOut = true;
  try {
    await _clearPrefs();
    ref.read(backendSessionProvider.notifier).state = null;
    ref.read(pixelAuthProvider.notifier).state = false;
    ref.read(pixelUsernameProvider.notifier).state = 'listener';
    _invalidateLibrary(ref);
    appRouter.go('/login');
  } finally {
    _loggingOut = false;
  }
}

/// Explicit disconnect: revoke the token server-side before local cleanup.
Future<void> signOut(WidgetRef ref) async {
  final session = ref.read(backendSessionProvider);
  if (session != null) await session.api.logout();
  await forceLogout(ref);
}

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'data/models/models.dart';

/// Public account information returned by /api/login, /api/me and /api/users.
class ServerAccount {
  const ServerAccount({
    required this.id,
    required this.username,
    required this.role,
    required this.isAdmin,
    required this.active,
    this.createdAt,
    this.lastLoginAt,
  });

  factory ServerAccount.fromJson(Map<String, dynamic> json) {
    final role = (json['role'] as String?) ?? 'user';
    final isAdmin = json['is_admin'] as bool? ?? role == 'admin';
    return ServerAccount(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: (json['username'] as String?) ?? '',
      role: role,
      isAdmin: isAdmin,
      active: json['active'] as bool? ?? true,
      createdAt: (json['created_at'] as num?)?.toDouble(),
      lastLoginAt: (json['last_login_at'] as num?)?.toDouble(),
    );
  }

  final int id;
  final String username;
  final String role;
  final bool isAdmin;
  final bool active;
  final double? createdAt;
  final double? lastLoginAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'role': role,
        'is_admin': isAdmin,
        'active': active,
        'created_at': createdAt,
        'last_login_at': lastLoginAt,
      };
}

/// Thin HTTP client for the Music Lab server.
class ServerApi {
  ServerApi(String rawUrl) {
    var url = rawUrl.trim();
    if (url.isEmpty) throw ArgumentError("Server address is empty");
    if (!url.startsWith("http://") && !url.startsWith("https://")) {
      url = "http://$url";
    }
    while (url.endsWith("/")) {
      url = url.substring(0, url.length - 1);
    }
    base = url;
  }

  late final String base;
  String? token;

  /// Short-lived, media-only token used in player/cover URLs. Full account
  /// tokens must never appear in query strings (they end up in HTTP logs).
  String? mediaToken;
  int? _mediaTokenExpiresAt;

  /// Account the current token belongs to (null until login/me succeeds).
  ServerAccount? account;

  /// Called when any authenticated request returns 401, so the UI can drop
  /// the session and send the user back to login.
  void Function()? onUnauthorized;

  static const _timeout = Duration(seconds: 10);

  Map<String, String> get headers => {
        if (token != null) "Authorization": "Bearer $token",
      };

  Uri _uri(String path) => Uri.parse("$base$path");

  // ---------------------------------------------------------------- calls

  Future<String> login(String username, String password) async {
    final resp = await _client
        .post(
          _uri("/api/login"),
          headers: {"Content-Type": "application/json"},
          body: jsonEncode({"username": username, "password": password}),
        )
        .timeout(_timeout);
    final body = _decode(resp);
    if (resp.statusCode == 401) {
      throw AuthException("Wrong username or password");
    }
    if (resp.statusCode != 200) {
      throw ServerException("Login failed (${resp.statusCode})");
    }
    final t = body["token"] as String?;
    if (t == null) throw ServerException("Server did not return a token");
    token = t;
    final rawUser = body["user"];
    account = rawUser is Map
        ? ServerAccount.fromJson(rawUser.cast<String, dynamic>())
        : ServerAccount.fromJson(body);
    await refreshMediaToken();
    return t;
  }

  /// Fetches a scoped token for stream/download/cover URLs. Old servers without
  /// this endpoint simply fall back to the full token in those URLs.
  Future<void> refreshMediaToken() async {
    final resp = await _client
        .get(_uri('/api/media-token'), headers: headers)
        .timeout(_timeout);
    if (resp.statusCode != 200) return;
    final body = _decode(resp);
    final issued = body['token'] as String?;
    if (issued == null || issued.isEmpty) return;
    mediaToken = issued;
    final ttl = (body['expires_in'] as num?)?.toInt() ?? 7 * 86400;
    _mediaTokenExpiresAt = DateTime.now().millisecondsSinceEpoch + ttl * 1000;
  }

  Future<void> ensureMediaToken() async {
    final expiry = _mediaTokenExpiresAt;
    if (mediaToken != null &&
        expiry != null &&
        DateTime.now().millisecondsSinceEpoch < expiry - 60000) {
      return;
    }
    try {
      await refreshMediaToken();
    } catch (_) {
      // Offline or older server; URLs keep working with the account token.
    }
  }

  Future<void> logout() async {
    final current = token;
    if (current == null || current.isEmpty) return;
    try {
      await _client.post(
        _uri('/api/logout'),
        headers: {'Authorization': 'Bearer $current'},
      ).timeout(_timeout);
    } catch (_) {
      // A revoked/expired token cannot be revoked again; local cleanup still
      // needs to happen, so callers should not fail on a network error here.
    }
  }

  // ---------------------------------------------------------------- users

  /// Refreshes the signed-in account (also picks up role changes made by an admin).
  Future<ServerAccount> me() async {
    final resp =
        await _client.get(_uri('/api/me'), headers: headers).timeout(_timeout);
    _guard(resp);
    account = ServerAccount.fromJson(_decode(resp));
    return account!;
  }

  Future<void> changePassword(String current, String next) async {
    final resp = await _client
        .post(
          _uri('/api/me/password'),
          headers: {...headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'current_password': current, 'new_password': next}),
        )
        .timeout(_timeout);
    _guard(resp);
    // Changing a password revokes older sessions; adopt the fresh ones.
    final body = _decode(resp);
    final fresh = body['token'] as String?;
    if (fresh != null && fresh.isNotEmpty) token = fresh;
    final issued = body['media_token'] as String?;
    if (issued != null && issued.isNotEmpty) {
      mediaToken = issued;
      final ttl = (body['media_expires_in'] as num?)?.toInt() ?? 7 * 86400;
      _mediaTokenExpiresAt = DateTime.now().millisecondsSinceEpoch + ttl * 1000;
    }
  }

  Future<List<ServerAccount>> users() async {
    final resp = await _client
        .get(_uri('/api/users'), headers: headers)
        .timeout(_timeout);
    _guard(resp);
    final body = _decode(resp);
    return ((body['users'] as List?) ?? [])
        .whereType<Map>()
        .map((u) => ServerAccount.fromJson(u.cast<String, dynamic>()))
        .toList();
  }

  Future<ServerAccount> createUser({
    required String username,
    required String password,
    required String role,
  }) async {
    final resp = await _client
        .post(
          _uri('/api/users'),
          headers: {...headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'username': username,
            'password': password,
            'role': role,
          }),
        )
        .timeout(_timeout);
    _guard(resp);
    return ServerAccount.fromJson(_decode(resp));
  }

  Future<ServerAccount> updateUser(
    int id, {
    String? role,
    bool? active,
    String? password,
    bool revokeSessions = false,
  }) async {
    final payload = <String, dynamic>{
      if (role != null) 'role': role,
      if (active != null) 'active': active,
      if (password != null) 'password': password,
      'revoke_sessions': revokeSessions,
    };
    final resp = await _client
        .patch(
          _uri('/api/users/$id'),
          headers: {...headers, 'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(_timeout);
    _guard(resp);
    return ServerAccount.fromJson(_decode(resp));
  }

  Future<void> revokeUserSessions(int id) async {
    final resp = await _client
        .post(_uri('/api/users/$id/revoke'), headers: headers)
        .timeout(_timeout);
    _guard(resp);
  }

  Future<void> deleteUser(int id) async {
    final resp = await _client
        .delete(_uri('/api/users/$id'), headers: headers)
        .timeout(_timeout);
    _guard(resp);
  }

  Future<Map<String, dynamic>> library() async {
    final result = await libraryFetch();
    return result.data ?? <String, dynamic>{};
  }

  /// Full library dump with conditional-request support.
  ///
  /// When [etag] matches the server's current library revision the server
  /// responds 304 and [LibraryFetchResult.notModified] is true, so callers can
  /// keep their cached copy without paying for a JSON re-parse.
  Future<LibraryFetchResult> libraryFetch({String? etag}) async {
    final requestHeaders = <String, String>{...headers};
    if (etag != null && etag.isNotEmpty) {
      requestHeaders['If-None-Match'] = etag;
    }
    final resp = await _client
        .get(_uri("/api/library"), headers: requestHeaders)
        .timeout(_timeout);
    if (resp.statusCode == 304) {
      return LibraryFetchResult(notModified: true, etag: etag);
    }
    _guard(resp);
    return LibraryFetchResult(
      data: _decode(resp),
      etag: resp.headers['etag'] ?? etag,
    );
  }

  Future<Map<String, dynamic>> status() async {
    final resp = await _client
        .get(_uri("/api/status"), headers: headers)
        .timeout(_timeout);
    _guard(resp);
    return _decode(resp);
  }

  Future<void> scan() async {
    final resp = await _client
        .post(_uri("/api/scan"), headers: headers)
        .timeout(_timeout);
    _guard(resp);
  }

  /// Ranked server-side search (FTS5 trigram + BM25 on the server).
  Future<Map<String, dynamic>> search(String query, {int limit = 30}) async {
    final uri = _uri('/api/search').replace(
      queryParameters: {'q': query, 'limit': '$limit'},
    );
    final resp = await _client.get(uri, headers: headers).timeout(_timeout);
    _guard(resp);
    return _decode(resp);
  }

  Future<List<String>> genres() async {
    final resp = await _client
        .get(_uri('/api/genres'), headers: headers)
        .timeout(_timeout);
    _guard(resp);
    final body = _decode(resp);
    return ((body['genres'] as List?) ?? [])
        .whereType<Map>()
        .map((g) => (g['name'] as String?) ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
  }

  Future<List<Map<String, dynamic>>> randomTracks({int limit = 20}) async {
    final uri = _uri('/api/random').replace(
      queryParameters: {'limit': '$limit'},
    );
    final resp = await _client.get(uri, headers: headers).timeout(_timeout);
    _guard(resp);
    final body = _decode(resp);
    return ((body['tracks'] as List?) ?? []).cast<Map<String, dynamic>>();
  }

  /// Streams the full audio file to a list of byte chunks (for downloads).
  Future<http.StreamedResponse> download(int trackId) async {
    final req = http.Request("GET", _uri("/api/download/$trackId"))
      ..headers.addAll(headers);
    final resp = await _client.send(req).timeout(const Duration(hours: 1));
    if (resp.statusCode == 401) {
      onUnauthorized?.call();
      throw AuthException("Session expired");
    }
    if (resp.statusCode != 200) {
      throw ServerException("Download failed (${resp.statusCode})");
    }
    return resp;
  }

  // ----------------------------------------------------------- playlists

  Future<List<Map<String, dynamic>>> playlists() async {
    final resp = await _client
        .get(_uri("/api/playlists"), headers: headers)
        .timeout(_timeout);
    _guard(resp);
    final body = _decode(resp);
    return ((body["playlists"] as List?) ?? []).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> createPlaylist(String name) async {
    final resp = await _client
        .post(
          _uri("/api/playlists"),
          headers: {...headers, "Content-Type": "application/json"},
          body: jsonEncode({"name": name}),
        )
        .timeout(_timeout);
    _guard(resp);
    return _decode(resp);
  }

  Future<void> renamePlaylist(int id, String name) async {
    final resp = await _client
        .patch(
          _uri("/api/playlists/$id"),
          headers: {...headers, "Content-Type": "application/json"},
          body: jsonEncode({"name": name}),
        )
        .timeout(_timeout);
    _guard(resp);
  }

  Future<void> deletePlaylist(int id) async {
    final resp = await _client
        .delete(_uri("/api/playlists/$id"), headers: headers)
        .timeout(_timeout);
    _guard(resp);
  }

  Future<void> addToPlaylist(int playlistId, int trackId) async {
    final resp = await _client
        .post(
          _uri("/api/playlists/$playlistId/tracks"),
          headers: {...headers, "Content-Type": "application/json"},
          body: jsonEncode({"track_id": trackId}),
        )
        .timeout(_timeout);
    _guard(resp);
  }

  Future<void> removeFromPlaylist(int playlistId, int trackId) async {
    final resp = await _client
        .delete(
          _uri("/api/playlists/$playlistId/tracks/$trackId"),
          headers: headers,
        )
        .timeout(_timeout);
    _guard(resp);
  }

  Future<void> reorderPlaylist(int playlistId, List<int> trackIds) async {
    final resp = await _client
        .put(
          _uri("/api/playlists/$playlistId/tracks"),
          headers: {...headers, "Content-Type": "application/json"},
          body: jsonEncode({"track_ids": trackIds}),
        )
        .timeout(_timeout);
    _guard(resp);
  }

  // ------------------------------------------------- history & playback sync

  Future<void> recordPlay(int realTrackId) async {
    await _json('POST', '/api/play', body: {'track_id': realTrackId});
  }

  Future<List<Map<String, dynamic>>> playHistory() async {
    final data = await _json('GET', '/api/history');
    return (data['plays'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> recommendations() =>
      _json('GET', '/api/recommendations');

  Future<Map<String, dynamic>> playback() => _json('GET', '/api/playback');

  Future<void> savePlayback({
    required List<int> queue,
    required int index,
    required int positionMs,
  }) async {
    await _json('PUT', '/api/playback', body: {
      'queue': queue,
      'index': index,
      'position_ms': positionMs,
    });
  }

  // ---------------------------------------------------------------- social

  /// All social routes return 200 with a JSON object, so one helper covers
  /// them. Media-only tokens are rejected by the server on these routes.
  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Object? body,
  }) async {
    late http.Response resp;
    switch (method) {
      case 'GET':
        resp =
            await _client.get(_uri(path), headers: headers).timeout(_timeout);
        break;
      case 'POST':
        resp = await _client
            .post(
              _uri(path),
              headers: {...headers, 'Content-Type': 'application/json'},
              body: jsonEncode(body ?? const <String, dynamic>{}),
            )
            .timeout(_timeout);
        break;
      case 'PATCH':
        resp = await _client
            .patch(
              _uri(path),
              headers: {...headers, 'Content-Type': 'application/json'},
              body: jsonEncode(body ?? const <String, dynamic>{}),
            )
            .timeout(_timeout);
        break;
      case 'DELETE':
        resp = await _client
            .delete(_uri(path), headers: headers)
            .timeout(_timeout);
        break;
      default:
        throw ArgumentError('Unsupported method: $method');
    }
    _guard(resp);
    return _decode(resp);
  }

  // -- profile

  Future<SocialProfile> socialProfile() async =>
      SocialProfile.fromJson(await _json('GET', '/api/social/profile'));

  Future<SocialProfile> updateSocialProfile(Map<String, dynamic> patch) async =>
      SocialProfile.fromJson(
          await _json('PATCH', '/api/social/profile', body: patch));

  Future<SocialProfile> uploadAvatar(String base64Data) async =>
      SocialProfile.fromJson(await _json(
        'POST',
        '/api/social/profile/avatar',
        body: {'data': base64Data},
      ));

  Future<SocialProfile> removeAvatar() async => SocialProfile.fromJson(
      await _json('DELETE', '/api/social/profile/avatar'));

  /// Avatar images are rendered by `Image.network`, which cannot send our
  /// Authorization header — only the short-lived scoped media token is ever
  /// placed in a query string, never the full account token.
  Uri avatarUri(int userId) {
    final uri = Uri.parse('$base/api/social/avatar/$userId');
    final t = mediaToken;
    if (t == null || t.isEmpty) return uri;
    return uri.replace(queryParameters: {'token': t});
  }

  Future<void> setPresence(String presence) async {
    await _json('POST', '/api/social/presence', body: {'presence': presence});
  }

  // -- friends

  Future<SocialPeople> socialPeople() async =>
      SocialPeople.fromJson(await _json('GET', '/api/social/people'));

  Future<List<SocialProfile>> friends() async {
    final data = await _json('GET', '/api/social/friends');
    return (data['friends'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => SocialProfile.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  Future<String> friendRequest(int userId) async {
    final data = await _json('POST', '/api/social/friends/$userId/request');
    return (data['state'] as String?) ?? 'none';
  }

  Future<void> friendAccept(int userId) =>
      _json('POST', '/api/social/friends/$userId/accept');

  Future<void> friendRemove(int userId) =>
      _json('DELETE', '/api/social/friends/$userId');

  Future<void> blockUser(int userId) =>
      _json('POST', '/api/social/users/$userId/block');

  Future<void> unblockUser(int userId) =>
      _json('DELETE', '/api/social/users/$userId/block');

  Future<List<SocialProfile>> blockedUsers() async {
    final data = await _json('GET', '/api/social/blocks');
    return (data['users'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => SocialProfile.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  // -- rooms & messages

  Future<ChatRoom> openDm(int userId) =>
      _json('POST', '/api/social/dm/$userId').then(ChatRoom.fromJson);

  Future<List<ChatRoom>> rooms() async {
    final data = await _json('GET', '/api/social/rooms');
    return (data['rooms'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => ChatRoom.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  Future<ChatRoom> createRoom(String name, String topic) async =>
      ChatRoom.fromJson(await _json('POST', '/api/social/rooms',
          body: {'name': name, 'topic': topic}));

  Future<ChatRoom> joinRoom(int roomId) async =>
      ChatRoom.fromJson(await _json('POST', '/api/social/rooms/$roomId/join'));

  Future<void> leaveRoom(int roomId) =>
      _json('POST', '/api/social/rooms/$roomId/leave');

  Future<void> kickMember(int roomId, int userId) =>
      _json('POST', '/api/social/rooms/$roomId/members/$userId/kick');

  Future<void> sendTyping(int roomId) =>
      _json('POST', '/api/social/rooms/$roomId/typing');

  Future<List<SocialProfile>> roomMembers(int roomId) async {
    final data = await _json('GET', '/api/social/rooms/$roomId/members');
    return (data['members'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => SocialProfile.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  Future<void> markRead(int roomId) =>
      _json('POST', '/api/social/rooms/$roomId/read');

  Future<void> markMessageRead(int messageId) =>
      _json('POST', '/api/social/messages/$messageId/read');

  Future<List<ChatMessage>> messages(
    int roomId, {
    int? before,
    String? query,
  }) async {
    final params = <String, String>{
      if (before != null) 'before': '$before',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
    };
    final path = params.isEmpty
        ? '/api/social/rooms/$roomId/messages'
        : '/api/social/rooms/$roomId/messages?${params.entries.map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}').join('&')}';
    final data = await _json('GET', path);
    return (data['messages'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => ChatMessage.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  Future<ChatMessage> sendMessage(
    int roomId,
    String body, {
    int? trackId,
    int? parentId,
  }) async {
    final payload = <String, dynamic>{
      'body': body,
      'kind': trackId == null ? 'text' : 'track',
      if (trackId != null) 'track_id': trackId,
      if (parentId != null) 'parent_id': parentId,
    };
    return ChatMessage.fromJson(await _json(
      'POST',
      '/api/social/rooms/$roomId/messages',
      body: payload,
    ));
  }

  Future<bool> react(int messageId, String emoji) async {
    final data = await _json(
      'POST',
      '/api/social/messages/$messageId/react',
      body: {'emoji': emoji},
    );
    return data['added'] as bool? ?? false;
  }

  Future<void> deleteMessage(int messageId) =>
      _json('DELETE', '/api/social/messages/$messageId');

  // ---------------------------------------------------------------- urls

  String streamUrl(int trackId) => "$base/api/stream/$trackId";
  String downloadUrl(int trackId) => "$base/api/download/$trackId";
  Uri coverUri(int albumId) => Uri.parse("$base/api/cover/$albumId");

  /// Scoped, short-lived tokens are used by media players (just_audio, system
  /// notifications, <img>) that cannot supply our Authorization header.
  String streamUrlWithToken(int trackId) {
    final url = streamUrl(trackId);
    final t = mediaToken;
    if (t == null || t.isEmpty) return url;
    return '$url?token=${Uri.encodeComponent(t)}';
  }

  Uri coverUriWithToken(int albumId) {
    final uri = coverUri(albumId);
    final t = mediaToken;
    if (t == null || t.isEmpty) return uri;
    return uri.replace(
      queryParameters: {...uri.queryParameters, 'token': t},
    );
  }

  // ---------------------------------------------------------------- helpers

  final http.Client _client = http.Client();

  Map<String, dynamic> _decode(http.Response resp) {
    try {
      return jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (_) {
      throw ServerException("Unexpected response from server");
    }
  }

  String _detail(http.Response resp) {
    try {
      final decoded = jsonDecode(resp.body);
      final detail = decoded is Map ? decoded['detail'] : null;
      if (detail is String && detail.isNotEmpty) return detail;
    } catch (_) {}
    return "Server error (${resp.statusCode})";
  }

  void _guard(http.Response resp) {
    if (resp.statusCode == 401) {
      onUnauthorized?.call();
      throw AuthException("Session expired");
    }
    if (resp.statusCode != 200) {
      throw ServerException(_detail(resp));
    }
  }
}

/// Result of a conditional `/api/library` request.
class LibraryFetchResult {
  const LibraryFetchResult({
    this.data,
    this.etag,
    this.notModified = false,
  });

  final Map<String, dynamic>? data;
  final String? etag;
  final bool notModified;
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ServerException implements Exception {
  ServerException(this.message);
  final String message;
  @override
  String toString() => message;
}

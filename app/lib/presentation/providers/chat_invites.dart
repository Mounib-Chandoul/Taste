import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A pending channel invite.
///
/// Invites must survive a cold start because Android delivers the custom-scheme
/// URL before Riverpod/providers exist, and the recipient may need to sign in
/// first. Only the server URL and numeric room ID are stored — never a token.
class ChatInvite {
  const ChatInvite({required this.server, required this.roomId});

  final String server;
  final int roomId;

  Map<String, dynamic> toJson() => {'s': server, 'r': roomId};

  factory ChatInvite.fromJson(Map<String, dynamic> json) => ChatInvite(
        server: (json['s'] as String?) ?? '',
        roomId: (json['r'] as num?)?.toInt() ?? 0,
      );

  String get route => '/join-chat?s=${Uri.encodeComponent(server)}&r=$roomId';
}

const _key = 'chat.pending_invite';
ChatInvite? _pending;

/// Remembers an invite synchronously (for the router redirect) and persists it
/// so a login flow that happens much later can still finish the join.
void rememberChatInvite(String server, int roomId) {
  if (roomId <= 0) return;
  _pending = ChatInvite(server: server, roomId: roomId);
  unawaited(SharedPreferences.getInstance().then((prefs) {
    return prefs.setString(_key, jsonEncode(_pending!.toJson()));
  }).catchError((_) => false));
}

Future<ChatInvite?> loadPendingChatInvite() async {
  final memory = _pending;
  if (memory != null) return memory;
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final invite = ChatInvite.fromJson(Map<String, dynamic>.from(decoded));
    if (invite.roomId <= 0) return null;
    _pending = invite;
    return invite;
  } catch (_) {
    return null;
  }
}

Future<ChatInvite?> takePendingChatInvite() async {
  final invite = await loadPendingChatInvite();
  if (invite != null) await clearPendingChatInvite();
  return invite;
}

Future<void> clearPendingChatInvite() async {
  _pending = null;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  } catch (_) {}
}

/// Used by both the deep link and the login screen so an invite aimed at a
/// different server cannot silently join the wrong account's room.
bool sameServer(String a, String b) {
  String clean(String value) {
    var v = value.trim().toLowerCase();
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v.replaceFirst('http://', '').replaceFirst('https://', '');
  }

  return clean(a) == clean(b);
}

/// Social models returned by `/api/social/*`.
///
/// Kept in the same immutable, defensive-parsing style as the other UI models:
/// a missing/null field degrades to a safe empty value instead of crashing a
/// whole list. Server IDs stay numeric so recommendations can be played
/// through the backend repository's `pixelTrackForRealId`.
library;

class SocialProfile {
  const SocialProfile({
    required this.id,
    required this.username,
    required this.role,
    required this.displayName,
    required this.bio,
    required this.statusText,
    required this.statusEmoji,
    required this.statusUntil,
    required this.accent,
    required this.banner,
    required this.avatarUrl,
    this.avatarVersion = '',
    required this.presence,
    required this.lastSeen,
    required this.online,
    required this.friendsOnly,
    required this.friendState,
    this.blocked = false,
  });

  factory SocialProfile.fromJson(Map<String, dynamic> json) => SocialProfile(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: (json['username'] as String?) ?? '',
        role: (json['role'] as String?) ?? 'user',
        displayName: (json['display_name'] as String?) ?? '',
        bio: (json['bio'] as String?) ?? '',
        statusText: (json['status_text'] as String?) ?? '',
        statusEmoji: (json['status_emoji'] as String?) ?? '',
        statusUntil: (json['status_until'] as num?)?.toDouble() ?? 0,
        accent: (json['accent'] as String?) ?? '#7DCFFF',
        banner: (json['banner'] as String?) ?? '#23263D',
        avatarUrl: (json['avatar_url'] as String?) ?? '',
        avatarVersion: (json['avatar_version'] as String?) ?? '',
        presence: (json['presence'] as String?) ?? 'online',
        lastSeen: (json['last_seen'] as num?)?.toDouble() ?? 0,
        online: json['online'] as bool? ?? false,
        friendsOnly: json['friends_only'] as bool? ?? false,
        friendState: (json['friend_state'] as String?) ?? 'none',
        blocked: json['blocked'] as bool? ?? false,
      );

  final int id;
  final String username;
  final String role;
  final String displayName;
  final String bio;
  final String statusText;
  final String statusEmoji;
  final double statusUntil;
  final String accent;
  final String banner;
  final String avatarUrl;
  final String avatarVersion;
  final String presence;
  final double lastSeen;
  final bool online;
  final bool friendsOnly;
  final String friendState;
  final bool blocked;

  String get name => displayName.isEmpty ? username : displayName;
  String get initials {
    final source = name.trim();
    if (source.isEmpty) return '?';
    final parts = source.split(RegExp(r'\s+'))..removeWhere((p) => p.isEmpty);
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return source
        .substring(0, source.length > 2 ? 2 : source.length)
        .toUpperCase();
  }

  bool get statusLive =>
      statusText.isNotEmpty &&
      (statusUntil <= 0 ||
          statusUntil * 1000 > DateTime.now().millisecondsSinceEpoch);

  SocialProfile copyWith({
    String? displayName,
    String? bio,
    String? statusText,
    String? statusEmoji,
    double? statusUntil,
    String? accent,
    String? banner,
    String? presence,
    bool? friendsOnly,
    String? friendState,
    String? avatarUrl,
    String? avatarVersion,
  }) =>
      SocialProfile(
        id: id,
        username: username,
        role: role,
        displayName: displayName ?? this.displayName,
        bio: bio ?? this.bio,
        statusText: statusText ?? this.statusText,
        statusEmoji: statusEmoji ?? this.statusEmoji,
        statusUntil: statusUntil ?? this.statusUntil,
        accent: accent ?? this.accent,
        banner: banner ?? this.banner,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        avatarVersion: avatarVersion ?? this.avatarVersion,
        presence: presence ?? this.presence,
        lastSeen: lastSeen,
        online: online,
        friendsOnly: friendsOnly ?? this.friendsOnly,
        friendState: friendState ?? this.friendState,
      );
}

class SocialPeople {
  const SocialPeople({required this.me, required this.people});

  factory SocialPeople.fromJson(Map<String, dynamic> json) => SocialPeople(
        me: json['me'] is Map
            ? SocialProfile.fromJson(
                (json['me'] as Map).cast<String, dynamic>())
            : const SocialProfile(
                id: 0,
                username: '',
                role: 'user',
                displayName: '',
                bio: '',
                statusText: '',
                statusEmoji: '',
                statusUntil: 0,
                accent: '#7DCFFF',
                banner: '#23263D',
                avatarUrl: '',
                presence: 'online',
                lastSeen: 0,
                online: false,
                friendsOnly: false,
                friendState: 'self',
              ),
        people: (json['people'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => SocialProfile.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false),
      );

  final SocialProfile me;
  final List<SocialProfile> people;
}

class ChatRoom {
  const ChatRoom({
    required this.id,
    required this.name,
    required this.topic,
    required this.isDm,
    required this.createdAt,
    required this.memberCount,
    required this.accent,
    required this.avatarUrl,
    required this.unread,
    required this.lastMessage,
    required this.lastAt,
    this.role = 'member',
    this.typing = const <int>[],
  });

  factory ChatRoom.fromJson(Map<String, dynamic> json) => ChatRoom(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
        topic: (json['topic'] as String?) ?? '',
        isDm: json['is_dm'] as bool? ?? false,
        createdAt: (json['created_at'] as num?)?.toDouble() ?? 0,
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        accent: (json['accent'] as String?) ?? '#7DCFFF',
        avatarUrl: (json['avatar_url'] as String?) ?? '',
        unread: (json['unread'] as num?)?.toInt() ?? 0,
        lastMessage: (json['last_message'] as String?) ?? '',
        lastAt: (json['last_at'] as num?)?.toDouble(),
        role: (json['role'] as String?) ?? 'member',
        typing: (json['typing'] as List<dynamic>? ?? [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(growable: false),
      );

  final int id;
  final String name;
  final String topic;
  final bool isDm;
  final double createdAt;
  final int memberCount;
  final String accent;
  final String avatarUrl;
  final int unread;
  final String lastMessage;
  final double? lastAt;
  final String role;
  final List<int> typing;

  bool get canModerate => role == 'owner' || role == 'mod';

  String get displayName => name.isEmpty ? 'Direct message' : name;
}

class SharedTrack {
  const SharedTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumId,
    required this.duration,
  });

  factory SharedTrack.fromJson(Map<String, dynamic> json) => SharedTrack(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: (json['title'] as String?) ?? 'Unknown Title',
        artist: (json['artist'] as String?) ?? 'Unknown Artist',
        album: (json['album'] as String?) ?? '',
        albumId: (json['album_id'] as num?)?.toInt() ?? 0,
        duration: (json['duration'] as num?)?.toDouble() ?? 0,
      );

  final int id;
  final String title;
  final String artist;
  final String album;
  final int albumId;
  final double duration;
}

class MessageReaction {
  const MessageReaction({
    required this.emoji,
    required this.count,
    required this.mine,
  });

  factory MessageReaction.fromJson(Map<String, dynamic> json) =>
      MessageReaction(
        emoji: (json['emoji'] as String?) ?? '',
        count: (json['count'] as num?)?.toInt() ?? 0,
        mine: json['mine'] as bool? ?? false,
      );

  final String emoji;
  final int count;
  final bool mine;
}

class ReplyPreview {
  const ReplyPreview({
    required this.id,
    required this.senderName,
    required this.body,
  });

  factory ReplyPreview.fromJson(Map<String, dynamic> json) => ReplyPreview(
        id: (json['id'] as num?)?.toInt() ?? 0,
        senderName: (json['sender_name'] as String?) ?? 'unknown',
        body: (json['body'] as String?) ?? '',
      );

  final int id;
  final String senderName;
  final String body;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.roomId,
    required this.senderId,
    required this.sender,
    required this.displayName,
    required this.accent,
    required this.avatarUrl,
    required this.body,
    required this.kind,
    required this.track,
    required this.deleted,
    required this.createdAt,
    required this.reactions,
    this.parentId,
    this.replyTo,
    this.readBy = const <int>[],
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: (json['id'] as num?)?.toInt() ?? 0,
        roomId: (json['room_id'] as num?)?.toInt() ?? 0,
        senderId: (json['sender_id'] as num?)?.toInt() ?? 0,
        sender: (json['sender'] as String?) ?? 'unknown',
        displayName: (json['display_name'] as String?) ?? '',
        accent: (json['accent'] as String?) ?? '#7DCFFF',
        avatarUrl: (json['avatar_url'] as String?) ?? '',
        body: (json['body'] as String?) ?? '',
        kind: (json['kind'] as String?) ?? 'text',
        track: json['track'] is Map
            ? SharedTrack.fromJson(
                (json['track'] as Map).cast<String, dynamic>())
            : null,
        deleted: json['deleted'] as bool? ?? false,
        createdAt: (json['created_at'] as num?)?.toDouble() ?? 0,
        reactions: (json['reactions'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => MessageReaction.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false),
        parentId: (json['parent_id'] as num?)?.toInt(),
        replyTo: json['reply_to'] is Map
            ? ReplyPreview.fromJson(
                (json['reply_to'] as Map).cast<String, dynamic>())
            : null,
        readBy: (json['read_by'] as List<dynamic>? ?? [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(growable: false),
      );

  final int id;
  final int roomId;
  final int senderId;
  final String sender;
  final String displayName;
  final String accent;
  final String avatarUrl;
  final String body;
  final String kind;
  final SharedTrack? track;
  final bool deleted;
  final double createdAt;
  final List<MessageReaction> reactions;
  final int? parentId;
  final ReplyPreview? replyTo;
  final List<int> readBy;

  String get author => displayName.isEmpty ? sender : displayName;
  bool get isTrack => kind == 'track' && track != null;
}

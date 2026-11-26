"""SQLAlchemy schema.

All additions are backwards-compatible with the original two-table schema;
`db.init_db()` performs additive migrations for existing databases.
"""

from __future__ import annotations

import time

from sqlalchemy import Column, Float, Index, Integer, String, UniqueConstraint

from .db import Base


class Album(Base):
    __tablename__ = "albums"
    __table_args__ = (
        Index("ix_albums_name", "name"),
        Index("ix_albums_artist", "artist"),
    )

    id = Column(Integer, primary_key=True)
    name = Column(String, nullable=False)
    artist = Column(String, nullable=False, default="Unknown Artist")
    year = Column(Integer, nullable=True)
    cover = Column(String, nullable=True)  # filename inside the covers dir


class Track(Base):
    __tablename__ = "tracks"
    __table_args__ = (
        Index("ix_tracks_title", "title"),
        Index("ix_tracks_artist", "artist"),
        Index("ix_tracks_album_id", "album_id"),
        # uid/genre indexes are created after their additive migration in
        # db.init_db(), so old databases don't fail during create_all().
    )

    id = Column(Integer, primary_key=True)
    path = Column(String, unique=True, nullable=False)
    title = Column(String, nullable=False)
    artist = Column(String, nullable=False, default="Unknown Artist")
    album_id = Column(Integer, nullable=False)
    track_no = Column(Integer, nullable=True)
    duration = Column(Float, nullable=True)
    ext = Column(String, nullable=False, default="")
    size = Column(Integer, nullable=False, default=0)
    mtime = Column(Float, nullable=False, default=0.0)

    # Added in v2 — filled by the scanner, safe to be NULL on old databases.
    genre = Column(String, nullable=True)
    disc_no = Column(Integer, nullable=True)
    # Stable identity derived from the path relative to MUSIC_DIR. Clients can
    # key caches on this; unlike the auto-increment id it survives a full
    # delete-and-rescan as long as the file stays in the same relative place.
    uid = Column(String, nullable=True)


class Playlist(Base):
    __tablename__ = "playlists"
    __table_args__ = (Index("ix_playlists_owner", "owner"),)

    id = Column(Integer, primary_key=True)
    name = Column(String, nullable=False)
    owner = Column(String, nullable=False, default="")
    created_at = Column(Float, nullable=False, default=time.time)


class PlaylistTrack(Base):
    __tablename__ = "playlist_tracks"
    __table_args__ = (
        UniqueConstraint("playlist_id", "track_id", name="uq_pl_track"),
        Index("ix_playlist_tracks_order", "playlist_id", "position"),
    )

    id = Column(Integer, primary_key=True)
    playlist_id = Column(Integer, nullable=False)
    track_id = Column(Integer, nullable=False)
    position = Column(Integer, nullable=False, default=0)
    added_at = Column(Float, nullable=False, default=time.time)


class Meta(Base):
    """Small key/value table for library revision and other install state."""

    __tablename__ = "meta"

    key = Column(String, primary_key=True)
    value = Column(String, nullable=False)


class User(Base):
    """An account that can sign in. Usernames are stored lower-cased."""

    __tablename__ = "users"
    __table_args__ = (Index("ix_users_username", "username", unique=True),)

    id = Column(Integer, primary_key=True)
    username = Column(String, nullable=False)
    password_hash = Column(String, nullable=False)
    role = Column(String, nullable=False, default="user")  # admin | user
    active = Column(Integer, nullable=False, default=1)
    # Tokens issued before this epoch (ms) are rejected ("revoke sessions").
    token_epoch = Column(Float, nullable=False, default=0.0)
    created_at = Column(Float, nullable=False, default=time.time)
    last_login_at = Column(Float, nullable=True)


class InviteCode(Base):
    """A one-time or reusable code that unlocks the APK download page.

    Only a SHA-256 fingerprint is stored; the readable code is shown once when
    it is created and cannot be recovered from the database.
    """

    __tablename__ = "invite_codes"
    __table_args__ = (Index("ix_invite_codes_hash", "code_hash", unique=True),)

    id = Column(Integer, primary_key=True)
    code_hash = Column(String, nullable=False)
    label = Column(String, nullable=False, default="")
    max_uses = Column(Integer, nullable=False, default=1)  # 0 = unlimited
    uses = Column(Integer, nullable=False, default=0)
    active = Column(Integer, nullable=False, default=1)
    expires_at = Column(Float, nullable=True)
    # Download grants issued before this epoch (ms) are rejected on revoke.
    grant_epoch = Column(Float, nullable=False, default=0.0)
    created_at = Column(Float, nullable=False, default=time.time)
    last_used_at = Column(Float, nullable=True)


class TokenDenylist(Base):
    """Hashed tokens revoked via /api/logout."""

    __tablename__ = "token_denylist"

    token_hash = Column(String, primary_key=True)
    created_at = Column(Float, nullable=False, default=time.time)


# ---------------------------------------------------------------- social


class SocialProfile(Base):
    """Public-facing identity for an account. One row per user.

    Kept separate from `users` so adding profile fields never needs a
    migration of the auth table (create_all simply adds this new table).
    """

    __tablename__ = "social_profiles"

    user_id = Column(Integer, primary_key=True)
    display_name = Column(String, nullable=False, default="")
    bio = Column(String, nullable=False, default="")
    status_text = Column(String, nullable=False, default="")
    status_emoji = Column(String, nullable=False, default="")
    status_until = Column(Float, nullable=False, default=0.0)  # 0 = no expiry
    accent = Column(String, nullable=False, default="#7DCFFF")
    banner = Column(String, nullable=False, default="#23263D")
    avatar = Column(String, nullable=False, default="")  # base64 image data
    presence = Column(String, nullable=False, default="online")
    friends_only = Column(Integer, nullable=False, default=0)
    last_seen = Column(Float, nullable=False, default=time.time)
    updated_at = Column(Float, nullable=False, default=time.time)


class Friendship(Base):
    """A one-way friend request, promoted to `accepted` by the addressee."""

    __tablename__ = "friendships"
    __table_args__ = (
        UniqueConstraint("requester_id", "addressee_id", name="uq_friend_pair"),
        Index("ix_friendships_addressee", "addressee_id"),
    )

    id = Column(Integer, primary_key=True)
    requester_id = Column(Integer, nullable=False)
    addressee_id = Column(Integer, nullable=False)
    status = Column(String, nullable=False, default="pending")
    created_at = Column(Float, nullable=False, default=time.time)


class ChatRoom(Base):
    """A group channel or a direct-message conversation (`is_dm=1`)."""

    __tablename__ = "chat_rooms"
    __table_args__ = (Index("ix_chat_rooms_dm_key", "dm_key", unique=True),)

    id = Column(Integer, primary_key=True)
    name = Column(String, nullable=False, default="")
    topic = Column(String, nullable=False, default="")
    created_by = Column(Integer, nullable=False)
    is_dm = Column(Integer, nullable=False, default=0)
    dm_key = Column(String, nullable=True)
    created_at = Column(Float, nullable=False, default=time.time)


class RoomMember(Base):
    """Membership of a chat room. DMs have exactly two rows."""

    __tablename__ = "room_members"
    __table_args__ = (
        UniqueConstraint("room_id", "user_id", name="uq_room_member"),
        Index("ix_room_members_user", "user_id"),
    )

    id = Column(Integer, primary_key=True)
    room_id = Column(Integer, nullable=False)
    user_id = Column(Integer, nullable=False)
    joined_at = Column(Float, nullable=False, default=time.time)
    last_read = Column(Integer, nullable=False, default=0)
    # Optional moderation flag; the creator is always the owner regardless.
    role = Column(String, nullable=False, default="member")


class ChatMessage(Base):
    """A text message or a shared track recommendation."""

    __tablename__ = "chat_messages"
    __table_args__ = (
        Index("ix_chat_messages_room", "room_id", "id"),
        Index("ix_chat_messages_parent", "parent_id"),
    )

    id = Column(Integer, primary_key=True)
    room_id = Column(Integer, nullable=False)
    sender_id = Column(Integer, nullable=False)
    body = Column(String, nullable=False, default="")
    kind = Column(String, nullable=False, default="text")  # text | track
    track_id = Column(Integer, nullable=True)
    deleted = Column(Integer, nullable=False, default=0)
    created_at = Column(Float, nullable=False, default=time.time)
    edited_at = Column(Float, nullable=True)
    # Added in v3; nullable so old databases survive the additive migration.
    parent_id = Column(Integer, nullable=True)


class MessageReaction(Base):
    """One emoji reaction per user per message per emoji."""

    __tablename__ = "message_reactions"
    __table_args__ = (
        UniqueConstraint(
            "message_id", "user_id", "emoji", name="uq_message_reaction"
        ),
        Index("ix_reactions_message", "message_id"),
    )

    id = Column(Integer, primary_key=True)
    message_id = Column(Integer, nullable=False)
    user_id = Column(Integer, nullable=False)
    emoji = Column(String, nullable=False)
    created_at = Column(Float, nullable=False, default=time.time)


class MessageReceipt(Base):
    """One "read" marker per user and message (message receipts)."""

    __tablename__ = "message_receipts"
    __table_args__ = (
        UniqueConstraint(
            "message_id", "user_id", name="uq_message_receipt"
        ),
        Index("ix_receipts_message", "message_id"),
    )

    id = Column(Integer, primary_key=True)
    message_id = Column(Integer, nullable=False)
    user_id = Column(Integer, nullable=False)
    created_at = Column(Float, nullable=False, default=time.time)


class TypingState(Base):
    """Short-lived "is typing" flag for one user in one room."""

    __tablename__ = "typing_states"
    __table_args__ = (
        UniqueConstraint("room_id", "user_id", name="uq_typing_room_user"),
        Index("ix_typing_room", "room_id"),
    )

    id = Column(Integer, primary_key=True)
    room_id = Column(Integer, nullable=False)
    user_id = Column(Integer, nullable=False)
    expires_at = Column(Float, nullable=False, default=0.0)


class Block(Base):
    """A one-way block; moderation helpers treat it as mutual visibility."""

    __tablename__ = "blocks"
    __table_args__ = (
        UniqueConstraint("blocker_id", "blocked_id", name="uq_block_pair"),
        Index("ix_blocks_blocked", "blocked_id"),
    )

    id = Column(Integer, primary_key=True)
    blocker_id = Column(Integer, nullable=False)
    blocked_id = Column(Integer, nullable=False)
    created_at = Column(Float, nullable=False, default=time.time)


# ------------------------------------------------------------------- music


class PlayHistory(Base):
    """Per-user play counts and last-played timestamps (epoch milliseconds)."""

    __tablename__ = "play_history"
    __table_args__ = (
        UniqueConstraint("user_id", "track_id", name="uq_play_history"),
        Index("ix_play_history_user", "user_id", "last_played_at"),
    )

    id = Column(Integer, primary_key=True)
    user_id = Column(Integer, nullable=False)
    track_id = Column(Integer, nullable=False)
    play_count = Column(Integer, nullable=False, default=0)
    last_played_at = Column(Integer, nullable=False, default=0)


class PlaybackState(Base):
    """Last-known queue/position so playback survives app restarts."""

    __tablename__ = "playback_states"

    user_id = Column(Integer, primary_key=True)
    queue_json = Column(String, nullable=False, default="[]")
    index = Column(Integer, nullable=False, default=0)
    position_ms = Column(Integer, nullable=False, default=0)
    updated_at = Column(Integer, nullable=False, default=0)

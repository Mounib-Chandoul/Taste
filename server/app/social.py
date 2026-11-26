"""Social layer: friends, direct messages, channels, recommendations, profiles.

No calls, no voice, no video — just text, shared tracks and presence.

Everything is additive: new tables are created by `db.init_db()` and all
routes are registered before the SPA catch-all in `main.py`. Account tokens
are required everywhere (media-only grants are accepted solely for avatar
images so `Image.network` can render them from a query string).
"""

from __future__ import annotations

import base64
import binascii
import hashlib
import re
import time
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import Response
from pydantic import BaseModel, Field
from sqlalchemy import and_, func, or_
from sqlalchemy.orm import Session

from .auth import verify, verify_flexible
from .db import session_scope
from .models import (
    Album,
    ChatMessage,
    ChatRoom,
    Friendship,
    MessageReaction,
    RoomMember,
    SocialProfile,
    Track,
    User,
)
from .users import find_user, get_user

router = APIRouter()

_COLOR_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
_PRESENCE = {"online", "away", "dnd", "invisible"}
_REACTIONS = {"❤️", "🔥", "😂", "👍", "😮", "😢", "🎵", "🙌"}


def _now() -> float:
    return time.time()


def _clean(value: str | None, limit: int) -> str:
    return (value or "").strip()[:limit]


def _color(value: str | None, default: str) -> str:
    value = (value or "").strip()
    return value if _COLOR_RE.match(value) else default


def _preview(message) -> str:
    """Chat-list preview that never calls a deleted text message a track."""
    if message.deleted:
        return "message deleted"
    if message.body:
        return message.body[:120]
    return "🎵 shared a track" if message.kind == "track" else ""


def _profile(session: Session, user_id: int, create: bool = True) -> SocialProfile:
    row = session.query(SocialProfile).filter_by(user_id=user_id).first()
    if row is None and create:
        row = SocialProfile(user_id=user_id)
        session.add(row)
        session.flush()
    return row


def _touch(session: Session, user_id: int) -> None:
    profile = _profile(session, user_id)
    profile.last_seen = _now()


def _are_friends(session: Session, a: int, b: int) -> bool:
    return (
        session.query(Friendship)
        .filter(
            Friendship.status == "accepted",
            or_(
                and_(Friendship.requester_id == a, Friendship.addressee_id == b),
                and_(Friendship.requester_id == b, Friendship.addressee_id == a),
            ),
        )
        .first()
        is not None
    )


def _can_see(session: Session, viewer_id: int, user_id: int, profile) -> bool:
    """Whether `viewer_id` may see private profile details of `user_id`."""
    if viewer_id == user_id:
        return True
    if not profile.friends_only:
        return True
    return _are_friends(session, viewer_id, user_id)


def _avatar_version(profile) -> str:
    """Stable, short cache key for an avatar. Empty when no avatar is set."""
    if not profile.avatar:
        return ""
    return hashlib.sha256(profile.avatar.encode("ascii")).hexdigest()[:12]


def _friend_state(session: Session, me: int, other: int) -> str:
    if me == other:
        return "self"
    row = (
        session.query(Friendship)
        .filter(
            or_(
                and_(Friendship.requester_id == me, Friendship.addressee_id == other),
                and_(Friendship.requester_id == other, Friendship.addressee_id == me),
            )
        )
        .first()
    )
    if row is None:
        return "none"
    if row.status == "accepted":
        return "friend"
    return "outgoing" if row.requester_id == me else "incoming"


def _person_dto(
    session: Session, user: User, viewer_id: int, include_state: bool = True
) -> dict[str, Any]:
    profile = _profile(session, user.id)
    private = not _can_see(session, viewer_id, user.id, profile)
    now = _now()
    status_live = bool(profile.status_text) and (
        not profile.status_until or profile.status_until > now
    )
    visible_presence = "invisible" if private else profile.presence
    dto: dict[str, Any] = {
        "id": user.id,
        "username": user.username,
        "role": user.role,
        "display_name": profile.display_name,
        "accent": profile.accent,
        "banner": profile.banner,
        "presence": visible_presence,
        "last_seen": 0.0 if private else profile.last_seen,
        "online": not private
        and now - profile.last_seen < 90
        and profile.presence != "invisible",
        "status_text": "" if private or not status_live else profile.status_text,
        "status_emoji": "" if private or not status_live else profile.status_emoji,
        "status_until": 0 if private else profile.status_until,
        "avatar_url": ""
        if private or not profile.avatar
        else f"/api/social/avatar/{user.id}",
        "avatar_version": "" if private else _avatar_version(profile),
        "friends_only": bool(profile.friends_only),
    }
    if not private:
        dto["bio"] = profile.bio
    else:
        dto["bio"] = ""
    if include_state:
        dto["friend_state"] = _friend_state(session, viewer_id, user.id)
    return dto


def _room_dto(session: Session, room: ChatRoom, user_id: int) -> dict[str, Any]:
    members = (
        session.query(RoomMember).filter_by(room_id=room.id).order_by(RoomMember.id).all()
    )
    mine = next((m for m in members if m.user_id == user_id), None)
    last = (
        session.query(ChatMessage)
        .filter_by(room_id=room.id, deleted=0)
        .order_by(ChatMessage.id.desc())
        .first()
    )
    unread = (
        session.query(func.count(ChatMessage.id))
        .filter(
            ChatMessage.room_id == room.id,
            ChatMessage.id > (mine.last_read if mine else 0),
            ChatMessage.sender_id != user_id,
            ChatMessage.deleted == 0,
        )
        .scalar()
        or 0
    )
    name, avatar_url, accent = room.name, "", "#7DCFFF"
    if room.is_dm:
        other_id = next((m.user_id for m in members if m.user_id != user_id), None)
        if other_id is not None:
            other = session.query(User).get(other_id)
            profile = _profile(session, other_id)
            if other:
                name = other.username
            avatar_url = (
                f"/api/social/avatar/{other_id}"
                if profile.avatar and _can_see(session, user_id, other_id, profile)
                else ""
            )
            accent = profile.accent
    return {
        "id": room.id,
        "name": name,
        "topic": room.topic,
        "is_dm": bool(room.is_dm),
        "created_at": room.created_at,
        "member_count": len(members),
        "accent": accent,
        "avatar_url": avatar_url,
        "unread": unread,
        "last_message": "" if last is None else _preview(last),
        "last_at": None if last is None else last.created_at,
    }


def _message_dto(session: Session, msg: ChatMessage, viewer_id: int) -> dict[str, Any]:
    sender = session.query(User).get(msg.sender_id)
    profile = _profile(session, msg.sender_id)
    reactions: dict[str, dict[str, Any]] = {}
    for reaction in (
        session.query(MessageReaction).filter_by(message_id=msg.id).order_by(
            MessageReaction.id
        )
    ):
        entry = reactions.setdefault(
            reaction.emoji, {"emoji": reaction.emoji, "count": 0, "mine": False}
        )
        entry["count"] += 1
        if reaction.user_id == viewer_id:
            entry["mine"] = True

    track: dict[str, Any] | None = None
    if msg.kind == "track" and msg.track_id is not None:
        row = session.query(Track).get(msg.track_id)
        if row is not None:
            album = session.query(Album).get(row.album_id) if row.album_id else None
            track = {
                "id": row.id,
                "title": row.title,
                "artist": row.artist,
                "album": album.name if album else "",
                "album_id": row.album_id,
                "duration": row.duration,
            }

    return {
        "id": msg.id,
        "room_id": msg.room_id,
        "sender_id": msg.sender_id,
        "sender": sender.username if sender else "unknown",
        "display_name": profile.display_name,
        "accent": profile.accent,
        "avatar_url": (
            f"/api/social/avatar/{msg.sender_id}"
            if profile.avatar and _can_see(session, viewer_id, msg.sender_id, profile)
            else ""
        ),
        "body": "" if msg.deleted else msg.body,
        "kind": msg.kind,
        "track": track,
        "deleted": bool(msg.deleted),
        "created_at": msg.created_at,
        "reactions": list(reactions.values()),
    }


def _member(session: Session, room_id: int, user_id: int) -> RoomMember:
    row = (
        session.query(RoomMember)
        .filter_by(room_id=room_id, user_id=user_id)
        .first()
    )
    if row is None:
        raise HTTPException(status_code=404, detail="Room not found")
    return row


# ------------------------------------------------------------------- bodies


class ProfileUpdate(BaseModel):
    display_name: str | None = Field(default=None, max_length=48)
    bio: str | None = Field(default=None, max_length=280)
    status_text: str | None = Field(default=None, max_length=120)
    status_emoji: str | None = Field(default=None, max_length=16)
    status_minutes: int | None = Field(default=None, ge=0, le=10080)
    accent: str | None = Field(default=None, max_length=9)
    banner: str | None = Field(default=None, max_length=9)
    presence: str | None = Field(default=None, max_length=16)
    friends_only: bool | None = None


class AvatarBody(BaseModel):
    data: str = Field(min_length=1, max_length=2_400_000)


class RoomCreate(BaseModel):
    name: str = Field(min_length=1, max_length=64)
    topic: str = Field(default="", max_length=160)


class MessageCreate(BaseModel):
    body: str = Field(default="", max_length=2000)
    kind: str = Field(default="text", max_length=8)
    track_id: int | None = None


class ReactionBody(BaseModel):
    emoji: str = Field(min_length=1, max_length=16)


class PresenceBody(BaseModel):
    presence: str = Field(min_length=1, max_length=16)


# ------------------------------------------------------------------ profile


@router.get("/api/social/profile")
def my_profile(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        _touch(session, account.id)
        return _person_dto(session, account, account.id)


@router.patch("/api/social/profile")
def update_profile(
    body: ProfileUpdate, user: str = Depends(verify)
) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        profile = _profile(session, account.id)
        for field in ("display_name", "bio", "status_text", "status_emoji"):
            value = getattr(body, field)
            if value is not None:
                setattr(profile, field, _clean(value, 280))
        if body.status_emoji is not None:
            profile.status_emoji = _clean(body.status_emoji, 16)
        if body.status_text is not None:
            profile.status_text = _clean(body.status_text, 120)
            if not profile.status_text:
                # Clearing the status always clears its expiry, even when the
                # client still sends a stale duration.
                profile.status_until = 0.0
        if body.status_minutes is not None and profile.status_text:
            profile.status_until = (
                0.0
                if body.status_minutes == 0
                else _now() + body.status_minutes * 60
            )
        if body.accent is not None:
            profile.accent = _color(body.accent, profile.accent)
        if body.banner is not None:
            profile.banner = _color(body.banner, profile.banner)
        if body.presence is not None:
            presence = body.presence.strip().lower()
            profile.presence = presence if presence in _PRESENCE else profile.presence
        if body.friends_only is not None:
            profile.friends_only = int(body.friends_only)
        profile.updated_at = _now()
        _touch(session, account.id)
        return _person_dto(session, account, account.id)


@router.post("/api/social/profile/avatar")
def upload_avatar(body: AvatarBody, user: str = Depends(verify)) -> dict[str, Any]:
    raw = body.data.strip()
    if "," in raw and raw.startswith("data:"):
        raw = raw.split(",", 1)[1]
    try:
        image = base64.b64decode(raw, validate=True)
    except (binascii.Error, ValueError):
        raise HTTPException(status_code=400, detail="Invalid image data")
    if not image.startswith((b"\x89PNG", b"\xff\xd8\xff", b"RIFF", b"GIF8")):
        raise HTTPException(status_code=400, detail="Use a PNG, JPEG, WebP or GIF")
    if len(image) > 1_500_000:
        raise HTTPException(status_code=400, detail="Image is too large")
    with session_scope() as session:
        account = get_user(session, user)
        profile = _profile(session, account.id)
        profile.avatar = base64.b64encode(image).decode("ascii")
        profile.updated_at = _now()
        _touch(session, account.id)
        return _person_dto(session, account, account.id)


@router.delete("/api/social/profile/avatar")
def remove_avatar(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        profile = _profile(session, account.id)
        profile.avatar = None
        profile.updated_at = _now()
        _touch(session, account.id)
        return _person_dto(session, account, account.id)


@router.get("/api/social/avatar/{user_id}")
def get_avatar(user_id: int, user: str = Depends(verify_flexible)) -> Response:
    with session_scope() as session:
        viewer = get_user(session, user)
        profile = _profile(session, user_id, create=False)
        if profile is None or not profile.avatar:
            raise HTTPException(status_code=404, detail="No avatar set")
        # A private profile is only visible to its owner and accepted friends.
        # The direct image URL must enforce the same rule as the profile DTO.
        if not _can_see(session, viewer.id, user_id, profile):
            raise HTTPException(status_code=404, detail="No avatar set")
        try:
            image = base64.b64decode(profile.avatar, validate=True)
        except (binascii.Error, ValueError):
            raise HTTPException(status_code=404, detail="No avatar set")
        media = "image/png"
        if image.startswith(b"\xff\xd8\xff"):
            media = "image/jpeg"
        elif image.startswith(b"RIFF") and image[8:12] == b"WEBP":
            media = "image/webp"
        elif image.startswith(b"GIF8"):
            media = "image/gif"
        version = _avatar_version(profile)
        return Response(
            content=image,
            media_type=media,
            headers={
                "Cache-Control": "private, max-age=31536000, immutable",
                "ETag": f'"{version}"',
            },
        )


@router.post("/api/social/presence")
def set_presence(body: PresenceBody, user: str = Depends(verify)) -> dict[str, Any]:
    value = body.presence.strip().lower()
    if value not in _PRESENCE:
        raise HTTPException(status_code=400, detail="Unknown presence")
    with session_scope() as session:
        account = get_user(session, user)
        profile = _profile(session, account.id)
        profile.presence = value
        profile.last_seen = _now()
        return {"ok": True, "presence": value}


# ------------------------------------------------------------------ friends


@router.get("/api/social/people")
def people(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        _touch(session, account.id)
        rows = (
            session.query(User)
            .filter(User.id != account.id, User.active == 1)
            .order_by(User.username)
            .all()
        )
        return {
            "people": [_person_dto(session, row, account.id) for row in rows],
            "me": _person_dto(session, account, account.id),
        }


@router.get("/api/social/friends")
def friends(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        _touch(session, account.id)
        ids = [
            row.requester_id if row.addressee_id == account.id else row.addressee_id
            for row in session.query(Friendship)
            .filter(
                Friendship.status == "accepted",
                or_(
                    Friendship.requester_id == account.id,
                    Friendship.addressee_id == account.id,
                ),
            )
            .all()
        ]
        result = []
        for user_id in ids:
            row = session.query(User).get(user_id)
            if row and row.active:
                result.append(_person_dto(session, row, account.id))
        return {"friends": result}


@router.post("/api/social/friends/{user_id}/request")
def friend_request(user_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        other = find_user(session, user_id)
        if other.id == account.id:
            raise HTTPException(status_code=400, detail="That's you")
        if not other.active:
            raise HTTPException(status_code=404, detail="User not found")
        state = _friend_state(session, account.id, other.id)
        if state in ("friend", "outgoing", "incoming"):
            # Requests are idempotent and only the recipient accepts. Auto-
            # accepting here allowed two opposing requests to race.
            return {"ok": True, "state": state}
        session.add(
            Friendship(
                requester_id=account.id,
                addressee_id=other.id,
                status="pending",
                created_at=_now(),
            )
        )
        return {"ok": True, "state": "outgoing"}


@router.post("/api/social/friends/{user_id}/accept")
def friend_accept(user_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        find_user(session, user_id)
        row = (
            session.query(Friendship)
            .filter_by(requester_id=user_id, addressee_id=account.id, status="pending")
            .first()
        )
        if row is None:
            raise HTTPException(status_code=404, detail="No friend request found")
        row.status = "accepted"
        return {"ok": True, "state": "friend"}


@router.delete("/api/social/friends/{user_id}")
def friend_remove(user_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        rows = (
            session.query(Friendship)
            .filter(
                or_(
                    and_(
                        Friendship.requester_id == account.id,
                        Friendship.addressee_id == user_id,
                    ),
                    and_(
                        Friendship.requester_id == user_id,
                        Friendship.addressee_id == account.id,
                    ),
                )
            )
            .all()
        )
        for row in rows:
            session.delete(row)
        return {"ok": True}


# -------------------------------------------------------------------- rooms


@router.post("/api/social/dm/{user_id}")
def open_dm(user_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        other = find_user(session, user_id)
        if other.id == account.id:
            raise HTTPException(status_code=400, detail="That's you")
        if not other.active:
            raise HTTPException(status_code=404, detail="User not found")
        low, high = sorted((account.id, other.id))
        key = f"{low}:{high}"
        room = session.query(ChatRoom).filter_by(dm_key=key).first()
        if room is None:
            room = ChatRoom(
                name="", topic="", created_by=account.id, is_dm=1, dm_key=key,
                created_at=_now(),
            )
            session.add(room)
            session.flush()
            session.add_all(
                [
                    RoomMember(room_id=room.id, user_id=low),
                    RoomMember(room_id=room.id, user_id=high),
                ]
            )
            # Sessions here use autoflush=False, so make the new members
            # queryable before the membership check below.
            session.flush()
        _member(session, room.id, account.id)
        return _room_dto(session, room, account.id)


@router.get("/api/social/rooms")
def rooms(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        _touch(session, account.id)
        room_ids = [
            row.room_id
            for row in session.query(RoomMember)
            .filter_by(user_id=account.id)
            .all()
        ]
        found = [
            _room_dto(session, room, account.id)
            for room in session.query(ChatRoom)
            .filter(ChatRoom.id.in_(room_ids))
            .all()
        ]
        found.sort(key=lambda item: item["last_at"] or 0, reverse=True)
        return {"rooms": found}


@router.post("/api/social/rooms")
def create_room(body: RoomCreate, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        room = ChatRoom(
            name=_clean(body.name, 64),
            topic=_clean(body.topic, 160),
            created_by=account.id,
            is_dm=0,
            created_at=_now(),
        )
        session.add(room)
        session.flush()
        session.add(RoomMember(room_id=room.id, user_id=account.id, last_read=0))
        return _room_dto(session, room, account.id)


@router.post("/api/social/rooms/{room_id}/join")
def join_room(room_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        room = session.query(ChatRoom).get(room_id)
        if room is None or room.is_dm:
            raise HTTPException(status_code=404, detail="Room not found")
        existing = (
            session.query(RoomMember)
            .filter_by(room_id=room_id, user_id=account.id)
            .first()
        )
        if existing is None:
            session.add(RoomMember(room_id=room_id, user_id=account.id))
        return _room_dto(session, room, account.id)


@router.get("/api/social/rooms/{room_id}/members")
def room_members(room_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        _member(session, room_id, account.id)
        ids = [
            row.user_id
            for row in session.query(RoomMember).filter_by(room_id=room_id).all()
        ]
        result = []
        for user_id in ids:
            row = session.query(User).get(user_id)
            if row:
                result.append(_person_dto(session, row, account.id))
        return {"members": result}


@router.post("/api/social/rooms/{room_id}/read")
def mark_read(room_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        member = _member(session, room_id, account.id)
        latest = (
            session.query(func.max(ChatMessage.id))
            .filter_by(room_id=room_id)
            .scalar()
        )
        member.last_read = latest or 0
        return {"ok": True, "last_read": member.last_read}


@router.get("/api/social/rooms/{room_id}/messages")
def messages(
    room_id: int,
    before: int | None = None,
    limit: int = 50,
    user: str = Depends(verify),
) -> dict[str, Any]:
    limit = max(1, min(limit, 100))
    with session_scope() as session:
        account = get_user(session, user)
        _member(session, room_id, account.id)
        query = session.query(ChatMessage).filter_by(room_id=room_id)
        if before is not None:
            query = query.filter(ChatMessage.id < before)
        rows = query.order_by(ChatMessage.id.desc()).limit(limit).all()
        return {
            "messages": [
                _message_dto(session, row, account.id) for row in reversed(rows)
            ]
        }


@router.post("/api/social/rooms/{room_id}/messages")
def send_message(
    room_id: int, body: MessageCreate, user: str = Depends(verify)
) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        member = _member(session, room_id, account.id)
        kind = body.kind.strip().lower()
        if kind not in {"text", "track"}:
            raise HTTPException(status_code=400, detail="Unknown message type")
        track_id = None
        text = _clean(body.body, 2000)
        if kind == "track":
            if body.track_id is None:
                raise HTTPException(status_code=400, detail="No track selected")
            track = session.query(Track).get(body.track_id)
            if track is None:
                raise HTTPException(status_code=404, detail="Track not found")
            track_id = track.id
        elif not text:
            raise HTTPException(status_code=400, detail="Message is empty")
        message = ChatMessage(
            room_id=room_id,
            sender_id=account.id,
            body=text,
            kind=kind,
            track_id=track_id,
            created_at=_now(),
        )
        session.add(message)
        session.flush()
        member.last_read = message.id
        return _message_dto(session, message, account.id)


@router.post("/api/social/messages/{message_id}/react")
def react(
    message_id: int, body: ReactionBody, user: str = Depends(verify)
) -> dict[str, Any]:
    emoji = body.emoji.strip()[:16]
    if not emoji:
        raise HTTPException(status_code=400, detail="No emoji")
    with session_scope() as session:
        account = get_user(session, user)
        message = session.query(ChatMessage).get(message_id)
        if message is None:
            raise HTTPException(status_code=404, detail="Message not found")
        _member(session, message.room_id, account.id)
        existing = (
            session.query(MessageReaction)
            .filter_by(message_id=message_id, user_id=account.id, emoji=emoji)
            .first()
        )
        if existing:
            session.delete(existing)
            added = False
        else:
            session.add(
                MessageReaction(
                    message_id=message_id,
                    user_id=account.id,
                    emoji=emoji,
                    created_at=_now(),
                )
            )
            added = True
        return {"ok": True, "added": added, "emoji": emoji}


@router.delete("/api/social/messages/{message_id}")
def delete_message(message_id: int, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        message = session.query(ChatMessage).get(message_id)
        if message is None:
            raise HTTPException(status_code=404, detail="Message not found")
        if message.sender_id != account.id:
            raise HTTPException(status_code=403, detail="Not your message")
        message.deleted = 1
        message.body = ""
        return {"ok": True}

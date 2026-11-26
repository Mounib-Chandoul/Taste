"""Music Lab HTTP API.

Contract is additive: every response from v1 keeps its original fields, so
existing app builds continue to work while new clients can use search, ETag
revalidation, genres, and playlist ordering.
"""

from __future__ import annotations

import asyncio
import json
import mimetypes
import os
import re
import time
from contextlib import asynccontextmanager
from typing import Any

from fastapi import Depends, FastAPI, Header, HTTPException, Request, Response
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field, conint, model_validator
from sqlalchemy import func, text
from sqlalchemy.orm import Session

from .auth import issue_media_token, issue_token, login as auth_login
from .auth import revoke, verify, verify_admin, verify_flexible
from .config import COVERS_DIR, MUSIC_DIR, PORTAL_WEB_DIR, SCAN_ON_START, WEB_DIR
from .db import get_db, get_meta, init_db, session_scope
from .models import (
    Album,
    PlaybackState,
    PlayHistory,
    Playlist,
    PlaylistTrack,
    Track,
    User,
)
from .portal import router as portal_router
from .scanner import ensure_cover_path, is_scanning, scan_library
from .security import SecurityMiddleware
from .search import fts_available, search_ids
from .social import router as social_router
from .users import (
    active_admin_count,
    find_user,
    get_user,
    hash_password,
    mark_bootstrap_password,
    normalize_username,
    require_admin,
    user_dto,
    validate_password,
    verify_password,
)

CHUNK = 64 * 1024
_MAX_PLAYBACK_QUEUE = 2000
_MAX_POSITION_MS = 24 * 60 * 60 * 1000  # one day, in milliseconds

MIME = {
    ".mp3": "audio/mpeg",
    ".flac": "audio/flac",
    ".m4a": "audio/mp4",
    ".mp4": "audio/mp4",
    ".ogg": "audio/ogg",
    ".opus": "audio/ogg",
    ".wav": "audio/wav",
    ".wma": "audio/x-ms-wma",
    ".aac": "audio/aac",
}


@asynccontextmanager
async def lifespan(_app: FastAPI):
    init_db()
    # Scan off the event loop so the server can answer immediately.
    if SCAN_ON_START and MUSIC_DIR and os.path.isdir(MUSIC_DIR):
        await asyncio.to_thread(scan_library, MUSIC_DIR)
    yield


app = FastAPI(title="Music Lab", version="0.2.0", lifespan=lifespan)
app.add_middleware(SecurityMiddleware)
app.include_router(portal_router)
app.include_router(social_router)


# ------------------------------------------------------------------ helpers


def _within(path: str, root: str) -> bool:
    """Defence in depth: never serve a file outside the expected directory."""
    if not path or not root:
        return False
    try:
        target = os.path.abspath(path)
        base = os.path.abspath(root)
        return os.path.commonpath([target, base]) == base
    except (ValueError, OSError):
        return False


def _album_dto(album: Album) -> dict[str, Any]:
    return {
        "id": album.id,
        "name": album.name,
        "artist": album.artist,
        "year": album.year,
        "cover": f"/api/cover/{album.id}",
    }


def _track_dto(track: Track, album_name: str | None = None) -> dict[str, Any]:
    return {
        "id": track.id,
        "uid": track.uid,
        "title": track.title,
        "artist": track.artist,
        "album": album_name,
        "album_id": track.album_id,
        "track_no": track.track_no,
        "disc_no": track.disc_no,
        "genre": track.genre,
        "duration": track.duration,
        "size": track.size,
        "ext": track.ext,
        "stream": f"/api/stream/{track.id}",
        "download": f"/api/download/{track.id}",
    }


def _track_info(track_id: int) -> dict[str, Any]:
    """Return plain values, never a detached ORM object."""
    with session_scope() as session:
        track = session.get(Track, track_id)
        if track is None:
            raise HTTPException(status_code=404, detail="Track not found")
        info = {
            "id": track.id,
            "path": track.path,
            "size": int(track.size or 0),
            "ext": track.ext,
            "mime": MIME.get(track.ext, "application/octet-stream"),
        }
    if not _within(info["path"], MUSIC_DIR) or not os.path.isfile(info["path"]):
        raise HTTPException(status_code=404, detail="Track file missing")
    return info


def _parse_range(header: str, size: int) -> tuple[int, int, bool]:
    """Return (start, end, partial). Raises 416 for unsatisfiable ranges."""
    if size <= 0:
        raise HTTPException(status_code=416, detail="Range not satisfiable")
    raw = header.strip()
    if "," in raw:
        # Multi-part ranges are pointless for audio players; reject clearly.
        raise HTTPException(status_code=416, detail="Multiple ranges not supported")
    match = re.fullmatch(r"bytes=(\d*)-(\d*)", raw)
    if not match or (not match.group(1) and not match.group(2)):
        raise HTTPException(status_code=416, detail="Malformed Range header")

    start_s, end_s = match.group(1), match.group(2)
    if not start_s:  # suffix range: last N bytes
        count = int(end_s)
        if count <= 0:
            raise HTTPException(status_code=416, detail="Range not satisfiable")
        start = max(0, size - count)
        end = size - 1
    else:
        start = int(start_s)
        end = int(end_s) if end_s else size - 1
        end = min(end, size - 1)

    if start >= size or start > end:
        raise HTTPException(status_code=416, detail="Range not satisfiable")
    return start, end, True


# -------------------------------------------------------------------- auth


class LoginBody(BaseModel):
    username: str
    password: str


@app.post("/api/login")
def do_login(body: LoginBody, request: Request):
    client_ip = request.client.host if request.client else ""
    return auth_login(body.username, body.password, client_ip)


@app.post("/api/logout")
def do_logout(authorization: str | None = Header(default=None)):
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Missing token")
    revoke(authorization.split(" ", 1)[1].strip())
    return {"ok": True}


# ------------------------------------------------------------------ users


class PasswordChange(BaseModel):
    current_password: str
    new_password: str


class UserCreate(BaseModel):
    username: str
    password: str
    role: str = "user"


class UserUpdate(BaseModel):
    role: str | None = None
    active: bool | None = None
    password: str | None = None
    revoke_sessions: bool = False


@app.get("/api/me")
def current_account(user: str = Depends(verify)):
    with session_scope() as session:
        row = get_user(session, user)
        if row is None:
            raise HTTPException(status_code=404, detail="User not found")
        return user_dto(row)


@app.post("/api/me/password")
def change_own_password(body: PasswordChange, user: str = Depends(verify)):
    with session_scope() as session:
        row = get_user(session, user)
        if row is None or not verify_password(body.current_password, row.password_hash):
            raise HTTPException(status_code=400, detail="Current password is incorrect")
        now_ms = int(time.time() * 1000)
        row.password_hash = hash_password(validate_password(body.new_password))
        # Password changes invalidate every other session, including media
        # tokens issued before the change. A fresh token is returned so the
        # current device stays signed in.
        row.token_epoch = now_ms
        mark_bootstrap_password(session, row.username, body.new_password)
        fresh = issue_token(row.username, issued_ms=now_ms + 1)
        media, media_ttl = issue_media_token(row.username, issued_ms=now_ms + 1)
        return {
            "ok": True,
            "token": fresh,
            "media_token": media,
            "media_expires_in": media_ttl,
        }


@app.get("/api/media-token")
def media_token(user: str = Depends(verify)):
    """Short-lived token for media URLs, so full tokens never enter logs."""
    token, ttl = issue_media_token(user)
    return {"token": token, "expires_in": ttl}


@app.get("/api/users")
def list_users(user: str = Depends(verify_admin)):
    with session_scope() as session:
        rows = session.query(User).order_by(User.id).all()
        return {"users": [user_dto(row) for row in rows]}


@app.post("/api/users")
def create_user(body: UserCreate, user: str = Depends(verify_admin)):
    name = normalize_username(body.username)
    password = validate_password(body.password)
    role = "admin" if body.role == "admin" else "user"
    with session_scope() as session:
        require_admin(session, user)
        if get_user(session, name) is not None:
            raise HTTPException(status_code=409, detail="Username already exists")
        row = User(
            username=name,
            password_hash=hash_password(password),
            role=role,
            active=1,
            token_epoch=0.0,
            created_at=time.time(),
        )
        session.add(row)
        session.flush()
        return user_dto(row)


@app.patch("/api/users/{user_id}")
def update_user(user_id: int, body: UserUpdate, user: str = Depends(verify_admin)):
    with session_scope() as session:
        require_admin(session, user)
        row = find_user(session, user_id)

        if body.role is not None:
            role = "admin" if body.role == "admin" else "user"
            if (
                row.role == "admin"
                and role != "admin"
                and active_admin_count(session) <= 1
            ):
                raise HTTPException(
                    status_code=400, detail="At least one active admin is required"
                )
            row.role = role

        if body.active is not None:
            active = bool(body.active)
            if (
                row.role == "admin"
                and not active
                and active_admin_count(session) <= 1
            ):
                raise HTTPException(
                    status_code=400, detail="At least one active admin is required"
                )
            row.active = 1 if active else 0

        if body.password:
            row.password_hash = hash_password(validate_password(body.password))
            mark_bootstrap_password(session, row.username, body.password)

        if body.revoke_sessions:
            row.token_epoch = time.time() * 1000
        return user_dto(row)


@app.post("/api/users/{user_id}/revoke")
def revoke_user_sessions(user_id: int, user: str = Depends(verify_admin)):
    with session_scope() as session:
        require_admin(session, user)
        row = find_user(session, user_id)
        row.token_epoch = time.time() * 1000
        return {"ok": True}


@app.delete("/api/users/{user_id}")
def delete_user(user_id: int, user: str = Depends(verify_admin)):
    with session_scope() as session:
        require_admin(session, user)
        row = find_user(session, user_id)
        if row.username == user:
            raise HTTPException(status_code=400, detail="You cannot delete your own account")
        if row.role == "admin" and active_admin_count(session) <= 1:
            raise HTTPException(
                status_code=400, detail="At least one active admin is required"
            )

        owned = [
            playlist.id
            for playlist in session.query(Playlist)
            .filter(Playlist.owner == row.username)
            .all()
        ]
        if owned:
            session.query(PlaylistTrack).filter(
                PlaylistTrack.playlist_id.in_(owned)
            ).delete(synchronize_session=False)
            session.query(Playlist).filter(Playlist.id.in_(owned)).delete(
                synchronize_session=False
            )
        # Tokens for a deleted username fail validation at the user lookup,
        # so no separate denylist write is needed here.
        session.delete(row)
        return {"ok": True}


# ------------------------------------------------------------- health/meta


@app.get("/health")
def health():
    """Unauthenticated liveness probe for launchers and reverse proxies."""
    return {"ok": True, "service": "music-lab"}


@app.post("/api/scan")
def do_scan(user: str = Depends(verify_admin)):
    if not MUSIC_DIR or not os.path.isdir(MUSIC_DIR):
        raise HTTPException(status_code=400, detail=f"MUSIC_DIR not found: {MUSIC_DIR!r}")
    started = scan_library(MUSIC_DIR)
    return {"status": "scanning" if started else "already_scanning", "scanning": is_scanning()}


@app.get("/api/status")
def status(user: str = Depends(verify)):
    with session_scope() as session:
        payload = {
            "scanning": is_scanning(),
            "tracks": session.query(Track).count(),
            "albums": session.query(Album).count(),
            "version": get_meta(session),
            "search_engine": "fts5-trigram" if fts_available() else "substring-fallback",
        }
        # The host filesystem path is useful to the owner, not to listeners.
        account = get_user(session, user)
        if account is not None and account.role == "admin":
            payload["music_dir"] = MUSIC_DIR
        return payload


# ----------------------------------------------------------------- library


@app.get("/api/library")
def library(request: Request, user: str = Depends(verify)):
    """Full library dump.

    Clients may send ``If-None-Match: <version>``; an unchanged library
    answers 304 with no body, which makes periodic sync essentially free.
    """
    with session_scope() as session:
        version = get_meta(session)
        etag = f'W/"{version}"'
        if request.headers.get("if-none-match", "").strip() in {etag, version}:
            return Response(status_code=304, headers={"ETag": etag})

        albums = session.query(Album).order_by(Album.artist, Album.name, Album.id).all()
        tracks = (
            session.query(Track)
            .outerjoin(Album, Track.album_id == Album.id)
            .order_by(Track.artist, Album.name, Track.disc_no, Track.track_no, Track.id)
            .all()
        )
        album_names = {a.id: a.name for a in albums}
        payload = {
            "version": version,
            "albums": [_album_dto(a) for a in albums],
            "tracks": [_track_dto(t, album_names.get(t.album_id)) for t in tracks],
        }
    return JSONResponse(payload, headers={"ETag": etag})


@app.get("/api/genres")
def genres(user: str = Depends(verify)):
    with session_scope() as session:
        rows = (
            session.execute(
                text(
                    "SELECT genre, count(*) AS n FROM tracks "
                    "WHERE genre IS NOT NULL AND trim(genre) <> '' "
                    "GROUP BY genre ORDER BY n DESC, genre COLLATE NOCASE"
                )
            )
            .all()
        )
        return {"genres": [{"name": name, "count": int(count)} for name, count in rows]}


@app.get("/api/random")
def random_tracks(limit: int = 20, user: str = Depends(verify)):
    limit = max(1, min(limit, 100))
    with session_scope() as session:
        tracks = (
            session.query(Track)
            .outerjoin(Album, Track.album_id == Album.id)
            .order_by(func.random())
            .limit(limit)
            .all()
        )
        album_names = {
            a.id: a.name for a in session.query(Album).filter(
                Album.id.in_([t.album_id for t in tracks])
            )
        }
        return {"tracks": [_track_dto(t, album_names.get(t.album_id)) for t in tracks]}


# ------------------------------------------------------------------ search


class SearchResponse(BaseModel):
    query: str
    tracks: list[dict[str, Any]]
    albums: list[dict[str, Any]]
    artists: list[dict[str, Any]]


@app.get("/api/search", response_model=SearchResponse)
def search(q: str = "", limit: int = 30, user: str = Depends(verify)):
    """Ranked substring search across tracks, albums and artists.

    ``q`` is accent-insensitive and works on partial words ("midn", "m83").
    Results are grouped, each group capped at ``limit`` (max 50).
    """
    limit = max(1, min(limit, 50))
    with session_scope() as session:
        ids = search_ids(session, q, limit)

        tracks: list[dict[str, Any]] = []
        if ids["tracks"]:
            found = session.query(Track).filter(Track.id.in_(ids["tracks"])).all()
            by_id = {t.id: t for t in found}
            album_ids = [t.album_id for t in by_id.values()]
            album_names = {
                a.id: a.name
                for a in session.query(Album).filter(Album.id.in_(album_ids)).all()
            }
            for track_id in ids["tracks"]:
                track = by_id.get(int(track_id))
                if track:
                    tracks.append(_track_dto(track, album_names.get(track.album_id)))

        albums: list[dict[str, Any]] = []
        if ids["albums"]:
            found_albums = session.query(Album).filter(Album.id.in_(ids["albums"])).all()
            by_album = {a.id: a for a in found_albums}
            for album_id in ids["albums"]:
                album = by_album.get(int(album_id))
                if album:
                    albums.append(_album_dto(album))

        artists: list[dict[str, Any]] = []
        if ids["artists"]:
            counts = dict(
                session.query(Track.artist, func.count())
                .filter(Track.artist.in_(ids["artists"]))
                .group_by(Track.artist)
                .all()
            )
            for name in ids["artists"]:
                artists.append({"name": name, "track_count": int(counts.get(name, 0))})

        return {"query": q, "tracks": tracks, "albums": albums, "artists": artists}


# ------------------------------------------------- history / recommendations


class PlayBody(BaseModel):
    track_id: int


class PlaybackBody(BaseModel):
    queue: list[conint(strict=True, gt=0)] = Field(
        default_factory=list, max_length=_MAX_PLAYBACK_QUEUE
    )
    index: int = Field(default=0, ge=0)
    position_ms: int = Field(default=0, ge=0, le=_MAX_POSITION_MS)

    @model_validator(mode="after")
    def _index_within_queue(self) -> "PlaybackBody":
        if self.queue:
            if self.index >= len(self.queue):
                raise ValueError("Playback index outside the queue")
        elif self.index != 0:
            raise ValueError("Playback index must be 0 when the queue is empty")
        return self


def _now_ms() -> int:
    return int(time.time() * 1000)


def _playback_dto(state: PlaybackState | None) -> dict[str, Any]:
    if state is None:
        return {"queue": [], "index": 0, "position_ms": 0, "updated_at": 0}
    try:
        queue = [int(value) for value in json.loads(state.queue_json or "[]")]
    except (TypeError, ValueError):
        queue = []
    return {
        "queue": queue,
        "index": state.index,
        "position_ms": state.position_ms,
        "updated_at": state.updated_at,
    }


@app.post("/api/play")
def record_play(body: PlayBody, user: str = Depends(verify)) -> dict[str, Any]:
    """Count one play. Unknown track IDs are silently ignored (offline sync)."""
    with session_scope() as session:
        account = get_user(session, user)
        if session.get(Track, body.track_id) is None:
            return {"ok": True}
        row = (
            session.query(PlayHistory)
            .filter_by(user_id=account.id, track_id=body.track_id)
            .first()
        )
        now = _now_ms()
        if row is None:
            session.add(
                PlayHistory(
                    user_id=account.id,
                    track_id=body.track_id,
                    play_count=1,
                    last_played_at=now,
                )
            )
            session.flush()
        else:
            row.play_count += 1
            row.last_played_at = now
        return {"ok": True}


@app.get("/api/history")
def play_history(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        rows = (
            session.query(PlayHistory)
            .filter_by(user_id=account.id)
            .order_by(PlayHistory.last_played_at.desc(), PlayHistory.id.desc())
            .limit(100)
            .all()
        )
        return {
            "plays": [
                {
                    "track_id": row.track_id,
                    "play_count": row.play_count,
                    "last_played_at": row.last_played_at,
                }
                for row in rows
            ]
        }


@app.get("/api/recommendations")
def recommendations(user: str = Depends(verify)) -> dict[str, Any]:
    """Library-only picks driven by the listener's own play history."""
    with session_scope() as session:
        account = get_user(session, user)
        tracks = session.query(Track).all()
        if not tracks:
            return {"tracks": [], "reason": "Your library is empty"}
        history = (
            session.query(PlayHistory)
            .filter_by(user_id=account.id)
            .order_by(PlayHistory.last_played_at.desc())
            .all()
        )
        if not history:
            picked = (
                session.query(Track.id).order_by(func.random()).limit(10).all()
            )
            return {
                "tracks": [row[0] for row in picked],
                "reason": "Discover something new from your library",
            }

        by_id = {track.id: track for track in tracks}
        last_played = {row.track_id: row.last_played_at for row in history}
        artist_score: dict[str, int] = {}
        genre_score: dict[str, int] = {}
        for row in history:
            track = by_id.get(row.track_id)
            if track is None:
                continue
            artist_score[track.artist] = (
                artist_score.get(track.artist, 0) + row.play_count
            )
            if track.genre:
                genre_score[track.genre] = (
                    genre_score.get(track.genre, 0) + row.play_count
                )
        top_artists = [
            name
            for name, _ in sorted(
                artist_score.items(), key=lambda item: (-item[1], item[0].lower())
            )[:2]
        ]
        top_genres = [
            name
            for name, _ in sorted(
                genre_score.items(), key=lambda item: (-item[1], item[0].lower())
            )[:2]
        ]
        if not artist_score and not genre_score:
            # History exists, but none of its tracks are in the library now.
            picked = session.query(Track.id).order_by(func.random()).limit(10).all()
            return {
                "tracks": [row[0] for row in picked],
                "reason": "Fresh picks from your library",
            }

        def rank(track: Track) -> tuple[int, int, int]:
            if track.artist in top_artists:
                bucket = 0
            elif track.genre and track.genre in top_genres:
                bucket = 1
            else:
                bucket = 2
            # Never/seldom played tracks come first within each bucket.
            return bucket, last_played.get(track.id, 0), track.id

        picked_ids = [track.id for track in sorted(tracks, key=rank)[:10]]
        labels = top_artists or top_genres
        reason = (
            f"Fresh tracks from artists you play most: {', '.join(labels)}"
            if labels
            else "Fresh picks from your library"
        )
        return {"tracks": picked_ids, "reason": reason}


@app.get("/api/playback")
def get_playback(user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        state = session.get(PlaybackState, account.id)
        return _playback_dto(state)


@app.put("/api/playback")
def put_playback(body: PlaybackBody, user: str = Depends(verify)) -> dict[str, Any]:
    with session_scope() as session:
        account = get_user(session, user)
        state = session.get(PlaybackState, account.id)
        if state is None:
            state = PlaybackState(user_id=account.id)
            session.add(state)
        state.queue_json = json.dumps(body.queue)
        state.index = body.index
        state.position_ms = body.position_ms
        state.updated_at = _now_ms()
        session.flush()
        return {"ok": True}


# ------------------------------------------------------------------- cover


@app.get("/api/cover/{album_id}")
def cover(album_id: int, user: str = Depends(verify_flexible)):
    with session_scope() as session:
        album = session.get(Album, album_id)
        if album is None:
            raise HTTPException(status_code=404, detail="Album not found")
        path = ensure_cover_path(session, album)
    if path and _within(path, COVERS_DIR) and os.path.isfile(path):
        media_type = mimetypes.guess_type(path)[0] or "image/jpeg"
        return FileResponse(
            path,
            media_type=media_type,
            headers={"Cache-Control": "public, max-age=604800, immutable"},
        )
    raise HTTPException(status_code=404, detail="No cover art")


# ------------------------------------------------------------------- audio


@app.api_route("/api/stream/{track_id}", methods=["GET", "HEAD"])
def stream(track_id: int, request: Request, user: str = Depends(verify_flexible)):
    """Range-capable streaming with seeking support."""
    track = _track_info(track_id)
    size = track["size"]
    start, end = 0, max(size - 1, 0)
    partial = False

    range_header = request.headers.get("range")
    if range_header:
        start, end, partial = _parse_range(range_header, size)

    length = end - start + 1 if size > 0 else 0
    headers = {
        "Content-Type": track["mime"],
        "Accept-Ranges": "bytes",
        "Content-Length": str(length),
        "Cache-Control": "no-store",
    }
    if partial:
        headers["Content-Range"] = f"bytes {start}-{end}/{size}"
        status_code = 206
    else:
        status_code = 200

    if request.method == "HEAD":
        return Response(status_code=status_code, headers=headers)

    def generate():
        if length <= 0:
            return
        try:
            with open(track["path"], "rb") as handle:
                handle.seek(start)
                remaining = length
                while remaining > 0:
                    chunk = handle.read(min(CHUNK, remaining))
                    if not chunk:
                        break
                    remaining -= len(chunk)
                    yield chunk
        except OSError:
            # The file may vanish mid-stream (external drive unplugged).
            # Closing the generator is the only safe response at this point.
            return

    return StreamingResponse(generate(), status_code=status_code, headers=headers)


@app.get("/api/download/{track_id}")
def download(track_id: int, user: str = Depends(verify_flexible)):
    """Full file for offline caching (Starlette handles Range requests here)."""
    track = _track_info(track_id)
    return FileResponse(
        track["path"],
        media_type=track["mime"],
        filename=os.path.basename(track["path"]),
        headers={"Accept-Ranges": "bytes"},
    )


# --------------------------------------------------------------- playlists


class PlaylistCreate(BaseModel):
    name: str = Field(min_length=1, max_length=200)


class PlaylistTrackAdd(BaseModel):
    track_id: int


class PlaylistOrder(BaseModel):
    track_ids: list[int]


def _owned_playlist(session: Session, playlist_id: int, user: str) -> Playlist:
    playlist = session.get(Playlist, playlist_id)
    if playlist is None or playlist.owner != user:
        raise HTTPException(status_code=404, detail="Playlist not found")
    return playlist


def _playlist_dto(session: Session, playlist: Playlist) -> dict[str, Any]:
    rows = (
        session.query(PlaylistTrack)
        .filter(PlaylistTrack.playlist_id == playlist.id)
        .order_by(PlaylistTrack.position, PlaylistTrack.id)
        .all()
    )
    return {
        "id": playlist.id,
        "name": playlist.name,
        "track_ids": [row.track_id for row in rows],
    }


@app.get("/api/playlists")
def list_playlists(user: str = Depends(verify)):
    with session_scope() as session:
        playlists = (
            session.query(Playlist)
            .filter(Playlist.owner == user)
            .order_by(Playlist.id.desc())
            .all()
        )
        return {"playlists": [_playlist_dto(session, p) for p in playlists]}


@app.post("/api/playlists")
def create_playlist(body: PlaylistCreate, user: str = Depends(verify)):
    with session_scope() as session:
        playlist = Playlist(name=body.name.strip() or "New playlist", owner=user)
        session.add(playlist)
        session.flush()
        return _playlist_dto(session, playlist)


@app.patch("/api/playlists/{playlist_id}")
def rename_playlist(playlist_id: int, body: PlaylistCreate, user: str = Depends(verify)):
    with session_scope() as session:
        playlist = _owned_playlist(session, playlist_id, user)
        playlist.name = body.name.strip() or playlist.name
        return _playlist_dto(session, playlist)


@app.delete("/api/playlists/{playlist_id}")
def delete_playlist(playlist_id: int, user: str = Depends(verify)):
    with session_scope() as session:
        playlist = _owned_playlist(session, playlist_id, user)
        session.query(PlaylistTrack).filter(
            PlaylistTrack.playlist_id == playlist_id
        ).delete(synchronize_session=False)
        session.delete(playlist)
        return {"ok": True}


@app.post("/api/playlists/{playlist_id}/tracks")
def add_playlist_track(playlist_id: int, body: PlaylistTrackAdd, user: str = Depends(verify)):
    with session_scope() as session:
        _owned_playlist(session, playlist_id, user)
        track = session.get(Track, body.track_id)
        if track is None:
            raise HTTPException(status_code=404, detail="Track not found")
        exists = (
            session.query(PlaylistTrack)
            .filter(
                PlaylistTrack.playlist_id == playlist_id,
                PlaylistTrack.track_id == body.track_id,
            )
            .first()
        )
        if exists is None:
            next_pos = (
                session.query(func.coalesce(func.max(PlaylistTrack.position), -1))
                .filter(PlaylistTrack.playlist_id == playlist_id)
                .scalar()
            ) + 1
            session.add(
                PlaylistTrack(
                    playlist_id=playlist_id, track_id=body.track_id, position=next_pos
                )
            )
            session.flush()
        return _playlist_dto(session, session.get(Playlist, playlist_id))


@app.delete("/api/playlists/{playlist_id}/tracks/{track_id}")
def remove_playlist_track(playlist_id: int, track_id: int, user: str = Depends(verify)):
    with session_scope() as session:
        _owned_playlist(session, playlist_id, user)
        session.query(PlaylistTrack).filter(
            PlaylistTrack.playlist_id == playlist_id,
            PlaylistTrack.track_id == track_id,
        ).delete(synchronize_session=False)
        return _playlist_dto(session, session.get(Playlist, playlist_id))


@app.put("/api/playlists/{playlist_id}/tracks")
def reorder_playlist(playlist_id: int, body: PlaylistOrder, user: str = Depends(verify)):
    """Replace the track order in one transaction (drag-and-drop support)."""
    with session_scope() as session:
        _owned_playlist(session, playlist_id, user)
        unique_ids = list(dict.fromkeys(body.track_ids))
        if unique_ids:
            found = {
                row[0]
                for row in session.query(Track.id).filter(Track.id.in_(unique_ids)).all()
            }
            if len(found) != len(unique_ids):
                raise HTTPException(status_code=404, detail="Unknown track in playlist")

        session.query(PlaylistTrack).filter(
            PlaylistTrack.playlist_id == playlist_id
        ).delete(synchronize_session=False)
        session.add_all(
            PlaylistTrack(playlist_id=playlist_id, track_id=track_id, position=pos)
            for pos, track_id in enumerate(unique_ids)
        )
        session.flush()
        return _playlist_dto(session, session.get(Playlist, playlist_id))


# ------------------------------------------------------------------- web UI

_SERVER_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_WEB_CANDIDATES = [
    WEB_DIR,
    os.path.join(_SERVER_DIR, "web"),
    os.path.join(_SERVER_DIR, "..", "app", "build", "web"),
]
# The Angular install portal owns the root URL (that is what friends need).
# A Flutter web build, if present, stays reachable at /player.
for _web_dir in _WEB_CANDIDATES:
    if _web_dir and os.path.isdir(_web_dir) and os.path.isfile(
        os.path.join(_web_dir, "index.html")
    ):
        app.mount("/player", StaticFiles(directory=_web_dir, html=True), name="player")
        break

_SITE_ROOT = (
    PORTAL_WEB_DIR
    if os.path.isfile(os.path.join(PORTAL_WEB_DIR, "index.html"))
    else next(
        (
            directory
            for directory in _WEB_CANDIDATES
            if directory and os.path.isfile(os.path.join(directory, "index.html"))
        ),
        "",
    )
)

_PLACEHOLDER = """<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Music Lab</title><style>
body{background:#0e1018;color:#c0caf5;font:14px monospace;margin:0;padding:3rem;
background-image:linear-gradient(#1b1e2d 1px,transparent 1px),linear-gradient(90deg,#1b1e2d 1px,transparent 1px);
background-size:32px 32px}main{max-width:600px;margin:auto;background:#171928;
border:2px solid #343850;box-shadow:6px 6px 0 #05060c;padding:2rem}
h1{color:#7dcfff}a{color:#bb9af7}</style></head><body><main>
<h1>music_lab // install portal</h1><p>The web build is not published yet.</p>
<p>The API is live — see <a href="/docs">/docs</a>.</p></main></body></html>"""


@app.get("/{full_path:path}", include_in_schema=False)
def site(full_path: str):
    """Serve the built Angular site, with SPA fallback and no directory listing."""
    if full_path.startswith(("api/", "portal/", "player/")):
        raise HTTPException(status_code=404, detail="Not found")
    root = os.path.abspath(_SITE_ROOT) if _SITE_ROOT else ""
    if root:
        candidate = os.path.abspath(os.path.join(root, full_path))
        if _within(candidate, root) and os.path.isfile(candidate):
            cache = (
                {"Cache-Control": "public, max-age=31536000, immutable"}
                if "/assets/" in candidate.replace("\\", "/")
                else {"Cache-Control": "no-cache"}
            )
            return FileResponse(candidate, headers=cache)
        index = os.path.join(root, "index.html")
        if os.path.isfile(index):
            return FileResponse(index, headers={"Cache-Control": "no-cache"})
    return HTMLResponse(_PLACEHOLDER)

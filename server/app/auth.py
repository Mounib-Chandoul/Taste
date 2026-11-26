"""Account auth: hashed passwords, scoped HMAC tokens, throttling, revocation.

Token formats (the signature always covers everything before the last dot):

* ``v2.<b64 username>.<expiry>.<issued-ms>.<sig>`` — current account token.
* ``m.<b64 username>.<expiry>.<issued-ms>.<sig>`` — media-only token, accepted
  only by ``verify_flexible`` (stream/download/cover) and short-lived.
* ``<username>.<expiry>.<sig>`` / ``<username>.<expiry>.<issued>.<sig>`` —
  legacy tokens, still accepted so existing app installs keep working.

Usernames are base64url-encoded in new tokens because user names may legally
contain a dot, which would otherwise break a dot-delimited token.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import threading
import time
from collections import defaultdict
from typing import Any

from fastapi import Header, HTTPException, Request
from sqlalchemy import text

from .config import (
    LOGIN_MAX_ATTEMPTS,
    LOGIN_WINDOW_SECONDS,
    MEDIA_TOKEN_TTL_DAYS,
    TOKEN_TTL_DAYS,
    get_secret,
)
from .db import session_scope
from .users import get_user, user_dto, verify_password

_TOKEN_TTL = TOKEN_TTL_DAYS * 24 * 3600
_MEDIA_TTL = MEDIA_TOKEN_TTL_DAYS * 24 * 3600

# A well-formed hash for a password nobody knows. Verifying it costs the same
# as a real user lookup, so unknown usernames cannot be detected by timing.
_DUMMY_HASH = (
    "pbkdf2_sha256$180000$00000000000000000000000000000000$"
    "0000000000000000000000000000000000000000000000000000000000000000"
)

_login_lock = threading.Lock()
_failures: dict[str, list[float]] = defaultdict(list)


def _throttled(key: str, limit: int) -> bool:
    now = time.time()
    with _login_lock:
        attempts = [
            t for t in _failures[key] if now - t < LOGIN_WINDOW_SECONDS
        ]
        _failures[key] = attempts
        return len(attempts) >= limit


def _record_failure(ip: str, username: str) -> None:
    now = time.time()
    with _login_lock:
        _failures[f"ip:{ip}"].append(now)
        _failures[f"user:{username}"].append(now)


def _clear_failures(ip: str, username: str) -> None:
    with _login_lock:
        _failures.pop(f"ip:{ip}", None)
        _failures.pop(f"user:{username}", None)


def _sign(payload: str) -> str:
    return hmac.new(get_secret(), payload.encode(), hashlib.sha256).hexdigest()


def _encode_username(username: str) -> str:
    return base64.urlsafe_b64encode(username.encode()).decode().rstrip("=")


def _decode_username(encoded: str) -> str:
    padded = encoded + "=" * (-len(encoded) % 4)
    return base64.urlsafe_b64decode(padded).decode()


def issue_token(username: str, issued_ms: int | None = None) -> str:
    """Mint a full account token (used by login and password changes)."""
    issued = str(issued_ms if issued_ms is not None else int(time.time() * 1000))
    exp = str(int(time.time()) + _TOKEN_TTL)
    encoded = _encode_username(username)
    return f"v2.{encoded}.{exp}.{issued}.{_sign(f'v2:{encoded}:{exp}:{issued}')}"


def issue_media_token(
    username: str, issued_ms: int | None = None
) -> tuple[str, int]:
    """Mint a short-lived token that can only fetch media, never call APIs."""
    issued = str(issued_ms if issued_ms is not None else int(time.time() * 1000))
    exp = str(int(time.time()) + _MEDIA_TTL)
    encoded = _encode_username(username)
    token = f"m.{encoded}.{exp}.{issued}.{_sign(f'm:{encoded}:{exp}:{issued}')}"
    return token, _MEDIA_TTL


def login(username: str, password: str, client_ip: str = "") -> dict[str, Any]:
    name = str(username or "").strip().lower()
    ip = client_ip or "unknown"
    # Per-IP catches spray; per-username catches a distributed attack on one
    # account even when every request arrives through the same proxy IP.
    if _throttled(f"ip:{ip}", LOGIN_MAX_ATTEMPTS * 3) or _throttled(
        f"user:{name}", LOGIN_MAX_ATTEMPTS
    ):
        raise HTTPException(
            status_code=429, detail="Too many failed logins, try again shortly"
        )

    with session_scope() as session:
        user = get_user(session, name)
        usable = user is not None and bool(user.active)
        stored = user.password_hash if usable else _DUMMY_HASH
        password_ok = verify_password(password, stored)
        if not usable or not password_ok:
            _record_failure(ip, name)
            raise HTTPException(status_code=401, detail="Wrong username or password")
        user.last_login_at = time.time()
        account = user_dto(user)

    token = issue_token(name)
    media_token, media_ttl = issue_media_token(name)
    return {
        "token": token,
        "media_token": media_token,
        "media_expires_in": media_ttl,
        "expires_in_days": TOKEN_TTL_DAYS,
        "username": name,
        "role": account["role"],
        "is_admin": account["is_admin"],
        "user": account,
    }


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def _is_revoked(token: str) -> bool:
    with session_scope() as session:
        row = session.execute(
            text("SELECT 1 FROM token_denylist WHERE token_hash = :h"),
            {"h": _token_hash(token)},
        ).first()
        return row is not None


def revoke(token: str) -> None:
    """Blacklist a single token (used by /api/logout)."""
    with session_scope() as session:
        # Expired entries can never be checked again; keep the table small.
        session.execute(
            text("DELETE FROM token_denylist WHERE created_at < :cutoff"),
            {"cutoff": time.time() - _TOKEN_TTL},
        )
        session.execute(
            text(
                "INSERT OR IGNORE INTO token_denylist(token_hash, created_at) "
                "VALUES (:h, :t)"
            ),
            {"h": _token_hash(token), "t": time.time()},
        )


def revoke_sessions(username: str) -> None:
    """Invalidate every token issued before now for one account."""
    with session_scope() as session:
        user = get_user(session, username)
        if user is not None:
            user.token_epoch = time.time() * 1000


def _validate_token(token: str, allow_media: bool = False) -> str:
    parts = token.split(".")
    issued: str | None
    scoped = False

    if parts and parts[0] in {"v2", "m"}:
        if len(parts) != 5:
            raise HTTPException(status_code=401, detail="Malformed token")
        prefix, encoded, exp, issued, sig = parts
        scoped = prefix == "m"
        if scoped and not allow_media:
            raise HTTPException(status_code=401, detail="Invalid token scope")
        try:
            username = _decode_username(encoded)
        except (ValueError, UnicodeDecodeError):
            raise HTTPException(status_code=401, detail="Malformed token")
        signed = f"{prefix}:{encoded}:{exp}:{issued}"
    elif len(parts) == 4:
        username, exp, issued, sig = parts
        signed = f"{username}:{exp}:{issued}"
    elif len(parts) == 3:
        username, exp, sig = parts
        signed = f"{username}:{exp}"
        issued = None
    else:
        raise HTTPException(status_code=401, detail="Malformed token")

    try:
        expiry = int(exp)
        issued_at = int(issued) if issued is not None else None
    except (TypeError, ValueError):
        raise HTTPException(status_code=401, detail="Malformed token")

    if not hmac.compare_digest(sig, _sign(signed)):
        raise HTTPException(status_code=401, detail="Invalid token")
    if expiry < time.time():
        raise HTTPException(status_code=401, detail="Token expired")
    if _is_revoked(token):
        raise HTTPException(status_code=401, detail="Token revoked")

    with session_scope() as session:
        user = get_user(session, username)
        if user is None or not user.active:
            raise HTTPException(status_code=401, detail="Account unavailable")
        if issued_at is not None and issued_at < user.token_epoch:
            raise HTTPException(status_code=401, detail="Session revoked")
    return username


def _extract_bearer(authorization: str | None) -> str:
    if not authorization:
        raise HTTPException(status_code=401, detail="Missing token")
    parts = authorization.split(" ", 1)
    if len(parts) != 2 or parts[0].lower() != "bearer" or not parts[1].strip():
        raise HTTPException(status_code=401, detail="Malformed Authorization header")
    return parts[1].strip()


def verify(authorization: str | None = Header(default=None)) -> str:
    """Bearer-token dependency for all account/API routes. Rejects media tokens."""
    return _validate_token(_extract_bearer(authorization))


def verify_admin(authorization: str | None = Header(default=None)) -> str:
    """Like [verify], but only active admins may pass."""
    username = verify(authorization)
    with session_scope() as session:
        user = get_user(session, username)
        if user is None or user.role != "admin" or not user.active:
            raise HTTPException(status_code=403, detail="Admin access required")
    return username


def verify_flexible(
    request: Request, authorization: str | None = Header(default=None)
) -> str:
    """Bearer header or ?token= for native media players and lock-screen art.

    Accepts both full account tokens (older clients) and short-lived media
    tokens (new clients). Never usable on account or admin endpoints.
    """
    token = request.query_params.get("token")
    if not token and authorization:
        token = _extract_bearer(authorization)
    if not token:
        raise HTTPException(status_code=401, detail="Missing token")
    if token.lower().startswith("bearer "):
        token = token.split(" ", 1)[1].strip()
    return _validate_token(token, allow_media=True)

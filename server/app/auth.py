"""Account auth: hashed passwords, HMAC-signed tokens, throttled login, revocation.

Token format is ``username.exp.sig`` (legacy) or ``username.exp.issued.sig``.
The signature covers every part before it. Legacy tokens keep working after an
upgrade, but cannot use per-user "revoke all sessions" until the user logs in
again and receives an issued-at claim.
"""

from __future__ import annotations

import hashlib
import hmac
import threading
import time
from collections import defaultdict
from typing import Any

from fastapi import Header, HTTPException, Request
from sqlalchemy import text

from .config import LOGIN_MAX_ATTEMPTS, LOGIN_WINDOW_SECONDS, TOKEN_TTL_DAYS, get_secret
from .db import session_scope
from .users import get_user, user_dto, verify_password

_TOKEN_TTL = TOKEN_TTL_DAYS * 24 * 3600

_login_lock = threading.Lock()
_failures: dict[str, list[float]] = defaultdict(list)


def _throttled(client_ip: str) -> bool:
    now = time.time()
    with _login_lock:
        attempts = [t for t in _failures[client_ip] if now - t < LOGIN_WINDOW_SECONDS]
        _failures[client_ip] = attempts
        return len(attempts) >= LOGIN_MAX_ATTEMPTS


def _record_failure(client_ip: str) -> None:
    with _login_lock:
        _failures[client_ip].append(time.time())


def _clear_failures(client_ip: str) -> None:
    with _login_lock:
        _failures.pop(client_ip, None)


def _sign(payload: str) -> str:
    return hmac.new(get_secret(), payload.encode(), hashlib.sha256).hexdigest()


def login(username: str, password: str, client_ip: str = "") -> dict[str, Any]:
    if _throttled(client_ip):
        raise HTTPException(
            status_code=429, detail="Too many failed logins, try again shortly"
        )

    name = str(username or "").strip().lower()
    with session_scope() as session:
        user = get_user(session, name)
        ok = (
            user is not None
            and bool(user.active)
            and verify_password(password, user.password_hash)
        )
        if not ok:
            _record_failure(client_ip)
            raise HTTPException(status_code=401, detail="Wrong username or password")
        _clear_failures(client_ip)
        user.last_login_at = time.time()
        account = user_dto(user)

    # Millisecond precision so "revoke all sessions" cannot reject a token
    # issued a moment later within the same second.
    issued = str(int(time.time() * 1000))
    exp = str(int(time.time()) + _TOKEN_TTL)
    signature = _sign(f"{name}:{exp}:{issued}")
    return {
        "token": f"{name}.{exp}.{issued}.{signature}",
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
            user.token_epoch = time.time()


def _validate_token(token: str) -> str:
    parts = token.split(".")
    if len(parts) == 4:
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
        if issued is not None:
            try:
                issued_at = int(issued)
            except (TypeError, ValueError):
                raise HTTPException(status_code=401, detail="Malformed token")
            if issued_at < user.token_epoch:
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
    """Bearer-token dependency. Returns the username or raises 401."""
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
    """Bearer header or ?token=, for media fetched outside our HTTP stack
    (lock-screen art, <audio> elements, native players)."""
    token = request.query_params.get("token")
    if not token and authorization:
        token = _extract_bearer(authorization)
    if not token:
        raise HTTPException(status_code=401, detail="Missing token")
    if token.lower().startswith("bearer "):
        token = token.split(" ", 1)[1].strip()
    return _validate_token(token)

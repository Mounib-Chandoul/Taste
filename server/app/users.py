"""Multi-user accounts: password hashing, bootstrap admin and user DTOs.

Passwords are stored as salted PBKDF2-HMAC-SHA256 hashes — never in plain text.
The ``ADMIN_USER``/``ADMIN_PASSWORD`` pair from ``.env`` is only a bootstrap
account: it is created on first run, re-synced when the env password changes,
and can be managed from the app like any other account.
"""

from __future__ import annotations

import hashlib
import hmac
import re
import secrets
import time
from typing import Any

from fastapi import HTTPException
from sqlalchemy.orm import Session

from .config import ADMIN_PASSWORD, ADMIN_USER
from .db import get_meta, session_scope, set_meta
from .models import User

_USERNAME_RE = re.compile(r"^[a-z0-9][a-z0-9_.-]{1,31}$")
_PBKDF2_ROUNDS = 180_000
_BOOTSTRAP_KEY = "bootstrap_admin_password_marker"


def normalize_username(raw: str) -> str:
    """Lower-case, validate and return a username."""
    name = str(raw or "").strip().lower()
    if not _USERNAME_RE.fullmatch(name):
        raise HTTPException(
            status_code=400,
            detail="Username must be 2-32 characters: letters, numbers, . _ or -",
        )
    return name


_WEAK_PASSWORDS = {
    "password", "password123", "12345678", "123456789", "qwertyui",
    "admin123", "changeme", "musiclab", "letmein123", "iloveyou",
}


def validate_password(raw: str) -> str:
    password = str(raw or "")
    if len(password) < 8 or len(password) > 200:
        raise HTTPException(
            status_code=400, detail="Password must be 8-200 characters"
        )
    if password.strip().lower() in _WEAK_PASSWORDS:
        raise HTTPException(status_code=400, detail="Password is too common")
    return password


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac(
        "sha256", password.encode("utf-8"), salt, _PBKDF2_ROUNDS
    )
    return f"pbkdf2_sha256${_PBKDF2_ROUNDS}${salt.hex()}${digest.hex()}"


def verify_password(password: str, stored: str) -> bool:
    """Constant-time check against a stored PBKDF2 hash."""
    try:
        scheme, rounds, salt_hex, digest_hex = stored.split("$", 3)
        if scheme != "pbkdf2_sha256":
            return False
        actual = hashlib.pbkdf2_hmac(
            "sha256",
            str(password or "").encode("utf-8"),
            bytes.fromhex(salt_hex),
            int(rounds),
        )
        return hmac.compare_digest(actual.hex(), digest_hex)
    except (AttributeError, TypeError, ValueError):
        return False


def password_marker(password: str) -> str:
    """Fingerprint used only to notice changes to the bootstrap .env password."""
    return hashlib.sha256(str(password or "").encode("utf-8")).hexdigest()


def user_dto(user: User) -> dict[str, Any]:
    """Public representation — never includes the password hash."""
    return {
        "id": user.id,
        "username": user.username,
        "role": user.role,
        "is_admin": user.role == "admin",
        "active": bool(user.active),
        "created_at": user.created_at,
        "last_login_at": user.last_login_at,
    }


def get_user(session: Session, username: str) -> User | None:
    return session.query(User).filter(User.username == username).first()


def find_user(session: Session, user_id: int) -> User:
    user = session.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="User not found")
    return user


def require_admin(session: Session, username: str) -> User:
    user = get_user(session, username)
    if user is None or user.role != "admin" or not user.active:
        raise HTTPException(status_code=403, detail="Admin access required")
    return user


def active_admin_count(session: Session) -> int:
    return (
        session.query(User)
        .filter(User.role == "admin", User.active == 1)
        .count()
    )


def mark_bootstrap_password(
    session: Session, username: str, new_password: str
) -> None:
    """Keep the .env re-sync marker in step with an in-app password change.

    Without this, the next server restart would restore the old env password.
    """
    if username == normalize_username(ADMIN_USER):
        set_meta(session, _BOOTSTRAP_KEY, password_marker(new_password))


def ensure_admin_exists() -> None:
    """Create/re-sync the bootstrap admin without clobbering in-app changes."""
    username = normalize_username(ADMIN_USER)
    password = validate_password(ADMIN_PASSWORD)
    marker = password_marker(password)

    with session_scope() as session:
        user = get_user(session, username)
        if user is None:
            session.add(
                User(
                    username=username,
                    password_hash=hash_password(password),
                    role="admin",
                    active=1,
                    token_epoch=0.0,
                    created_at=time.time(),
                )
            )
            set_meta(session, _BOOTSTRAP_KEY, marker)
            return

        if get_meta(session, _BOOTSTRAP_KEY, "") != marker:
            # An explicit .env password change is also a recovery action.
            user.password_hash = hash_password(password)
            user.active = 1
            set_meta(session, _BOOTSTRAP_KEY, marker)
        # Otherwise leave role/active exactly as the admin set them in the app.
        # Re-forcing them on every restart would undo a deliberate disabling.

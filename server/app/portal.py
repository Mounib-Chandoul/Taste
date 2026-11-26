"""Code-gated install portal API.

Visitors redeem an invite code to get a short-lived, single-purpose download
grant. Codes are stored only as SHA-256 fingerprints; grants are HMAC-signed
and cannot be used for the music API. Admin endpoints reuse the existing
admin bearer token, so codes can also be managed from the phone later.
"""

from __future__ import annotations

import hashlib
import hmac
import os
import re
import secrets
import string
import threading
import time
from collections import defaultdict
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Request
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import text

from .auth import verify_admin
from .config import (
    PORTAL_APK_PATH,
    PORTAL_DOWNLOAD_TTL_MINUTES,
    PORTAL_GITHUB_URL,
    PORTAL_KIT_ZIP_PATH,
    PORTAL_MAX_REDEEM_ATTEMPTS,
    PORTAL_REDEEM_WINDOW_SECONDS,
    PORTAL_SELFHOST_APK_PATH,
    get_secret,
)
from .db import session_scope
from .models import InviteCode

_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O/1/I confusion
_FAIL_MESSAGE = "That code is invalid, used up, or expired"

router = APIRouter()

_lock = threading.Lock()
_attempts: dict[str, list[float]] = defaultdict(list)


def _rate_limited(key: str) -> bool:
    now = time.time()
    with _lock:
        recent = [
            t
            for t in _attempts[key]
            if now - t < PORTAL_REDEEM_WINDOW_SECONDS
        ]
        _attempts[key] = recent
        return len(recent) >= PORTAL_MAX_REDEEM_ATTEMPTS


def _failed(key: str) -> None:
    with _lock:
        _attempts[key].append(time.time())


def _succeeded(*keys: str) -> None:
    with _lock:
        for key in keys:
            _attempts.pop(key, None)


def normalize_code(raw: str) -> str:
    """Upper-case, strip punctuation and whitespace: ML-AB12-CD34 -> MLAB12CD34."""
    return re.sub(r"[^A-Z0-9]", "", str(raw or "").upper())


def _code_hash(normalized: str) -> str:
    return hashlib.sha256(normalized.encode()).hexdigest()


def _display(normalized: str) -> str:
    return f"{normalized[:2]}-{normalized[2:6]}-{normalized[6:]}"


def _sign(payload: str) -> str:
    return hmac.new(get_secret(), payload.encode(), hashlib.sha256).hexdigest()


def generate_code() -> str:
    """Create a random 8-character code body with an ML prefix."""
    return "ML" + "".join(secrets.choice(_ALPHABET) for _ in range(8))


def create_code(
    label: str = "", max_uses: int = 1, expires_in_days: int | None = None
) -> dict[str, Any]:
    """Store one invite code and return it in readable form (shown only once)."""
    with session_scope() as session:
        for _ in range(20):
            readable = generate_code()
            normalized = normalize_code(readable)
            digest = _code_hash(normalized)
            if (
                session.execute(
                    text("SELECT 1 FROM invite_codes WHERE code_hash = :h"),
                    {"h": digest},
                ).first()
                is None
            ):
                break
        else:
            raise HTTPException(status_code=500, detail="Could not generate a code")

        row = InviteCode(
            code_hash=digest,
            label=(label or "").strip()[:100],
            max_uses=max(0, min(int(max_uses or 0), 1000)),
            uses=0,
            active=1,
            expires_at=(
                time.time() + max(1, int(expires_in_days)) * 86400
                if expires_in_days
                else None
            ),
            grant_epoch=0.0,
            created_at=time.time(),
        )
        session.add(row)
        session.flush()
        return {"code": _display(normalized), **code_dto(row)}


def code_dto(row: InviteCode) -> dict[str, Any]:
    return {
        "id": row.id,
        "label": row.label,
        "max_uses": row.max_uses,
        "uses": row.uses,
        "remaining": None if row.max_uses == 0 else max(0, row.max_uses - row.uses),
        "active": bool(row.active),
        "expires_at": row.expires_at,
        "created_at": row.created_at,
        "last_used_at": row.last_used_at,
    }


def _issue_grant(code_id: int) -> tuple[str, int]:
    ttl = PORTAL_DOWNLOAD_TTL_MINUTES * 60
    exp = str(int(time.time()) + ttl)
    issued = str(int(time.time() * 1000))
    payload = f"portal:{code_id}:{exp}:{issued}"
    return f"p.{code_id}.{exp}.{issued}.{_sign(payload)}", ttl


def _valid_grant(token: str) -> bool:
    parts = token.split(".")
    if len(parts) != 5 or parts[0] != "p":
        return False
    try:
        code_id, exp, issued = int(parts[1]), int(parts[2]), int(parts[3])
    except ValueError:
        return False
    if not hmac.compare_digest(
        parts[4], _sign(f"portal:{code_id}:{exp}:{issued}")
    ) or exp < time.time():
        return False
    with session_scope() as session:
        row = session.get(InviteCode, code_id)
        return bool(
            row
            and row.active
            and (row.expires_at is None or row.expires_at > time.time())
            and issued >= row.grant_epoch
        )


def _grant_from(request: Request, authorization: str | None) -> str:
    token = request.query_params.get("token")
    if not token and authorization:
        parts = authorization.split(" ", 1)
        if len(parts) == 2 and parts[0].lower() == "bearer":
            token = parts[1].strip()
    if not token or not _valid_grant(token):
        raise HTTPException(status_code=401, detail="Download link expired")
    return token


class RedeemBody(BaseModel):
    code: str = Field(min_length=1, max_length=40)


class CodeCreate(BaseModel):
    label: str = ""
    max_uses: int = 1
    expires_in_days: int | None = None


class CodeUpdate(BaseModel):
    active: bool | None = None
    max_uses: int | None = None


_APK_MIME = "application/vnd.android.package-archive"
_ZIP_MIME = "application/zip"


def _artifacts() -> dict[str, dict[str, Any]]:
    """Allowlisted downloads, resolved per request so publishing needs no restart."""
    return {
        "hosted-apk": {
            "label": "Music Lab - use Mounib's server",
            "path": PORTAL_APK_PATH,
            "media_type": _APK_MIME,
        },
        "selfhost-apk": {
            "label": "Music Lab - your own server",
            "path": PORTAL_SELFHOST_APK_PATH,
            "media_type": _APK_MIME,
        },
        "selfhost-kit": {
            "label": "Self-host kit (APK + server + guide)",
            "path": PORTAL_KIT_ZIP_PATH,
            "media_type": _ZIP_MIME,
        },
    }


def _artifact_dto(key: str, spec: dict[str, Any]) -> dict[str, Any]:
    available = os.path.isfile(spec["path"])
    return {
        "id": key,
        "label": spec["label"],
        "filename": os.path.basename(spec["path"]),
        "size": os.path.getsize(spec["path"]) if available else 0,
        "available": available,
    }


@router.get("/portal/info")
def portal_info():
    artifacts = _artifacts()
    hosted = _artifact_dto("hosted-apk", artifacts["hosted-apk"])
    return {
        "app": "Music Lab",
        # Legacy flat fields keep older clients working; the list is the API.
        "filename": hosted["filename"],
        "size": hosted["size"],
        "available": hosted["available"],
        "downloads": [_artifact_dto(k, v) for k, v in artifacts.items()],
        "github_url": PORTAL_GITHUB_URL,
    }


@router.post("/portal/redeem")
def redeem(body: RedeemBody, request: Request):
    normalized = normalize_code(body.code)
    ip = request.client.host if request.client else "unknown"
    ip_key = f"ip:{ip}"
    code_key = f"code:{_code_hash(normalized)}"

    if _rate_limited(ip_key) or _rate_limited(code_key):
        raise HTTPException(status_code=429, detail="Too many attempts, try again shortly")
    if len(normalized) != 10 or not normalized.startswith("ML"):
        _failed(ip_key)
        raise HTTPException(status_code=400, detail=_FAIL_MESSAGE)

    with session_scope() as session:
        row = session.execute(
            text("SELECT * FROM invite_codes WHERE code_hash = :h"),
            {"h": _code_hash(normalized)},
        ).first()
        if (
            row is None
            or not row.active
            or (row.expires_at is not None and row.expires_at <= time.time())
            or (row.max_uses > 0 and row.uses >= row.max_uses)
        ):
            _failed(ip_key)
            _failed(code_key)
            raise HTTPException(status_code=400, detail=_FAIL_MESSAGE)

        # Atomic conditional increment: concurrent redemptions cannot exceed
        # max_uses.
        result = session.execute(
            text(
                "UPDATE invite_codes SET uses = uses + 1, last_used_at = :now "
                "WHERE id = :id AND active = 1 "
                "AND (max_uses = 0 OR uses < max_uses)"
            ),
            {"now": time.time(), "id": row.id},
        )
        if result.rowcount != 1:
            _failed(ip_key)
            raise HTTPException(status_code=400, detail=_FAIL_MESSAGE)

    token, ttl = _issue_grant(int(row.id))
    _succeeded(ip_key, code_key)
    return {
        "token": token,
        "expires_in": ttl,
        "filename": os.path.basename(PORTAL_APK_PATH),
    }


@router.get("/portal/download")
def download_apk(
    request: Request,
    authorization: str | None = Header(default=None),
    file: str = "hosted-apk",
):
    """Serve one of the allowlisted artifacts behind a redeemed grant."""
    _grant_from(request, authorization)
    spec = _artifacts().get(file)
    if spec is None:
        raise HTTPException(status_code=404, detail="Unknown download")
    path = spec["path"]
    if not os.path.isfile(path):
        raise HTTPException(status_code=404, detail="Download not published yet")
    return FileResponse(
        path,
        media_type=spec["media_type"],
        filename=os.path.basename(path),
        headers={"Cache-Control": "no-store"},
    )


# ------------------------------------------------------------ admin controls


@router.get("/api/portal/codes")
def list_codes(user: str = Depends(verify_admin)):
    with session_scope() as session:
        rows = session.query(InviteCode).order_by(InviteCode.id.desc()).all()
        return {"codes": [code_dto(row) for row in rows]}


@router.post("/api/portal/codes")
def add_code(body: CodeCreate, user: str = Depends(verify_admin)):
    return create_code(body.label, body.max_uses, body.expires_in_days)


@router.patch("/api/portal/codes/{code_id}")
def edit_code(code_id: int, body: CodeUpdate, user: str = Depends(verify_admin)):
    with session_scope() as session:
        row = session.get(InviteCode, code_id)
        if row is None:
            raise HTTPException(status_code=404, detail="Code not found")
        if body.active is not None:
            row.active = 1 if body.active else 0
        if body.max_uses is not None:
            row.max_uses = max(0, min(int(body.max_uses), 1000))
        return code_dto(row)


@router.post("/api/portal/codes/{code_id}/revoke")
def revoke_code(code_id: int, user: str = Depends(verify_admin)):
    with session_scope() as session:
        row = session.get(InviteCode, code_id)
        if row is None:
            raise HTTPException(status_code=404, detail="Code not found")
        row.grant_epoch = time.time() * 1000
        return {"ok": True}


@router.delete("/api/portal/codes/{code_id}")
def delete_code(code_id: int, user: str = Depends(verify_admin)):
    with session_scope() as session:
        row = session.get(InviteCode, code_id)
        if row is None:
            raise HTTPException(status_code=404, detail="Code not found")
        session.delete(row)
        return {"ok": True}

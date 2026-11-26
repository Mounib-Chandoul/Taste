"""Isolated security + install-portal test suite.

Uses a temporary database and a dummy APK, so the real library, accounts and
published APK are untouched.

Run:  .venv\\Scripts\\python.exe test_security.py
"""

from __future__ import annotations

import os
import shutil
import sys
import tempfile

SERVER_DIR = os.path.dirname(os.path.abspath(__file__))
if SERVER_DIR not in sys.path:
    sys.path.insert(0, SERVER_DIR)

_TMP = tempfile.mkdtemp(prefix="musiclab-security-test-")
os.environ["DATA_DIR"] = os.path.join(_TMP, "data")
os.environ["MUSIC_DIR"] = os.path.join(_TMP, "music")
os.makedirs(os.environ["MUSIC_DIR"], exist_ok=True)
os.environ["ADMIN_USER"] = "boss"
os.environ["ADMIN_PASSWORD"] = "boss-pass"
os.environ["LOGIN_MAX_ATTEMPTS"] = "3"
os.environ["LOGIN_WINDOW_SECONDS"] = "60"
os.environ["SCAN_ON_START"] = "0"
os.environ["WEB_DIR"] = ""
os.environ["PORTAL_WEB_DIR"] = ""
_APK = os.path.join(_TMP, "MusicLab.apk")
_SELFHOST_APK = os.path.join(_TMP, "MusicLab-SelfHosted.apk")
_KIT = os.path.join(_TMP, "MusicLab-SelfHosted-Kit.zip")
for _path, _content in ((_APK, b"APK"), (_SELFHOST_APK, b"SELFHOST"), (_KIT, b"KIT")):
    with open(_path, "wb") as handle:
        handle.write(_content)
os.environ["PORTAL_APK_PATH"] = _APK
os.environ["PORTAL_SELFHOST_APK_PATH"] = _SELFHOST_APK
os.environ["PORTAL_KIT_ZIP_PATH"] = _KIT
os.environ["PORTAL_MAX_REDEEM_ATTEMPTS"] = "20"

from fastapi.testclient import TestClient  # noqa: E402

from app.db import init_db, session_scope  # noqa: E402
from app.main import app  # noqa: E402
from app.models import Track  # noqa: E402

RESULTS: list[tuple[str, bool, str]] = []


def check(name: str, ok: bool, detail: str = "") -> None:
    RESULTS.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name} {detail}")


def auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


with TestClient(app) as client:
    r = client.post("/api/login", json={"username": "boss", "password": "boss-pass"})
    check("login succeeds", r.status_code == 200, f"({r.status_code})")
    body = r.json()
    admin = body["token"]
    media = body["media_token"]
    ah = auth(admin)
    check("current account token format", admin.startswith("v2."))
    check("media token format", media.startswith("m."))
    check("no password hash in login", "password_hash" not in str(body))

    # ------------------------------------------------------------ headers/CORS
    r = client.get("/health")
    check(
        "security headers",
        r.headers.get("x-content-type-options") == "nosniff"
        and r.headers.get("x-frame-options") == "DENY"
        and r.headers.get("referrer-policy") == "no-referrer",
        str(dict(r.headers)),
    )
    r = client.get("/health", headers={"x-forwarded-proto": "https"})
    check("HSTS on HTTPS", "max-age=31536000" in r.headers.get("strict-transport-security", ""))
    check("Server banner stripped", "server" not in {k.lower() for k in r.headers})
    r = client.options(
        "/api/status",
        headers={
            "Origin": "http://localhost:4200",
            "Access-Control-Request-Method": "GET",
        },
    )
    check("allowed-origin preflight", r.status_code == 204, f"({r.status_code})")
    r = client.get("/api/status", headers={**ah, "Origin": "https://evil.example"})
    check("foreign origin blocked", r.status_code == 403, f"({r.status_code})")

    # ------------------------------------------------------------ media scope
    r = client.get("/api/stream/999", params={"token": media})
    check("media token works for streams", r.status_code == 404, f"({r.status_code})")
    r = client.get("/api/users", headers=auth(media))
    check("media token rejected on admin API", r.status_code == 401, f"({r.status_code})")
    r = client.get("/api/library", headers=auth(media))
    check("media token rejected on library", r.status_code == 401, f"({r.status_code})")
    r = client.get("/api/me", headers=auth(media))
    check("media token rejected on /me", r.status_code == 401, f"({r.status_code})")
    r = client.get("/api/stream/999", params={"token": media[:-3] + "aaa"})
    check("tampered token rejected", r.status_code == 401, f"({r.status_code})")
    r = client.get("/api/stream/999", params={"token": admin})
    check("full token still works in media URL", r.status_code == 404, f"({r.status_code})")
    r = client.get("/api/media-token", headers=ah)
    check("media token refresh endpoint", r.status_code == 200 and r.json()["token"].startswith("m."))

    # ---------------------------------------------------------------- privacy
    r = client.post(
        "/api/users",
        json={"username": "listener", "password": "listener-pass"},
        headers=ah,
    )
    check("create listener", r.status_code == 200, f"({r.status_code})")
    listener_id = r.json()["id"]
    r = client.post("/api/login", json={"username": "listener", "password": "listener-pass"})
    lh = auth(r.json()["token"])
    check("listener login", r.status_code == 200)
    r = client.get("/api/status", headers=lh)
    check("music path hidden from listener", "music_dir" not in r.json(), str(r.json()))
    r = client.get("/api/status", headers=ah)
    check("music path visible to admin", "music_dir" in r.json())

    # ------------------------------------------------------- password rotation
    r = client.post(
        "/api/me/password",
        json={"current_password": "listener-pass", "new_password": "better-pass"},
        headers=lh,
    )
    check("password change returns fresh tokens", r.status_code == 200 and "token" in r.json())
    stale = lh
    fresh = r.json()["token"]
    lh = auth(fresh)  # keep later checks on a valid session
    r = client.get("/api/library", headers=stale)
    check("old session invalid after password change", r.status_code == 401, f"({r.status_code})")
    r = client.get("/api/library", headers=auth(fresh))
    check("fresh session works", r.status_code == 200, f"({r.status_code})")

    # ------------------------------------------------------------ username dot
    r = client.post(
        "/api/users",
        json={"username": "dj.mix", "password": "dot-user-pass"},
        headers=ah,
    )
    check("dotted username created", r.status_code == 200, f"({r.status_code})")
    r = client.post("/api/login", json={"username": "dj.mix", "password": "dot-user-pass"})
    check("dotted username logs in", r.status_code == 200, f"({r.status_code})")
    if r.status_code == 200:
        r = client.get("/api/me", headers=auth(r.json()["token"]))
        check("dotted username token works", r.status_code == 200, f"({r.status_code})")

    r = client.post(
        "/api/users", json={"username": "weakling", "password": "password123"}, headers=ah
    )
    check("common password rejected", r.status_code == 400, f"({r.status_code})")

    # --------------------------------------------------------- path containment
    outside = os.path.join(_TMP, "secret.txt")
    with open(outside, "wb") as handle:
        handle.write(b"secret")
    with session_scope() as session:
        evil = Track(
            path=outside,
            title="outside",
            artist="x",
            album_id=1,
            ext="mp3",
            size=6,
        )
        session.add(evil)
        session.flush()
        evil_id = evil.id
    r = client.get(f"/api/stream/{evil_id}", headers=ah)
    check("file outside MUSIC_DIR not served", r.status_code == 404, f"({r.status_code})")

    # ------------------------------------------------------------------ portal
    r = client.post(
        "/api/portal/codes",
        json={"label": "friend one", "max_uses": 1},
        headers=ah,
    )
    check("admin creates invite code", r.status_code == 200, f"({r.status_code})")
    invite = r.json()
    check("invite code readable", invite["code"].startswith("ML-"), str(invite["code"]))
    check("code hash never exposed", "code_hash" not in str(invite))
    r = client.get("/api/portal/codes", headers=lh)
    check("listener cannot list codes", r.status_code == 403, f"({r.status_code})")
    r = client.get("/api/portal/codes", headers=ah)
    check("admin lists codes", r.status_code == 200 and len(r.json()["codes"]) == 1)

    r = client.post("/portal/redeem", json={"code": "ML-0000-0000"})
    check("wrong code rejected", r.status_code == 400, f"({r.status_code})")
    r = client.post("/portal/redeem", json={"code": invite["code"].lower()})
    check("redeem accepts lowercase + dashes", r.status_code == 200, f"({r.status_code})")
    grant = r.json()["token"]
    check("grant token format", grant.startswith("p."))
    r = client.get("/portal/download", params={"token": grant})
    check("grant downloads APK", r.status_code == 200 and r.content == b"APK", f"({r.status_code})")
    r = client.get("/api/library", headers=auth(grant))
    check("grant cannot use music API", r.status_code == 401, f"({r.status_code})")
    r = client.post("/portal/redeem", json={"code": invite["code"]})
    check("single-use code cannot be reused", r.status_code == 400, f"({r.status_code})")

    # All three artifacts are advertised and served from an allowlist.
    r = client.get("/portal/info")
    info = r.json()
    ids = [item["id"] for item in info.get("downloads", [])]
    check(
        "portal lists both builds and the kit",
        ids == ["hosted-apk", "selfhost-apk", "selfhost-kit"],
        str(ids),
    )
    check("portal exposes GitHub link", info.get("github_url", "").startswith("https://"))
    for file_id, expected in (
        ("hosted-apk", b"APK"),
        ("selfhost-apk", b"SELFHOST"),
        ("selfhost-kit", b"KIT"),
    ):
        r = client.get("/portal/download", params={"token": grant, "file": file_id})
        check(
            f"grant downloads {file_id}",
            r.status_code == 200 and r.content == expected,
            f"({r.status_code})",
        )
    r = client.get(
        "/portal/download", params={"token": grant, "file": "../secret.txt"}
    )
    check("unknown download id rejected", r.status_code == 404, f"({r.status_code})")

    r = client.post(
        "/api/portal/codes", json={"label": "reusable", "max_uses": 0}, headers=ah
    )
    reusable = r.json()
    r = client.post("/portal/redeem", json={"code": reusable["code"]})
    grant2 = r.json()["token"]
    r = client.post(f"/api/portal/codes/{reusable['id']}/revoke", headers=ah)
    check("revoke code", r.status_code == 200)
    r = client.get("/portal/download", params={"token": grant2})
    check("revoked code invalidates grant", r.status_code == 401, f"({r.status_code})")

    # ------------------------------------------- bootstrap state survives boot
    r = client.get("/api/users", headers=ah)
    boss_id = next(u["id"] for u in r.json()["users"] if u["username"] == "boss")
    r = client.post(
        "/api/users",
        json={"username": "admin2", "password": "admin2-pass", "role": "admin"},
        headers=ah,
    )
    a2h = auth(
        client.post(
            "/api/login", json={"username": "admin2", "password": "admin2-pass"}
        ).json()["token"]
    )
    r = client.patch(f"/api/users/{boss_id}", json={"active": False}, headers=ah)
    check("bootstrap admin can be disabled", r.status_code == 200, f"({r.status_code})")
    init_db()  # simulates a server restart
    r = client.post("/api/login", json={"username": "boss", "password": "boss-pass"})
    check("restart does not re-enable disabled admin", r.status_code == 401, f"({r.status_code})")
    r = client.patch(f"/api/users/{boss_id}", json={"active": True}, headers=a2h)
    check("other admin can re-enable", r.status_code == 200, f"({r.status_code})")

    # ---------------------------------------------------------------- throttle
    for _ in range(3):
        client.post("/api/login", json={"username": "throttleuser", "password": "wrong-one"})
    r = client.post("/api/login", json={"username": "throttleuser", "password": "wrong-one"})
    check("per-username login throttle", r.status_code == 429, f"({r.status_code})")

failed = [item for item in RESULTS if not item[1]]
print(f"\n{len(RESULTS) - len(failed)}/{len(RESULTS)} passed")
shutil.rmtree(_TMP, ignore_errors=True)
if failed:
    raise SystemExit(1)

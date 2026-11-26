"""Isolated multi-user / admin control test suite.

Uses a temporary database so the real library and accounts are untouched.

Run:  .venv\\Scripts\\python.exe test_users.py
"""

from __future__ import annotations

import os
import shutil
import sys
import tempfile

SERVER_DIR = os.path.dirname(os.path.abspath(__file__))
if SERVER_DIR not in sys.path:
    sys.path.insert(0, SERVER_DIR)

_TMP = tempfile.mkdtemp(prefix="musiclab-users-test-")
os.environ["DATA_DIR"] = os.path.join(_TMP, "data")
os.environ["MUSIC_DIR"] = ""
os.environ["ADMIN_USER"] = "boss"
os.environ["ADMIN_PASSWORD"] = "boss-pass"
os.environ["LOGIN_MAX_ATTEMPTS"] = "1000"
os.environ["SCAN_ON_START"] = "0"
os.environ["WEB_DIR"] = ""

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402

RESULTS: list[tuple[str, bool, str]] = []


def check(name: str, ok: bool, detail: str = "") -> None:
    RESULTS.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name} {detail}")


def auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


with TestClient(app) as client:
    r = client.post("/api/login", json={"username": "boss", "password": "boss-pass"})
    check("bootstrap admin login", r.status_code == 200, f"({r.status_code})")
    body = r.json()
    admin_token = body.get("token", "")
    admin_headers = auth(admin_token)
    check("login reports admin role", body.get("is_admin") is True, str(body.get("role")))
    check("login never leaks hash", "password_hash" not in str(body))

    r = client.get("/api/me", headers=admin_headers)
    check("/api/me", r.status_code == 200 and r.json()["username"] == "boss")

    r = client.get("/api/users", headers=admin_headers)
    users = r.json().get("users", [])
    check("admin lists users", len(users) == 1, str(users))
    check("user DTO is safe", all("password_hash" not in u for u in users))

    r = client.get("/api/users")
    check("missing token -> 401", r.status_code == 401, f"({r.status_code})")

    r = client.post(
        "/api/users",
        json={"username": "Friend", "password": "friend-pass", "role": "user"},
        headers=admin_headers,
    )
    check("create user normalizes name", r.status_code == 200 and r.json()["username"] == "friend",
          f"({r.status_code}) {r.json()}")
    friend = r.json()
    friend_id = friend["id"]

    r = client.post(
        "/api/users",
        json={"username": "friend", "password": "another-pass"},
        headers=admin_headers,
    )
    check("duplicate username -> 409", r.status_code == 409, f"({r.status_code})")

    r = client.post(
        "/api/users",
        json={"username": "weak", "password": "123", "role": "user"},
        headers=admin_headers,
    )
    check("weak password -> 400", r.status_code == 400, f"({r.status_code})")

    r = client.post("/api/login", json={"username": "friend", "password": "friend-pass"})
    check("friend login", r.status_code == 200 and r.json()["is_admin"] is False,
          f"({r.status_code})")
    friend_token = r.json().get("token", "")
    friend_headers = auth(friend_token)

    r = client.get("/api/users", headers=friend_headers)
    check("non-admin cannot list users", r.status_code == 403, f"({r.status_code})")
    r = client.post("/api/scan", headers=friend_headers)
    check("non-admin cannot trigger scan", r.status_code == 403, f"({r.status_code})")
    r = client.get("/api/library", headers=friend_headers)
    check("non-admin can read library", r.status_code == 200, f"({r.status_code})")

    r = client.post("/api/playlists", json={"name": "Admin list"}, headers=admin_headers)
    check("admin creates playlist", r.status_code == 200)
    r = client.get("/api/playlists", headers=friend_headers)
    check("playlists are per user", r.json()["playlists"] == [], str(r.json()))

    admin_id = next(u["id"] for u in users if u["username"] == "boss")
    r = client.patch(
        f"/api/users/{admin_id}", json={"role": "user"}, headers=admin_headers
    )
    check("cannot demote last active admin", r.status_code == 400, f"({r.status_code})")
    r = client.patch(
        f"/api/users/{admin_id}", json={"active": False}, headers=admin_headers
    )
    check("cannot disable last active admin", r.status_code == 400, f"({r.status_code})")

    r = client.patch(
        f"/api/users/{friend_id}", json={"role": "admin"}, headers=admin_headers
    )
    check("promote to admin", r.status_code == 200 and r.json()["is_admin"] is True)
    r = client.get("/api/users", headers=friend_headers)
    check("promoted token gains admin access", r.status_code == 200, f"({r.status_code})")

    r = client.patch(
        f"/api/users/{friend_id}", json={"role": "user"}, headers=admin_headers
    )
    check("demote back to user", r.status_code == 200)

    r = client.patch(
        f"/api/users/{friend_id}", json={"active": False}, headers=admin_headers
    )
    check("disable user", r.status_code == 200 and r.json()["active"] is False)
    r = client.get("/api/library", headers=friend_headers)
    check("disabled user token rejected", r.status_code == 401, f"({r.status_code})")
    r = client.post("/api/login", json={"username": "friend", "password": "friend-pass"})
    check("disabled user cannot log in", r.status_code == 401, f"({r.status_code})")

    r = client.patch(
        f"/api/users/{friend_id}", json={"active": True, "password": "new-pass"},
        headers=admin_headers,
    )
    check("reactivate + reset password", r.status_code == 200)
    r = client.post("/api/login", json={"username": "friend", "password": "friend-pass"})
    check("old password rejected", r.status_code == 401, f"({r.status_code})")
    r = client.post("/api/login", json={"username": "friend", "password": "new-pass"})
    check("new password works", r.status_code == 200, f"({r.status_code})")
    friend_token = r.json()["token"]
    friend_headers = auth(friend_token)

    r = client.post(f"/api/users/{friend_id}/revoke", headers=admin_headers)
    check("revoke sessions", r.status_code == 200)
    r = client.get("/api/library", headers=friend_headers)
    check("revoked token rejected", r.status_code == 401, f"({r.status_code})")

    r = client.post("/api/login", json={"username": "friend", "password": "new-pass"})
    friend_headers = auth(r.json()["token"])
    r = client.post(
        "/api/me/password",
        json={"current_password": "new-pass", "new_password": "even-newer"},
        headers=friend_headers,
    )
    check("change own password", r.status_code == 200, f"({r.status_code})")
    r = client.post("/api/login", json={"username": "friend", "password": "new-pass"})
    check("own old password rejected", r.status_code == 401, f"({r.status_code})")
    r = client.post("/api/login", json={"username": "friend", "password": "even-newer"})
    check("own new password works", r.status_code == 200, f"({r.status_code})")

    r = client.delete(f"/api/users/{friend_id}", headers=admin_headers)
    check("delete user", r.status_code == 200, f"({r.status_code})")
    r = client.get("/api/users", headers=admin_headers)
    check("only bootstrap admin remains", len(r.json()["users"]) == 1)
    r = client.delete(f"/api/users/{admin_id}", headers=admin_headers)
    check("cannot delete self", r.status_code == 400, f"({r.status_code})")

failed = [item for item in RESULTS if not item[1]]
print(f"\n{len(RESULTS) - len(failed)}/{len(RESULTS)} passed")
shutil.rmtree(_TMP, ignore_errors=True)
if failed:
    raise SystemExit(1)

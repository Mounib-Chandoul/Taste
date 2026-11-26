"""Isolated social-feature test suite (profiles, friends, chat, recommends).

Uses a temporary database so the real library and accounts are untouched.

Run:  .venv\\Scripts\\python.exe test_social.py
"""

from __future__ import annotations

import base64
import os
import shutil
import sys
import tempfile

SERVER_DIR = os.path.dirname(os.path.abspath(__file__))
if SERVER_DIR not in sys.path:
    sys.path.insert(0, SERVER_DIR)

_TMP = tempfile.mkdtemp(prefix="musiclab-social-test-")
os.environ["DATA_DIR"] = os.path.join(_TMP, "data")
os.environ["MUSIC_DIR"] = ""
os.environ["ADMIN_USER"] = "boss"
os.environ["ADMIN_PASSWORD"] = "boss-pass"
os.environ["LOGIN_MAX_ATTEMPTS"] = "1000"
os.environ["SCAN_ON_START"] = "0"
os.environ["WEB_DIR"] = ""
os.environ["PORTAL_WEB_DIR"] = ""

from fastapi.testclient import TestClient  # noqa: E402

from app.db import session_scope  # noqa: E402
from app.main import app  # noqa: E402
from app.models import Album, Track  # noqa: E402

RESULTS: list[tuple[str, bool, str]] = []


def check(name: str, ok: bool, detail: str = "") -> None:
    RESULTS.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name} {detail}")


def auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


PNG = (
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8Dw"
    "HwAFAAH/q842iQAAAABJRU5ErkJggg=="
)

with TestClient(app) as client:
    def login(username: str, password: str) -> str:
        r = client.post(
            "/api/login", json={"username": username, "password": password}
        )
        check(f"login {username}", r.status_code == 200, f"({r.status_code})")
        return r.json()["token"]

    admin = login("boss", "boss-pass")
    for name in ("alice", "bob", "carol"):
        r = client.post(
            "/api/users",
            json={"username": name, "password": f"{name}-pass", "role": "user"},
            headers=auth(admin),
        )
        check(f"create {name}", r.status_code == 200, f"({r.status_code})")
    alice, bob, carol = (
        login("alice", "alice-pass"),
        login("bob", "bob-pass"),
        login("carol", "carol-pass"),
    )
    A, B, C = auth(alice), auth(bob), auth(carol)

    # ---- profile customization -------------------------------------------
    r = client.get("/api/social/profile", headers=A)
    ids = {r.json().get("id")}
    check("default profile", r.status_code == 200 and r.json()["username"] == "alice")
    r = client.patch(
        "/api/social/profile",
        json={
            "display_name": "Alice 🎧",
            "bio": "night drives and synthwave",
            "status_text": "listening to M83",
            "status_emoji": "🎵",
            "status_minutes": 30,
            "accent": "#BB9AF7",
            "banner": "#171928",
            "presence": "away",
        },
        headers=A,
    )
    data = r.json()
    check(
        "profile edit applies",
        r.status_code == 200
        and data["display_name"] == "Alice 🎧"
        and data["status_emoji"] == "🎵"
        and data["accent"] == "#BB9AF7"
        and data["presence"] == "away",
        f"({r.status_code})",
    )
    r = client.patch(
        "/api/social/profile", json={"accent": "javascript:alert(1)"}, headers=A
    )
    check(
        "bad color rejected safely",
        r.status_code == 422 or r.json().get("accent") == "#BB9AF7",
        f"({r.status_code})",
    )
    r = client.post(
        "/api/social/profile/avatar", json={"data": PNG}, headers=A
    )
    check("avatar upload", r.status_code == 200 and r.json()["avatar_url"].startswith("/api/social/avatar/"), r.text[:200] if r.status_code != 200 else "")
    alice_id = client.get("/api/social/profile", headers=A).json()["id"]
    r = client.get(f"/api/social/avatar/{alice_id}", headers=B)
    check("avatar readable", r.status_code == 200 and r.content.startswith(b"\x89PNG"), f"({r.status_code})")
    r = client.post(
        "/api/social/profile/avatar", json={"data": "bm90IGFuIGltYWdl"}, headers=A
    )
    check("invalid avatar rejected", r.status_code == 400, f"({r.status_code})")

    # ---- privacy ----------------------------------------------------------
    r = client.patch(
        "/api/social/profile",
        json={"friends_only": True, "bio": "secret", "status_text": "hidden"},
        headers=C,
    )
    check("friends-only saved", r.json()["friends_only"] is True)
    r = client.get("/api/social/people", headers=B)
    carol = next(p for p in r.json()["people"] if p["username"] == "carol")
    check("private profile hidden from strangers", carol["bio"] == "" and carol["status_text"] == "")

    # ---- friends ----------------------------------------------------------
    r = client.get("/api/social/people", headers=A)
    bob_entry = next(p for p in r.json()["people"] if p["username"] == "bob")
    bob_id = bob_entry["id"]
    check("people list", bob_entry["friend_state"] == "none")
    r = client.post(f"/api/social/friends/{bob_id}/request", headers=A)
    check("friend request sent", r.json()["state"] == "outgoing")
    r = client.get("/api/social/friends", headers=B)
    check("request not yet a friend", r.json()["friends"] == [])
    r = client.get("/api/social/people", headers=B)
    alice_entry = next(p for p in r.json()["people"] if p["username"] == "alice")
    check("incoming request visible", alice_entry["friend_state"] == "incoming")
    # Sending a second opposing request must NOT auto-accept: only the
    # recipient can accept, so mutual requests can't race into duplicate rows.
    r = client.post(f"/api/social/friends/{alice_id}/request", headers=B)
    check("opposing request stays incoming", r.json()["state"] == "incoming")
    r = client.get("/api/social/friends", headers=A)
    check("no friendship before accept", r.json()["friends"] == [])
    r = client.post(f"/api/social/friends/{alice_id}/accept", headers=B)
    check("request accepted from other side", r.json()["state"] == "friend")
    r = client.get("/api/social/friends", headers=A)
    check("friendship listed", [f["username"] for f in r.json()["friends"]] == ["bob"])
    r = client.delete(f"/api/social/friends/{bob_id}", headers=A)
    check("friend removed", client.get("/api/social/friends", headers=A).json()["friends"] == [])
    client.post(f"/api/social/friends/{bob_id}/request", headers=A)
    client.post(f"/api/social/friends/{alice_id}/request", headers=B)

    # ---- seed a track for recommendations --------------------------------
    with session_scope() as session:
        album = Album(name="Hurry Up, We're Dreaming", artist="M83")
        session.add(album)
        session.flush()
        track = Track(
            path="M83/02 - Midnight City.mp3",
            title="Midnight City",
            artist="M83",
            album_id=album.id,
            duration=244.0,
            ext="mp3",
            size=1,
        )
        session.add(track)
        session.flush()
        track_id = track.id

    # ---- DMs, messages, reactions, recommendations -----------------------
    r = client.post(f"/api/social/dm/{bob_id}", headers=A)
    room = r.json()
    check("DM opened", r.status_code == 200 and room["is_dm"] is True, f"({r.status_code})")
    room_id = room["id"]
    check("DM named after friend", room["name"] == "bob")
    r = client.post(
        f"/api/social/rooms/{room_id}/messages",
        json={"body": "hey, hear this"},
        headers=A,
    )
    check("text message sent", r.status_code == 200 and r.json()["body"] == "hey, hear this")
    r = client.post(
        f"/api/social/rooms/{room_id}/messages",
        json={"kind": "track", "track_id": track_id, "body": "for the drive"},
        headers=A,
    )
    msg = r.json()
    check(
        "track recommendation sent",
        r.status_code == 200
        and msg["kind"] == "track"
        and msg["track"]["title"] == "Midnight City",
        f"({r.status_code})",
    )
    r = client.get(f"/api/social/rooms/{room_id}/messages", headers=B)
    check("friend reads messages", len(r.json()["messages"]) == 2)
    r = client.post(
        f"/api/social/messages/{msg['id']}/react", json={"emoji": "🔥"}, headers=B
    )
    check("reaction added", r.json()["added"] is True)
    r = client.get(f"/api/social/rooms/{room_id}/messages", headers=A)
    reaction = r.json()["messages"][-1]["reactions"][0]
    check("reaction visible", reaction["emoji"] == "🔥" and reaction["count"] == 1)
    r = client.post(
        f"/api/social/messages/{msg['id']}/react", json={"emoji": "🔥"}, headers=B
    )
    check("reaction toggled off", r.json()["added"] is False)
    r = client.delete(f"/api/social/messages/{msg['id']}", headers=B)
    check("cannot delete other's message", r.status_code == 403, f"({r.status_code})")
    r = client.delete(f"/api/social/messages/{msg['id']}", headers=A)
    check("sender deletes message", r.json()["ok"] is True)
    r = client.get(f"/api/social/rooms/{room_id}/messages", headers=A)
    check("deleted message has no body", r.json()["messages"][-1]["body"] == "")

    # ---- group rooms and unread -------------------------------------------
    r = client.post(
        "/api/social/rooms", json={"name": "night drive", "topic": "synthwave only"}, headers=A
    )
    group = r.json()
    check("room created", group["name"] == "night drive")
    gid = group["id"]
    r = client.get("/api/social/rooms", headers=B)
    check("non-member cannot see room", all(x["id"] != gid for x in r.json()["rooms"]))
    r = client.post(f"/api/social/rooms/{gid}/join", headers=B)
    check("friend joins room", r.status_code == 200)
    client.post(
        f"/api/social/rooms/{gid}/messages", json={"body": "welcome"}, headers=A
    )
    r = client.get("/api/social/rooms", headers=B)
    entry = next(x for x in r.json()["rooms"] if x["id"] == gid)
    check("unread counted", entry["unread"] == 1)
    r = client.post(f"/api/social/rooms/{gid}/read", headers=B)
    check("mark read", r.json()["last_read"] > 0)
    r = client.get("/api/social/rooms", headers=B)
    check("unread cleared", next(x for x in r.json()["rooms"] if x["id"] == gid)["unread"] == 0)
    r = client.get(f"/api/social/rooms/{gid}/members", headers=A)
    check("room members", [m["username"] for m in r.json()["members"]] == ["alice", "bob"])

    # ---- token scope ------------------------------------------------------
    r = client.post("/api/login", json={"username": "alice", "password": "alice-pass"})
    media = r.json()["media_token"]
    r = client.post(
        f"/api/social/rooms/{gid}/messages",
        json={"body": "media token should fail"},
        headers=auth(media),
    )
    check("media token cannot post", r.status_code == 401, f"({r.status_code})")
    r = client.post("/api/social/presence", json={"presence": "dnd"}, headers=A)
    check("presence update", r.json()["presence"] == "dnd")

print(f"\n{sum(1 for _, ok, _ in RESULTS if ok)}/{len(RESULTS)} passed")
shutil.rmtree(_TMP, ignore_errors=True)
if not all(ok for _, ok, _ in RESULTS):
    raise SystemExit(1)

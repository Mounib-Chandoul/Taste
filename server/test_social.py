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
from app.models import Album, Track, User  # noqa: E402
from app.social import _person_dto  # noqa: E402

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

    # ---- room roles, typing presence --------------------------------------
    carol_id = next(
        p["id"]
        for p in client.get("/api/social/people", headers=A).json()["people"]
        if p["username"] == "carol"
    )
    r = client.get("/api/social/rooms", headers=A)
    own_room = next(x for x in r.json()["rooms"] if x["id"] == gid)
    check(
        "room DTO additions",
        own_room["role"] == "owner"
        and own_room["typing"] == []
        and own_room["member_count"] == 2,
        str({k: own_room.get(k) for k in ("role", "typing", "member_count")}),
    )
    r = client.get("/api/social/rooms", headers=B)
    check(
        "member role reported",
        next(x for x in r.json()["rooms"] if x["id"] == gid)["role"] == "member",
    )
    r = client.post(f"/api/social/rooms/{gid}/typing", headers=A)
    check("typing posted", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get("/api/social/rooms", headers=B)
    check(
        "typing visible to other member",
        alice_id in next(x for x in r.json()["rooms"] if x["id"] == gid)["typing"],
    )
    r = client.get("/api/social/rooms", headers=A)
    check(
        "typing excludes self",
        alice_id not in next(x for x in r.json()["rooms"] if x["id"] == gid)["typing"],
    )

    # ---- replies, receipts, message search --------------------------------
    r = client.post(
        f"/api/social/rooms/{gid}/messages",
        json={"body": "Midnight City is perfect for this"},
        headers=A,
    )
    parent = r.json()
    r = client.post(
        f"/api/social/rooms/{gid}/messages",
        json={"body": "Agreed", "parent_id": parent["id"]},
        headers=B,
    )
    reply = r.json()
    check(
        "reply carries parent preview",
        r.status_code == 200
        and reply["parent_id"] == parent["id"]
        and reply["reply_to"]["id"] == parent["id"]
        and reply["reply_to"]["sender_name"] == "alice"
        and "Midnight City" in reply["reply_to"]["body"],
        f"({r.status_code}) {reply.get('reply_to')}",
    )
    r = client.post(
        f"/api/social/rooms/{gid}/messages",
        json={"body": "bad parent", "parent_id": 999999},
        headers=A,
    )
    check("cross-room/unknown parent rejected", r.status_code == 400, f"({r.status_code})")
    r = client.post(f"/api/social/messages/{parent['id']}/read", headers=B)
    check("message marked read", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get(f"/api/social/rooms/{gid}/messages", headers=A)
    found = next(m for m in r.json()["messages"] if m["id"] == parent["id"])
    check("read_by receipt visible", bob_id in found["read_by"], str(found["read_by"]))
    r = client.get(f"/api/social/rooms/{gid}/messages", params={"q": "MIDNIGHT"}, headers=A)
    hits = r.json()["messages"]
    check(
        "case-insensitive message search",
        r.status_code == 200
        and any(m["id"] == parent["id"] for m in hits)
        and all(m["id"] != reply["id"] for m in hits),
        f"({r.status_code}, {len(hits)} hits)",
    )
    r = client.get(f"/api/social/rooms/{gid}/messages", params={"q": "%"}, headers=A)
    check(
        "LIKE wildcard '%' is literal in search",
        r.status_code == 200 and r.json()["messages"] == [],
        f"({r.status_code}, {len(r.json()['messages'])} hits)",
    )
    r = client.get(f"/api/social/rooms/{gid}/messages", params={"q": "_"}, headers=A)
    check(
        "LIKE wildcard '_' is literal in search",
        r.status_code == 200 and r.json()["messages"] == [],
        f"({r.status_code}, {len(r.json()['messages'])} hits)",
    )
    r = client.get(
        f"/api/social/rooms/{gid}/messages", params={"q": "x" * 201}, headers=A
    )
    check("overlong message search rejected", r.status_code in (400, 422), f"({r.status_code})")
    r = client.get(f"/api/social/rooms/{gid}/messages", headers=A)
    check("no-query behavior unchanged", len(r.json()["messages"]) >= 3)

    # ---- blocking ---------------------------------------------------------
    r = client.post(f"/api/social/users/{bob_id}/block", headers=A)
    check("block user", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get("/api/social/blocks", headers=A)
    entry = next((u for u in r.json()["users"] if u["id"] == bob_id), None)
    check(
        "block list entry",
        r.status_code == 200
        and entry is not None
        and set(entry) == {"id", "username", "display_name", "avatar_url"}
        and entry["username"] == "bob",
        f"({r.status_code}) {entry}",
    )
    r = client.get("/api/social/blocks", headers=B)
    check(
        "block list is outgoing only",
        all(u["id"] != alice_id for u in r.json()["users"]),
    )
    # Member lists are guarded now: a blocker cannot enumerate a room that
    # contains the blocked member, so check the DTO flag directly.
    with session_scope() as session:
        check(
            "blocked flag true on person DTO",
            _person_dto(session, session.get(User, bob_id), alice_id)["blocked"] is True,
        )
    r = client.get(f"/api/social/rooms/{gid}/members", headers=A)
    check("blocker cannot list room members", r.status_code == 404, f"({r.status_code})")
    r = client.get("/api/social/people", headers=A)
    check("blocked user hidden from people", all(p["id"] != bob_id for p in r.json()["people"]))
    r = client.get("/api/social/people", headers=B)
    check("blocker hidden from other side", all(p["id"] != alice_id for p in r.json()["people"]))
    r = client.post(f"/api/social/friends/{alice_id}/request", headers=B)
    check("blocked friend request prevented", r.status_code == 400, f"({r.status_code})")
    r = client.post(f"/api/social/friends/{alice_id}/accept", headers=B)
    check("blocked friend accept prevented", r.status_code == 400, f"({r.status_code})")
    r = client.post(f"/api/social/dm/{bob_id}", headers=A)
    check("blocked DM open prevented", r.status_code == 400, f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/messages", json={"body": "blocked"}, headers=B)
    check("blocked member cannot message room", r.status_code != 200, f"({r.status_code})")
    r = client.get(f"/api/social/rooms/{gid}/messages", headers=B)
    check("blocked member cannot read messages", r.status_code != 200, f"({r.status_code})")
    r = client.delete(f"/api/social/users/{bob_id}/block", headers=A)
    check("unblock user", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get("/api/social/blocks", headers=A)
    check("block list cleared", r.json()["users"] == [], str(r.json()["users"]))
    r = client.get("/api/social/people", headers=A)
    check("unblocked user visible again", any(p["id"] == bob_id for p in r.json()["people"]))
    bob_entry = next(p for p in r.json()["people"] if p["id"] == bob_id)
    check("blocked flag false after unblock", bob_entry["blocked"] is False)
    r = client.post(f"/api/social/rooms/{gid}/join", headers=B)
    check("unblocked member can message", r.status_code == 200 and client.post(
        f"/api/social/rooms/{gid}/messages", json={"body": "back"}, headers=B
    ).status_code == 200, f"({r.status_code})")

    r = client.post(f"/api/social/friends/{carol_id}/request", headers=A)
    client.post(f"/api/social/friends/{alice_id}/accept", headers=C)
    friend_entries = client.get("/api/social/friends", headers=A).json()["friends"]
    check(
        "friend added for block test",
        any(f["id"] == carol_id for f in friend_entries),
    )
    check(
        "blocked flag false on friend DTO",
        all(f["blocked"] is False for f in friend_entries),
    )
    r = client.post(f"/api/social/users/{carol_id}/block", headers=A)
    check("block friend", r.status_code == 200)
    check(
        "blocked friend in block list",
        any(
            u["id"] == carol_id
            for u in client.get("/api/social/blocks", headers=A).json()["users"]
        ),
    )
    r = client.get("/api/social/friends", headers=A)
    check("blocked friend hidden", all(f["id"] != carol_id for f in r.json()["friends"]))
    r = client.get("/api/social/friends", headers=C)
    check("blocked friend hidden from other side", all(f["id"] != alice_id for f in r.json()["friends"]))
    client.delete(f"/api/social/users/{carol_id}/block", headers=A)
    check(
        "block list empty after unblocking friend",
        client.get("/api/social/blocks", headers=A).json()["users"] == [],
    )

    # ---- kick, leave, ownership transfer ----------------------------------
    r = client.post(f"/api/social/rooms/{gid}/members/{bob_id}/kick", headers=B)
    check("cannot kick self", r.status_code == 400, f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/members/{alice_id}/kick", headers=B)
    check("plain member cannot kick", r.status_code == 403, f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/join", headers=auth(admin))
    check("admin joins as mod", r.status_code == 200 and r.json()["role"] == "mod", f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/members/{bob_id}/kick", headers=auth(admin))
    check("mod kicks member", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    check(
        "kicked member loses room",
        all(x["id"] != gid for x in client.get("/api/social/rooms", headers=B).json()["rooms"]),
    )
    r = client.post(f"/api/social/rooms/{gid}/leave", headers=auth(admin))
    check("mod leaves room", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    client.post(f"/api/social/rooms/{gid}/join", headers=B)
    r = client.post(f"/api/social/rooms/{gid}/leave", headers=B)
    check("member leaves room", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/leave", headers=A)
    check("last owner cannot leave", r.status_code == 400, f"({r.status_code})")
    client.post(f"/api/social/rooms/{gid}/join", headers=B)
    r = client.post(f"/api/social/rooms/{gid}/leave", headers=A)
    check("owner leaves with successor", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get("/api/social/rooms", headers=B)
    check(
        "oldest member becomes owner",
        next(x for x in r.json()["rooms"] if x["id"] == gid)["role"] == "owner",
    )
    check(
        "former owner no longer sees room",
        all(x["id"] != gid for x in client.get("/api/social/rooms", headers=A).json()["rooms"]),
    )

    # ---- unblock must not remove the other side's block -------------------
    boss_id = client.get("/api/social/profile", headers=auth(admin)).json()["id"]
    r = client.post(f"/api/social/users/{boss_id}/block", headers=B)
    check("bob blocks boss", r.status_code == 200, f"({r.status_code})")
    r = client.delete(f"/api/social/users/{bob_id}/block", headers=auth(admin))
    check("boss unblocks bob", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get("/api/social/blocks", headers=B)
    check(
        "bob still blocks boss after boss unblocks",
        any(u["id"] == boss_id for u in r.json()["users"]),
        str(r.json()["users"]),
    )
    r = client.get("/api/social/blocks", headers=auth(admin))
    check(
        "boss block list stays empty after unblock",
        r.json()["users"] == [],
        str(r.json()["users"]),
    )
    client.delete(f"/api/social/users/{boss_id}/block", headers=B)

    # ---- blocking applies to room members and typing ----------------------
    client.post(f"/api/social/rooms/{gid}/join", headers=A)
    client.post(f"/api/social/rooms/{gid}/join", headers=C)
    check(
        "unblocked member joins room for guard test",
        any(x["id"] == gid for x in client.get("/api/social/rooms", headers=C).json()["rooms"]),
    )
    r = client.post(f"/api/social/users/{alice_id}/block", headers=B)
    check("bob blocks alice", r.status_code == 200, f"({r.status_code})")
    r = client.get(f"/api/social/rooms/{gid}/members", headers=A)
    check("blocked user cannot list room members", r.status_code == 404, f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/typing", headers=A)
    check("blocked user cannot post typing", r.status_code == 404, f"({r.status_code})")
    r = client.get(f"/api/social/rooms/{gid}/members", headers=C)
    check("unblocked member can list room members", r.status_code == 200, f"({r.status_code})")
    r = client.post(f"/api/social/rooms/{gid}/typing", headers=C)
    check(
        "unblocked member can post typing",
        r.status_code == 200 and r.json()["ok"] is True,
        f"({r.status_code})",
    )
    client.delete(f"/api/social/users/{alice_id}/block", headers=B)

print(f"\n{sum(1 for _, ok, _ in RESULTS if ok)}/{len(RESULTS)} passed")
shutil.rmtree(_TMP, ignore_errors=True)
if not all(ok for _, ok, _ in RESULTS):
    raise SystemExit(1)

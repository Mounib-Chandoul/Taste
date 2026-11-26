"""Isolated play-history / recommendation / playback test suite.

Uses a temporary database so the real library and accounts are untouched.

Run:  .venv\\Scripts\\python.exe test_history.py
"""

from __future__ import annotations

import os
import shutil
import sys
import tempfile

SERVER_DIR = os.path.dirname(os.path.abspath(__file__))
if SERVER_DIR not in sys.path:
    sys.path.insert(0, SERVER_DIR)

_TMP = tempfile.mkdtemp(prefix="musiclab-history-test-")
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


with TestClient(app) as client:
    def login(username: str, password: str) -> str:
        r = client.post(
            "/api/login", json={"username": username, "password": password}
        )
        check(f"login {username}", r.status_code == 200, f"({r.status_code})")
        return r.json()["token"]

    admin = login("boss", "boss-pass")
    A = auth(admin)
    r = client.post(
        "/api/users",
        json={"username": "listener", "password": "listener-pass", "role": "user"},
        headers=A,
    )
    check("create listener", r.status_code == 200, f"({r.status_code})")
    listener = login("listener", "listener-pass")
    L = auth(listener)

    with session_scope() as session:
        album_a = Album(name="A Album", artist="Artist A")
        album_b = Album(name="B Album", artist="Artist B")
        session.add_all([album_a, album_b])
        session.flush()
        tracks = [
            Track(
                path="a/played.mp3", title="Played", artist="Artist A",
                album_id=album_a.id, genre="Rock", duration=100.0, ext="mp3", size=1,
            ),
            Track(
                path="a/fresh.mp3", title="Fresh", artist="Artist A",
                album_id=album_a.id, genre="Rock", duration=100.0, ext="mp3", size=1,
            ),
            Track(
                path="b/other.mp3", title="Other", artist="Artist B",
                album_id=album_b.id, genre="Jazz", duration=100.0, ext="mp3", size=1,
            ),
        ]
        extras = [
            Track(
                path=f"extra/{i}.mp3", title=f"Extra {i}", artist="Artist C",
                album_id=album_b.id, genre="Pop", ext="mp3", size=1,
            )
            for i in range(101)
        ]
        session.add_all(tracks + extras)
        session.flush()
        played_id, fresh_id, other_id = (track.id for track in tracks)
        extra_ids = [track.id for track in extras]
        library_ids = {played_id, fresh_id, other_id, *extra_ids}

    # ---- defaults and cross-device playback -------------------------------
    r = client.get("/api/playback", headers=A)
    check(
        "playback defaults",
        r.status_code == 200
        and r.json() == {"queue": [], "index": 0, "position_ms": 0, "updated_at": 0},
        f"({r.status_code}) {r.json()}",
    )
    r = client.put(
        "/api/playback",
        json={"queue": [played_id, fresh_id], "index": 1, "position_ms": 42000},
        headers=A,
    )
    check("playback saved", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    r = client.get("/api/playback", headers=A)
    state = r.json()
    check(
        "playback round-trip",
        state["queue"] == [played_id, fresh_id]
        and state["index"] == 1
        and state["position_ms"] == 42000
        and isinstance(state["updated_at"], int)
        and state["updated_at"] > 0,
        str(state),
    )
    r = client.get("/api/playback", headers=L)
    check(
        "playback is per user",
        r.status_code == 200 and r.json()["queue"] == [],
        f"({r.status_code})",
    )

    # ---- play counting / history ------------------------------------------
    r = client.post("/api/play", json={"track_id": 999999}, headers=A)
    check("unknown track silent", r.status_code == 200 and r.json()["ok"] is True, f"({r.status_code})")
    for _ in range(3):
        client.post("/api/play", json={"track_id": played_id}, headers=A)
    client.post("/api/play", json={"track_id": other_id}, headers=A)
    r = client.get("/api/history", headers=A)
    plays = r.json()["plays"]
    check(
        "history newest first",
        r.status_code == 200
        and [p["track_id"] for p in plays] == [other_id, played_id],
        f"({r.status_code}) {plays}",
    )
    by_track = {p["track_id"]: p for p in plays}
    check(
        "history play count and timestamp",
        by_track[played_id]["play_count"] == 3
        and isinstance(by_track[played_id]["last_played_at"], int)
        and by_track[played_id]["last_played_at"] > 0,
        str(by_track.get(played_id)),
    )
    r = client.get("/api/history", headers=L)
    check("history is per user", r.status_code == 200 and r.json()["plays"] == [], f"({r.status_code})")

    # ---- recommendations --------------------------------------------------
    r = client.get("/api/recommendations", headers=A)
    recs = r.json()
    check(
        "recommendation from own history",
        r.status_code == 200
        and bool(recs["tracks"])
        and all(tid in library_ids for tid in recs["tracks"]),
        f"({r.status_code}) {recs}",
    )
    check(
        "least-recently-played same-artist track first",
        recs["tracks"][0] == fresh_id and "Artist A" in recs["reason"],
        str(recs["tracks"][:3]),
    )
    check("recommendation reason is text", isinstance(recs["reason"], str) and bool(recs["reason"]))
    r = client.get("/api/recommendations", headers=L)
    check(
        "no-history fallback uses library",
        r.status_code == 200
        and bool(r.json()["tracks"])
        and set(r.json()["tracks"]) <= library_ids,
        f"({r.status_code}) {r.json()}",
    )

    # ---- history cap ------------------------------------------------------
    for track_id in extra_ids:
        client.post("/api/play", json={"track_id": track_id}, headers=A)
    r = client.get("/api/history", headers=A)
    check("history capped at 100", len(r.json()["plays"]) == 100, str(len(r.json()["plays"])))
    r = client.get("/api/playback", headers=A)
    check(
        "playback survives later plays",
        r.json()["queue"] == [played_id, fresh_id] and r.json()["index"] == 1,
    )

    # ---- playback input validation ----------------------------------------
    for name, payload in (
        ("playback rejects zero id", {"queue": [0]}),
        ("playback rejects negative id", {"queue": [-1]}),
        ("playback rejects out-of-range index", {"queue": [played_id, fresh_id], "index": 2}),
        ("playback rejects index on empty queue", {"queue": [], "index": 1}),
        ("playback rejects negative index", {"queue": [played_id], "index": -1}),
        ("playback rejects negative position", {"position_ms": -1}),
        ("playback rejects position over 24h", {"position_ms": 86_400_001}),
        ("playback rejects oversized queue", {"queue": list(range(1, 2002))}),
    ):
        r = client.put("/api/playback", json=payload, headers=A)
        check(name, r.status_code in (400, 422), f"({r.status_code})")
    r = client.put(
        "/api/playback", json={"queue": [], "index": 0, "position_ms": 0}, headers=A
    )
    check("playback accepts empty queue", r.status_code == 200, f"({r.status_code})")
    r = client.put(
        "/api/playback",
        json={
            "queue": list(range(1, 2001)),
            "index": 1999,
            "position_ms": 86_400_000,
        },
        headers=A,
    )
    check("playback accepts boundary values", r.status_code == 200, f"({r.status_code})")

print(f"\n{sum(1 for _, ok, _ in RESULTS if ok)}/{len(RESULTS)} passed")
shutil.rmtree(_TMP, ignore_errors=True)
if not all(ok for _, ok, _ in RESULTS):
    raise SystemExit(1)

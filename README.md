# Taste — Music Lab

A self-hosted, LAN-first music player. Run the FastAPI server on your PC, point
the Flutter app at it, and stream your own library on web, Android or desktop —
no cloud account, no transcoding, no subscription.

## Features

- **FastAPI backend** with SQLite WAL, incremental scanning and additive migrations.
- **Real search** — FTS5 trigram index with accent folding and weighted BM25
  ranking (title ×10, artist ×5, album ×2, genre ×1). Partial and mid-word
  queries like `midn` or `ght cit` work.
- **Efficient sync** — monotonic library revision + `ETag` / `304` responses.
- **Range streaming** with seeking, `HEAD` support and safe mid-stream disconnects.
- **Multi-user accounts** — salted PBKDF2 passwords, HMAC-signed tokens, login
  throttling, admin/listener roles, per-token and per-user revocation. An admin
  manages accounts from the phone; playlists stay private to each account.
  Media endpoints also accept `?token=` for browsers.
- **Pixel-style Flutter client** — responsive web/Android/desktop UI, ranked
  search, genres, random tracks, playlists, shuffle/repeat, and a queue-first
  Now Playing screen with a live spectrum monitor and time widgets.
- **Offline downloads on Android** — full files cached locally and played with
  zero connection. Selected playlists auto-download on Wi-Fi when the app opens;
  cached tracks are skipped.
- **Persistent sleep timer** — the deadline survives app and device restarts;
  an Android alarm pauses playback even if the app is closed.
- **On-device library** — the Library's **Device** tab reads the phone's own
  music with MediaStore, so it also works as a normal offline music player with
  the server switched off.
- **Native Android equalizer** — the EQ button on Now Playing exposes the
  device's real audio bands plus bass/treble/vocal presets and a loudness boost;
  settings survive restarts.
- **Phone ↔ monitor layouts** — shared breakpoints, capped text scaling and
  fitted control rows keep the pixel UI aligned on small phones and wide
  monitors.
- **Full theme editor** — six palettes, custom accent and per-color overrides,
  grid/dots/flat canvas, font choice, radius, outline, shadow depth, spacing and
  text size. Everything applies live and is saved on the device.
- **Social without calls** — friends, DMs, channels, reactions, expiring status,
  presence, customizable avatars/banners and song recommendations. Stored in the
  same SQLite database; short polling, no WebSocket port or cloud chat service.
- **No transcoding** — original bytes are streamed; the client decodes them.

## Layout

```
music-lab/
├── server/   FastAPI + SQLite API, scanner, portal API, tests
├── app/      Flutter client (lib/main.dart → Pixel UI)
├── site/     Angular install website (code gate + two download paths)
├── kit/      Self-host setup guide + one-click server launchers
└── scripts/  build_kit.py (packages the self-host ZIP)
```

**New here? Start with the [complete guide](GUIDE.md)** — install either APK,
first login, every feature, customization and troubleshooting.

Key docs: [server setup](server/README.md),
[music folders & tagging](server/MUSIC_SETUP.md),
[install portal + invite codes](server/PORTAL.md),
[Flutter app](app/README.md).

## Quick start

### 1. Server

```powershell
cd server
py -3 -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
copy .env.example .env      # then set MUSIC_DIR and admin credentials
uvicorn app.main:app --host 0.0.0.0 --port 4533
```

Check: `http://localhost:4533/health` → `{"ok":true,...}`.
API docs: `http://localhost:4533/docs`.

To let a phone in on Windows, allow the port once:

```powershell
netsh advfirewall firewall add rule name="Music Lab" dir=in action=allow protocol=TCP localport=4533
```

### 2. App

```powershell
cd app
flutter pub get
flutter run        # or: flutter build web --release --base-href=/player/ / flutter build apk
```

Enter `http://<pc-ip>:4533` as the Server, plus the credentials from `.env`.
Leave the Server field blank to explore the built-in demo data.

### Play outside your Wi-Fi

The app no longer has to be on the same Wi-Fi as the PC, but the PC does have
to be awake and reachable. Pick the option that fits how you want to share:

**A. Tailscale (private VPN)** — creates a private VPN between your phone and
PC, so no public port is opened:

1. Install Tailscale on the PC and phone, sign in with the same account.
2. In the app's Server field use the PC's Tailscale address, e.g.
   `http://100.x.y.z:4533`.
3. Tailscale creates its own inbound rules for its adapter, so no manual
   firewall change is needed. The app authenticates with the normal login.

**B. Cloudflare Tunnel (public HTTPS without port forwarding)** — for a real
domain name that works on any network:

1. Install `cloudflared` on the PC and run `cloudflared tunnel login`.
2. Create a tunnel and DNS record, then run it with an ingress rule pointing
   to `http://localhost:4533`.
3. Put `https://music.example.com` in the app's Server field.
4. Protect it with Cloudflare Access or strong credentials; never expose the
   unauthenticated API directly.

**C. Tailscale Funnel (current setup — no app install for friends)** — exposes
just this backend publicly over HTTPS with a stable URL. Enable Funnel once in
the Tailscale admin console, then run:

```powershell
tailscale funnel --bg --yes 4533
```

The app's Server field is `https://mounib.taild65d23.ts.net`. A friend only
needs the APK and that URL plus the normal login — no VPN app. The backend is
registered as the **Music Lab Server** scheduled task and starts at logon.

Plain `http://<home-ip>:4533` is fine on trusted Wi-Fi, but use HTTPS or a
private VPN on the open internet. Streaming still needs the PC online, a
decent upload speed, and no transcoding (the phone must decode the file type).
A public URL will be scanned by bots; the API still requires a login, so keep
the `.env` password strong.

### Give a friend access

1. On your phone, sign in as the admin and open **Settings → MANAGE USERS**.
2. Tap **ADD USER**, pick a username and password, leave the role as LISTENER.
3. Send them the APK, the Server URL above, and those credentials.
4. Their playlists and offline downloads stay separate from yours.

Use **RESET PASSWORD**, **DISABLE**, **REVOKE** and **DELETE** on the same
screen to manage the account later. The first admin from `.env` cannot be
deleted, and the server always keeps at least one active admin.

### Two APKs, one codebase

Both builds come from the same Flutter source and share a package id, so
installing one replaces the other. A compile-time flag changes only where the
app points on first launch; the Server field stays editable in both.

| Build | Command | Starts with | Download |
|---|---|---|---|
| Hosted | `flutter build apk --release --dart-define=APP_MODE=hosted` | `https://mounib.taild65d23.ts.net` prefilled | `MusicLab.apk` |
| Self-hosted | `flutter build apk --release --dart-define=APP_MODE=selfhosted` | blank (enter your own PC address) | `MusicLab-SelfHosted.apk` |

Self-hosters also get `MusicLab-SelfHosted-Kit.zip`: the APK, the FastAPI
server, a `start-server.bat` / `.sh` launcher, `.env.example` and a
plain-English setup guide. Build it with
`python scripts/build_kit.py` after copying in the new APK.

### Install website

The same server serves an Angular site at `/` (API stays on the same origin).
Visitors enter an invite code to unlock the downloads; nothing is served
without a valid, short-lived grant. See [server/PORTAL.md](server/PORTAL.md)
for code creation, publishing a release, and the admin endpoints.

## Configuration

All server settings come from `server/.env` (see `.env.example`):

| Variable | Purpose |
|---|---|
| `MUSIC_DIR` | Folder that is scanned read-only |
| `ADMIN_USER` / `ADMIN_PASSWORD` | App login |
| `TOKEN_TTL_DAYS` | Token lifetime (default 90) |
| `SCAN_ON_START` | Auto-scan on startup (default 1) |
| `LOGIN_MAX_ATTEMPTS` / `LOGIN_WINDOW_SECONDS` | Login throttle |
| `DATA_DIR` | Database and cover cache location |
| `WEB_DIR` | Optional Flutter web build served from `/player` |
| `PORTAL_WEB_DIR` | Built Angular site served at `/` |
| `PORTAL_APK_PATH` / `PORTAL_SELFHOST_APK_PATH` / `PORTAL_KIT_ZIP_PATH` | Downloadable artifacts |
| `PORTAL_GITHUB_URL` | Source link shown to self-hosters |
| `MEDIA_TOKEN_TTL_DAYS` | Lifetime of scoped media-URL tokens (default 7) |

Your real `.env`, database, cover cache and token secret are git-ignored.

## API

`POST /api/login` returns a token; send `Authorization: Bearer <token>` on other
`/api` calls. Endpoints: `/health`, `/api/status`, `/api/library`,
`/api/search`, `/api/genres`, `/api/random`, `/api/stream/{id}`,
`/api/download/{id}`, `/api/cover/{id}`, `/api/playlists`, `/api/scan`,
`/api/logout`, plus `/api/social/*` (profile, people, friends, rooms, messages,
reactions, presence). See the [server README](server/README.md#api-contract)
for details.

## Tests

```powershell
# backend (177 checks total, no real library touched)
cd server
.\.venv\Scripts\python.exe test_backend.py
.\.venv\Scripts\python.exe test_migration.py
.\.venv\Scripts\python.exe test_security.py
.\.venv\Scripts\python.exe test_users.py
.\.venv\Scripts\python.exe test_social.py

# client
cd ..\app
flutter test
flutter analyze --no-fatal-infos
flutter build web --release --base-href=/player/
```

## Music sources

Use music you own or that is explicitly free. Public-domain / CC0 sources such
as [Free Music Archive](https://freemusicarchive.org/),
[Incompetech](https://incompetech.com/) and
[Wikimedia Commons](https://commons.wikimedia.org/wiki/Category:Audio_files)
are good starting points. Some CC licenses require attribution — check each
track's license. No pirated content, please.

## License

[MIT](LICENSE).

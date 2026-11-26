# Music Lab — the complete guide

Everything you need to install, connect, and actually use Music Lab. No cloud
account, no subscription, no transcoding. The music lives on a PC you control;
the app is just a window into it.

**Jump to:** [Pick your version](#1-pick-your-version) · [Install](#2-install)
· [First login](#3-first-login) · [App tour](#4-app-tour) · [Playback](#5-playback)
· [Equalizer](#6-equalizer) · [Sleep timer](#7-sleep-timer) · [Offline](#8-offline-listening)
· [Your own device music](#9-music-already-on-your-phone) · [Accounts](#10-accounts-and-permissions)
· [Friends & chat](#11-friends-and-chat)
· [Make it yours](#12-make-it-yours-theme-and-layout) · [Troubleshooting](#13-troubleshooting)
· [Privacy](#14-privacy-and-security)

---

## 1. Pick your version

There are two APKs. They are the same app with different starting server
addresses. They share an app identity, so installing one **replaces** the other.

| | **Music Lab** (hosted) | **Music Lab — Self-Hosted** |
|---|---|---|
| Who runs the server | The person who gave you the code | You |
| Where songs come from | Their PC | Your PC |
| Server field on first launch | Their address is prefilled | Empty — you type your PC's address |
| What you need | APK + invite code + account | APK + invite code + the server kit ZIP |
| Internet needed | Yes, for streaming (downloads are offline) | Same Wi-Fi; Tailscale if you're away |

Both downloads need an invite code from the server owner. The download page is
`https://mounib.taild65d23.ts.net` (or your own server's address).

---

## 2. Install

### 2.1 Use someone else's server (hosted APK)

1. Get an **invite code** (`ML-XXXX-XXXX`) and an **account** (username +
   password) from the server owner.
2. On your phone, open the download page, enter the code, tap **UNLOCK**.
3. Under **01 / HOSTED**, tap **DOWNLOAD MusicLab.apk**.
   The link lasts 30 minutes; if it expires, enter the code again.
4. Open the downloaded file. Android will ask to allow installing from your
   browser/file manager — allow it **for that app only**.
5. Open Music Lab. The **Server** field is already filled in. Don't change it
   unless the owner tells you to.
6. Enter your username and password, tap **LOGIN**. Go to
   [First login](#3-first-login).

Requirements: Android 8+, about 55 MB free.

### 2.2 Run your own server (self-hosted APK + kit)

**On the PC:**

1. Download **MusicLab-SelfHosted-Kit.zip** from the download page after
   unlocking with a code. Unzip it somewhere easy to find, e.g. `C:\MusicLab`.
2. Make sure **Python 3.10+** is installed (from python.org; tick *Add Python to
   PATH*).
3. Double-click **`start-server.bat`** (Windows) or run
   `chmod +x start-server.sh && ./start-server.sh` (macOS/Linux).
4. On the first run it creates a `.env` file and opens it. Change only two
   lines:
   - `MUSIC_DIR=` — the full path to the folder with your songs
   - `ADMIN_PASSWORD=` — your own password, 8+ characters
5. Save, close, and run the launcher again. Wait for
   `Uvicorn running on http://0.0.0.0:4533`.
6. Allow the port through Windows Firewall once (admin PowerShell):

   ```powershell
   netsh advfirewall firewall add rule name="Music Lab" dir=in action=allow protocol=TCP localport=4533
   ```

**On the phone:**

7. Install `MusicLab-SelfHosted.apk` from the ZIP (same "allow unknown apps"
   prompt).
8. Find your PC's local address with `ipconfig` (look for **IPv4 Address**,
   e.g. `192.168.1.23`).
9. In the app's **Server** field type `http://192.168.1.23:4533`, then use the
   `ADMIN_USER` / `ADMIN_PASSWORD` values from `.env`.

Phone and PC must be on the same Wi-Fi. To listen away from home, install
[Tailscale](https://tailscale.com) on both and use the PC's `100.x.y.z` address
instead — no port forwarding, no public exposure.

Full server details: [`server/README.md`](server/README.md) and
[`server/MUSIC_SETUP.md`](server/MUSIC_SETUP.md) for folder layout and tags.

### 2.3 Building from source (optional)

```powershell
git clone https://github.com/Mounib-Chandoul/Taste.git
cd Taste\server
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
copy .env.example .env        # edit MUSIC_DIR + admin password
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 4533

cd ..\app
flutter pub get
flutter run                   # or: flutter build apk --release
```

The hosted and self-hosted APKs are built from the same source:

```powershell
flutter build apk --release --dart-define=APP_MODE=hosted
flutter build apk --release --dart-define=APP_MODE=selfhosted
```

---

## 3. First login

The app opens on a terminal-style login screen:

- **username** — the account the admin created (or `ADMIN_USER` on your own server)
- **password** — its password
- **server** — already filled for hosted builds; your PC address for self-hosted

Tap **LOGIN**. The first sync pulls the library from the server; after that the
app keeps a local cache and opens fast even when the PC is off.

> Leaving the Server field blank opens **demo mode** with sample data. It's
> useful for looking around, but nothing is real and there is no server to
> stream from. Type a server address to use your music.

If the connection fails, check: is the server running, is the address exactly
right (including `http://` or `https://` and port `4533`), and are both devices
on the same network (or Tailscale)?

---

## 4. App tour

The bottom bar on phones (or the side rail on larger screens) has five tabs:

- **Home** — recently added/random picks, the mixing-desk **volume** card and
  the mini player. Drag or tap the vertical LED fader, tap/drag the horizontal
  meter, scroll over the fader with a mouse, or use `+ / −`. Tap the speaker dial
  to mute and again to restore the last audible level. The `+ / −` controls also
  adjust how much space the mini player takes.
- **Search** — type any part of a title, artist or album. Partial and mid-word
  searches work (`midn`, `ght cit`); genre chips such as *synthwave*, *lofi*,
  *ambient* and *techno* jump to matching tracks.
- **Library** — six tabs: **Playlists**, **Artists**, **Albums**, **Tracks**,
  **Genres**, and **Device**. There are four display modes (grid, list, compact,
  cards) plus sorting.
- **Social** — friends, direct messages, channels and song recommendations.
- **Settings** — theme, equalizer, playback, media controls, sleep timer,
  library sync, offline playlists, storage, accounts, links.

Tap any album or artist to open its detail page; use the play or shuffle buttons
there to start a queue. A slim **mini player** stays visible while you browse —
tap it to expand the full Now Playing screen.

---

## 5. Playback

The Now Playing screen is **queue-first**: the upcoming tracks are the main
content, with elapsed/remaining time tiles, a live clock and a small spectrum
monitor driven by the actual audio output.

| Control | What it does |
|---|---|
| Play / pause, skip, previous | Standard transport; also on the notification and lock screen |
| Shuffle | Randomises the queue |
| Repeat | Repeats the queue or the current track |
| Seek bar | Drag anywhere in the track (range streaming from the server) |
| Equalizer button | Opens the native EQ sheet (see below) |
| Caret down | Collapses back to the mini player |

Playback continues with the screen off. On Android you get a persistent
notification with play/pause, skip and reopen, plus lock-screen controls.
Android 13+ needs notification permission — Settings has a **MEDIA CONTROLS**
card that checks it and can open Android's settings if it was denied.

Playback speed is in **Settings → PLAYBACK**.

**Continue on another device.** While you listen, the app quietly stores the
queue, track index and position on **your own server** every few seconds. Sign
into the same account on a second phone and your queue is waiting there —
nothing starts automatically, so you press play when you're ready. Songs that
are only on your phone (the **Device** tab) are never synced.

**For You.** Home now has a real recommendation card. It learns from the tracks
you play on that account and favours familiar artists plus songs you haven't
heard lately. Play a few tracks and it gets better; it's calculated on your PC,
not by a cloud service.

---

## 6. Equalizer

**Settings → EQUALIZER → OPEN EQUALIZER** (or the EQ button on Now Playing)
uses your device's **real** audio bands, not a fake graphic. You get:

- per-band gain sliders for the bands your phone actually exposes,
- bass/treble/vocal presets,
- a **BOOST** loudness toggle,
- an on/off switch whose state is saved across restarts.

If your device has no native equalizer, the app says so instead of pretending.

---

## 7. Sleep timer

**Settings → SLEEP TIMER** sets a deadline. It keeps counting if you close the
app or restart the phone: the deadline is saved, and an Android alarm pauses
playback at the right time even when the app isn't open. If exact alarms aren't
permitted, it falls back to an inexact alarm.

Clear the timer from the same card when you don't want it any more.

---

## 8. Offline listening

Two ways to take music with you:

**Manual download.** On a track, album, artist or playlist page, use the
download button. Android caches the **complete original file** on the phone.
Cached copies take priority over the network, so they play with zero connection.
**Settings → STORAGE → CLEAR DOWNLOADS** removes them.

**Wi-Fi-only auto-download.** In **Settings → OFFLINE PLAYLISTS** (or on a
playlist page), pick playlists to keep offline. When the app opens on Wi-Fi it
downloads new tracks sequentially and skips anything already cached. It is a
best-effort Wi-Fi check, not a background service — the app has to be open.

Downloads belong to the server you downloaded them from. Switching servers
clears them, because track IDs would no longer match.

---

## 9. Music already on your phone

**Library → Device** reads your phone's own music through MediaStore. It works
exactly like a normal offline player with the server switched off. Android 13+
will ask for the *Music and audio* permission; if you decline, the tab shows a
**GRANT ACCESS** button.

This is separate from the server library: the same player handles both, but
device tracks never get uploaded anywhere.

---

## 10. Accounts and permissions

Accounts are created on the server, and an admin manages them from the phone:

- **Settings → ACCOUNT → MANAGE USERS** (admins only)
- **ADD USER** → username, password, role **LISTENER** or **ADMIN**
- Per user: **RESET PASSWORD**, disable/enable, **REVOKE** all sessions, **DELETE**
- **MY PASSWORD** changes your own password; other sessions are signed out
- **SWITCH / LOGIN** or **DISCONNECT** changes/clears the signed-in account

Playlists are private to each account. A disabled account or revoked session
stops working on the next request. The bootstrap admin from `.env` can't be
deleted, and the server always keeps at least one active admin.

On your own server, add friends as **LISTENER** unless they need to manage
accounts too.

---

## 11. Friends and chat

The **Social** tab turns the app into a small Discord-like hangout — text only,
**no voice or video calls**. It works on the same server as the music, so a
friend needs only the APK, the Server URL and an account.

### Get friends in

1. The admin creates an account for each friend: **Settings → MANAGE USERS →
   ADD USER** (role LISTENER).
2. Send them the APK, the Server URL and their credentials.
3. In **Social → DISCOVER** you'll see everyone on that server. Tap **ADD**;
   they'll see the request under **REQUESTS**. Nothing is auto-accepted: they
   must tap **ACCEPT**. You can **DECLINE** a request you don't want.
4. Faster: both people tap **QR ADD** in Social. Show **MY CODE** and scan the
   other phone's code in the **SCAN** tab. The code carries the server URL, your
   ID and username — no password or token. You can also copy the invite text or
   enter the short numeric ID by hand (that uses your current server, so check
   the URL first).

### Talk

- **MESSAGE** on a friend opens a direct message. DMs are private to the two of
  you and reuse the same conversation every time.
- The floating **+** button on **CHATS** creates a public channel with a name
  and topic. Share the channel ID with friends; they use the **group+** button
  in the Social header to **JOIN** it, or join from the room list.
- Messages update about every four seconds while the chat screen is open — no
  socket, no extra port, works through Tailscale Funnel. Unread counts appear on
  the room list. Polling pauses when the app is in the background.
- Busy rooms keep the newest 50 messages. Use **LOAD OLDER MESSAGES** at the top
  to page back through the history.
- Tap a message to add a reaction (❤️, 🔥, 😂, 👍, 😮, 😢, 🎵, 🙌). Long-press
  your own message to delete it for everyone.
- Tap a room's **members** button in the header to see who's there. Owners and
  server admins can **KICK** a member from that sheet; the **leave** button in
  the header leaves a channel. The last owner can't leave until they promote
  someone else.
- While someone types you'll see a small **typing...** line. Your own typing
  signal is throttled, and it expires automatically on the server after eight
  seconds.
- Tap **REPLY** under a message to quote it; the quoted author and text stay
  attached. Your own messages show a **read by N** receipt once others have
  read them.
- The magnifier in the chat header searches that channel's message history.
  It's a real server-side search, so it also finds older pages you haven't
  loaded on screen.
- The unread badge on the Social tab counts every unread DM and channel. New
  messages raise a short in-app toast with an **OPEN** action while the app is
  in the foreground. Because there is no cloud push relay, messages that arrive
  while the app is fully closed are picked up the next time it polls — true OS
  push would need an extra push service.
- To share a channel, use the **share** button in its header. It copies a
  `musiclab://chat?...` invite with the server URL and room ID but no token or
  password. The same dialog offers a `/player/` web link for browsers. Either
  link survives a cold start and the sign-in flow; opening it joins the channel
  (or asks that person to sign into that server first).
- The **block** button in the Social header lists blocked users. You can also
  **BLOCK USER** from someone's profile. Blocked people disappear from
  discover/friends, can't request friendship or open a DM, and are removed from
  shared channel views; unblock them from the same list.

### Recommend songs

The ♪ button in a chat composer opens a searchable list of your library. Pick a
track and it appears in the chat as a **track card** with artwork. Anyone in the
room can tap it to play that song from their own library queue. Only the track
ID is shared — no files are uploaded and nothing leaves your server.

### Status and presence

**Social → EDIT** (or your profile card) opens profile customization:

- **Avatar** — take a photo or pick an image from the gallery; it's cropped
  square and resized on the phone before upload, and stored on your server.
- **Banner** and **accent** — solid hex colors; tap the swatches or the color
  button for the full picker.
- **Display name**, **bio**, **status emoji** and **status text** — for example
  `🎵 listening to M83`.
- **Expires** — set a status lifetime (15 minutes up to 7 days), or no expiry.
  It clears itself automatically.
- **Presence** — online, away, dnd or invisible.
- **Friends only** — hides your bio, status and avatar from people who aren't
  your friends.

Tap anyone's avatar or name to see their public profile. Everything here lives
in the server's SQLite database, not in a cloud account.

---

## 12. Make it yours: theme and layout

**Settings → THEME** is where the app becomes yours. Everything changes live:
no restart, no relogin. **RESET ALL** puts the default back.

- **Base palette** — six complete dark palettes: Tokyo Night, Midnight,
  Dracula, Nord, Gruvbox and Matrix.
- **Accent color** — ten ready swatches plus a custom color button (hex field,
  hue/saturation/value sliders).
- **Repaint individual colors** — eight tiles: background, grid/dots, card
  surface, elevated, borders, main text, muted text and hard shadow. Each has
  its own picker and a small × to put that one color back to the preset.
  **CLEAR CUSTOM COLORS** removes all overrides at once.
- **Background** — `GRID`, `DOTS` or `FLAT`.
- **Typeface** — `PIXEL` (Silkscreen), `MONO` (JetBrains Mono), or `ALL PIXEL`
  for every label. Both fonts ship with the app; nothing is downloaded.
- **Corner radius** — from sharp pixel edges (0px) to rounded cards (28px).
- **Border weight** — outline thickness from 0 to 5px.
- **Shadow depth** — 0% is entirely flat, 150% is a heavy hard shadow.
- **Spacing** — 80% denser to 130% roomier page/card padding.
- **Text size** — 85% to 135% on top of Android's own font size.

Your choices are saved on the device and restored before the first frame on the
next launch. They are purely local: they don't touch the server or other
accounts.

**Settings → LIBRARY** controls the four display modes (grid/list/compact/cards),
sorting and how many columns fit on your screen. **Home**'s `+ / −` buttons resize
the mini player. **Settings → PLAYBACK** now also controls text size globally.

---

## 13. Troubleshooting

| Symptom | Fix |
|---|---|
| "Could not reach the server" | Check the address, port `4533`, and that the server process is running. On a public URL, try opening `/health` in a browser. |
| "Invalid, used up, or expired" code | Codes are single-use by default and links last 30 minutes. Ask for a new one. Case and dashes don't matter. |
| Login works, library empty | The server hasn't scanned yet. Restart it or ask the admin to run a rescan (**Settings → LIBRARY → SYNC LIBRARY** for admins). |
| No sound / notifications missing | Grant notification permission in **Settings → MEDIA CONTROLS**. Check the phone's media volume. |
| Downloads disappear | They belong to the server they came from; switching servers clears them. |
| Device tab empty | Grant MediaStore access via **GRANT ACCESS**. |
| EQ missing | Some phones don't expose native audio bands; the app reports that honestly. |
| Site won't download | The code may be used up, or the admin hasn't published the APK/ZIP yet. Ask them to check `server/PORTAL.md`. |
| Friend can't connect away from home | The PC must be awake and online. Use a public HTTPS address or Tailscale, not a raw home IP. |
| Social tab says "connect to your server" | Sign in on the Login screen first — social features need an account. |
| Friend doesn't appear in DISCOVER | The admin has to create their account on your server. Accounts on a different server can't see each other. |
| Chat isn't updating | Messages refresh every four seconds while the room is open; check the server is online. |
| Invite link asks me to sign in | The link points at a different server. Set that server on the login screen and use the account created there. |
| Someone vanished from Social | You blocked them, or they blocked you. Check **Social → block list**. |
| Track card won't play | That song isn't in your own library yet. Add the file to `MUSIC_DIR` and rescan. |

Server health check: `http://<server>:4533/health` → `{"ok":true,...}`.
API docs: `http://<server>:4533/docs`.

---

## 14. Privacy and security

- Music is **read** from the PC's folder; nothing is uploaded to a cloud service.
- Passwords are salted PBKDF2 hashes. Account tokens are signed; a password
  change signs out other sessions.
- Media URLs carry a short-lived, media-only token — your full login token is
  never placed in a URL.
- Invite codes are stored only as hashes. A download grant can only fetch an
  APK/ZIP; it cannot call the music API.
- The install website restricts browser origins and sends security headers.
- Profiles, friendships, channel messages, replies, read receipts, typing
  signals, song recommendations and play history are rows in the same SQLite
  database on your PC. There is no external chat service, no push relay and no
  cloud account.
- Blocking is enforced on the server, both ways. A blocked account can't see
  your profile or shared rooms and can't message you.
- Cross-device playback state is per account on your server. It contains only
  track IDs, index and position — not your files.
- **Friends only** profiles hide bio, status and avatar from non-friends.
  Invisible presence looks offline to everyone else.
- Your theme, playlists (server-side, per account) and downloads are yours.
  No analytics or third-party assets are bundled.

Use music you own or that is explicitly free. Public-domain sources such as
[Free Music Archive](https://freemusicarchive.org/),
[Incompetech](https://incompetech.com/) and
[Wikimedia Commons](https://commons.wikimedia.org/wiki/Category:Audio_files)
are good starting points.

More docs: [README](README.md) · [server setup](server/README.md) ·
[install portal](server/PORTAL.md) · [music folders & tags](server/MUSIC_SETUP.md)
· [Flutter client](app/README.md). Licensed under [MIT](LICENSE).

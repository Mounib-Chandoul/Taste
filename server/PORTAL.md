# Install portal (code-gated website)

The FastAPI server also serves an Angular website at `/`. It is the public
front door: visitors enter an invite code, then download one of three artifacts.
No code, no download — the APKs and kit are never exposed as static URLs.

Public address: `https://mounib.taild65d23.ts.net`

## What visitors get

| Download id | File | For whom |
|---|---|---|
| `hosted-apk` | `MusicLab.apk` | People using **your** music library. Server URL is prefilled. |
| `selfhost-apk` | `MusicLab-SelfHosted.apk` | People running **their own** server. Server field starts blank. |
| `selfhost-kit` | `MusicLab-SelfHosted-Kit.zip` | APK + server source + one-click launcher + plain-English setup guide. |

The website also links to `https://github.com/Mounib-Chandoul/Taste` for source
and updates. Both APKs share one package id, so installing one replaces the
other — that is intentional.

## Publish a new release

```powershell
# From the repo root. Build the hosted APK (your URL prefilled).
cd app
flutter build apk --release --dart-define=APP_MODE=hosted
Copy-Item -Force build\app\outputs\flutter-apk\app-release.apk ..\server\portal\downloads\MusicLab.apk
Copy-Item -Force build\app\outputs\flutter-apk\app-release.apk C:\Users\salty\Downloads\MusicLab.apk

# Build the self-hosted APK (blank server field).
flutter build apk --release --dart-define=APP_MODE=selfhosted
Copy-Item -Force build\app\outputs\flutter-apk\app-release.apk ..\server\portal\downloads\MusicLab-SelfHosted.apk

# Rebuild the ZIP with the new APK, server code and guide.
cd ..
.\server\.venv\Scripts\python.exe .\scripts\build_kit.py

# Rebuild the website if its source changed.
cd site
npm run build
```

Files are read from disk on every request, so the running server picks up new
APKs/ZIPs without a restart. Restart it only after changing Python code.

The prefilled URL is a compile-time default in `app/lib/build_config.dart`.
Override it without editing source:

```powershell
flutter build apk --release --dart-define=APP_MODE=hosted `
  --dart-define=HOSTED_SERVER_URL=https://your-name.tailnet.ts.net
```

## Invite codes

Codes are generated server-side, shown **once**, and stored only as SHA-256
fingerprints. Format `ML-XXXX-XXXX`; case and dashes do not matter when entering.
Redemption hands out a short-lived (30 min) HMAC-signed grant that can only
download artifacts — it cannot call any `/api` route. Codes can be single-use
or reusable, expiry-dated, paused, or revoked (revoking kills existing grants).

Create codes with the admin endpoints below using your admin bearer token
(there is no invite-code screen on the phone yet).

PowerShell example:

```powershell
$base = 'https://mounib.taild65d23.ts.net'
$login = Invoke-RestMethod "$base/api/login" -Method Post `
  -ContentType application/json `
  -Body (@{username='<admin>';password='<password>'} | ConvertTo-Json)
$h = @{Authorization = "Bearer $($login.token)"}

# One-time code for a friend.
Invoke-RestMethod "$base/api/portal/codes" -Method Post -Headers $h `
  -ContentType application/json `
  -Body (@{label='friend one'; max_uses=1} | ConvertTo-Json)

# Reusable code that expires in 30 days.
Invoke-RestMethod "$base/api/portal/codes" -Method Post -Headers $h `
  -ContentType application/json `
  -Body (@{label='self-host crew'; max_uses=0; expires_in_days=30} | ConvertTo-Json)

# List / pause / revoke / delete.
Invoke-RestMethod "$base/api/portal/codes" -Headers $h
Invoke-RestMethod "$base/api/portal/codes/1/revoke" -Method Post -Headers $h
```

`max_uses: 0` means unlimited. Copy the returned `code` value and send it to the
friend — there is no way to display it again later.

## Endpoints

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/portal/info` | none | Available downloads + GitHub link |
| POST | `/portal/redeem` | code in body | Exchange code for a download grant |
| GET | `/portal/download?file=<id>` | grant | Stream one allowlisted artifact |
| GET · POST | `/api/portal/codes` | admin | List / create codes |
| PATCH · DELETE | `/api/portal/codes/{id}` | admin | Pause / edit / delete |
| POST | `/api/portal/codes/{id}/revoke` | admin | Kill all grants from a code |

Omitting `file` defaults to `hosted-apk` for older clients. Unknown ids are
rejected — there is no filesystem path in the request, so traversal is impossible.

## Security notes

- Codes are hashed; the plaintext is never written to disk or logs.
- Redemption is throttled per IP and per code.
- Grants are rejected after expiry, or when the code is revoked, paused or deleted.
- Grants work only on `/portal/download`; the music API rejects them.
- Full account tokens never appear in media URLs — short-lived `m.*` tokens do.
- Browser origins are restricted by `ALLOWED_ORIGINS`; disallowed origins get a
  403. Security headers (HSTS, nosniff, frame deny) are added on HTTPS.

## Tests

```powershell
cd server
.\.venv\Scripts\python.exe test_security.py   # portal + hardening
.\.venv\Scripts\python.exe test_backend.py
.\.venv\Scripts\python.exe test_users.py
```

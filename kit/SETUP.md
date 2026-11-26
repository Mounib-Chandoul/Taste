# Music Lab — your own server (setup guide)

This ZIP contains everything you need to run **your** music library on **your**
PC and listen from your own phone. Nothing is uploaded anywhere: the server
only reads the folder you point it at.

## What's in the box

| File | What it is |
|---|---|
| `MusicLab-SelfHosted.apk` | The Android app. Install this on your phone. |
| `start-server.bat` | Windows: double-click to set up and start the server. |
| `start-server.sh` | macOS/Linux: `chmod +x start-server.sh && ./start-server.sh`. |
| `.env.example` | The settings template (music folder + admin login). |
| `app/` | The FastAPI server source code. |
| `requirements.txt` | Python packages the server needs. |
| `README.md`, `MUSIC_SETUP.md` | Full server docs and music-folder/tagging tips. |

Source code and future updates: https://github.com/Mounib-Chandoul/Taste

---

## 1. Install the app on your phone

Copy `MusicLab-SelfHosted.apk` to your phone and open it. Android will ask to
allow installing from your file manager/browser — allow it for that app only.

## 2. Set up the server on your PC

You need **Python 3.10 or newer**. If you don't have it, get it from
https://www.python.org/downloads/ and tick **"Add Python to PATH"**.

### Windows

1. Unzip this folder somewhere easy to find, e.g. `C:\MusicLab`.
2. Double-click **`start-server.bat`**.
3. First run only: it creates a `.env` file and opens it in Notepad. Set:
   - `MUSIC_DIR` = the folder with your songs, e.g. `C:\Users\You\Music`
   - `ADMIN_PASSWORD` = a password you'll remember (8+ characters)
   - Leave everything else as it is.
4. Save and close Notepad, then double-click `start-server.bat` again.

### macOS / Linux

1. Unzip, then open a terminal in the folder.
2. `cp .env.example .env` and edit `.env` (same two values as above).
3. `chmod +x start-server.sh && ./start-server.sh`

The first start downloads a few small Python packages and scans your music.
Wait until you see `Uvicorn running on http://0.0.0.0:4533`.

## 3. Let your phone reach the PC

Allow the port once through Windows Firewall (admin PowerShell):

```powershell
netsh advfirewall firewall add rule name="Music Lab" dir=in action=allow protocol=TCP localport=4533
```

Your PC and phone should be on the **same Wi-Fi**. Find the PC's address:

```powershell
ipconfig
```

Look for **IPv4 Address**, e.g. `192.168.1.23`. In the app:

- **Server:** `http://192.168.1.23:4533`
- **Username / Password:** whatever you put in `.env`

Tap **LOGIN**. Your library appears after the first scan.

## 4. Add music later

Drop songs into your `MUSIC_DIR` folder, then either restart the server or open
`http://localhost:4533/docs` on the PC and call `POST /api/scan`. The app also
has a rescan button for admins.

## 5. Listening away from home

The simple setup is same-Wi-Fi only. To listen anywhere, install **Tailscale**
on both the PC and the phone (https://tailscale.com), sign in with the same
account, and use the PC's `100.x.y.z` Tailscale address as the Server. No port
forwarding, no public exposure.

## 6. Friends on your server

Open the app's **Settings → MANAGE USERS** (admin only) to add listener
accounts, reset passwords, change roles, or revoke sessions. Each person gets
their own private playlists.

## Need help?

- Full docs: https://github.com/Mounib-Chandoul/Taste
- Music folder layout and tagging: see `MUSIC_SETUP.md` in this ZIP.
- Server health check: open `http://localhost:4533/health` on the PC — you
  should see `{"ok":true,...}`.

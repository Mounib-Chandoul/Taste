# Music Lab install portal

Angular site served by the FastAPI backend at `/`. Visitors enter an invite
code, then download one of three artifacts: the hosted APK, the self-hosted APK,
or the self-host kit ZIP. The source/GitHub link is shown to self-hosters.

## Develop

`npm install` then `npm start` → http://localhost:4200. `proxy.conf.json`
forwards `/api`, `/portal` and `/health` to the local backend on port 4533, so
the code gate works during development.

## Build for publishing

```powershell
npm run build
# output: dist/portal/browser
```

The server reads `PORTAL_WEB_DIR` (defaults to that output path). No restart is
needed after rebuilding the site — the files are read per request.

Theme: Tokyo Night Pixel colors and the app's Silkscreen / JetBrains Mono
fonts (copied into `public/fonts`). No external assets or tracking.

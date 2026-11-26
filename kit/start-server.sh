#!/usr/bin/env bash
# Music Lab - self-hosted server launcher (macOS / Linux).
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v python3 >/dev/null 2>&1; then
  echo "Python 3 is required. Install it from https://www.python.org/downloads/" >&2
  exit 1
fi

if [ ! -d .venv ]; then
  echo "[1/3] Creating a private Python environment..."
  python3 -m venv .venv
fi

if [ ! -f .env ]; then
  echo "[2/3] First run: creating .env from the example..."
  cp .env.example .env
  echo
  echo "EDIT .env NOW:"
  echo "  MUSIC_DIR      = folder that contains your songs"
  echo "  ADMIN_PASSWORD = your own password (8+ characters)"
  echo "Save it, then run this script again to start the server."
  ${EDITOR:-nano} .env
  exit 0
fi

echo "[2/3] Installing/updating packages..."
.venv/bin/python -m pip install -q -r requirements.txt
echo "[3/3] Starting Music Lab on http://localhost:4533"
echo "In the app, use  http://<this-pc-ip>:4533  as the Server."
echo "Press Ctrl+C here to stop the server."
exec .venv/bin/python -m uvicorn app.main:app --host 0.0.0.0 --port 4533

"""Package the self-hosted server kit ZIP served by the install portal.

Run after building the self-hosted APK:

    python scripts/build_kit.py

The ZIP is written to server/portal/downloads/MusicLab-SelfHosted-Kit.zip and
contains the APK, the server source, a launcher and a plain-English guide.
Real credentials (.env), databases and virtualenvs are never included.
"""

from __future__ import annotations

import os
import shutil
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SERVER = ROOT / "server"
DOWNLOADS = SERVER / "portal" / "downloads"
APK = DOWNLOADS / "MusicLab-SelfHosted.apk"
OUTPUT = DOWNLOADS / "MusicLab-SelfHosted-Kit.zip"


def main() -> None:
    if not APK.is_file():
        raise SystemExit(
            f"Missing {APK}. Build it first with:\n"
            "  flutter build apk --release --dart-define=APP_MODE=selfhosted"
        )
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix="musiclab-kit-"))
    try:
        # Phone app.
        shutil.copy2(APK, staging / "MusicLab-SelfHosted.apk")

        # One-click launchers and the human-readable guide.
        for name in ("SETUP.md", "start-server.bat", "start-server.sh"):
            shutil.copy2(ROOT / "kit" / name, staging / name)

        # Docs + dependency list + settings template.
        for name in (
            "requirements.txt",
            ".env.example",
            "README.md",
            "MUSIC_SETUP.md",
        ):
            shutil.copy2(SERVER / name, staging / name)

        # The server itself (no .venv, no data/, no .env, no __pycache__).
        app_dir = staging / "app"
        app_dir.mkdir()
        for source in sorted((SERVER / "app").glob("*.py")):
            shutil.copy2(source, app_dir / source.name)

        # Deterministic order, compressed, flat paths (no absolute paths).
        files = sorted(
            (p for p in staging.rglob("*") if p.is_file()),
            key=lambda p: str(p.relative_to(staging)).lower(),
        )
        tmp_zip = OUTPUT.with_suffix(".zip.tmp")
        with zipfile.ZipFile(
            tmp_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9
        ) as archive:
            for path in files:
                archive.write(path, str(path.relative_to(staging)).replace(os.sep, "/"))
        os.replace(tmp_zip, OUTPUT)

        print(f"Created {OUTPUT} ({OUTPUT.stat().st_size:,} bytes)")
        for path in files:
            print(f"  + {path.relative_to(staging).as_posix()}")
    finally:
        shutil.rmtree(staging, ignore_errors=True)


if __name__ == "__main__":
    main()

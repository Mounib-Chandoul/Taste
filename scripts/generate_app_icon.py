"""Generate Music Lab's pixel launcher icons.

The icon is drawn on a 32x32 grid and scaled with nearest-neighbour sampling so
it stays crisp on every Android density. Run from anywhere:

    python scripts/generate_app_icon.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "app" / "android" / "app" / "src" / "main" / "res"
BASE = 1024
GRID = 32
CELL = BASE // GRID

COLORS = {
    "bg": (11, 16, 32, 255),
    "grid": (27, 38, 68, 255),
    "cyan": (94, 231, 255, 255),
    "violet": (178, 107, 255, 255),
    "magenta": (255, 95, 210, 255),
    "white": (242, 248, 255, 255),
    "yellow": (255, 209, 102, 255),
}


def build_small() -> Image.Image:
    img = Image.new("RGBA", (GRID, GRID), COLORS["bg"])
    d = ImageDraw.Draw(img)

    # Faint terminal grid, like the app's background.
    for i in range(4, GRID, 4):
        d.line([(i, 0), (i, GRID - 1)], fill=COLORS["grid"], width=1)
        d.line([(0, i), (GRID - 1, i)], fill=COLORS["grid"], width=1)

    # Two-tone pixel border so the icon reads as "Music Lab" at a glance.
    d.line([(0, 0), (GRID - 1, 0)], fill=COLORS["cyan"])
    d.line([(0, 0), (0, GRID - 1)], fill=COLORS["cyan"])
    d.line([(GRID - 1, 0), (GRID - 1, GRID - 1)], fill=COLORS["violet"])
    d.line([(0, GRID - 1), (GRID - 1, GRID - 1)], fill=COLORS["violet"])

    def rect(x0: int, y0: int, x1: int, y1: int, color: str) -> None:
        d.rectangle((x0, y0, x1, y1), fill=COLORS[color])

    # Headphones: stepped headband + chunky ear cups.
    rect(9, 5, 22, 6, "cyan")
    rect(7, 7, 9, 8, "cyan")
    rect(22, 7, 24, 8, "cyan")
    rect(5, 9, 7, 11, "cyan")
    rect(24, 9, 26, 11, "cyan")
    rect(4, 12, 6, 14, "cyan")
    rect(25, 12, 27, 14, "cyan")

    rect(3, 14, 8, 23, "violet")
    rect(4, 16, 7, 21, "magenta")
    rect(4, 16, 4, 18, "white")
    rect(23, 14, 28, 23, "violet")
    rect(24, 16, 27, 21, "magenta")
    rect(24, 16, 24, 18, "white")

    # Eighth note in the middle, bright enough to spot in a crowded drawer.
    rect(16, 8, 18, 20, "white")
    rect(18, 8, 23, 9, "cyan")
    rect(21, 10, 23, 12, "cyan")
    rect(19, 12, 23, 13, "cyan")
    rect(12, 20, 18, 24, "cyan")
    rect(13, 19, 17, 19, "cyan")

    # Tiny equalizer along the bottom.
    rect(10, 27, 11, 29, "violet")
    rect(14, 26, 15, 29, "cyan")
    rect(18, 25, 19, 29, "magenta")
    rect(22, 27, 23, 29, "cyan")

    # Sparkle pixels.
    rect(2, 3, 2, 4, "yellow")
    rect(29, 4, 29, 5, "yellow")
    rect(2, 26, 2, 27, "white")
    rect(29, 27, 29, 28, "white")

    return img


def build_base() -> Image.Image:
    pixel = build_small().resize((BASE, BASE), Image.Resampling.NEAREST)
    mask = Image.new("L", (BASE, BASE), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, BASE - 1, BASE - 1), radius=int(BASE * 0.20), fill=255
    )
    pixel.putalpha(mask)
    return pixel


def build_round(base: Image.Image) -> Image.Image:
    icon = base.copy()
    mask = Image.new("L", (BASE, BASE), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, BASE - 1, BASE - 1), fill=255)
    icon.putalpha(mask)
    return icon


def main() -> None:
    base = build_base()
    round_icon = build_round(base)
    sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in sizes.items():
        target = RES / folder
        target.mkdir(parents=True, exist_ok=True)
        base.resize((size, size), Image.Resampling.NEAREST).save(
            target / "ic_launcher.png"
        )
        round_icon.resize((size, size), Image.Resampling.NEAREST).save(
            target / "ic_launcher_round.png"
        )
        print(f"wrote {folder}/ic_launcher*.png ({size}px)")


if __name__ == "__main__":
    main()

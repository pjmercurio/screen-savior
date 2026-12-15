#!/usr/bin/env python3
"""Capture README screenshots and rebuild the README's screenshot grid.

    python3 scripts/screenshots.py                 # just rebuild the grid
    python3 scripts/screenshots.py waterTank bulge # capture these, then rebuild

Needs a Debug build of Screen Savior (it has the capture launch option; see
AppDelegate.startCaptureIfRequested). Each capture takes over the main display
for a few seconds: set up a screen that's fine to publish first, and don't
touch the Mac until it's done. Screenshots are saved to docs/screenshots as
900-pixel-wide JPEGs; the grid lists every one there, in menu order.
"""
import glob
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, "docs", "screenshots")
APP = next(iter(sorted(glob.glob(os.path.expanduser(
    "~/Library/Developer/Xcode/DerivedData/ScreenSavior-*/Build/Products/Debug/Screen Savior.app")),
    key=os.path.getmtime, reverse=True)), "Screen Savior.app")

# (kind, menu title, file name, seconds to wait, extra launch arguments) — in menu order.
KINDS = [
    ("movingPhotos3D", "3D Photos", "3d-photos", 15, []),
    ("bouncingWindows", "Bouncing Windows", "bouncing-windows", 8, []),
    ("bulge", "Bulge", "bulge", 6, []),
    ("christmasLights", "Christmas Lights", "christmas-lights", 8, []),
    ("fenetresVolantes", "Fenêtres Volantes", "fenetres-volantes", 10, []),
    ("flyingObjects", "Flying Objects", "flying-objects", 6, []),
    ("hills", "Hills", "hills", 8, []),
    ("jetSetter", "Jet Setter", "jet-setter", 15, []),
    ("lattice", "Lattice", "lattice", 6, []),
    ("lotsaGlass", "Lotsa Glass", "lotsa-glass", 8, []),
    ("lotsaSnow", "Lotsa Snow", "lotsa-snow", 20, ["-lotsaSnow.useDesktop", "NO"]),
    ("lotsaWater", "Lotsa Water", "lotsa-water", 10, []),
    ("maze", "Maze", "maze", 12, []),
    ("photoMosaic", "Photo Mosaic", "photo-mosaic", 20, []),
    ("pipes", "Pipes", "pipes", 25, []),
    ("plasmaTunnel", "Plasma Tunnel", "plasma-tunnel", 8, []),
    ("waterTank", "Water Tank", "water-tank", 35, ["-waterTank.fillTime", "45"]),
]


def capture(kind, slug, delay, extra):
    os.makedirs(DEST, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        png = os.path.join(tmp, kind + ".png")
        subprocess.run(["pkill", "-x", "Screen Savior"])
        subprocess.run(["open", "-W", APP, "--args",
                        "-selectedScreensaver", kind, "-randomScreensaver", "NO",
                        "-captureOutput", png, "-captureDelay", str(delay)] + extra, check=True)
        if not os.path.exists(png):
            print(f"{kind}: capture failed")
            return
        subprocess.run(["sips", "-Z", "900", "-s", "format", "jpeg", "-s", "formatOptions", "80",
                        png, "--out", os.path.join(DEST, slug + ".jpg")], check=True, capture_output=True)
        print(f"{kind}: saved docs/screenshots/{slug}.jpg")


def rebuild_grid():
    have = [(title, slug) for _, title, slug, _, _ in KINDS
            if os.path.exists(os.path.join(DEST, slug + ".jpg"))]
    rows = []
    for i in range(0, len(have), 3):
        cells = "".join(
            f'\n    <td align="center" width="33%"><img src="docs/screenshots/{slug}.jpg" alt="{title}">'
            f'<br><sub><b>{title}</b></sub></td>' for title, slug in have[i:i + 3])
        rows.append(f"  <tr>{cells}\n  </tr>")
    block = ("<!-- screenshots:start -->\n<table>\n" + "\n".join(rows)
             + "\n</table>\n<!-- screenshots:end -->")
    path = os.path.join(ROOT, "README.md")
    text = open(path).read()
    start = text.index("<!-- screenshots:start -->")
    end = text.index("<!-- screenshots:end -->") + len("<!-- screenshots:end -->")
    open(path, "w").write(text[:start] + block + text[end:])
    print(f"README grid: {len(have)} screenshots")


if __name__ == "__main__":
    wanted = sys.argv[1:]
    known = {k[0]: k for k in KINDS}
    for name in wanted:
        if name not in known:
            sys.exit(f"Unknown screensaver '{name}'. Choose from: {', '.join(known)}")
    for name in wanted:
        kind, _, slug, delay, extra = known[name]
        capture(kind, slug, delay, extra)
    if wanted:
        subprocess.run(["open", APP])  # back to normal
    rebuild_grid()

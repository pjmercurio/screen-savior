#!/usr/bin/env python3
"""Exports Water Tank's built-in fish and builds a web page to browse them.

    python3 scripts/fish_browser.py            # export, build the page, open it
    python3 scripts/fish_browser.py --no-open  # just build it

Needs a Debug build of Screen Savior (build it in Xcode first): the app's
`-exportFish <folder>` launch option writes each fish as a .glb (for the
page) and a USD scene, which usdzip packs into a .usdz that Xcode and Quick
Look open.

Everything goes in build/fish-browser/ (ignored by git):
    index.html          the browser (the fish are embedded, so it opens from disk)
    models/<fish>.usdz  each fish, for Xcode or Quick Look
    models/<fish>.glb   each fish as glTF

The page loads three.js from a CDN, so it needs an internet connection.
"""

import base64
import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "build", "fish-browser")
TEMPLATE = os.path.join(ROOT, "scripts", "fish_browser.html")

# The fish in the order the app lists them, with a colour for the list.
FISH = [
    ("Orange Banded", "radial-gradient(circle at 35% 35%, #ff9a3c, #e2620c)"),
    ("Blue Surgeon", "radial-gradient(circle at 35% 35%, #4d7cff, #1638b8)"),
    ("Yellow Disc", "radial-gradient(circle at 35% 35%, #ffe55c, #e0b400)"),
    ("Striped Angel", "repeating-linear-gradient(90deg, #eceeea 0 5px, #1a1a1a 5px 8px)"),
    ("Neon", "linear-gradient(180deg, #7d8a72 0 38%, #22d3ff 38% 58%, #e0242a 58%)"),
    ("Two-Tone Gramma", "linear-gradient(90deg, #a03ee0 50%, #fbcb1c 50%)"),
]


def slug(name):
    return "".join(c if c.isalnum() else "-" for c in name.lower())


def debug_app():
    apps = glob.glob(os.path.expanduser(
        "~/Library/Developer/Xcode/DerivedData/ScreenSavior-*/Build/Products/Debug/Screen Savior.app"))
    if not apps:
        sys.exit("No Debug build of Screen Savior found: build it in Xcode first.")
    return max(apps, key=os.path.getmtime)


def main():
    app = debug_app()
    os.makedirs(os.path.join(OUT, "models"), exist_ok=True)
    with tempfile.TemporaryDirectory() as export:
        subprocess.run([os.path.join(app, "Contents", "MacOS", "Screen Savior"), "-exportFish", export], check=True)

        fish = []
        for name, swatch in FISH:
            s = slug(name)
            glb = os.path.join(export, s + ".glb")
            if not os.path.exists(glb):
                print("skipping %s: not exported" % name)
                continue
            shutil.copy(glb, os.path.join(OUT, "models", s + ".glb"))

            usd = os.path.join(export, s)
            usdz = os.path.join(OUT, "models", s + ".usdz")
            if os.path.exists(usdz):
                os.remove(usdz)
            files = [s + ".usda"] + sorted(f for f in os.listdir(usd) if f.endswith(".png"))
            subprocess.run(["usdzip", usdz] + files, cwd=usd, check=True, stdout=subprocess.DEVNULL)

            with open(glb, "rb") as f:
                fish.append({"name": name, "slug": s, "swatch": swatch,
                             "glb": base64.b64encode(f.read()).decode("ascii")})
            print("exported", name)

    with open(TEMPLATE) as f:
        page = f.read()
    page = page.replace("/*FISH_DATA*/[]", json.dumps(fish))
    index = os.path.join(OUT, "index.html")
    with open(index, "w") as f:
        f.write(page)
    print("wrote", os.path.relpath(index, ROOT))

    if "--no-open" not in sys.argv:
        subprocess.run(["open", index])


if __name__ == "__main__":
    main()

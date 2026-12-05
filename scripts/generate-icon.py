#!/usr/bin/env python3
"""
Rebuild Floew macOS icon assets from canonical brand sources in docs/brand/:
  - docs/brand/floew-app-icon-1024.png  -> AppIcon.appiconset + dist/Floew.icns
  - docs/brand/floew-menubar-mark.png   -> MenuBarIcon.imageset + FloewBrandMark.imageset
"""

import json
import shutil
import subprocess
import tempfile
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "FloewApp" / "FloewApp" / "Assets.xcassets"
APPICON_DIR = ASSETS / "AppIcon.appiconset"
BRAND_DIR = ROOT / "docs" / "brand"
DIST_DIR = ROOT / "dist"


def write_appiconset_and_icns():
    master_path = BRAND_DIR / "floew-app-icon-1024.png"
    icon_1024 = Image.open(master_path).convert("RGBA")
    APPICON_DIR.mkdir(parents=True, exist_ok=True)
    sizes = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for filename, px in sizes:
        resized = icon_1024 if px == 1024 else icon_1024.resize((px, px), Image.LANCZOS)
        resized.save(APPICON_DIR / filename, "PNG")

    if shutil.which("iconutil"):
        DIST_DIR.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory() as tmp:
            iconset = Path(tmp) / "Floew.iconset"
            iconset.mkdir()
            for filename, _ in sizes:
                shutil.copy2(APPICON_DIR / filename, iconset / filename)
            subprocess.run(
                ["iconutil", "-c", "icns", str(iconset), "-o", str(DIST_DIR / "Floew.icns")],
                check=True,
            )


def write_template_imagesets():
    mark_path = BRAND_DIR / "floew-menubar-mark.png"
    if not mark_path.exists():
        return
    mark_master = Image.open(mark_path).convert("RGBA")
    for name, base_pt in [("MenuBarIcon", 18), ("FloewBrandMark", 32)]:
        imageset = ASSETS / f"{name}.imageset"
        imageset.mkdir(parents=True, exist_ok=True)
        entries = []
        for scale_num in (1, 2, 3):
            fname = f"{name}@{scale_num}x.png"
            px = base_pt * scale_num
            mark_master.resize((px, px), Image.LANCZOS).save(imageset / fname, "PNG")
            entries.append({"filename": fname, "idiom": "universal", "scale": f"{scale_num}x"})
        contents = {
            "images": entries,
            "info": {"author": "xcode", "version": 1},
            "properties": {"template-rendering-intent": "template"},
        }
        (imageset / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8")


def main():
    write_appiconset_and_icns()
    write_template_imagesets()
    print(f"Rebuilt Floew AppIcon, MenuBarIcon, FloewBrandMark, and {DIST_DIR / 'Floew.icns'}")


if __name__ == "__main__":
    main()

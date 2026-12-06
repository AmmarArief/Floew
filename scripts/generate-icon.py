#!/usr/bin/env python3
"""
Rebuild Floew macOS icon assets from canonical brand sources in docs/brand/:
  - docs/brand/floew-app-icon-1024.png  -> AppIcon.icon + AppIcon.appiconset + dist/Floew.icns
  - docs/brand/floew-menubar-mark.png   -> MenuBarIcon.imageset + FloewBrandMark.imageset
"""

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
APP_ROOT = ROOT / "FloewApp" / "FloewApp"
ASSETS = APP_ROOT / "Assets.xcassets"
APPICON_DIR = ASSETS / "AppIcon.appiconset"
APPICON_BUNDLE = APP_ROOT / "AppIcon.icon"
BRAND_DIR = ROOT / "docs" / "brand"
DIST_DIR = ROOT / "dist"


def find_actool():
    xcode_actool = Path("/Applications/Xcode.app/Contents/Developer/usr/bin/actool")
    if xcode_actool.is_file():
        return str(xcode_actool)
    return shutil.which("actool")


def write_appiconset_and_icns():
    master_path = BRAND_DIR / "floew-app-icon-1024.png"
    icon_1024 = Image.open(master_path).convert("RGB")
    if icon_1024.size != (1024, 1024):
        icon_1024 = icon_1024.resize((1024, 1024), Image.LANCZOS)

    # Keep native macOS 26+ Icon Composer bundle in sync
    bundle_assets = APPICON_BUNDLE / "Assets"
    bundle_assets.mkdir(parents=True, exist_ok=True)
    icon_1024.save(bundle_assets / "FloewFull.png", "PNG")

    # Keep fallback AppIcon.appiconset in sync (full-bleed opaque RGB)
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

    DIST_DIR.mkdir(parents=True, exist_ok=True)
    actool = find_actool()
    if actool and (APPICON_BUNDLE / "icon.json").is_file():
        with tempfile.TemporaryDirectory() as tmp:
            env = os.environ.copy()
            if Path("/Applications/Xcode.app/Contents/Developer").is_dir():
                env.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
            subprocess.run(
                [
                    actool,
                    str(APPICON_BUNDLE),
                    "--compile",
                    tmp,
                    "--platform",
                    "macosx",
                    "--minimum-deployment-target",
                    "14.0",
                    "--app-icon",
                    "AppIcon",
                    "--output-partial-info-plist",
                    str(Path(tmp) / "partial.plist"),
                ],
                env=env,
                check=True,
                stdout=subprocess.DEVNULL,
            )
            generated_icns = Path(tmp) / "AppIcon.icns"
            if generated_icns.is_file():
                shutil.copy2(generated_icns, DIST_DIR / "Floew.icns")
                return

    if shutil.which("iconutil"):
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
    aspect = mark_master.width / mark_master.height
    for name, base_h in [("MenuBarIcon", 18), ("FloewBrandMark", 32)]:
        base_w = max(base_h, int(round(base_h * aspect)))
        imageset = ASSETS / f"{name}.imageset"
        imageset.mkdir(parents=True, exist_ok=True)
        entries = []
        for scale_num in (1, 2, 3):
            fname = f"{name}@{scale_num}x.png"
            w_px = base_w * scale_num
            h_px = base_h * scale_num
            mark_master.resize((w_px, h_px), Image.LANCZOS).save(imageset / fname, "PNG")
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

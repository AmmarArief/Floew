#!/usr/bin/env python3
"""
Generate FastLaunch brand assets:
  1. All macOS AppIcon sizes in FastLaunchApp/FastLaunchApp/Assets.xcassets/AppIcon.appiconset/
  2. dist/FastLaunch.icns (for DMG volume icon)
  3. dmg/background.tiff (660x397 installer backdrop matching FastLaunch's palette)
  4. docs/brand/fastlaunch-mark.svg and docs/brand/fastlaunch-icon.svg (vector masters)
"""

import math
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
APPICON_DIR = ROOT / "FastLaunchApp" / "FastLaunchApp" / "Assets.xcassets" / "AppIcon.appiconset"
BRAND_DIR = ROOT / "docs" / "brand"
DMG_DIR = ROOT / "dmg"
DIST_DIR = ROOT / "dist"

SIZE = 1024
S = 4  # 4x supersampling
W = SIZE * S


def chamfer_blade_svg(xL, y0, y1, xTR, rL=14.0, rTR=9.0, rBR=14.0, angle_deg=60.0):
    rad = math.radians(angle_deg)
    H = y1 - y0
    xBR = xTR - H / math.tan(rad)
    dTR = rTR / math.tan(rad / 2.0)
    tr_top_x, tr_top_y = xTR - dTR, y0
    tr_diag_x, tr_diag_y = xTR - dTR * math.cos(rad), y0 + dTR * math.sin(rad)
    dBR = rBR / math.tan((math.pi - rad) / 2.0)
    br_diag_x, br_diag_y = xBR + dBR * math.cos(rad), y1 - dBR * math.sin(rad)
    br_bot_x, br_bot_y = xBR - dBR, y1
    return (
        f"M {xL:.2f} {y0 + rL:.2f} "
        f"A {rL:.2f} {rL:.2f} 0 0 1 {xL + rL:.2f} {y0:.2f} "
        f"H {tr_top_x:.2f} "
        f"A {rTR:.2f} {rTR:.2f} 0 0 1 {tr_diag_x:.2f} {tr_diag_y:.2f} "
        f"L {br_diag_x:.2f} {br_diag_y:.2f} "
        f"A {rBR:.2f} {rBR:.2f} 0 0 1 {br_bot_x:.2f} {br_bot_y:.2f} "
        f"H {xL + rL:.2f} "
        f"A {rL:.2f} {rL:.2f} 0 0 1 {xL:.2f} {y1 - rL:.2f} Z"
    )


def rounded_rect_svg(x, y, w, h, r):
    return (
        f"M {x:.2f} {y+r:.2f} "
        f"A {r:.2f} {r:.2f} 0 0 1 {x+r:.2f} {y:.2f} "
        f"H {x+w-r:.2f} "
        f"A {r:.2f} {r:.2f} 0 0 1 {x+w:.2f} {y+r:.2f} "
        f"V {y+h-r:.2f} "
        f"A {r:.2f} {r:.2f} 0 0 1 {x+w-r:.2f} {y+h:.2f} "
        f"H {x+r:.2f} "
        f"A {r:.2f} {r:.2f} 0 0 1 {x:.2f} {y+h-r:.2f} Z"
    )


def write_svg_masters():
    BRAND_DIR.mkdir(parents=True, exist_ok=True)
    spine = rounded_rect_svg(44, 42, 58, 172, 14)
    top_blade = chamfer_blade_svg(120, 42, 98, 218)
    mid_blade = chamfer_blade_svg(120, 116, 168, 192)

    mark_svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">
  <title>FastLaunch mark</title>
  <path fill="#000000" d="{spine}"/>
  <path fill="#000000" d="{top_blade}"/>
  <path fill="#000000" d="{mid_blade}"/>
</svg>
'''
    (BRAND_DIR / "fastlaunch-mark.svg").write_text(mark_svg, encoding="utf-8")

    icon_svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <title>FastLaunch macOS App Icon</title>
  <defs>
    <linearGradient id="bgGrad" x1="0.15" y1="0" x2="0.85" y2="1">
      <stop offset="0%" stop-color="#090F1F"/>
      <stop offset="52%" stop-color="#11224D"/>
      <stop offset="100%" stop-color="#1D4ED8"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.74" cy="0.22" r="0.62">
      <stop offset="0%" stop-color="#38BDF8" stop-opacity="0.38"/>
      <stop offset="55%" stop-color="#2563EB" stop-opacity="0.12"/>
      <stop offset="100%" stop-color="#090F1F" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="spineGrad" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#FFFFFF"/>
      <stop offset="100%" stop-color="#CEDCF0"/>
    </linearGradient>
    <linearGradient id="topBladeGrad" x1="0" y1="0.5" x2="1" y2="0.15">
      <stop offset="0%" stop-color="#38BDF8"/>
      <stop offset="100%" stop-color="#E0F2FE"/>
    </linearGradient>
    <linearGradient id="midBladeGrad" x1="0" y1="0.5" x2="1" y2="0.15">
      <stop offset="0%" stop-color="#0EA5E9"/>
      <stop offset="100%" stop-color="#7DD3FC"/>
    </linearGradient>
    <linearGradient id="rimGrad" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.34"/>
      <stop offset="45%" stop-color="#93C5FD" stop-opacity="0.10"/>
      <stop offset="100%" stop-color="#000000" stop-opacity="0.30"/>
    </linearGradient>
    <filter id="dockShadow" x="-12%" y="-10%" width="124%" height="126%">
      <feDropShadow dx="0" dy="18" stdDeviation="18" flood-color="#000000" flood-opacity="0.32"/>
    </filter>
    <filter id="paneShadow" x="-20%" y="-20%" width="140%" height="145%">
      <feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#020617" flood-opacity="0.45"/>
    </filter>
  </defs>
  <g filter="url(#dockShadow)">
    <rect x="100" y="100" width="824" height="824" rx="185" ry="185" fill="url(#bgGrad)"/>
    <rect x="100" y="100" width="824" height="824" rx="185" ry="185" fill="url(#glow)"/>
    <rect x="103" y="103" width="818" height="818" rx="182" ry="182" fill="none" stroke="url(#rimGrad)" stroke-width="5"/>
  </g>
  <g transform="translate(154, 148) scale(2.84)" filter="url(#paneShadow)">
    <path fill="url(#spineGrad)" d="{spine}"/>
    <path fill="url(#topBladeGrad)" d="{top_blade}"/>
    <path fill="url(#midBladeGrad)" d="{mid_blade}"/>
  </g>
</svg>
'''
    (BRAND_DIR / "fastlaunch-icon.svg").write_text(icon_svg, encoding="utf-8")


def rounded_polygon_points(vertices, radii, arc_steps=20):
    pts = []
    n = len(vertices)
    for i in range(n):
        p_prev = vertices[(i - 1) % n]
        p_curr = vertices[i]
        p_next = vertices[(i + 1) % n]
        r = radii[i]
        v1 = (p_prev[0] - p_curr[0], p_prev[1] - p_curr[1])
        v2 = (p_next[0] - p_curr[0], p_next[1] - p_curr[1])
        l1 = math.hypot(*v1)
        l2 = math.hypot(*v2)
        u1 = (v1[0] / l1, v1[1] / l1)
        u2 = (v2[0] / l2, v2[1] / l2)
        dot = max(-1.0, min(1.0, u1[0] * u2[0] + u1[1] * u2[1]))
        angle = math.acos(dot)
        half = angle / 2.0
        d = r / math.tan(half)
        t1 = (p_curr[0] + u1[0] * d, p_curr[1] + u1[1] * d)
        t2 = (p_curr[0] + u2[0] * d, p_curr[1] + u2[1] * d)
        bx, by = u1[0] + u2[0], u1[1] + u2[1]
        bl = math.hypot(bx, by)
        bx, by = bx / bl, by / bl
        dist_c = r / math.sin(half)
        cx, cy = p_curr[0] + bx * dist_c, p_curr[1] + by * dist_c
        a1 = math.atan2(t1[1] - cy, t1[0] - cx)
        a2 = math.atan2(t2[1] - cy, t2[0] - cx)
        diff = (a2 - a1 + math.pi) % (2 * math.pi) - math.pi
        for step in range(arc_steps + 1):
            a = a1 + diff * (step / arc_steps)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def make_gradient(size, c0, c1, c2=None, horizontal=False):
    w, h = size
    if horizontal:
        strip = Image.new("RGBA", (w, 1))
        px = strip.load()
        for x in range(w):
            t = x / max(w - 1, 1)
            px[x, 0] = (
                int(c0[0] + (c1[0] - c0[0]) * t),
                int(c0[1] + (c1[1] - c0[1]) * t),
                int(c0[2] + (c1[2] - c0[2]) * t),
                255,
            )
        return strip.resize((w, h), Image.NEAREST)
    strip = Image.new("RGBA", (1, h))
    px = strip.load()
    for y in range(h):
        t = y / max(h - 1, 1)
        if c2 is None:
            px[0, y] = (
                int(c0[0] + (c1[0] - c0[0]) * t),
                int(c0[1] + (c1[1] - c0[1]) * t),
                int(c0[2] + (c1[2] - c0[2]) * t),
                255,
            )
        elif t < 0.52:
            u = t / 0.52
            px[0, y] = (
                int(c0[0] + (c1[0] - c0[0]) * u),
                int(c0[1] + (c1[1] - c0[1]) * u),
                int(c0[2] + (c1[2] - c0[2]) * u),
                255,
            )
        else:
            u = (t - 0.52) / 0.48
            px[0, y] = (
                int(c1[0] + (c2[0] - c1[0]) * u),
                int(c1[1] + (c2[1] - c1[1]) * u),
                int(c1[2] + (c2[2] - c1[2]) * u),
                255,
            )
    return strip.resize((w, h), Image.NEAREST)


def render_app_icon_1024():
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))

    sq_mask_hi = Image.new("L", (W, W), 0)
    ImageDraw.Draw(sq_mask_hi).rounded_rectangle(
        [100 * S, 100 * S, 924 * S, 924 * S], radius=185 * S, fill=255
    )
    sq_mask = sq_mask_hi.resize((SIZE, SIZE), Image.LANCZOS)

    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    shadow.paste(Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 82)), (0, 16), sq_mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=16))
    canvas.alpha_composite(shadow)

    bg = make_gradient((SIZE, SIZE), (9, 15, 31), (17, 34, 77), (29, 78, 216))
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gx, gy = int(SIZE * 0.72), int(SIZE * 0.25)
    for i in range(48, 0, -1):
        rad = int(SIZE * 0.44 * (i / 48))
        alpha = int(12 * (1 - i / 48))
        gd.ellipse([gx - rad, gy - rad, gx + rad, gy + rad], fill=(56, 189, 248, alpha))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=32))
    bg.alpha_composite(glow)

    bg_masked = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    bg_masked.paste(bg, (0, 0), sq_mask)
    canvas.alpha_composite(bg_masked)

    rim_hi = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(rim_hi).rounded_rectangle(
        [103 * S, 103 * S, 921 * S, 921 * S],
        radius=182 * S,
        outline=(200, 225, 255, 72),
        width=4 * S,
    )
    canvas.alpha_composite(rim_hi.resize((SIZE, SIZE), Image.LANCZOS))

    def map_pt(x, y):
        return ((154 + x * 2.84) * S, (148 + y * 2.84) * S)

    tan60 = math.tan(math.radians(60))

    def blade_poly(xL, y0, y1, xTR, rL=14, rTR=9, rBR=14):
        H = y1 - y0
        xBR = xTR - H / tan60
        verts = [map_pt(xL, y0), map_pt(xTR, y0), map_pt(xBR, y1), map_pt(xL, y1)]
        rads = [rL * 2.84 * S, rTR * 2.84 * S, rBR * 2.84 * S, rL * 2.84 * S]
        return rounded_polygon_points(verts, rads, arc_steps=20)

    spine_pts = rounded_polygon_points(
        [map_pt(44, 42), map_pt(102, 42), map_pt(102, 214), map_pt(44, 214)],
        [14 * 2.84 * S] * 4,
        arc_steps=20,
    )
    top_pts = blade_poly(120, 42, 98, 218)
    mid_pts = blade_poly(120, 116, 168, 192)

    shapes = [
        (spine_pts, make_gradient((SIZE, SIZE), (255, 255, 255), (206, 220, 240), horizontal=False)),
        (top_pts, make_gradient((SIZE, SIZE), (56, 189, 248), (224, 242, 254), horizontal=True)),
        (mid_pts, make_gradient((SIZE, SIZE), (14, 165, 233), (125, 211, 252), horizontal=True)),
    ]

    all_mask_hi = Image.new("L", (W, W), 0)
    ad = ImageDraw.Draw(all_mask_hi)
    for pts, _ in shapes:
        ad.polygon(pts, fill=255)
    all_mask = all_mask_hi.resize((SIZE, SIZE), Image.LANCZOS)

    mark_shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    mark_shadow.paste(Image.new("RGBA", (SIZE, SIZE), (2, 6, 23, 120)), (0, 22), all_mask)
    mark_shadow = mark_shadow.filter(ImageFilter.GaussianBlur(radius=18))
    canvas.alpha_composite(mark_shadow)

    for pts, grad in shapes:
        m_hi = Image.new("L", (W, W), 0)
        ImageDraw.Draw(m_hi).polygon(pts, fill=255)
        m = m_hi.resize((SIZE, SIZE), Image.LANCZOS)
        layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        layer.paste(grad, (0, 0), m)
        canvas.alpha_composite(layer)

    return canvas


def write_appiconset_and_icns(icon_1024):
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
            iconset = Path(tmp) / "FastLaunch.iconset"
            iconset.mkdir()
            for filename, _ in sizes:
                shutil.copy2(APPICON_DIR / filename, iconset / filename)
            subprocess.run(
                ["iconutil", "-c", "icns", str(iconset), "-o", str(DIST_DIR / "FastLaunch.icns")],
                check=True,
            )


def render_dmg_background():
    """Generate a clean 660x397 DMG installer backdrop in FastLaunch's cobalt-sky palette."""
    DMG_DIR.mkdir(parents=True, exist_ok=True)
    w, h = 660, 397
    scale = 2
    hi_w, hi_h = w * scale, h * scale

    bg = make_gradient((hi_w, hi_h), (244, 248, 255), (229, 240, 255), horizontal=True)

    # Soft frosted drop-zone cards behind FastLaunch.app (164, 200) and Applications (497, 200)
    overlay = Image.new("RGBA", (hi_w, hi_h), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    for cx_pt in (164, 497):
        x0, y0 = (cx_pt - 92) * scale, (198 - 96) * scale
        x1, y1 = (cx_pt + 92) * scale, (198 + 96) * scale
        od.rounded_rectangle([x0, y0, x1, y1], radius=24 * scale, fill=(255, 255, 255, 130))
        od.rounded_rectangle([x0, y0, x1, y1], radius=24 * scale, outline=(29, 78, 216, 26), width=2 * scale)

    # Subtle bottom bar
    od.rectangle([0, 336 * scale, hi_w, hi_h], fill=(255, 255, 255, 150))
    bg.alpha_composite(overlay)

    # Crisp centered right-pointing chevron between (164, 200) and (497, 200)
    cx, cy = 330 * scale, 198 * scale
    arm = 28 * scale
    stroke = 10 * scale
    arrow_layer = Image.new("RGBA", (hi_w, hi_h), (0, 0, 0, 0))
    ad = ImageDraw.Draw(arrow_layer)
    p1 = (cx - arm * 0.42, cy - arm)
    p2 = (cx + arm * 0.58, cy)
    p3 = (cx - arm * 0.42, cy + arm)
    ad.line([p1, p2, p3], fill=(29, 78, 216, 210), width=stroke, joint="curve")
    for pt in (p1, p2, p3):
        r = stroke / 2.0
        ad.ellipse([pt[0] - r, pt[1] - r, pt[0] + r, pt[1] + r], fill=(29, 78, 216, 210))
    bg.alpha_composite(arrow_layer)

    out_1x = bg.resize((w, h), Image.LANCZOS).convert("RGB")
    out_1x.save(DMG_DIR / "background.tiff", "TIFF")


def main():
    write_svg_masters()
    icon_1024 = render_app_icon_1024()
    write_appiconset_and_icns(icon_1024)
    render_dmg_background()
    print(f"Generated AppIcon sizes in {APPICON_DIR}")
    print(f"Generated SVG masters in {BRAND_DIR}")
    print(f"Generated DMG background at {DMG_DIR / 'background.tiff'}")
    if (DIST_DIR / "FastLaunch.icns").exists():
        print(f"Generated volume icon at {DIST_DIR / 'FastLaunch.icns'}")


if __name__ == "__main__":
    main()

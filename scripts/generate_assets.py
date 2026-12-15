#!/usr/bin/env python3
"""
Programmatically generates the cinema-grade "Çevirmen" iOS App Icon (1024x1024)
and Launch Screen brand emblem assets (@2x, @3x) using Pillow.
Palette:
  - Deep Slate Black: #0B0D12
  - Elevated Slate:   #151B28
  - Electric Teal:    #2DD4BF
  - Warm Amber:       #FBBF24
"""

import json
import math
import os
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS_DIR = ROOT / "Cevirmen" / "Resources" / "Assets.xcassets"

BG_DARK = (11, 13, 18, 255)
BG_MID = (20, 26, 40, 255)
TEAL = (45, 212, 191, 255)
TEAL_SOFT = (45, 212, 191, 95)
AMBER = (251, 191, 36, 255)
AMBER_SOFT = (251, 191, 36, 85)
WHITE = (244, 247, 252, 255)


def draw_radial_glow(size: int, center: tuple[float, float], radius: float, color: tuple[int, int, int], max_alpha: int) -> Image.Image:
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(glow)
    steps = 40
    for i in range(steps, 0, -1):
        ratio = i / steps
        r = radius * ratio
        alpha = int(max_alpha * ((1.0 - ratio) ** 2.2))
        bbox = [center[0] - r, center[1] - r, center[0] + r, center[1] + r]
        draw.ellipse(bbox, fill=(color[0], color[1], color[2], alpha))
    return glow.filter(ImageFilter.GaussianBlur(radius=size * 0.03))


def draw_cinema_background(size: int) -> Image.Image:
    img = Image.new("RGBA", (size, size), BG_DARK)
    pixels = img.load()
    for y in range(size):
        t = y / max(size - 1, 1)
        r = int(BG_DARK[0] * (1 - t * 0.35) + BG_MID[0] * (t * 0.35))
        g = int(BG_DARK[1] * (1 - t * 0.35) + BG_MID[1] * (t * 0.35))
        b = int(BG_DARK[2] * (1 - t * 0.35) + BG_MID[2] * (t * 0.35))
        for x in range(size):
            pixels[x, y] = (r, g, b, 255)

    # Ambient teal glow top-left and warm amber glow bottom-right
    teal_glow = draw_radial_glow(size, (size * 0.28, size * 0.26), size * 0.56, (45, 212, 191), 95)
    amber_glow = draw_radial_glow(size, (size * 0.76, size * 0.76), size * 0.48, (251, 191, 36), 80)
    img = Image.alpha_composite(img, teal_glow)
    img = Image.alpha_composite(img, amber_glow)
    return img


def draw_emblem(canvas: Image.Image, transparent_bg: bool = False) -> Image.Image:
    size = canvas.width
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    cx, cy = size * 0.5, size * 0.5

    # Subtle outer cinema aperture ring
    ring_r = size * 0.39
    ring_w = max(2, int(size * 0.014))
    draw.ellipse(
        [cx - ring_r, cy - ring_r, cx + ring_r, cy + ring_r],
        outline=(45, 212, 191, 70),
        width=ring_w,
    )

    # Cinema widescreen frame (subtitle screen container)
    frame_w = size * 0.62
    frame_h = size * 0.44
    fx0 = cx - frame_w / 2
    fy0 = cy - frame_h / 2 - size * 0.03
    fx1 = cx + frame_w / 2
    fy1 = cy + frame_h / 2 - size * 0.03
    frame_r = size * 0.075

    # Soft shadow under frame
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(shadow)
    sdraw.rounded_rectangle(
        [fx0, fy0 + size * 0.02, fx1, fy1 + size * 0.02],
        radius=frame_r,
        fill=(0, 0, 0, 150),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=size * 0.028))
    canvas = Image.alpha_composite(canvas, shadow)

    # Frame fill + electric teal rim
    draw.rounded_rectangle(
        [fx0, fy0, fx1, fy1],
        radius=frame_r,
        fill=(18, 24, 38, 235),
        outline=TEAL,
        width=max(3, int(size * 0.018)),
    )

    # Stylized live audio waveform bars in upper-center of frame
    bar_heights = [0.24, 0.52, 0.82, 1.0, 0.74, 0.46, 0.66, 0.36]
    bar_count = len(bar_heights)
    wave_area_w = frame_w * 0.56
    bar_spacing = wave_area_w / bar_count
    bar_w = bar_spacing * 0.48
    wave_cy = fy0 + frame_h * 0.36
    max_bar_h = frame_h * 0.34
    start_x = cx - wave_area_w / 2 + bar_spacing * 0.25

    for idx, h_ratio in enumerate(bar_heights):
        bh = max_bar_h * h_ratio
        bx0 = start_x + idx * bar_spacing
        bx1 = bx0 + bar_w
        by0 = wave_cy - bh / 2
        by1 = wave_cy + bh / 2
        t = idx / max(bar_count - 1, 1)
        col = (
            int(TEAL[0] * (1 - t) + AMBER[0] * t),
            int(TEAL[1] * (1 - t) + AMBER[1] * t),
            int(TEAL[2] * (1 - t) + AMBER[2] * t),
            255,
        )
        draw.rounded_rectangle([bx0, by0, bx1, by1], radius=bar_w / 2, fill=col)

    # Live indicator dot (top-left inside frame)
    dot_r = size * 0.018
    dot_x = fx0 + size * 0.055
    dot_y = fy0 + size * 0.055
    draw.ellipse([dot_x - dot_r, dot_y - dot_r, dot_x + dot_r, dot_y + dot_r], fill=AMBER)

    # Floating PiP Subtitle Bar overlapping bottom edge of cinema screen
    pip_w = size * 0.68
    pip_h = size * 0.19
    px0 = cx - pip_w / 2
    py0 = fy1 - pip_h * 0.38
    px1 = cx + pip_w / 2
    py1 = py0 + pip_h
    pip_r = size * 0.048

    draw.rounded_rectangle(
        [px0, py0, px1, py1],
        radius=pip_r,
        fill=(11, 15, 24, 248),
        outline=AMBER,
        width=max(2, int(size * 0.012)),
    )

    # Dual subtitle lines inside PiP bar: subtle original line + vivid Turkish accent line
    line1_w = pip_w * 0.44
    line1_h = max(3, int(size * 0.018))
    l1x0 = cx - line1_w / 2
    l1y0 = py0 + pip_h * 0.28
    draw.rounded_rectangle(
        [l1x0, l1y0, l1x0 + line1_w, l1y0 + line1_h],
        radius=line1_h / 2,
        fill=(160, 175, 198, 210),
    )

    line2_w = pip_w * 0.68
    line2_h = max(4, int(size * 0.028))
    l2x0 = cx - line2_w / 2
    l2y0 = py0 + pip_h * 0.58
    draw.rounded_rectangle(
        [l2x0, l2y0, l2x0 + line2_w, l2y0 + line2_h],
        radius=line2_h / 2,
        fill=WHITE,
    )

    # Subtle Turkish "Ç" cedilla spark beneath the PiP bar
    cedilla_y = py1 + size * 0.042
    cedilla_r = size * 0.022
    draw.arc(
        [cx - cedilla_r, cedilla_y - cedilla_r, cx + cedilla_r, cedilla_y + cedilla_r],
        start=10,
        end=175,
        fill=TEAL,
        width=max(3, int(size * 0.014)),
    )

    # Subtle glow over foreground vector layer
    bloom = layer.filter(ImageFilter.GaussianBlur(radius=size * 0.012))
    out = Image.alpha_composite(canvas, bloom)
    out = Image.alpha_composite(out, layer)
    if not transparent_bg:
        # Flatten onto opaque RGB for App Store / iOS AppIcon compliance (no alpha channel)
        rgb = Image.new("RGB", (size, size), BG_DARK[:3])
        rgb.paste(out, mask=out.split()[3])
        return rgb
    return out


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
        f.write("\n")


def main() -> None:
    # 1. Root Assets.xcassets Contents.json
    write_json(
        ASSETS_DIR / "Contents.json",
        {"info": {"author": "xcode", "version": 1}},
    )

    # 2. AccentColor (#2DD4BF Electric Teal)
    write_json(
        ASSETS_DIR / "AccentColor.colorset" / "Contents.json",
        {
            "colors": [
                {
                    "color": {
                        "color-space": "srgb",
                        "components": {
                            "alpha": "1.000",
                            "blue": "0.749",
                            "green": "0.831",
                            "red": "0.176",
                        },
                    },
                    "idiom": "universal",
                }
            ],
            "info": {"author": "xcode", "version": 1},
        },
    )

    # 3. AppIcon (1024x1024 iOS single-size universal icon, opaque RGB PNG)
    appicon_dir = ASSETS_DIR / "AppIcon.appiconset"
    appicon_dir.mkdir(parents=True, exist_ok=True)
    bg = draw_cinema_background(1024)
    app_icon = draw_emblem(bg, transparent_bg=False)
    app_icon.save(appicon_dir / "AppIcon-1024.png", format="PNG", optimize=True)

    write_json(
        appicon_dir / "Contents.json",
        {
            "images": [
                {
                    "filename": "AppIcon-1024.png",
                    "idiom": "universal",
                    "platform": "ios",
                    "size": "1024x1024",
                }
            ],
            "info": {"author": "xcode", "version": 1},
        },
    )

    # 4. LaunchLogo imageset (@2x = 320px, @3x = 480px transparent emblem)
    logo_dir = ASSETS_DIR / "LaunchLogo.imageset"
    logo_dir.mkdir(parents=True, exist_ok=True)
    for suffix, px in [("@2x", 320), ("@3x", 480)]:
        transparent = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        glow = draw_radial_glow(px, (px * 0.5, px * 0.48), px * 0.45, (45, 212, 191), 70)
        transparent = Image.alpha_composite(transparent, glow)
        emblem = draw_emblem(transparent, transparent_bg=True)
        emblem.save(logo_dir / f"LaunchLogo{suffix}.png", format="PNG", optimize=True)

    write_json(
        logo_dir / "Contents.json",
        {
            "images": [
                {"idiom": "universal", "scale": "1x"},
                {"filename": "LaunchLogo@2x.png", "idiom": "universal", "scale": "2x"},
                {"filename": "LaunchLogo@3x.png", "idiom": "universal", "scale": "3x"},
            ],
            "info": {"author": "xcode", "version": 1},
        },
    )

    print(f"Generated cinema assets in {ASSETS_DIR}")


if __name__ == "__main__":
    main()

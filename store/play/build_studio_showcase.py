#!/usr/bin/env python3
"""Studio showcase previews for the six Play Store screens.

Fixture goldens in, studio PNGs out. Nothing is uploaded; this only writes
files under --out.

Geometry follows the `device-frames` skill: the screen is laid out at its
native aspect (360 x 800 logical, 9:20), the whole device is scaled uniformly,
content is `cover`-cropped from the top (never stretched), the screen is
clipped to a continuous-corner display outline, and the camera cutout sits
above the content. The bezel is clean and unbranded.

Lighting follows `photographing-software` only in look (soft key light, floor
shadow, vignette). It is a 2D studio composite, NOT a photographed 3D render:
there is no depth of field. Say so wherever these are shown.

Inputs are the test goldens (flutter test renders: font and colour are test
renders). Play listing shots must be taken on the device instead.

Usage: python3 store/play/build_studio_showcase.py [--out DIR]
Needs Pillow.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

REPO = Path(__file__).resolve().parents[2]
GOLD = REPO / "test" / "golden" / "goldens"

# (output slug, golden file, headline). Order = the 6 screens in
# design-plans/gym-supreme-cooler-plan.md section 4.
SCREENS = [
    ("1-today", "ledger_tab_today_rotation_default.png", "Today's lift, ready"),
    ("2-live-set", "ledger_live_set_default.png", "Log a set in one tap"),
    ("3-rest", "ledger_live_rest_next_default.png", "Rest, then what's next"),
    ("4-lift", "ledger_lift_default.png", "See every lift trend"),
    ("5-progress", "ledger_dashboard_default.png", "Your whole body, mapped"),
    ("6-post-workout", "post_workout.png", "Light up the muscles. Hit a PB."),
]

SCREEN_W, SCREEN_H = 360, 800  # logical; 9:20 like a tall Android phone
SCALE = 3  # output px per logical px
BEZEL = 14  # logical
CORNER = 44  # logical screen corner radius
STATUS_BAR = 36  # logical px reserved above the golden
CANVAS = (1600, 2400)
BG_TOP, BG_BOTTOM = (236, 234, 229), (205, 203, 197)
CASE = (28, 29, 33)


def cover_crop(img: Image.Image, w: int, h: int) -> tuple[Image.Image, str]:
    """Fill w x h without stretching; anchor the top. Returns image + note."""
    img = img.convert("RGB")
    scale = w / img.width
    scaled = img.resize((w, round(img.height * scale)), Image.LANCZOS)
    if scaled.height >= h:
        note = "cropped bottom" if scaled.height > h else "exact"
        return scaled.crop((0, 0, w, h)), note
    # Shorter than the screen: scale to height and crop the sides instead.
    scale = h / img.height
    scaled = img.resize((round(img.width * scale), h), Image.LANCZOS)
    left = (scaled.width - w) // 2
    return scaled.crop((left, 0, left + w, h)), "cropped sides"


def rounded_mask(size: tuple[int, int], radius: int) -> Image.Image:
    ss = 4  # supersample for smooth edges
    m = Image.new("L", (size[0] * ss, size[1] * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        (0, 0, size[0] * ss - 1, size[1] * ss - 1), radius * ss, fill=255
    )
    return m.resize(size, Image.LANCZOS)


def studio_background() -> Image.Image:
    w, h = CANVAS
    bg = Image.new("RGB", CANVAS)
    px = ImageDraw.Draw(bg)
    for y in range(h):
        t = y / (h - 1)
        px.line(
            [(0, y), (w, y)],
            fill=tuple(round(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM)),
        )
    # Soft key light from the upper left, then a gentle vignette.
    glow = Image.new("L", CANVAS, 0)
    ImageDraw.Draw(glow).ellipse((-300, -400, w * 0.9, h * 0.5), fill=110)
    glow = glow.filter(ImageFilter.GaussianBlur(220))
    bg = Image.composite(Image.new("RGB", CANVAS, (255, 255, 252)), bg, glow)
    vig = Image.new("L", CANVAS, 0)
    ImageDraw.Draw(vig).ellipse((-w * 0.2, -h * 0.1, w * 1.2, h * 1.1), fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(260))
    dark = Image.new("RGB", CANVAS, (150, 148, 142))
    return Image.composite(bg, Image.blend(bg, dark, 0.45), vig)


def device(screen: Image.Image) -> Image.Image:
    """Case + bezel + clipped screen + camera, RGBA, uniformly scaled."""
    s = SCALE
    sw, sh = SCREEN_W * s, SCREEN_H * s
    b = BEZEL * s
    dw, dh = sw + 2 * b, sh + 2 * b
    out = Image.new("RGBA", (dw, dh), (0, 0, 0, 0))
    case = Image.new("RGBA", (dw, dh), CASE + (255,))
    out.paste(case, (0, 0), rounded_mask((dw, dh), (CORNER + BEZEL) * s))
    # Faint rim highlight so the case reads as metal, not a flat slab.
    rim = Image.new("RGBA", (dw, dh), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        (1, 1, dw - 2, dh - 2), (CORNER + BEZEL) * s, outline=(92, 94, 100, 255), width=3
    )
    out = Image.alpha_composite(out, rim)
    # Side keys (power + volume), right edge.
    d = ImageDraw.Draw(out)
    for y0, y1 in ((0.22, 0.30), (0.34, 0.46)):
        d.rounded_rectangle(
            (dw - 4, int(dh * y0), dw + 2, int(dh * y1)), 3, fill=(46, 47, 52, 255)
        )
    # Screen, clipped to its own continuous-corner outline.
    scr = screen.resize((sw, sh), Image.LANCZOS).convert("RGBA")
    out.paste(scr, (b, b), rounded_mask((sw, sh), CORNER * s))
    # Camera punch-hole above the content.
    r = 9 * s
    cx, cy = dw // 2, b + 18 * s
    d = ImageDraw.Draw(out)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(8, 8, 10, 255))
    d.ellipse((cx - r // 3, cy - r // 3, cx + r // 3, cy + r // 3), fill=(26, 30, 44, 255))
    return out


def shadow_for(dev: Image.Image) -> Image.Image:
    pad = 140
    a = Image.new("L", (dev.width + 2 * pad, dev.height + 2 * pad), 0)
    a.paste(dev.split()[3].point(lambda v: int(v * 0.5)), (pad, pad))
    a = a.filter(ImageFilter.GaussianBlur(46))
    sh = Image.new("RGBA", a.size, (0, 0, 0, 0))
    sh.putalpha(a)
    return sh


def render(slug: str, gold: Path, out_dir: Path) -> str:
    if not gold.exists():
        return f"{slug}: MISSING {gold.name}"
    src = Image.open(gold)
    # Goldens have no status bar: reserve one (flat, sampled from the top-left
    # pixel) so the camera cutout never sits on content. Cropped, not stretched.
    bar = STATUS_BAR * SCALE
    body, note = cover_crop(src, SCREEN_W * SCALE, SCREEN_H * SCALE - bar)
    screen = Image.new("RGB", (SCREEN_W * SCALE, SCREEN_H * SCALE), src.convert("RGB").getpixel((2, 2)))
    screen.paste(body, (0, bar))
    dev = device(screen)
    # Fit the device in the canvas with room for the floor shadow.
    k = min((CANVAS[0] * 0.62) / dev.width, (CANVAS[1] * 0.86) / dev.height)
    dev = dev.resize((round(dev.width * k), round(dev.height * k)), Image.LANCZOS)
    canvas = studio_background().convert("RGBA")
    x = (CANVAS[0] - dev.width) // 2
    y = (CANVAS[1] - dev.height) // 2
    shadow = shadow_for(dev)
    canvas.alpha_composite(shadow, (x + 26 - 140, y + 70 - 140))
    canvas.alpha_composite(dev, (x, y))
    path = out_dir / f"gym-supreme-{slug}.png"
    canvas.convert("RGB").save(path, optimize=True)
    return f"{slug}: {path.name} ({src.width}x{src.height} golden, {note})"


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument(
        "--out",
        type=Path,
        default=Path.home() / "Drop" / "design-10x-overnight" / "fitness" / "gym-supreme",
    )
    args = ap.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    bad = 0
    for slug, name, _headline in SCREENS:
        line = render(slug, GOLD / name, args.out)
        bad += "MISSING" in line
        print(line)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

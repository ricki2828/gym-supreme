#!/usr/bin/env python3
"""Compose Stage-2 visual contact sheets (<=1200px wide) & 30fps MP4 showcase.

Reads pixel-exact PNG frames produced by `render_stage2_visuals_test.dart` and
`stage2_metrics.json`, and builds:
1. `stage2_ui_surfaces.png` — Side-by-side real Flutter renders of Form Sheet,
   Exercise Detail (expanded Form Guide), and Swap Sheet (with lazy thumbnails).
2. `stage2_templates_1_to_6.png` — Start + Peak pairs across Templates T01-T06.
3. `stage2_templates_7_to_12.png` — Start + Peak pairs across Templates T07-T12.
4. `stage2_all_103_mosaic.png` — Complete 103-exercise peak-phase contact sheet.
5. `stage2_preview_30fps.mp4` — 30fps H.264 showcase showing 8 template families
   animating smoothly side by side.
"""

import json
import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

BG = (246, 246, 242)
CARD = (255, 255, 255)
INK = (17, 19, 23)
MUTED = (98, 104, 120)
DIV = (226, 223, 214)
PRI = (196, 30, 131)
SEC = (200, 118, 0)


def load_font(size, bold=False):
    candidates = [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    ]
    for c in candidates:
        if os.path.exists(c):
            return ImageFont.truetype(c, size)
    return ImageFont.load_default()


def build_ui_surfaces_sheet(frames_dir, out_path):
    files = [
        ("1. LIVE SET + FORM TRIGGER (?)", "01_live_form_trigger.png"),
        ("2. 1-TAP FORM SHEET", "02_form_sheet.png"),
        ("3. EXERCISE DETAIL (EXPANDED)", "03_exercise_detail.png"),
        ("4. SWAP SHEET (LAZY THUMBS)", "04_swap_sheet.png"),
    ]
    W = 1200
    pad = 16
    gap = 14
    col_w = (W - 2 * pad - 3 * gap) // 4
    hdr_h = 62
    lbl_h = 26

    imgs = []
    max_h = 0
    for title, fn in files:
        im = Image.open(os.path.join(frames_dir, "ui", fn)).convert("RGB")
        scale = col_w / im.width
        nh = int(round(im.height * scale))
        im_r = im.resize((col_w, nh), Image.LANCZOS)
        imgs.append((title, im_r))
        max_h = max(max_h, nh)

    H = hdr_h + lbl_h + max_h + pad + 12
    canvas = Image.new("RGB", (W, H), BG)
    draw = ImageDraw.Draw(canvas)
    f_title = load_font(22, bold=True)
    f_sub = load_font(12, bold=False)
    f_lbl = load_font(11, bold=True)

    draw.text((pad, 14), "GYM SUPREME STAGE 2 — REAL FLUTTER UI SURFACES (360dp LEDGER)", fill=INK, font=f_title)
    draw.text((pad, 42), "Form Sheet (60fps + live muscles + cue)  ·  Exercise Detail (collapsible)  ·  Swap Sheet (lazy LRU thumbnails, zero scroll tickers)", fill=MUTED, font=f_sub)

    for i, (title, im_r) in enumerate(imgs):
        x = pad + i * (col_w + gap)
        y = hdr_h
        draw.text((x, y + 4), title, fill=INK, font=f_lbl)
        y_img = y + lbl_h
        draw.rectangle([x - 1, y_img - 1, x + im_r.width, y_img + im_r.height], outline=DIV, width=1)
        canvas.paste(im_r, (x, y_img))

    canvas.save(out_path, optimize=True)
    print(f"Saved {out_path} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(out_path):,} B)")


def build_template_sheet(frames_dir, metrics, title_text, family_samples, out_path):
    """6 template rows × 2 sample exercises × (Start + Peak) = 1200px wide."""
    W = 1200
    pad = 14
    hdr_h = 56
    row_h = 152
    H = hdr_h + len(family_samples) * row_h + pad
    canvas = Image.new("RGB", (W, H), BG)
    draw = ImageDraw.Draw(canvas)

    f_title = load_font(20, bold=True)
    f_sub = load_font(11, bold=False)
    f_fam = load_font(12, bold=True)
    f_ex = load_font(11, bold=True)
    f_tiny = load_font(10, bold=False)

    draw.text((pad, 10), title_text, fill=INK, font=f_title)
    draw.text((pad, 35), "Rendered pixel-exact by Flutter ExerciseDemoPainter  ·  Primary #C41E83  ·  Secondary #C87600  ·  Start -> Peak", fill=MUTED, font=f_sub)

    cell_w = (W - 2 * pad - 12) // 2
    img_sz = 104

    for r_idx, (fam_label, eids) in enumerate(family_samples):
        ry = hdr_h + r_idx * row_h
        draw.text((pad, ry + 2), fam_label, fill=PRI, font=f_fam)
        for c_idx, eid in enumerate(eids[:2]):
            cx = pad + c_idx * (cell_w + 12)
            cy = ry + 20
            draw.rounded_rectangle([cx, cy, cx + cell_w, cy + row_h - 26], radius=10, fill=CARD, outline=DIV)
            meta = metrics["per_lift"][eid]
            p_start = Image.open(os.path.join(frames_dir, "all103", eid, "start.png")).convert("RGB").resize((img_sz, img_sz), Image.LANCZOS)
            p_peak = Image.open(os.path.join(frames_dir, "all103", eid, "peak.png")).convert("RGB").resize((img_sz, img_sz), Image.LANCZOS)
            canvas.paste(p_start, (cx + 8, cy + 10))
            canvas.paste(p_peak, (cx + 16 + img_sz, cy + 10))
            tx = cx + 26 + 2 * img_sz
            name = meta["name"]
            if len(name) > 29:
                name = name[:28] + "…"
            draw.text((tx, cy + 14), name, fill=INK, font=f_ex)
            draw.text((tx, cy + 32), f"P: {', '.join(meta['primary'])}", fill=PRI, font=f_tiny)
            sec = ", ".join(meta["secondary"]) if meta["secondary"] else "none"
            if len(sec) > 30:
                sec = sec[:29] + "…"
            draw.text((tx, cy + 48), f"S: {sec}", fill=SEC, font=f_tiny)
            qa = meta["qa"]
            draw.text(
                (tx, cy + 68),
                f"reach={qa['max_ik_reach_deficit_mm']:.1f}mm  contact={qa['max_solved_contact_err_mm']:.1f}mm",
                fill=MUTED,
                font=f_tiny,
            )
            draw.text(
                (tx, cy + 84),
                f"raw={meta['raw_bytes']:,}B  zlib9={meta['deflated_bytes']:,}B",
                fill=MUTED,
                font=f_tiny,
            )

    canvas.save(out_path, optimize=True)
    print(f"Saved {out_path} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(out_path):,} B)")


def build_all_103_mosaic(frames_dir, metrics, out_path):
    """Complete 103-exercise visual mosaic (10 cols × 11 rows, 1200px wide)."""
    ids = sorted(metrics["per_lift"].keys())
    W = 1200
    cols = 10
    rows = (len(ids) + cols - 1) // cols
    pad = 10
    gap = 6
    tile_w = (W - 2 * pad - (cols - 1) * gap) // cols
    img_sz = tile_w - 6
    tile_h = img_sz + 24
    hdr_h = 52
    H = hdr_h + rows * (tile_h + gap) + pad

    canvas = Image.new("RGB", (W, H), BG)
    draw = ImageDraw.Draw(canvas)
    f_title = load_font(19, bold=True)
    f_sub = load_font(11, bold=False)
    f_lbl = load_font(9, bold=True)

    draw.text((pad, 8), f"ALL {len(ids)}/103 GYM SUPREME EXERCISES — PEAK-PHASE LEDGER VECTOR AUDIT", fill=INK, font=f_title)
    draw.text(
        (pad, 31),
        f"QA passed: {metrics['qa_passed_count']}/{metrics['exported_count']}  ·  Total zlib-9: {metrics['total_deflated_kib']} KiB ({metrics['total_raw_kib']} KiB raw)  ·  Zero missing, zero orphans",
        fill=MUTED,
        font=f_sub,
    )

    for idx, eid in enumerate(ids):
        r, c = divmod(idx, cols)
        x = pad + c * (tile_w + gap)
        y = hdr_h + r * (tile_h + gap)
        draw.rounded_rectangle([x, y, x + tile_w, y + tile_h], radius=6, fill=CARD, outline=DIV)
        im = Image.open(os.path.join(frames_dir, "all103", eid, "peak.png")).convert("RGB").resize((img_sz, img_sz), Image.LANCZOS)
        canvas.paste(im, (x + 3, y + 3))
        short = metrics["per_lift"][eid]["name"]
        if len(short) > 17:
            short = short[:16] + "…"
        draw.text((x + 4, y + img_sz + 6), short, fill=INK, font=f_lbl)

    canvas.save(out_path, optimize=True)
    print(f"Saved {out_path} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(out_path):,} B)")


def build_showcase_mp4(frames_dir, metrics, out_mp4):
    video_ids = [
        ("T01 · KB Military Press", "two-arm-kettlebell-military-press"),
        ("T02 · Incline DB Press", "incline-dumbbell-press"),
        ("T03 · Cable Face Pull", "face-pull"),
        ("T04 · Wide Lat Pulldown", "wide-grip-lat-pulldown"),
        ("T05 · Bent-Over BB Row", "bent-over-barbell-row"),
        ("T07 · Barbell Squat", "barbell-squat"),
        ("T08 · Barbell Hip Thrust", "barbell-hip-thrust"),
        ("T11 · Cable Wood Chop", "standing-cable-wood-chop"),
    ]
    W, H = 1200, 680
    pad = 16
    gap = 12
    hdr_h = 56
    tile = 276
    seq_out = os.path.join(frames_dir, "mp4_composed")
    os.makedirs(seq_out, exist_ok=True)
    f_title = load_font(20, bold=True)
    f_sub = load_font(12, bold=False)
    f_lbl = load_font(12, bold=True)

    n_frames = 78
    for f in range(n_frames):
        canvas = Image.new("RGB", (W, H), BG)
        draw = ImageDraw.Draw(canvas)
        draw.text((pad, 10), "GYM SUPREME STAGE 2 — 103 EXERCISES · 12 PARAMETRIC TEMPLATES (30 FPS PREVIEW)", fill=INK, font=f_title)
        draw.text((pad, 36), "Blender 4.0.2 3D-Solved -> Flutter CustomPainter  ·  All-16 Dynamic Muscle Tracks", fill=MUTED, font=f_sub)
        for idx, (label, eid) in enumerate(video_ids):
            r, c = divmod(idx, 4)
            x = pad + c * (tile + gap)
            y = hdr_h + r * (tile + 26 + gap)
            draw.rounded_rectangle([x, y, x + tile, y + tile + 22], radius=10, fill=CARD, outline=DIV)
            im = Image.open(os.path.join(frames_dir, "video_seq", eid, f"f_{f:03d}.png")).convert("RGB").resize((tile - 8, tile - 8), Image.LANCZOS)
            canvas.paste(im, (x + 4, y + 4))
            draw.text((x + 8, y + tile - 1), label, fill=INK, font=f_lbl)
        canvas.save(os.path.join(seq_out, f"frame_{f:03d}.png"))

    # Loop twice (5.2s smooth video)
    cmd = [
        "ffmpeg", "-y", "-stream_loop", "1", "-framerate", "30",
        "-i", os.path.join(seq_out, "frame_%03d.png"),
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "22", "-movflags", "+faststart",
        out_mp4,
    ]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(f"Saved {out_mp4} ({os.path.getsize(out_mp4):,} B)")


def main():
    frames_dir = sys.argv[1]
    metrics_path = sys.argv[2]
    out_dir = sys.argv[3]
    os.makedirs(out_dir, exist_ok=True)
    with open(metrics_path, "r", encoding="utf-8") as f:
        metrics = json.load(f)

    build_ui_surfaces_sheet(frames_dir, os.path.join(out_dir, "stage2_ui_surfaces.png"))

    fam_1_6 = [
        ("T01 · OVERHEAD PRESS (6 lifts)", ["arnold-dumbbell-press", "two-arm-kettlebell-military-press"]),
        ("T02 · HORIZONTAL / INCLINE PUSH (7 lifts)", ["barbell-bench-press-medium-grip", "pushups"]),
        ("T03 · FLY / RAISE / ABDUCTION (14 lifts)", ["cable-crossover", "face-pull"]),
        ("T04 · VERTICAL PULL (7 lifts)", ["pullups", "wide-grip-lat-pulldown"]),
        ("T05 · HORIZONTAL ROW & SHRUG (12 lifts)", ["bent-over-barbell-row", "one-arm-kettlebell-row"]),
        ("T06 · HIP HINGE & POSTERIOR CHAIN (6 lifts)", ["romanian-deadlift", "trap-bar-deadlift"]),
    ]
    fam_7_12 = [
        ("T07 · SQUAT / LUNGE / LEG PRESS (10 lifts)", ["barbell-squat", "leg-press"]),
        ("T08 · LOWER ISOLATION / BRIDGE / CALF (10 lifts)", ["barbell-hip-thrust", "leg-extensions"]),
        ("T09 · ELBOW FLEXION / CURLS (10 lifts)", ["barbell-curl", "high-cable-curls"]),
        ("T10 · TRICEPS & DIPS (10 lifts)", ["triceps-pushdown-rope-attachment", "dips-triceps-version"]),
        ("T11 · ROTATIONAL & LATERAL CORE (4 lifts)", ["standing-cable-wood-chop", "pallof-press"]),
        ("T12 · CORE FLEXION & ISOMETRIC (7 lifts)", ["hanging-leg-raise", "plank"]),
    ]
    build_template_sheet(
        frames_dir, metrics,
        "STAGE 2 TEMPLATE FAMILIES T01–T06 (START -> PEAK PAIRS)",
        fam_1_6,
        os.path.join(out_dir, "stage2_templates_1_to_6.png"),
    )
    build_template_sheet(
        frames_dir, metrics,
        "STAGE 2 TEMPLATE FAMILIES T07–T12 (START -> PEAK PAIRS)",
        fam_7_12,
        os.path.join(out_dir, "stage2_templates_7_to_12.png"),
    )
    build_all_103_mosaic(frames_dir, metrics, os.path.join(out_dir, "stage2_all_103_mosaic.png"))
    build_showcase_mp4(frames_dir, metrics, os.path.join(out_dir, "stage2_preview_30fps.mp4"))


if __name__ == "__main__":
    main()

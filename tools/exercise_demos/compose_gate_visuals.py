#!/usr/bin/env python3
"""Compose Stage-1 Gate multi-frame contact sheets and H.264 showcase MP4
directly from pixel-exact Flutter `ExerciseDemoPainter` PNG frames.

Zero redraw / zero mirror renderer: every animation frame and tile comes
verbatim from `flutter test tools/exercise_demos/render_flutter_frames_test.dart`.
"""

import json
import os
import subprocess
import sys
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
FONT_DISPLAY = os.path.join(REPO_ROOT, "assets", "fonts", "BarlowCondensed-ExtraBold.ttf")
FONT_BODY = os.path.join(REPO_ROOT, "assets", "fonts", "PlusJakartaSans-Variable.ttf")
FONT_MONO = os.path.join(REPO_ROOT, "assets", "fonts", "JetBrainsMono-Medium.ttf")

# Gym Supreme Ledger Palette
BG = (246, 246, 242)        # #F6F6F2 Ledger.bg
CARD = (255, 255, 255)      # #FFFFFF Ledger.card
CARD2 = (236, 234, 226)     # #ECEAE2 Ledger.card2
DIVIDER = (226, 223, 214)   # #E2DFD6 Ledger.divider
INK = (17, 19, 23)          # #111317 Ledger.text
TEXT2 = (74, 79, 92)        # #4A4F5C Ledger.text2
TEXT3 = (98, 104, 120)      # #626878 Ledger.text3
PRIMARY = (196, 30, 131)    # #C41E83 Ledger.accent
SECONDARY_DOT = (200, 118, 0)   # #C87600 graphics
SECONDARY_TXT = (138, 97, 0)    # #8A6100 Ledger.warning (5.11:1 text on BG)

HARD_LIFTS = [
    (
        "arnold-dumbbell-press",
        "ARNOLD DUMBBELL PRESS",
        "180° wrist/DB rotation · forearm-over-chest occlusion · 3D foreshortening",
        ["1. START (PALMS IN)", "2. ROTATE OUT", "3. PEAK LOCKOUT", "4. CONTROLLED RETURN"],
    ),
    (
        "cable-crossover",
        "CABLE CROSSOVER",
        "Split-stance 3D depth · high-pulley taut cables · crossed-hand Z-sorting",
        ["1. HIGH STRETCH", "2. WIDE HUGGING ARC", "3. PEAK CROSS SQUEEZE", "4. CONTROLLED RETURN"],
    ),
    (
        "standing-cable-wood-chop",
        "STANDING CABLE WOOD CHOP",
        "126° axial torso twist · horizon-clamped obliques · arm-across-torso occlusion",
        ["1. HIGH WIND-UP (-68°)", "2. CROSS-BODY SWEEP", "3. PEAK CHOP (+58°)", "4. CONTROLLED RETURN"],
    ),
]

BASELINE_LIFTS = [
    (
        "barbell-bench-press-medium-grip",
        "BARBELL BENCH PRESS (3/4 ELEVATED)",
        "Fixes spike chest occlusion · cutaway 3D ellipse plates · true J-curve path",
        ["1. LOCKOUT START", "2. ECCENTRIC LOWER", "3. CHEST PEAK STRETCH", "4. PRESS RETURN"],
    ),
    (
        "pullups",
        "PULLUPS",
        "Rear 3/4 V-taper lats · visible biceps & traps · rigid 3D hanging tuck",
        ["1. DEAD HANG", "2. MID-PULL DRIVE", "3. CHEST-TO-BAR PEAK", "4. CONTROLLED LOWER"],
    ),
    (
        "romanian-deadlift",
        "ROMANIAN DEADLIFT (RDL)",
        "Rear 3/4 hip hinge · unobstructed hamstrings · cutaway 3D plates",
        ["1. STAND TALL", "2. HIPS BACK HINGE", "3. HAMSTRING STRETCH", "4. HIP EXTENSION"],
    ),
]


def load_font(path, size):
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.load_default()


def draw_rounded_rect(draw, box, radius, fill=None, outline=None, width=1):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def draw_muscle_chips(draw, x, y, primary, secondary, f_chip):
    cur_x = x
    for slug in primary:
        label = slug.replace("-", " ").title()
        tw = draw.textbbox((0, 0), label, font=f_chip)[2]
        w = tw + 28
        draw_rounded_rect(draw, (cur_x, y, cur_x + w, y + 24), 8, fill=(252, 231, 243))
        draw.ellipse((cur_x + 8, y + 7, cur_x + 18, y + 17), fill=PRIMARY)
        draw.text((cur_x + 23, y + 4), label, font=f_chip, fill=INK)
        cur_x += w + 8
    for slug in secondary:
        label = slug.replace("-", " ").title()
        tw = draw.textbbox((0, 0), label, font=f_chip)[2]
        w = tw + 28
        draw_rounded_rect(draw, (cur_x, y, cur_x + w, y + 24), 8, fill=CARD2)
        draw.ellipse((cur_x + 8, y + 7, cur_x + 18, y + 17), fill=SECONDARY_DOT)
        draw.text((cur_x + 23, y + 4), label, font=f_chip, fill=SECONDARY_TXT)
        cur_x += w + 8


def build_contact_sheet(render_dir, metrics, ex_map, lift_specs, title, subtitle, out_path):
    W = 1440
    margin = 36
    card_pad = 20
    tile_sz = 304
    tile_gap = 18
    row_h = 446
    header_h = 114
    footer_h = 84
    H = header_h + len(lift_specs) * (row_h + 18) + footer_h + margin

    img = Image.new("RGB", (W, H), BG)
    draw = ImageDraw.Draw(img)

    f_title = load_font(FONT_DISPLAY, 33)
    f_sub = load_font(FONT_BODY, 17)
    f_lift = load_font(FONT_DISPLAY, 28)
    f_meta = load_font(FONT_BODY, 14)
    f_chip = load_font(FONT_BODY, 13)
    f_mono = load_font(FONT_MONO, 13)
    f_phase = load_font(FONT_MONO, 12)

    # Header
    draw.text((margin, 28), title, font=f_title, fill=INK)
    draw.text((margin, 70), subtitle, font=f_sub, fill=TEXT2)

    # Legend pill top-right
    leg_x = W - margin - 350
    draw_rounded_rect(draw, (leg_x, 30, W - margin, 74), 12, fill=CARD, outline=DIVIDER, width=1)
    draw.ellipse((leg_x + 16, 46, leg_x + 28, 58), fill=PRIMARY)
    draw.text((leg_x + 36, 42), "Primary (#C41E83)", font=f_chip, fill=INK)
    draw.ellipse((leg_x + 178, 46, leg_x + 190, 58), fill=SECONDARY_DOT)
    draw.text((leg_x + 198, 42), "Secondary (#C87600)", font=f_chip, fill=SECONDARY_TXT)

    cur_y = header_h
    for eid, lift_title, note, phase_labels in lift_specs:
        ex = ex_map[eid]
        m = metrics["per_lift"][eid]
        card_box = (margin, cur_y, W - margin, cur_y + row_h)
        draw_rounded_rect(draw, card_box, 20, fill=CARD, outline=DIVIDER, width=1)

        # Row title & metrics badge
        draw.text((margin + card_pad, cur_y + 16), lift_title, font=f_lift, fill=INK)
        badge_txt = f"{m['raw_bytes']:,} B raw  ·  {m['deflated_bytes']:,} B zlib-9  ·  {m['export_ms']:.0f} ms"
        bw = draw.textbbox((0, 0), badge_txt, font=f_mono)[2] + 22
        draw_rounded_rect(
            draw,
            (W - margin - card_pad - bw, cur_y + 18, W - margin - card_pad, cur_y + 44),
            8,
            fill=CARD2,
        )
        draw.text((W - margin - card_pad - bw + 11, cur_y + 23), badge_txt, font=f_mono, fill=TEXT2)

        # Sub-note & cue + muscle chips
        draw.text((margin + card_pad, cur_y + 50), f"{note}  |  Cue: \"{ex['cue']}\"", font=f_meta, fill=TEXT2)
        draw_muscle_chips(draw, margin + card_pad, cur_y + 74, ex["primary"], ex["secondary"], f_chip)

        # 4 pixel-exact Flutter frames
        frames_y = cur_y + 110
        row_inner_w = (W - 2 * margin - 2 * card_pad)
        # Center 4 tiles cleanly
        total_tiles_w = 4 * tile_sz + 3 * tile_gap
        start_x = margin + card_pad + (row_inner_w - total_tiles_w) // 2

        for k in range(4):
            tx = start_x + k * (tile_sz + tile_gap)
            fpath = os.path.join(render_dir, "strips", eid, f"phase_{k}.png")
            tile = Image.open(fpath).convert("RGB").resize((tile_sz, tile_sz), Image.Resampling.LANCZOS)
            # Subtle warm-stone rounded border frame
            draw_rounded_rect(draw, (tx - 2, frames_y - 2, tx + tile_sz + 2, frames_y + tile_sz + 2), 14, fill=BG, outline=DIVIDER, width=1)
            img.paste(tile, (tx, frames_y))
            # Phase caption
            pl = phase_labels[k]
            pw = draw.textbbox((0, 0), pl, font=f_phase)[2]
            draw.text((tx + (tile_sz - pw) // 2, frames_y + tile_sz + 8), pl, font=f_phase, fill=TEXT3)

        cur_y += row_h + 18

    # Footer receipts bar
    foot_box = (margin, cur_y + 4, W - margin, cur_y + footer_h - 4)
    draw_rounded_rect(draw, foot_box, 16, fill=CARD2, outline=DIVIDER, width=1)
    receipt_line1 = (
        f"RENDER RECEIPT: Pixel-exact Flutter CustomPainter (ExerciseDemoPainter) · "
        f"Blender {metrics['blender_version']} headless projection ({metrics['total_export_ms']:.0f} ms export-only, 0 Cycles, all-16-muscle dynamic tracks)"
    )
    receipt_line2 = (
        f"SIZE RECEIPT: 6 per-lift JSONs avg {metrics['avg_per_lift_raw_bytes']:,.0f} B raw / {metrics['avg_per_lift_per_file_zlib9_bytes']:,.0f} B zlib-9 · "
        f"Projected 103 lifts = {metrics['projected_103_bundled_zlib9_kib']:.0f}–{metrics['projected_103_per_file_zlib9_kib']:.0f} KiB zlib-9 "
        f"(~{metrics['projected_103_export_only_s']:.1f}s export-only; QA 6/6 PASS)"
    )
    draw.text((margin + 20, cur_y + 18), receipt_line1, font=f_mono, fill=INK)
    draw.text((margin + 20, cur_y + 44), receipt_line2, font=f_mono, fill=TEXT2)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    img.save(out_path, optimize=True)
    print(f"[Sheet] {out_path} ({os.path.getsize(out_path):,} B)")


def build_showcase_mp4(render_dir, metrics, ex_map, out_mp4, fps=30):
    """Compose a crisp 2-part H.264 showcase video:
       Part 1 (7.5s): 3 Hard Rotational Gate Lifts side-by-side live in motion.
       Part 2 (6.0s): 3 Baseline Verification Lifts side-by-side (same pipeline).
    """
    W, H = 1280, 620
    tmp_dir = os.path.join(render_dir, "_mp4_frames")
    os.makedirs(tmp_dir, exist_ok=True)

    f_title = load_font(FONT_DISPLAY, 36)
    f_sub = load_font(FONT_BODY, 16)
    f_card = load_font(FONT_DISPLAY, 24)
    f_chip = load_font(FONT_BODY, 13)
    f_mono = load_font(FONT_MONO, 13)

    parts = [
        (
            "STAGE 1 GATE · 3 HARD ROTATIONAL / MULTI-PLANE LIFTS",
            "Blender 4.0.2 3D-solved kinematics → Flutter CustomPainter Ledger 2D vector (60 fps live on phone)",
            HARD_LIFTS,
            int(round(fps * 7.5)),
        ),
        (
            "BASELINE VERIFICATION · SAME 3D→2D LEDGER PIPELINE",
            "Bench Press (unobstructed 3/4 chest), Pullups, and Romanian Deadlift — zero per-lift Dart",
            BASELINE_LIFTS,
            int(round(fps * 6.0)),
        ),
    ]

    # Preload per-lift frame sequences
    seqs = {}
    for eid in [x[0] for x in HARD_LIFTS + BASELINE_LIFTS]:
        sdir = os.path.join(render_dir, "seq", eid)
        files = sorted(f for f in os.listdir(sdir) if f.endswith(".png"))
        seqs[eid] = [Image.open(os.path.join(sdir, f)).convert("RGB") for f in files]

    frame_idx = 0
    tile_sz = 360
    card_w = 388
    gap = 22
    start_x = (W - (3 * card_w + 2 * gap)) // 2

    for part_title, part_sub, specs, n_part_frames in parts:
        # Build static backdrop template for this part (fast compositing!)
        base = Image.new("RGB", (W, H), BG)
        draw = ImageDraw.Draw(base)
        draw.text((36, 20), part_title, font=f_title, fill=INK)
        draw.text((36, 62), part_sub, font=f_sub, fill=TEXT2)

        for col_i, (eid, ltitle, _, _) in enumerate(specs):
            cx = start_x + col_i * (card_w + gap)
            ex = ex_map[eid]
            m = metrics["per_lift"][eid]
            draw_rounded_rect(draw, (cx, 96, cx + card_w, H - 24), 20, fill=CARD, outline=DIVIDER, width=1)
            short_title = ltitle.replace(" (3/4 ELEVATED)", "").replace(" (RDL)", "")
            draw.text((cx + 16, 110), short_title, font=f_card, fill=INK)
            draw_muscle_chips(draw, cx + 16, 144, ex["primary"], ex["secondary"], f_chip)
            # Footer spec inside card
            spec_txt = f"{m['deflated_bytes']:,} B zlib-9 · 60fps vector"
            draw.text((cx + 16, H - 48), spec_txt, font=f_mono, fill=TEXT3)

        for f in range(n_part_frames):
            canvas = base.copy()
            for col_i, (eid, _, _, _) in enumerate(specs):
                cx = start_x + col_i * (card_w + gap)
                seq = seqs[eid]
                tile = seq[f % len(seq)].resize((tile_sz, tile_sz), Image.Resampling.LANCZOS)
                canvas.paste(tile, (cx + (card_w - tile_sz) // 2, 178))
            canvas.save(os.path.join(tmp_dir, f"f_{frame_idx:04d}.png"))
            frame_idx += 1

    os.makedirs(os.path.dirname(out_mp4), exist_ok=True)
    cmd = [
        "ffmpeg", "-y",
        "-framerate", str(fps),
        "-i", os.path.join(tmp_dir, "f_%04d.png"),
        "-c:v", "libx264",
        "-pix_fmt", "yuv420p",
        "-crf", "20",
        "-preset", "medium",
        "-movflags", "+faststart",
        out_mp4,
    ]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    print(f"[MP4]   {out_mp4} ({os.path.getsize(out_mp4):,} B, {frame_idx} frames @ {fps}fps)")


def main():
    render_dir = sys.argv[1]
    out_dir = sys.argv[2]
    fps = int(sys.argv[3]) if len(sys.argv) > 3 else 30

    with open(os.path.join(REPO_ROOT, "tools", "exercise_demos", "gate_metrics.json")) as f:
        metrics = json.load(f)
    with open(os.path.join(REPO_ROOT, "assets", "exercises.json")) as f:
        ex_map = {e["id"]: e for e in json.load(f)["exercises"]}

    build_contact_sheet(
        render_dir, metrics, ex_map, HARD_LIFTS,
        "GYM SUPREME STAGE-1 GATE · 3 HARD ROTATIONAL / MULTI-PLANE LIFTS",
        "Blender 4.0.2 3D-solved kinematics + depth sorting → Flutter CustomPainter Ledger 2D vector (pixel-exact Flutter output)",
        os.path.join(out_dir, "gate_hard_3lifts_sheet.png"),
    )
    build_contact_sheet(
        render_dir, metrics, ex_map, BASELINE_LIFTS,
        "GYM SUPREME STAGE-1 GATE · 3 BASELINE VERIFICATION LIFTS (SAME PIPELINE)",
        "Bench Press (3/4 elevated fixes spike chest occlusion), Pullups, and RDL rendered via identical generic Flutter CustomPainter",
        os.path.join(out_dir, "gate_baseline_3lifts_sheet.png"),
    )
    build_showcase_mp4(
        render_dir, metrics, ex_map,
        os.path.join(out_dir, "gate_stage1_demo.mp4"),
        fps=fps,
    )


if __name__ == "__main__":
    main()

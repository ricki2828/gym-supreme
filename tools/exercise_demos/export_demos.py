#!/usr/bin/env python3
"""Blender 4.0.2 Headless 3D-to-2D Ledger Vector Exporter — Full 103-Exercise Catalog.

Reads declarative `tools/exercise_demos/catalog_params.json` + live `assets/exercises.json`,
solves all 103 exercises across 12 parametric 3D biomechanical templates inside Blender 4.0.2,
projects all-16 dynamic muscle tracks and props through a real `bpy.types.Camera`, and enforces
a strict non-tautological QA gate (`--python-exit-code 1` + `sys.exit(1)` on ANY failure):

1. Exact 103/103 catalog coverage (0 missing IDs, 0 orphan JSONs in out-dir)
2. Zero IK reach deficit (<= 2.0 mm)
3. Exact solved forearm-to-prop contact (<= 3.0 mm)
4. Non-degenerate framing bounds across all body parts & props ([0.015..0.985, 0.015..0.955])
5. 3D joint-angle sanity (elbow in [12..180 deg], knee in [15..180 deg])
6. Mirrored left/right symmetry consistency for bilateral symmetric exercises
7. Live primary & secondary muscle visibility from `assets/exercises.json`
8. Exercise-specific invariants (Wood Chop torso yaw alignment, RDL bar-to-leg proximity & mid-foot)
9. Planted feet and hands stay planted, lockouts lock out, joints and held weights stay above the floor,
   no limb rolls over between two keyframes

Usage:
    /home/ricki28/tools/blender-4.0.2-portable/blender --background --python-exit-code 1 \
        --python tools/exercise_demos/export_demos.py -- \
        --out-dir assets/exercise_demos \
        --metrics tools/exercise_demos/stage2_metrics.json
"""

import hashlib
import json
import math
import os
import sys
import time
import zlib

# Allow sibling imports (`rig_core`, `templates`) inside Blender's embedded Python
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import bpy
from mathutils import Vector

from rig_core import (
    LIMB_MUSCLE_SPECS,
    LIMB_RADII,
    N_KEYFRAMES,
    QUANT,
    TORSO_MUSCLE_SPECS,
    WEIGHT_LOW_Z,
    aim_camera,
    bone_world_frame,
    build_armature,
    clamp,
    project_head_silhouette,
    project_limb_muscle,
    project_pt,
    project_radius,
    project_torso_muscle,
    project_torso_silhouette,
    q_coord,
    q_depth,
    wrap_pi,
)
from templates import TEMPLATES


# Feet that legitimately move during the rep. Every other foot must stay put.
MOVING_FEET = {
    "standing-dumbbell-calf-raise": "LR", "dumbbell-seated-one-leg-calf-raise": "L",
    "dumbbell-lunges": "LR", "dumbbell-rear-lunge": "R", "split-squat-with-dumbbells": "R",
    "dumbbell-step-ups": "R", "leg-press": "LR", "leg-extensions": "LR", "single-leg-leg-extension": "L",
    "lying-leg-curls": "LR", "one-legged-cable-kickback": "L", "hip-extension-with-bands": "L",
    "single-leg-glute-bridge": "L", "hyperextensions-with-no-hyperextension-bench": "LR",
    "reverse-crunch": "LR", "dead-bug": "R", "hanging-leg-raise": "LR", "pullups": "LR",
    "dips-triceps-version": "LR",
}
# Hands fixed to the floor, a bar or a bench for the whole rep.
PLANTED_HANDS = {
    "pushups": "LR", "pullups": "LR", "dips-triceps-version": "LR", "bench-dips": "LR",
    "hanging-leg-raise": "LR", "side-bridge": "L", "butt-lift-bridge": "LR", "single-leg-glute-bridge": "LR",
}
# Working elbow must open to at least 160 deg somewhere in the rep.
LOCKOUT_ARMS = {
    "standing-dumbbell-press": "LR", "seated-dumbbell-press": "LR", "two-arm-kettlebell-military-press": "LR",
    "shoulder-press-with-bands": "LR", "dumbbell-bench-press": "LR", "one-arm-kettlebell-floor-press": "L",
    "pushups": "LR", "front-dumbbell-raise": "L", "straight-arm-pulldown": "LR", "cable-incline-pushdown": "LR",
    "bent-over-barbell-row": "LR", "bent-over-two-dumbbell-row": "LR", "one-arm-dumbbell-row": "L",
    "one-arm-kettlebell-row": "L", "triceps-pushdown": "LR", "triceps-pushdown-rope-attachment": "LR",
    "cable-rope-overhead-triceps-extension": "LR", "standing-dumbbell-triceps-extension": "LR",
    "kettlebell-overhead-triceps-extension": "LR", "lying-dumbbell-tricep-extension": "LR",
    "cable-lying-triceps-extension": "LR", "tricep-dumbbell-kickback": "L", "dips-triceps-version": "LR",
    "pallof-press": "L", "romanian-deadlift": "LR", "stiff-legged-dumbbell-deadlift": "LR", "barbell-deadlift": "LR",
}


def _joint_angle_deg(a: Vector, mid: Vector, b: Vector) -> float:
    """Interior angle at `mid` in degrees (180 = fully straight, 90 = right angle)."""
    v1 = a - mid
    v2 = b - mid
    l1, l2 = v1.length, v2.length
    if l1 < 1e-6 or l2 < 1e-6:
        return 180.0
    cos_a = clamp(v1.dot(v2) / (l1 * l2), -1.0, 1.0)
    return math.degrees(math.acos(cos_a))


def _track_prop_bounds(prop, track_fn):
    t = prop["t"]
    if t == "poly":
        pts = prop["pts"]
        for i in range(0, len(pts), 2):
            track_fn(pts[i] / QUANT, pts[i + 1] / QUANT)
    elif t in ("beam", "bar", "cable", "handle", "band"):
        d = prop["d"]
        track_fn(d[0] / QUANT, d[1] / QUANT)
        track_fn(d[2] / QUANT, d[3] / QUANT)
    elif t == "pulley":
        d = prop["d"]
        cx, cy, r = d[0] / QUANT, d[1] / QUANT, d[2] / QUANT
        track_fn(cx - r, cy - r)
        track_fn(cx + r, cy + r)
    elif t == "kb":
        d = prop["d"]
        hx, hy, bx, by, r = d[0] / QUANT, d[1] / QUANT, d[2] / QUANT, d[3] / QUANT, d[4] / QUANT
        track_fn(hx, hy)
        track_fn(bx - r, by - r)
        track_fn(bx + r, by + r)
    elif t == "plate":
        d = prop["d"]
        cx, cy, r = d[0] / QUANT, d[1] / QUANT, max(d[2], d[3]) / QUANT
        track_fn(cx - r, cy - r)
        track_fn(cx + r, cy + r)
    elif t == "db":
        d = prop["d"]
        r0 = max(d[5], d[6]) / QUANT
        r1 = max(d[9], d[10]) / QUANT
        track_fn(d[0] / QUANT - r0, d[1] / QUANT - r0)
        track_fn(d[0] / QUANT + r0, d[1] / QUANT + r0)
        track_fn(d[2] / QUANT - r1, d[3] / QUANT - r1)
        track_fn(d[2] / QUANT + r1, d[3] / QUANT + r1)


def export_exercise(scene, arm_obj, cam_obj, spec, ex_meta, export_all_muscles=True):
    """Solve & project all keyframes for one exercise with strict non-tautological QA."""
    pose_fn, static_props_fn = TEMPLATES[spec["template"]]
    params = spec.get("params", {})

    aim_camera(cam_obj, spec["cam_loc"], spec["cam_target"], spec["cam_lens"])

    active_slugs = set(ex_meta["primary"]) | set(ex_meta["secondary"])
    target_muscles = None if export_all_muscles else active_slugs

    static_props = static_props_fn(scene, cam_obj, params)
    _, floor_y_norm, _ = project_pt(scene, cam_obj, Vector((0.0, 0.0, 0.0)))
    gx0_w, gx1_w = spec["ground_span_world"]
    gx0, _, _ = project_pt(scene, cam_obj, Vector((gx0_w, 0.0, 0.0)))
    gx1, _, _ = project_pt(scene, cam_obj, Vector((gx1_w, 0.0, 0.0)))
    if gx0 > gx1:
        gx0, gx1 = gx1, gx0

    raw_frames = []
    guide_tracks = []
    qa = {
        "max_ik_reach_deficit_mm": 0.0,
        "max_solved_contact_err_mm": 0.0,
        "min_elbow_deg": 180.0,
        "min_knee_deg": 180.0,
        "max_lr_sym_err_mm": 0.0,
        "max_planted_drift_mm": 0.0,
        "min_joint_height_mm": 9999.0,
        "min_weight_height_mm": None,
        "min_roll_dot": 1.0,
        "lockout_elbow_deg": None,
        "max_motion_span": 0.0,
        "min_x": 1.0,
        "max_x": 0.0,
        "min_y": 1.0,
        "max_y": 0.0,
        "primary_visible_area": {m: 0.0 for m in ex_meta["primary"]},
        "secondary_visible_area": {m: 0.0 for m in ex_meta["secondary"]},
        "extra_checks": {},
        "failures": [],
    }

    def track_bounds(px, py):
        qa["min_x"] = min(qa["min_x"], px)
        qa["max_x"] = max(qa["max_x"], px)
        qa["min_y"] = min(qa["min_y"], py)
        qa["max_y"] = max(qa["max_y"], py)

    for sp in static_props:
        _track_prop_bounds(sp, track_bounds)

    limb_order = [
        ("uL", "upper_arm.L"), ("fL", "forearm.L"),
        ("uR", "upper_arm.R"), ("fR", "forearm.R"),
        ("tL", "thigh.L"),     ("sL", "shin.L"),
        ("tR", "thigh.R"),     ("sR", "shin.R"),
    ]

    patch_ever_visible = {}
    per_frame_muscles = []
    first_frame_pts = None

    first_joints = {}
    last_roll = {}
    max_elbow = {"L": 0.0, "R": 0.0}
    for fi in range(N_KEYFRAMES):
        p = fi / float(N_KEYFRAMES - 1)
        WEIGHT_LOW_Z.clear()
        dyn_props, g_pts, contacts, reach_checks, extra_qa = pose_fn(scene, cam_obj, arm_obj, p, params)

        # 1. Real IK reach deficit
        for _, def_m in reach_checks:
            qa["max_ik_reach_deficit_mm"] = max(qa["max_ik_reach_deficit_mm"], def_m * 1000.0)

        # 2. Non-tautological solved forearm tail vs 3D prop grip point
        for bone_name, target_grip_world in contacts:
            _, solved_tail, _, _, _, _ = bone_world_frame(arm_obj, bone_name)
            err_mm = (solved_tail - target_grip_world).length * 1000.0
            qa["max_solved_contact_err_mm"] = max(qa["max_solved_contact_err_mm"], err_mm)

        # 3. 3D joint-angle sanity (elbows & knees)
        for side in ("L", "R"):
            sh, el, _, _, _, _ = bone_world_frame(arm_obj, f"upper_arm.{side}")
            _, wr, _, _, _, _ = bone_world_frame(arm_obj, f"forearm.{side}")
            hp, kn, _, _, _, _ = bone_world_frame(arm_obj, f"thigh.{side}")
            _, an, _, _, _, _ = bone_world_frame(arm_obj, f"shin.{side}")
            qa["min_elbow_deg"] = min(qa["min_elbow_deg"], _joint_angle_deg(sh, el, wr))
            qa["min_knee_deg"] = min(qa["min_knee_deg"], _joint_angle_deg(hp, kn, an))
            max_elbow[side] = max(max_elbow[side], _joint_angle_deg(sh, el, wr))
            planted = []
            if side not in MOVING_FEET.get(spec["id"], ""):
                planted.append(("ankle", an))
            if side in PLANTED_HANDS.get(spec["id"], ""):
                planted.append(("wrist", wr))
            for name, pos in planted:
                p0 = first_joints.setdefault(name + side, pos.copy())
                qa["max_planted_drift_mm"] = max(qa["max_planted_drift_mm"], (pos - p0).length * 1000.0)
            for pos in (el, wr, kn, an):
                qa["min_joint_height_mm"] = min(qa["min_joint_height_mm"], pos.z * 1000.0)

        if WEIGHT_LOW_Z:
            low = min(WEIGHT_LOW_Z) * 1000.0
            prev = qa["min_weight_height_mm"]
            qa["min_weight_height_mm"] = low if prev is None else min(prev, low)
        for bone in ("upper_arm", "forearm", "hand", "thigh", "shin", "foot"):
            for side in ("L", "R"):
                name = f"{bone}.{side}"
                roll = bone_world_frame(arm_obj, name)[2]
                dot = roll.dot(last_roll.get(name, roll))
                if dot < qa["min_roll_dot"]:
                    qa["min_roll_dot"], qa["min_roll_bone"] = dot, f"{name} KF{fi}"
                last_roll[name] = roll

        # 4. Mirrored left/right symmetry check for bilateral symmetric lifts
        if spec.get("bilateral_sym", False):
            _, wL, _, _, _, _ = bone_world_frame(arm_obj, "forearm.L")
            _, wR, _, _, _, _ = bone_world_frame(arm_obj, "forearm.R")
            wR_mirrored = Vector((-wR.x, wR.y, wR.z))
            sym_err_mm = (wL - wR_mirrored).length * 1000.0
            if not spec.get("staggered_legs", False):
                _, aL, _, _, _, _ = bone_world_frame(arm_obj, "shin.L")
                _, aR, _, _, _, _ = bone_world_frame(arm_obj, "shin.R")
                aR_mirrored = Vector((-aR.x, aR.y, aR.z))
                sym_err_mm = max(sym_err_mm, (aL - aR_mirrored).length * 1000.0)
            qa["max_lr_sym_err_mm"] = max(qa["max_lr_sym_err_mm"], sym_err_mm)

        # 5. Exercise-specific biomechanical invariants
        if spec["id"] == "standing-cable-wood-chop" and fi in (0, N_KEYFRAMES - 1):
            cfx = extra_qa["chest_front_x"]
            hx = extra_qa["handle_x"]
            aligned = (cfx * hx) > 0.0
            qa["extra_checks"][f"kf{fi}_torso_faces_handle"] = aligned
            if not aligned:
                qa["failures"].append(f"Wood Chop KF{fi} torso facing wrong way (chest_x={cfx:.3f}, handle_x={hx:.3f})")

        if spec["id"] in ("romanian-deadlift", "stiff-legged-dumbbell-deadlift"):
            bar_y = extra_qa["bar_y"]
            toe_y = extra_qa["toe_y"]
            gap_mm = extra_qa["bar_leg_gap_mm"]
            qa["extra_checks"]["max_bar_over_toe_mm"] = max(
                qa["extra_checks"].get("max_bar_over_toe_mm", -999.0),
                round((bar_y - toe_y) * 1000.0, 2),
            )
            qa["extra_checks"]["max_bar_leg_gap_mm"] = max(
                qa["extra_checks"].get("max_bar_leg_gap_mm", 0.0),
                round(gap_mm, 2),
            )
            if bar_y > toe_y:
                qa["failures"].append(f"{spec['id']} KF{fi} bar past toes (bar_y={bar_y:.3f} > toe_y={toe_y:.3f})")
            if gap_mm > 65.0:
                qa["failures"].append(f"{spec['id']} KF{fi} bar floats {gap_mm:.1f}mm off leg (>65mm)")

        for dp in dyn_props:
            _track_prop_bounds(dp, track_bounds)

        if fi == 0:
            guide_tracks = [[] for _ in g_pts]
        for gi, gpt in enumerate(g_pts):
            gx, gy, _ = project_pt(scene, cam_obj, gpt)
            guide_tracks[gi].append([q_coord(gx), q_coord(gy)])

        torso_z, torso_pts = project_torso_silhouette(scene, cam_obj, arm_obj)
        head_z, head_pts = project_head_silhouette(scene, cam_obj, arm_obj)
        for i in range(0, len(torso_pts), 2):
            track_bounds(torso_pts[i] / QUANT, torso_pts[i + 1] / QUANT)
        for i in range(0, len(head_pts), 2):
            track_bounds(head_pts[i] / QUANT, head_pts[i + 1] / QUANT)

        nh, nt, _, _, _, _ = bone_world_frame(arm_obj, "neck")
        nx0, ny0, nz0 = project_pt(scene, cam_obj, nh)
        nx1, ny1, nz1 = project_pt(scene, cam_obj, nt)
        nr1 = project_radius(scene, cam_obj, nh, 0.056)
        nr2 = project_radius(scene, cam_obj, nt, 0.048)
        neck_rec = [q_coord(nx0), q_coord(ny0), q_coord(nx1), q_coord(ny1), q_coord(nr1), q_coord(nr2), q_depth((nz0 + nz1) * 0.5)]

        limbs_arr = []
        frame_key_pts = []
        for lkey, bname in limb_order:
            bh, bt, _, _, _, _ = bone_world_frame(arm_obj, bname)
            ax, ay, az = project_pt(scene, cam_obj, bh)
            bx, by, bz = project_pt(scene, cam_obj, bt)
            r1_m, r2_m = LIMB_RADII[lkey]
            r1 = project_radius(scene, cam_obj, bh, r1_m)
            r2 = project_radius(scene, cam_obj, bt, r2_m)
            limbs_arr.append([q_coord(ax), q_coord(ay), q_coord(bx), q_coord(by), q_coord(r1), q_coord(r2), q_depth(az), q_depth(bz)])
            track_bounds(ax, ay)
            track_bounds(bx, by)
            frame_key_pts.extend(((ax, ay), (bx, by)))

        if first_frame_pts is None:
            first_frame_pts = frame_key_pts
        else:
            for (x0, y0), (x1, y1) in zip(first_frame_pts, frame_key_pts):
                qa["max_motion_span"] = max(qa["max_motion_span"], math.hypot(x1 - x0, y1 - y0))

        hands_arr = []
        for side in ("L", "R"):
            hh, ht, _, _, _, _ = bone_world_frame(arm_obj, f"hand.{side}")
            hc = hh.lerp(ht, 0.35)
            hx, hy, hz = project_pt(scene, cam_obj, hc)
            hr = project_radius(scene, cam_obj, hc, 0.040)
            hands_arr.append([q_coord(hx), q_coord(hy), q_coord(hr), q_depth(hz)])
            track_bounds(hx, hy)

        shoes_arr = []
        for side in ("L", "R"):
            fh, ft, _, _, _, _ = bone_world_frame(arm_obj, f"foot.{side}")
            fdir = (ft - fh).normalized() if (ft - fh).length > 1e-5 else Vector((0, 1, 0))
            heel = fh - fdir * 0.045
            toe = ft + fdir * 0.025
            ax, ay, az = project_pt(scene, cam_obj, heel)
            bx, by, bz = project_pt(scene, cam_obj, toe)
            sr = project_radius(scene, cam_obj, fh, 0.042)
            shoes_arr.append([q_coord(ax), q_coord(ay), q_coord(bx), q_coord(by), q_coord(sr), q_depth((az + bz) * 0.5)])
            track_bounds(ax, ay)
            track_bounds(bx, by)

        frame_m = []
        for pid, slug, ring_sp in TORSO_MUSCLE_SPECS:
            if target_muscles is not None and slug not in target_muscles:
                continue
            vis, mz, mpts, area = project_torso_muscle(scene, cam_obj, arm_obj, ring_sp)
            if vis > 0:
                patch_ever_visible[pid] = True
                if slug in qa["primary_visible_area"]:
                    qa["primary_visible_area"][slug] = max(qa["primary_visible_area"][slug], area)
                if slug in qa["secondary_visible_area"]:
                    qa["secondary_visible_area"][slug] = max(qa["secondary_visible_area"][slug], area)
            frame_m.append((pid, slug, "torso", vis, mz, mpts))

        for slug, lpref, bpref, tc, tr, phi_l, phi_r in LIMB_MUSCLE_SPECS:
            if target_muscles is not None and slug not in target_muscles:
                continue
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                pid = f"{slug}_{side}"
                lkey = f"{lpref}{side}"
                bname = f"{bpref}.{side}"
                r1_m, r2_m = LIMB_RADII[lkey]
                phi_c = wrap_pi(phi_l * sgn)
                vis, mz, mpts, area = project_limb_muscle(scene, cam_obj, arm_obj, bname, r1_m, r2_m, tc, tr, phi_c, phi_r)
                if vis > 0:
                    patch_ever_visible[pid] = True
                    if slug in qa["primary_visible_area"]:
                        qa["primary_visible_area"][slug] = max(qa["primary_visible_area"][slug], area)
                    if slug in qa["secondary_visible_area"]:
                        qa["secondary_visible_area"][slug] = max(qa["secondary_visible_area"][slug], area)
                frame_m.append((pid, slug, lkey, vis, mz, mpts))

        per_frame_muscles.append(frame_m)
        raw_frames.append({
            "t": [torso_z] + torso_pts,
            "n": neck_rec,
            "h": [head_z] + head_pts,
            "l": limbs_arr,
            "hd": hands_arr,
            "sh": shoes_arr,
            "pr": dyn_props,
        })

    muscle_meta = []
    seen_pids = set()
    for pid, slug, grp, _, _, _ in per_frame_muscles[0]:
        if patch_ever_visible.get(pid, False) and pid not in seen_pids:
            seen_pids.add(pid)
            muscle_meta.append([slug, grp])

    for fi, frame_m in enumerate(per_frame_muscles):
        m_arr = []
        for pid, _, _, vis, mz, mpts in frame_m:
            if pid in seen_pids:
                m_arr.append([vis, mz] + mpts)
        raw_frames[fi]["m"] = m_arr

    ex_data = {
        "v": 1,
        "q": QUANT,
        "id": spec["id"],
        "dur": spec["duration_ms"],
        "tempo": spec["tempo"],
        "peak": spec["peak_phase"],
        "floorY": q_coord(clamp(floor_y_norm, 0.12, 0.93)),
        "gSpan": [q_coord(clamp(gx0, 0.06, 0.45)), q_coord(clamp(gx1, 0.55, 0.94))],
        "guides": guide_tracks,
        "sProps": static_props,
        "mMeta": muscle_meta,
        "frames": raw_frames,
    }

    # Strict QA checks
    w_span = qa["max_x"] - qa["min_x"]
    h_span = qa["max_y"] - qa["min_y"]
    qa["framing_ok"] = (
        qa["min_x"] >= 0.015 and qa["max_x"] <= 0.985 and
        qa["min_y"] >= 0.015 and qa["max_y"] <= 0.955 and
        w_span >= 0.14 and h_span >= 0.18
    )
    qa["reach_ok"] = qa["max_ik_reach_deficit_mm"] <= 2.0
    qa["contact_ok"] = qa["max_solved_contact_err_mm"] <= 3.0
    qa["joint_angle_ok"] = qa["min_elbow_deg"] >= 12.0 and qa["min_knee_deg"] >= 15.0
    qa["symmetry_ok"] = (not spec.get("bilateral_sym", False)) or (qa["max_lr_sym_err_mm"] <= 15.0)
    qa["planted_ok"] = qa["max_planted_drift_mm"] <= 8.0
    qa["floor_ok"] = qa["min_joint_height_mm"] >= 25.0
    qa["weights_ok"] = qa["min_weight_height_mm"] is None or qa["min_weight_height_mm"] >= -5.0
    qa["roll_ok"] = qa["min_roll_dot"] > 0.0
    lockout_sides = LOCKOUT_ARMS.get(spec["id"], "")
    if lockout_sides:
        qa["lockout_elbow_deg"] = min(max_elbow[s] for s in lockout_sides)
    qa["lockout_ok"] = qa["lockout_elbow_deg"] is None or qa["lockout_elbow_deg"] >= 160.0
    qa["motion_ok"] = spec.get("isometric", False) or (qa["max_motion_span"] >= 0.012)
    qa["primary_all_visible"] = all(v > 0.0005 for v in qa["primary_visible_area"].values())
    qa["secondary_all_visible"] = all(v > 0.0002 for v in qa["secondary_visible_area"].values())
    qa["muscle_patches_exported"] = len(muscle_meta)

    if not qa["framing_ok"]:
        qa["failures"].append(
            f"Framing out of bounds/degenerate: x=({qa['min_x']:.3f}..{qa['max_x']:.3f}, w={w_span:.2f}), "
            f"y=({qa['min_y']:.3f}..{qa['max_y']:.3f}, h={h_span:.2f})"
        )
    if not qa["reach_ok"]:
        qa["failures"].append(f"IK reach deficit {qa['max_ik_reach_deficit_mm']:.2f}mm > 2.0mm")
    if not qa["contact_ok"]:
        qa["failures"].append(f"Solved contact error {qa['max_solved_contact_err_mm']:.2f}mm > 3.0mm")
    if not qa["joint_angle_ok"]:
        qa["failures"].append(
            f"Joint angle collapse: min_elbow={qa['min_elbow_deg']:.1f}deg, min_knee={qa['min_knee_deg']:.1f}deg"
        )
    if not qa["symmetry_ok"]:
        qa["failures"].append(f"Bilateral symmetry error {qa['max_lr_sym_err_mm']:.2f}mm > 15.0mm")
    if not qa["planted_ok"]:
        qa["failures"].append(f"Planted foot/hand slides {qa['max_planted_drift_mm']:.1f}mm > 8mm")
    if not qa["floor_ok"]:
        qa["failures"].append(f"Joint centre {qa['min_joint_height_mm']:.0f}mm above floor < 25mm")
    if not qa["weights_ok"]:
        qa["failures"].append(f"Held weight goes {-qa['min_weight_height_mm']:.0f}mm into the floor")
    if not qa["roll_ok"]:
        qa["failures"].append(f"Limb rolls over: {qa['min_roll_bone']} (dot {qa['min_roll_dot']:.2f})")
    if not qa["lockout_ok"]:
        qa["failures"].append(f"Elbow only opens to {qa['lockout_elbow_deg']:.0f}deg < 160deg")
    if not qa["motion_ok"]:
        qa["failures"].append(f"Motion span {qa['max_motion_span']:.4f} < 0.012 on dynamic lift")
    if not qa["primary_all_visible"]:
        qa["failures"].append(f"Primary muscle visibility below threshold: {qa['primary_visible_area']}")
    if not qa["secondary_all_visible"]:
        qa["failures"].append(f"Secondary muscle visibility below threshold: {qa['secondary_visible_area']}")

    qa["passed"] = len(qa["failures"]) == 0
    return ex_data, qa


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    repo_root = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
    out_dir = os.path.join(repo_root, "assets", "exercise_demos")
    metrics_path = os.path.join(SCRIPT_DIR, "stage2_metrics.json")
    catalog_params_path = os.path.join(SCRIPT_DIR, "catalog_params.json")
    exercises_json = os.path.join(repo_root, "assets", "exercises.json")
    export_all_muscles = True
    only_ids = None

    i = 0
    while i < len(argv):
        if argv[i] == "--out-dir" and i + 1 < len(argv):
            out_dir = argv[i + 1]; i += 2
        elif argv[i] == "--metrics" and i + 1 < len(argv):
            metrics_path = argv[i + 1]; i += 2
        elif argv[i] == "--catalog-params" and i + 1 < len(argv):
            catalog_params_path = argv[i + 1]; i += 2
        elif argv[i] == "--exercises" and i + 1 < len(argv):
            exercises_json = argv[i + 1]; i += 2
        elif argv[i] == "--only" and i + 1 < len(argv):
            only_ids = set(argv[i + 1].split(",")); i += 2
        elif argv[i] == "--active-only":
            export_all_muscles = False; i += 1
        elif argv[i] == "--all-muscles":
            export_all_muscles = True; i += 1
        else:
            i += 1

    with open(exercises_json, "r", encoding="utf-8") as f:
        ex_list = json.load(f)["exercises"]
    ex_map = {e["id"]: e for e in ex_list}

    with open(catalog_params_path, "r", encoding="utf-8") as f:
        specs_all = json.load(f)["exercises"]
    spec_ids = [s["id"] for s in specs_all]

    # Strict 103/103 catalog completeness check (unless --only subset debugging)
    missing_from_params = sorted(set(ex_map.keys()) - set(spec_ids))
    extra_in_params = sorted(set(spec_ids) - set(ex_map.keys()))
    dup_in_params = sorted({x for x in spec_ids if spec_ids.count(x) > 1})
    if missing_from_params or extra_in_params or dup_in_params:
        print(f"FATAL CATALOG MISMATCH: missing={missing_from_params}, extra={extra_in_params}, dups={dup_in_params}")
        sys.exit(1)

    specs = [s for s in specs_all if (only_ids is None or s["id"] in only_ids)]
    os.makedirs(out_dir, exist_ok=True)

    # Clean stale orphan JSONs in out_dir on full export
    if only_ids is None:
        valid_files = {f"{eid}.json" for eid in ex_map.keys()}
        for fn in os.listdir(out_dir):
            if fn.endswith(".json") and fn not in valid_files:
                os.remove(os.path.join(out_dir, fn))

    t_start = time.time()
    scene, arm_obj, cam_obj = build_armature()

    metrics = {
        "blender_version": bpy.app.version_string,
        "catalog_count": len(ex_map),
        "exported_count": len(specs),
        "keyframes_per_lift": N_KEYFRAMES,
        "quantization": QUANT,
        "export_all_muscles": export_all_muscles,
        "per_lift": {},
    }

    passed_count = 0
    failed_list = []
    combined_hash = hashlib.sha256()
    total_raw_bytes = 0
    total_deflated_bytes = 0

    for spec in sorted(specs, key=lambda s: s["id"]):
        eid = spec["id"]
        ex_meta = ex_map[eid]
        t0 = time.time()
        ex_data, qa = export_exercise(scene, arm_obj, cam_obj, spec, ex_meta, export_all_muscles=export_all_muscles)
        elapsed_ms = round((time.time() - t0) * 1000.0, 1)

        per_lift_str = json.dumps(ex_data, separators=(",", ":"))
        per_lift_path = os.path.join(out_dir, f"{eid}.json")
        with open(per_lift_path, "w", encoding="utf-8") as f:
            f.write(per_lift_str)

        raw_bytes = per_lift_str.encode("utf-8")
        deflated_bytes = zlib.compress(raw_bytes, level=9)
        sha = hashlib.sha256(raw_bytes).hexdigest()[:12]
        combined_hash.update(eid.encode("utf-8"))
        combined_hash.update(raw_bytes)
        total_raw_bytes += len(raw_bytes)
        total_deflated_bytes += len(deflated_bytes)

        metrics["per_lift"][eid] = {
            "template": spec["template"],
            "variant": spec.get("params", {}).get("variant", ""),
            "name": ex_meta["name"],
            "primary": ex_meta["primary"],
            "secondary": ex_meta["secondary"],
            "export_ms": elapsed_ms,
            "raw_bytes": len(raw_bytes),
            "deflated_bytes": len(deflated_bytes),
            "sha256_12": sha,
            "qa": qa,
        }
        if qa["passed"]:
            passed_count += 1
        else:
            failed_list.append((eid, qa["failures"]))
            print(f"[FAIL] {eid:42s} | {spec['template']} | {qa['failures']}")

    # Verify zero orphan JSON files in out_dir on full export
    orphan_files = []
    if only_ids is None:
        actual_files = {fn for fn in os.listdir(out_dir) if fn.endswith(".json")}
        expected_files = {f"{eid}.json" for eid in ex_map.keys()}
        orphan_files = sorted(actual_files - expected_files)
        missing_files = sorted(expected_files - actual_files)
        if orphan_files or missing_files:
            failed_list.append(("CATALOG_FILES", [f"orphans={orphan_files}, missing={missing_files}"]))

    total_ms = round((time.time() - t_start) * 1000.0, 1)
    n_lifts = len(metrics["per_lift"])

    metrics["total_export_ms"] = total_ms
    metrics["total_raw_bytes"] = total_raw_bytes
    metrics["total_deflated_bytes"] = total_deflated_bytes
    metrics["total_raw_kib"] = round(total_raw_bytes / 1024.0, 2)
    metrics["total_deflated_kib"] = round(total_deflated_bytes / 1024.0, 2)
    metrics["avg_per_lift_raw_bytes"] = round(total_raw_bytes / max(1, n_lifts), 1)
    metrics["avg_per_lift_deflated_bytes"] = round(total_deflated_bytes / max(1, n_lifts), 1)
    metrics["combined_sha256"] = combined_hash.hexdigest()
    metrics["qa_passed_count"] = passed_count
    metrics["qa_failed_count"] = len(failed_list)
    metrics["orphan_files"] = orphan_files
    metrics["all_qa_passed"] = (len(failed_list) == 0 and passed_count == n_lifts)

    os.makedirs(os.path.dirname(metrics_path), exist_ok=True)
    with open(metrics_path, "w", encoding="utf-8") as f:
        json.dump(metrics, f, indent=2)

    print(
        f"\n[{'PASS' if metrics['all_qa_passed'] else 'FAIL'}] {passed_count}/{n_lifts} exercises passed QA in {total_ms:.1f} ms\n"
        f"       Total raw: {total_raw_bytes:,} B ({metrics['total_raw_kib']} KiB) | "
        f"Total zlib-9: {total_deflated_bytes:,} B ({metrics['total_deflated_kib']} KiB)\n"
        f"       Avg/lift: {metrics['avg_per_lift_raw_bytes']:,.0f} B raw / {metrics['avg_per_lift_deflated_bytes']:,.0f} B zlib-9 | "
        f"SHA-256: {metrics['combined_sha256'][:16]}..."
    )
    if not metrics["all_qa_passed"]:
        sys.exit(1)


if __name__ == "__main__":
    main()

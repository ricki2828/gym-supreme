#!/usr/bin/env python3
"""Blender 4.0.2 Headless 3D-to-2D Ledger Vector Exporter (Gym Supreme).

Solves exact 3D joint kinematics, bone-length-preserving 3D IK, twisting torso
silhouettes, horizon-clamped 3D anatomical muscle patches (all 16 Gym Supreme
taxonomy slugs), and 3D equipment props inside Blender 4.0.2 — then projects
them through a real bpy.types.Camera into compact, byte-deterministic per-lift
2D vector JSON assets (plus an optional combined gate bundle) for Gym Supreme's
Flutter CustomPainter (zero runtime 3D dependencies, zero Cycles raytracing).

Strict biomechanical & framing QA gates fail with non-zero exit code if ANY
lift violates reach, hand-to-prop contact, leg contact, framing bounds (all
body parts AND props), RDL mid-foot bar alignment, or primary/secondary muscle
visibility.

Usage:
    /home/ricki28/tools/blender-4.0.2-portable/blender --background --python-exit-code 1 \
        --python tools/exercise_demos/export_demos.py -- \
        --out-dir assets/exercise_demos \
        --metrics tools/exercise_demos/gate_metrics.json
"""

import hashlib
import json
import math
import os
import sys
import time
import zlib

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

QUANT = 1000
N_KEYFRAMES = 11  # Smooth Catmull-Rom interpolation in Flutter at 60 fps

# Athletic editorial mannequin dimensions (meters, standing height ~1.78m)
DIMS = {
    "pelvis_h": 0.14,
    "spine_h": 0.19,
    "chest_h": 0.25,
    "neck_h": 0.08,
    "head_h": 0.20,
    "shoulder_half_w": 0.208,
    "hip_half_w": 0.105,
    "upper_arm": 0.30,
    "forearm": 0.265,
    "hand": 0.082,
    "thigh": 0.435,
    "shin": 0.42,
    "foot_len": 0.175,
}

# Limb bone capsule radii (proximal, distal) in meters
LIMB_RADII = {
    "uL": (0.060, 0.041),
    "fL": (0.042, 0.028),
    "uR": (0.060, 0.041),
    "fR": (0.042, 0.028),
    "tL": (0.086, 0.055),
    "sL": (0.054, 0.034),
    "tR": (0.086, 0.055),
    "sR": (0.054, 0.034),
}

# Torso elliptical cross-section stations along pelvis -> spine -> chest
# (s_norm, bone_name, y_local, cz_back_offset, rx_lateral, rz_depth)
TORSO_STATIONS = [
    (0.00, "pelvis",  0.005,  0.012, 0.158, 0.108),
    (0.15, "pelvis",  0.080,  0.013, 0.162, 0.112),
    (0.30, "spine",   0.030,  0.003, 0.146, 0.100),
    (0.46, "spine",   0.130, -0.004, 0.158, 0.106),
    (0.62, "chest",   0.040, -0.009, 0.190, 0.122),
    (0.78, "chest",   0.135, -0.014, 0.214, 0.130),
    (0.91, "chest",   0.210, -0.007, 0.200, 0.110),
    (1.00, "chest",   0.252,  0.000, 0.118, 0.072),
]

# Head elliptical stations along head bone (local +Y = up, -Z = front/face)
HEAD_STATIONS = [
    (0.005, -0.008, 0.046, 0.054),
    (0.040, -0.018, 0.064, 0.080),
    (0.098, -0.014, 0.077, 0.095),
    (0.154,  0.000, 0.079, 0.098),
    (0.196,  0.004, 0.058, 0.072),
    (0.212,  0.002, 0.024, 0.028),
]


def lerp(a, b, t):
    return a + (b - a) * t


def smoothstep(edge0, edge1, x):
    t = clamp((x - edge0) / max(1e-6, edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def wrap_pi(a):
    while a > math.pi:
        a -= math.tau
    while a < -math.pi:
        a += math.tau
    return a


def q_coord(v):
    return int(round(v * QUANT))


def q_depth(z_m):
    return int(round(z_m * 1000.0))


def build_armature():
    """Create the clean Blender 4.0.2 rig armature for 3D kinematic solving."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.resolution_x = 1000
    scene.render.resolution_y = 1000
    scene.render.pixel_aspect_x = 1.0
    scene.render.pixel_aspect_y = 1.0

    arm_data = bpy.data.armatures.new("GymDemoRig")
    arm_obj = bpy.data.objects.new("GymDemoRig", arm_data)
    scene.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm_data.edit_bones

    def add_bone(name, head, tail, parent=None):
        b = eb.new(name)
        b.head = Vector(head)
        b.tail = Vector(tail)
        if parent:
            b.parent = eb[parent]
        return b

    z_hip = 0.92
    z_waist = z_hip + DIMS["pelvis_h"]
    z_mid = z_waist + DIMS["spine_h"]
    z_sh = z_mid + DIMS["chest_h"]
    z_neck = z_sh + DIMS["neck_h"]
    z_head = z_neck + DIMS["head_h"]

    add_bone("pelvis", (0, 0, z_hip), (0, 0, z_waist))
    add_bone("spine", (0, 0, z_waist), (0, 0, z_mid), "pelvis")
    add_bone("chest", (0, 0, z_mid), (0, 0, z_sh), "spine")
    add_bone("neck", (0, 0, z_sh), (0, 0, z_neck), "chest")
    add_bone("head", (0, 0, z_neck), (0, 0, z_head), "neck")

    sw, hw = DIMS["shoulder_half_w"], DIMS["hip_half_w"]
    ua, fa, ha = DIMS["upper_arm"], DIMS["forearm"], DIMS["hand"]
    th, sh, fl = DIMS["thigh"], DIMS["shin"], DIMS["foot_len"]

    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sx, hx = sgn * sw, sgn * hw
        add_bone(f"upper_arm.{side}", (sx, 0, z_sh - 0.03), (sx, 0, z_sh - 0.03 - ua), "chest")
        add_bone(f"forearm.{side}", (sx, 0, z_sh - 0.03 - ua), (sx, 0, z_sh - 0.03 - ua - fa), f"upper_arm.{side}")
        add_bone(f"hand.{side}", (sx, 0, z_sh - 0.03 - ua - fa), (sx, 0, z_sh - 0.03 - ua - fa - ha), f"forearm.{side}")
        add_bone(f"thigh.{side}", (hx, 0, z_hip), (hx, 0, z_hip - th), "pelvis")
        add_bone(f"shin.{side}", (hx, 0, z_hip - th), (hx, 0, z_hip - th - sh), f"thigh.{side}")
        add_bone(f"foot.{side}", (hx, 0, z_hip - th - sh), (hx, fl, z_hip - th - sh), f"shin.{side}")

    bpy.ops.object.mode_set(mode="OBJECT")

    cam_data = bpy.data.cameras.new("DemoCam")
    cam_data.lens = 50.0
    cam_data.sensor_width = 36.0
    cam_data.sensor_fit = "HORIZONTAL"
    cam_obj = bpy.data.objects.new("DemoCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, arm_obj, cam_obj


def aim_camera(cam_obj, loc, target, lens=50.0):
    cam_obj.data.lens = lens
    cam_obj.location = Vector(loc)
    direction = Vector(target) - cam_obj.location
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    bpy.context.view_layer.update()


def solve_ik_3d(a: Vector, t: Vector, l1: float, l2: float, pole_dir: Vector):
    """Exact 3D analytical 2-bone IK returning (mid_joint, clamped_end, reach_deficit_m)."""
    ab = t - a
    raw_d = ab.length
    min_d = abs(l1 - l2) + 1e-4
    max_d = l1 + l2 - 1e-4
    reach_deficit = max(0.0, raw_d - max_d, min_d - raw_d)
    d = clamp(raw_d, min_d, max_d)
    fwd = ab.normalized() if raw_d > 1e-6 else Vector((0, 0, -1))
    proj = pole_dir - fwd * pole_dir.dot(fwd)
    if proj.length < 1e-5:
        fallback = Vector((0, 0, 1)) if abs(fwd.z) < 0.9 else Vector((1, 0, 0))
        proj = fallback.cross(fwd)
    up = proj.normalized()
    cos_a = clamp((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
    sin_a = math.sqrt(max(0.0, 1.0 - cos_a * cos_a))
    mid = a + fwd * (l1 * cos_a) + up * (l1 * sin_a)
    # Exact rigid end position reachable with l1 + l2
    end = a + fwd * d
    return mid, end, reach_deficit


def set_pose_bone_world(arm_obj, bone_name, head_world: Vector, tail_world: Vector,
                        z_hint_world: Vector):
    """Set exact Blender PoseBone world orientation and head/tail endpoints.

    Local frame convention:
    - +Y = head -> tail (bone axis)
    - +Z = z_hint orthogonalized to +Y (for torso: BACK; for limbs: FRONT)
    - +X = Y x Z (athlete's LEFT in neutral upright pose)
    """
    pb = arm_obj.pose.bones[bone_name]
    y_axis = (tail_world - head_world).normalized()
    z_vec = z_hint_world - y_axis * z_hint_world.dot(y_axis)
    if z_vec.length < 1e-5:
        fallback = Vector((0, 1, 0)) if abs(y_axis.y) < 0.9 else Vector((1, 0, 0))
        z_vec = fallback.cross(y_axis)
    z_axis = z_vec.normalized()
    x_axis = y_axis.cross(z_axis).normalized()
    z_axis = x_axis.cross(y_axis).normalized()

    mat = Matrix((
        (x_axis.x, y_axis.x, z_axis.x, head_world.x),
        (x_axis.y, y_axis.y, z_axis.y, head_world.y),
        (x_axis.z, y_axis.z, z_axis.z, head_world.z),
        (0.0,      0.0,      0.0,      1.0),
    ))
    pb.matrix = arm_obj.matrix_world.inverted() @ mat
    bpy.context.view_layer.update()


def bone_world_frame(arm_obj, bone_name):
    """Return (head_world, tail_world, x_axis, y_axis, z_axis, mat_world) from Blender."""
    pb = arm_obj.pose.bones[bone_name]
    m = arm_obj.matrix_world @ pb.matrix
    head = m.translation.copy()
    x_axis = Vector((m[0][0], m[1][0], m[2][0])).normalized()
    y_axis = Vector((m[0][1], m[1][1], m[2][1])).normalized()
    z_axis = Vector((m[0][2], m[1][2], m[2][2])).normalized()
    tail = head + y_axis * pb.bone.length
    return head, tail, x_axis, y_axis, z_axis, m


def project_pt(scene, cam_obj, world_pt: Vector):
    """Project 3D world point to Flutter screen space (x, y in [0,1], depth_m)."""
    co = world_to_camera_view(scene, cam_obj, world_pt)
    return float(co.x), float(1.0 - co.y), float(co.z)


def project_radius(scene, cam_obj, world_pt: Vector, r_world: float) -> float:
    """Exact perspective screen-space radius at world_pt."""
    cam_right = (cam_obj.matrix_world.to_3x3() @ Vector((1.0, 0.0, 0.0))).normalized()
    x0, y0, _ = project_pt(scene, cam_obj, world_pt)
    x1, y1, _ = project_pt(scene, cam_obj, world_pt + cam_right * r_world)
    return math.hypot(x1 - x0, y1 - y0)


def torso_station_world(arm_obj, s_norm):
    """Interpolate torso elliptical cross-section frame smoothly along pelvis->spine->chest.

    Returns (center_world, x_left, y_up, front_dir, rx, rz).
    """
    s_norm = clamp(s_norm, 0.0, 1.0)
    idx = 0
    for i in range(len(TORSO_STATIONS) - 1):
        if TORSO_STATIONS[i][0] <= s_norm <= TORSO_STATIONS[i + 1][0]:
            idx = i
            break
    s0, b0, y0, cz0, rx0, rz0 = TORSO_STATIONS[idx]
    s1, b1, y1, cz1, rx1, rz1 = TORSO_STATIONS[idx + 1]
    t = 0.0 if s1 == s0 else (s_norm - s0) / (s1 - s0)

    def eval_raw(bname, yloc, czloc):
        h, _, xa, ya, za, _ = bone_world_frame(arm_obj, bname)
        c = h + ya * yloc + za * czloc
        # For torso bones: +X = left, +Y = up, +Z = back -> front = -Z
        return c, xa, ya, -za

    c0, x0, u0, f0 = eval_raw(b0, y0, cz0)
    c1, x1, u1, f1 = eval_raw(b1, y1, cz1)

    c = c0.lerp(c1, t)
    u = u0.lerp(u1, t).normalized()
    f = f0.lerp(f1, t)
    f = (f - u * f.dot(u)).normalized()
    x = f.cross(u).normalized()  # front (+Y) x up (+Z) = (+1,0,0) = athlete LEFT
    rx = lerp(rx0, rx1, t)
    rz = lerp(rz0, rz1, t)
    return c, x, u, f, rx, rz


def project_torso_silhouette(scene, cam_obj, arm_obj):
    """Compute smooth 18-point closed 2D silhouette of the twisting 3D torso."""
    centers_2d = []
    ring_2d = []
    depths = []
    for s_norm, _, _, _, _, _ in TORSO_STATIONS:
        c, x_dir, _, f_dir, rx, rz = torso_station_world(arm_obj, s_norm)
        cx, cy, cz = project_pt(scene, cam_obj, c)
        centers_2d.append((cx, cy))
        depths.append(cz)
        pts = []
        for k in range(32):
            ang = math.tau * k / 32.0
            wp = c + x_dir * (rx * math.cos(ang)) + f_dir * (rz * math.sin(ang))
            px, py, _ = project_pt(scene, cam_obj, wp)
            pts.append((px, py))
        ring_2d.append(pts)

    n = len(TORSO_STATIONS)
    left_pts = []
    right_pts = []
    for i in range(n):
        p_prev = centers_2d[max(0, i - 1)]
        p_next = centers_2d[min(n - 1, i + 1)]
        tx = p_next[0] - p_prev[0]
        ty = p_next[1] - p_prev[1]
        tlen = math.hypot(tx, ty)
        if tlen < 1e-6:
            tx, ty = 0.0, -1.0
        else:
            tx, ty = tx / tlen, ty / tlen
        nx, ny = -ty, tx
        cx, cy = centers_2d[i]
        best_l = min(ring_2d[i], key=lambda p: (p[0] - cx) * nx + (p[1] - cy) * ny)
        best_r = max(ring_2d[i], key=lambda p: (p[0] - cx) * nx + (p[1] - cy) * ny)
        left_pts.append(best_l)
        right_pts.append(best_r)

    c0, _, u0, _, _, _ = torso_station_world(arm_obj, 0.0)
    b_cap_x, b_cap_y, _ = project_pt(scene, cam_obj, c0 - u0 * 0.018)
    c_top, _, u_top, _, _, _ = torso_station_world(arm_obj, 1.0)
    t_cap_x, t_cap_y, _ = project_pt(scene, cam_obj, c_top + u_top * 0.016)

    contour = [(b_cap_x, b_cap_y)] + left_pts + [(t_cap_x, t_cap_y)] + list(reversed(right_pts))
    avg_z = sum(depths[1:6]) / 5.0
    flat = []
    for px, py in contour:
        flat.extend((q_coord(px), q_coord(py)))
    return q_depth(avg_z), flat


def project_head_silhouette(scene, cam_obj, arm_obj):
    """Compute smooth 12-point radial silhouette of the sculpted 3D head."""
    h, _, xa, ya, za, _ = bone_world_frame(arm_obj, "head")
    f_dir = -za
    head_c = h + ya * 0.105
    cx, cy, cz = project_pt(scene, cam_obj, head_c)
    tx, ty, _ = project_pt(scene, cam_obj, head_c + ya * 0.10)
    base_ang = math.atan2(ty - cy, tx - cx)

    cloud = []
    for yloc, czloc, rx, rz in HEAD_STATIONS:
        sc = h + ya * yloc + za * czloc
        for k in range(20):
            ang = math.tau * k / 20.0
            wp = sc + xa * (rx * math.cos(ang)) + f_dir * (rz * math.sin(ang))
            px, py, _ = project_pt(scene, cam_obj, wp)
            cloud.append((px, py))
    for y_end in (-0.008, 0.218):
        px, py, _ = project_pt(scene, cam_obj, h + ya * y_end)
        cloud.append((px, py))

    n_rays = 12
    pts = []
    for i in range(n_rays):
        ang = base_ang + math.tau * i / n_rays
        dx, dy = math.cos(ang), math.sin(ang)
        best = max(cloud, key=lambda p: (p[0] - cx) * dx + (p[1] - cy) * dy)
        proj_d = (best[0] - cx) * dx + (best[1] - cy) * dy
        pts.append((cx + dx * proj_d, cy + dy * proj_d))

    flat = []
    for px, py in pts:
        flat.extend((q_coord(px), q_coord(py)))
    return q_depth(cz), flat


# ---- 3D PARAMETRIC ANATOMICAL MUSCLE PATCH DEFINITIONS (ALL 16 TAXONOMY SLUGS) ----

def _mirror_torso_ring(ring):
    return [(s, wrap_pi(-phi)) for (s, phi) in reversed(ring)]


_PEC_L = [
    (0.56, 0.06), (0.55, 0.50), (0.63, 0.96), (0.77, 1.08),
    (0.89, 0.90), (0.93, 0.48), (0.89, 0.08), (0.72, 0.05),
]
_OBLIQUE_L = [
    (0.18, 0.46), (0.17, 1.06), (0.26, 1.56), (0.44, 1.62),
    (0.59, 1.40), (0.61, 0.88), (0.51, 0.46), (0.34, 0.44),
]
_LAT_L = [
    (0.34, 2.86), (0.38, 2.26), (0.52, 1.64), (0.72, 1.52),
    (0.84, 1.94), (0.81, 2.66), (0.66, 2.98), (0.48, 2.94),
]
_LOWER_BACK_L = [
    (0.19, 3.00), (0.21, 2.48), (0.34, 2.34), (0.50, 2.40),
    (0.56, 2.74), (0.53, 3.06), (0.38, 3.08), (0.26, 3.06),
]
_GLUTE_L = [
    (0.01, 2.96), (0.01, 2.18), (0.09, 1.74), (0.20, 1.88),
    (0.26, 2.38), (0.24, 3.02), (0.14, 3.08), (0.05, 3.04),
]
_ABS_CENTER = [
    (0.19, -0.38), (0.18, 0.00), (0.19, 0.38), (0.38, 0.42),
    (0.56, 0.36), (0.58, 0.00), (0.56, -0.36), (0.38, -0.42),
]
_TRAPS_CENTER = [
    (0.65, 3.14), (0.78, 2.52), (0.90, 2.08), (0.99, 2.62),
    (1.00, 3.14), (0.99, -2.62), (0.90, -2.08), (0.78, -2.52),
]

TORSO_MUSCLE_SPECS = [
    ("chest_L", "chest", _PEC_L),
    ("chest_R", "chest", _mirror_torso_ring(_PEC_L)),
    ("abs_C", "abs", _ABS_CENTER),
    ("obliques_L", "obliques", _OBLIQUE_L),
    ("obliques_R", "obliques", _mirror_torso_ring(_OBLIQUE_L)),
    ("lats_L", "lats", _LAT_L),
    ("lats_R", "lats", _mirror_torso_ring(_LAT_L)),
    ("traps_C", "traps", _TRAPS_CENTER),
    ("lower-back_L", "lower-back", _LOWER_BACK_L),
    ("lower-back_R", "lower-back", _mirror_torso_ring(_LOWER_BACK_L)),
    ("glutes_L", "glutes", _GLUTE_L),
    ("glutes_R", "glutes", _mirror_torso_ring(_GLUTE_L)),
]

# Limb muscle specs: (muscle_slug, limb_prefix, bone_prefix, t_center, t_rad, phi_center_L, phi_rad)
# Delts span right over the proximal shoulder dome (t_min = -0.16..+0.26) so they read as
# sculpted anatomical shoulder caps rather than detached mid-arm ovals!
LIMB_MUSCLE_SPECS = [
    ("front-delts", "u", "upper_arm", 0.08, 0.24,  0.34, 1.32),
    ("side-delts",  "u", "upper_arm", 0.08, 0.23,  1.52, 1.05),
    ("rear-delts",  "u", "upper_arm", 0.08, 0.23,  2.58, 1.05),
    ("biceps",      "u", "upper_arm", 0.50, 0.30, -0.18, 0.96),
    ("triceps",     "u", "upper_arm", 0.54, 0.30,  3.14, 1.20),
    ("forearms",    "f", "forearm",   0.36, 0.28,  0.45, 0.82),
    ("quads",       "t", "thigh",     0.48, 0.35,  0.00, 0.92),
    ("hamstrings",  "t", "thigh",     0.48, 0.36,  3.14, 0.98),
    ("calves",      "s", "shin",      0.38, 0.27,  3.14, 0.92),
]


def project_torso_muscle(scene, cam_obj, arm_obj, ring_sp):
    """Project a parametric torso muscle patch with 3D horizon clamping & smooth visibility."""
    cam_pos = cam_obj.location
    pts_2d = []
    depths = []
    vis_scores = []

    for s_norm, phi in ring_sp:
        c, x_dir, _, f_dir, rx, rz = torso_station_world(arm_obj, s_norm)
        v_dir = cam_pos - c
        v_x = v_dir.dot(x_dir)
        v_f = v_dir.dot(f_dir)
        phi_cam = math.atan2(v_x, v_f)
        dphi = wrap_pi(phi - phi_cam)
        vis_scores.append(math.cos(dphi))

        dphi_clamped = clamp(dphi, -1.44, 1.44)
        phi_eff = phi_cam + dphi_clamped

        wp = c + x_dir * (rx * 0.945 * math.sin(phi_eff)) + f_dir * (rz * 0.945 * math.cos(phi_eff))
        px, py, pz = project_pt(scene, cam_obj, wp)
        pts_2d.append((px, py))
        depths.append(pz)

    max_cos = max(vis_scores)
    mean_cos = sum(vis_scores) / len(vis_scores)
    raw_vis = clamp((mean_cos + 0.16) / 0.42, 0.0, 1.0)
    if max_cos < 0.10:
        raw_vis = 0.0

    area = 0.0
    n = len(pts_2d)
    for i in range(n):
        x0, y0 = pts_2d[i]
        x1, y1 = pts_2d[(i + 1) % n]
        area += x0 * y1 - x1 * y0
    area = abs(area) * 0.5
    if area < 0.00014:
        raw_vis = 0.0

    vis_int = int(round(raw_vis * 100))
    avg_z = sum(depths) / len(depths)
    flat = []
    for px, py in pts_2d:
        flat.extend((q_coord(px), q_coord(py)))
    return vis_int, q_depth(avg_z), flat, area


def project_limb_muscle(scene, cam_obj, arm_obj, bone_name, r1, r2, t_c, t_r, phi_c, phi_r):
    """Project an 8-point parametric limb muscle patch with 3D dome wrapping & horizon clamping."""
    cam_pos = cam_obj.location
    h, tail, xa, ya, za, _ = bone_world_frame(arm_obj, bone_name)
    bone_len = (tail - h).length
    f_dir = za
    x_dir = xa

    pts_2d = []
    depths = []
    vis_scores = []
    n = 8
    for i in range(n):
        a = math.tau * i / n
        t_val = clamp(t_c + t_r * math.sin(a), -0.17, 1.0)
        phi = wrap_pi(phi_c + phi_r * math.cos(a))
        c = h + ya * (t_val * bone_len)
        # Taper cleanly over the proximal hemispherical cap when t_val < 0 (shoulder dome!)
        if t_val < 0.0:
            cap_frac = clamp(abs(t_val * bone_len) / max(r1, 1e-4), 0.0, 0.94)
            rad = r1 * math.sqrt(max(0.05, 1.0 - cap_frac * cap_frac)) * 0.94
        else:
            rad = lerp(r1, r2, clamp(t_val, 0.0, 1.0)) * 0.94

        v_dir = cam_pos - c
        phi_cam = math.atan2(v_dir.dot(x_dir), v_dir.dot(f_dir))
        dphi = wrap_pi(phi - phi_cam)
        vis_scores.append(math.cos(dphi))

        dphi_clamped = clamp(dphi, -1.42, 1.42)
        phi_eff = phi_cam + dphi_clamped

        wp = c + x_dir * (rad * math.sin(phi_eff)) + f_dir * (rad * math.cos(phi_eff))
        px, py, pz = project_pt(scene, cam_obj, wp)
        pts_2d.append((px, py))
        depths.append(pz)

    max_cos = max(vis_scores)
    mean_cos = sum(vis_scores) / len(vis_scores)
    eff_cos = 0.45 * mean_cos + 0.55 * max_cos
    raw_vis = clamp((eff_cos - 0.14) / 0.38, 0.0, 1.0)
    if max_cos < 0.22:
        raw_vis = 0.0

    area = 0.0
    for i in range(n):
        x0, y0 = pts_2d[i]
        x1, y1 = pts_2d[(i + 1) % n]
        area += x0 * y1 - x1 * y0
    area = abs(area) * 0.5
    if area < 0.00008:
        raw_vis = 0.0

    vis_int = int(round(raw_vis * 100))
    avg_z = sum(depths) / len(depths)
    flat = []
    for px, py in pts_2d:
        flat.extend((q_coord(px), q_coord(py)))
    return vis_int, q_depth(avg_z), flat, area


# ---- 3D PROJECTION HELPERS FOR PROPS ----

def project_oriented_disc(scene, cam_obj, center: Vector, axis_normal: Vector, radius: float):
    """Project a 3D circular disc (barbell plate / dumbbell endcap) to a 2D ellipse."""
    n = axis_normal.normalized()
    ref = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))
    u = n.cross(ref).normalized()
    v = n.cross(u).normalized()

    cx, cy, cz = project_pt(scene, cam_obj, center)
    pts = []
    for k in range(24):
        ang = math.tau * k / 24.0
        wp = center + (u * math.cos(ang) + v * math.sin(ang)) * radius
        px, py, _ = project_pt(scene, cam_obj, wp)
        pts.append((px - cx, py - cy))

    sxx = sum(x * x for x, _ in pts) / len(pts)
    syy = sum(y * y for _, y in pts) / len(pts)
    sxy = sum(x * y for x, y in pts) / len(pts)
    tr = sxx + syy
    disc = math.sqrt(max(0.0, (sxx - syy) ** 2 + 4.0 * sxy * sxy))
    lam1 = max(1e-9, 0.5 * (tr + disc))
    lam2 = max(1e-9, 0.5 * (tr - disc))
    rx = math.sqrt(2.0 * lam1)
    ry = math.sqrt(2.0 * lam2)
    ang = 0.5 * math.atan2(2.0 * sxy, sxx - syy)
    ang_deg10 = int(round(math.degrees(ang) * 10))
    return [q_coord(cx), q_coord(cy), q_coord(rx), q_coord(ry), ang_deg10, q_depth(cz)]


def project_barbell_props(scene, cam_obj, bar_center: Vector, bar_axis: Vector,
                          half_len=0.86, plate_offset=0.66, plate_r=0.205):
    ax = bar_axis.normalized()
    p0 = bar_center - ax * half_len
    p1 = bar_center + ax * half_len
    x0, y0, z0 = project_pt(scene, cam_obj, p0)
    x1, y1, z1 = project_pt(scene, cam_obj, p1)
    w_bar = project_radius(scene, cam_obj, bar_center, 0.017) * 2.0

    pl_l = project_oriented_disc(scene, cam_obj, bar_center + ax * plate_offset, ax, plate_r)
    pl_r = project_oriented_disc(scene, cam_obj, bar_center - ax * plate_offset, ax, plate_r)
    return [
        {"t": "bar", "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w_bar), q_depth((z0 + z1) * 0.5)]},
        {"t": "plate", "d": pl_l},
        {"t": "plate", "d": pl_r},
    ]


def project_dumbbell_prop(scene, cam_obj, wrist: Vector, grip_axis: Vector,
                          half_len=0.125, plate_r=0.062):
    ax = grip_axis.normalized()
    p0 = wrist - ax * half_len
    p1 = wrist + ax * half_len
    x0, y0, z0 = project_pt(scene, cam_obj, p0)
    x1, y1, z1 = project_pt(scene, cam_obj, p1)
    e0 = project_oriented_disc(scene, cam_obj, p0, ax, plate_r)
    e1 = project_oriented_disc(scene, cam_obj, p1, ax, plate_r)
    return {
        "t": "db",
        "d": [
            q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_depth((z0 + z1) * 0.5),
            e0[2], e0[3], e0[4], e0[5],
            e1[2], e1[3], e1[4], e1[5],
        ],
    }


def project_cable_prop(scene, cam_obj, pulley_world: Vector, handle_world: Vector,
                       pulley_depth_bias=0.72, split_segments=False):
    """Project a taut 3D cable line (single or 2-segment depth-sorted) + D-handle stirrup.

    Splitting into 2 segments (`pulley -> mid` behind shoulder, `mid -> handle` in front)
    ensures high-pulley crossover cables pass cleanly behind the torso while visibly
    connecting right into the crossed hands at peak squeeze.
    """
    px, py, pz = project_pt(scene, cam_obj, pulley_world)
    hx, hy, hz = project_pt(scene, cam_obj, handle_world)
    if split_segments:
        mid_world = pulley_world.lerp(handle_world, 0.58)
        mx, my, mz = project_pt(scene, cam_obj, mid_world)
        z_upper = pz * 0.72 + mz * 0.28
        z_lower = hz - 0.025  # Emerges cleanly in front to meet the D-handle at the hand!
        return [
            {"t": "cable", "d": [q_coord(px), q_coord(py), q_coord(mx), q_coord(my), q_depth(z_upper)]},
            {"t": "cable", "d": [q_coord(mx), q_coord(my), q_coord(hx), q_coord(hy), q_depth(z_lower)]},
            {"t": "handle", "d": [q_coord(hx), q_coord(hy), q_coord(px), q_coord(py), q_depth(hz - 0.03)]},
        ]
    z_cable = pz * pulley_depth_bias + hz * (1.0 - pulley_depth_bias)
    return [
        {"t": "cable", "d": [q_coord(px), q_coord(py), q_coord(hx), q_coord(hy), q_depth(z_cable)]},
        {"t": "handle", "d": [q_coord(hx), q_coord(hy), q_coord(px), q_coord(py), q_depth(hz - 0.015)]},
    ]


# ============================================================================
# 3D BIOMECHANICAL POSE SOLVERS (PARAMETRIC TEMPLATES READY FOR 103 LIFTS)
# ============================================================================

def _pose_standing_spine(arm_obj, pelvis_pos: Vector, lean_rad: float,
                         pelvis_yaw: float, spine_yaw: float, chest_yaw: float,
                         head_yaw: float, head_pitch: float = 0.0):
    """Pose a twisting, smoothly articulated 3D spine from pelvis to head.

    Yaw sign convention (right-handed around +Z):
    - yaw = 0 -> front faces +Y (straight ahead)
    - yaw > 0 -> front rotates toward +X (athlete LEFT): front = (+sin(yaw), +cos(yaw))
    - yaw < 0 -> front rotates toward -X (athlete RIGHT): front = (-sin(|yaw|), +cos(yaw))
    Since torso local +Z is BACK (= -front), back = (-sin(yaw)*cos(lean), -cos(yaw)*cos(lean), sin(lean)).
    """
    def yaw_back(yaw, lean):
        cy, sy = math.cos(yaw), math.sin(yaw)
        cl, sl = math.cos(lean), math.sin(lean)
        return Vector((-sy * cl, -cy * cl, sl)).normalized()

    up_dir = Vector((0.0, math.sin(lean_rad), math.cos(lean_rad))).normalized()
    waist = pelvis_pos + up_dir * DIMS["pelvis_h"]
    mid = waist + up_dir * DIMS["spine_h"]
    sh_c = mid + up_dir * DIMS["chest_h"]
    neck_t = sh_c + up_dir * DIMS["neck_h"]
    head_up = Vector((0.0, math.sin(lean_rad + head_pitch), math.cos(lean_rad + head_pitch))).normalized()
    head_t = neck_t + head_up * DIMS["head_h"]

    set_pose_bone_world(arm_obj, "pelvis", pelvis_pos, waist, yaw_back(pelvis_yaw, lean_rad))
    set_pose_bone_world(arm_obj, "spine", waist, mid, yaw_back(spine_yaw, lean_rad))
    set_pose_bone_world(arm_obj, "chest", mid, sh_c, yaw_back(chest_yaw, lean_rad))
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, yaw_back(lerp(chest_yaw, head_yaw, 0.5), lean_rad))
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, yaw_back(head_yaw, lean_rad + head_pitch))
    return sh_c


def pose_arnold_dumbbell_press(scene, cam_obj, arm_obj, p):
    """Template T01 (Overhead Press / Arnold): full 180 deg wrist/DB rotation + overhead press."""
    lean = math.radians(lerp(2.0, -3.0, p))
    pelvis_pos = Vector((0.0, 0.0, 0.895))
    _pose_standing_spine(arm_obj, pelvis_pos, lean, 0.0, 0.0, 0.0, 0.0, math.radians(lerp(-2.0, 3.0, p)))

    reach_checks = []
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        ankle = Vector((sgn * 0.165, 0.0, 0.060))
        knee, ankle_solved, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.12, 1.0, 0.05)))
        reach_checks.append((f"leg.{side}", def_m))
        toe = ankle_solved + Vector((sgn * 0.04, DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((sgn * 0.15, 1.0, 0.0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_solved, Vector((sgn * 0.15, 1.0, 0.0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_solved, toe, Vector((0, 0, 1)))

    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032

    open_t = math.sin(min(1.0, p / 0.64) * math.pi * 0.5)
    press_smooth = smoothstep(0.16, 1.0, p)

    props = []
    guide_pts = []
    contacts = []

    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])

        # KF0: Two clearly separated dumbbells below chin/clavicle height so head & both front delts are unobstructed!
        # KF5: Elbows sweep out in the anatomical scapular plane (~20 deg forward of torso) while rotating to 90 deg neutral.
        # KF10: Overhead lockout within comfortable reach (<0.54m from shoulder), palms facing forward (180 deg).
        wx = sgn * (0.215 + 0.205 * math.sin(p * math.pi * 0.84) + 0.015 * press_smooth)
        wy = lerp(0.265, 0.045, open_t) + 0.055 * math.sin(p * math.pi)
        wz = lerp(1.375, 1.965, 0.20 * open_t + 0.80 * press_smooth)
        wrist_target = Vector((wx, wy, wz))

        pole = Vector((
            sgn * lerp(0.26, 0.92, open_t),
            lerp(0.84, 0.28, open_t),
            lerp(-0.54, -0.32, press_smooth),
        )).normalized()
        elbow, wrist_solved, def_m = solve_ik_3d(sh, wrist_target, DIMS["upper_arm"], DIMS["forearm"], pole)
        reach_checks.append((f"arm.{side}", def_m))

        ua_front = Vector((
            sgn * lerp(0.18, 0.46, open_t),
            lerp(0.86, 0.38, open_t),
            lerp(0.46, 0.76, open_t),
        )).normalized()
        fa_front = Vector((sgn * lerp(-0.30, 0.20, open_t), 0.92, 0.20)).normalized()

        # Full 180-degree rotation: 0 deg (palms facing body, shafts medial-lateral)
        # -> 90 deg (neutral mid-rotation, shafts front-to-back) -> 180 deg (palms forward overhead!)
        rot_ang = lerp(math.radians(0.0), math.radians(180.0), open_t)
        grip_axis = Vector((
            sgn * math.cos(rot_ang),
            math.sin(rot_ang) * 0.98,
            0.10 * math.sin(p * math.pi),
        )).normalized()

        hand_tip = wrist_solved + (wrist_solved - elbow).normalized() * DIMS["hand"]
        set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, ua_front)
        set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist_solved, fa_front)
        set_pose_bone_world(arm_obj, f"hand.{side}", wrist_solved, hand_tip, fa_front)

        # Dumbbell sits rigidly on the target grip center (QA verifies solved forearm tail == grip center!)
        props.append(project_dumbbell_prop(scene, cam_obj, wrist_target, grip_axis, half_len=0.122, plate_r=0.060))
        guide_pts.append(wrist_target.copy())
        contacts.append((f"forearm.{side}", wrist_target))

    return props, guide_pts, contacts, reach_checks, {}


def pose_cable_crossover(scene, cam_obj, arm_obj, p):
    """Template T03 (Fly / Cable Crossover): distinct split stance, wide-to-crossed 3D sweep."""
    lean = math.radians(lerp(13.0, 18.0, p))
    pelvis_pos = Vector((0.0, 0.02 + 0.03 * p, 0.825))
    _pose_standing_spine(arm_obj, pelvis_pos, lean, math.radians(-4.0), math.radians(-4.0), math.radians(-4.0), math.radians(-2.0), math.radians(-8.0))

    reach_checks = []
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    # Mirrored split stance (R forward +Y, L trailing -Y) runs PERPENDICULAR to the front-left
    # 3/4 camera (+X, +Y) -> ~56 cm horizontal screen separation so both legs read unmistakably!
    stance = {
        "R": (Vector((-0.17, 0.30, 0.060)), Vector((-0.12, 1.0, 0.18))),
        "L": (Vector((0.18, -0.26, 0.060)), Vector((0.10, 1.0, 0.05))),
    }
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        ankle, k_pole = stance[side]
        knee, ankle_solved, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], k_pole)
        reach_checks.append((f"leg.{side}", def_m))
        toe = ankle_solved + Vector((sgn * 0.02, DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_solved, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_solved, toe, Vector((0, 0, 1)))

    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032

    pulleys = {
        "L": Vector((1.16, -0.38, 2.04)),
        "R": Vector((-1.16, -0.38, 2.04)),
    }

    props = []
    guide_pts = []
    contacts = []
    max_arm_reach = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.945

    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])

        # Smooth cross-over ramp across p in [0.65..1.0] (zero discontinuous jump at KF8->KF9!)
        cross_x = -sgn * 0.036 * smoothstep(0.65, 1.0, p)
        wx = lerp(sgn * 0.67, cross_x, p)
        wy = lerp(0.02, 0.44, math.sin(p * math.pi * 0.62)) + (0.024 if side == "L" else -0.012) * p
        wz = lerp(1.56, 0.99, p) + (0.016 if side == "L" else -0.016) * p
        wrist_target = Vector((wx, wy, wz))

        # Keep handle strictly within anatomical arm reach from shoulder
        delta = wrist_target - sh
        if delta.length > max_arm_reach:
            wrist_target = sh + delta.normalized() * max_arm_reach

        pole = Vector((sgn * 0.90, -0.28, lerp(0.32, 0.45, p))).normalized()
        elbow, wrist_solved, def_m = solve_ik_3d(sh, wrist_target, DIMS["upper_arm"], DIMS["forearm"], pole)
        reach_checks.append((f"arm.{side}", def_m))

        hand_tip = wrist_solved + (wrist_solved - elbow).normalized() * DIMS["hand"]
        set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, Vector((0, 1.0, 0.25)))
        set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist_solved, Vector((0, 1.0, 0.1)))
        set_pose_bone_world(arm_obj, f"hand.{side}", wrist_solved, hand_tip, Vector((0, 1.0, 0.0)))

        # Two-segment 3D depth-sorted cable: upper segment behind shoulder, lower segment visibly reaching hand!
        props.extend(project_cable_prop(scene, cam_obj, pulleys[side], wrist_target, split_segments=True))
        guide_pts.append(wrist_target.copy())
        contacts.append((f"forearm.{side}", wrist_target))

    return props, guide_pts, contacts, reach_checks, {}


def pose_wood_chop(scene, cam_obj, arm_obj, p):
    """Template T11 (Rotational Core / Wood Chop): true 126 deg torso twist facing pulley -> opposite hip."""
    # Yaw convention: negative yaw faces athlete RIGHT (-X, high pulley); positive yaw faces athlete LEFT (+X, finish)
    pelvis_yaw = math.radians(lerp(-24.0, 24.0, p))
    spine_yaw = math.radians(lerp(-46.0, 42.0, p))
    chest_yaw = math.radians(lerp(-68.0, 58.0, p))
    head_yaw = math.radians(lerp(-54.0, 46.0, p))
    lean = math.radians(lerp(4.0, 10.0, p))

    shift_x = lerp(-0.07, 0.09, p)
    pelvis_z = lerp(0.855, 0.825, p)
    pelvis_pos = Vector((shift_x, 0.0, pelvis_z))
    _pose_standing_spine(arm_obj, pelvis_pos, lean, pelvis_yaw, spine_yaw, chest_yaw, head_yaw, math.radians(lerp(8.0, -12.0, p)))

    reach_checks = []
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        ankle = Vector((sgn * 0.255, 0.02 if side == "L" else -0.02, 0.060))
        knee_yaw = math.radians(lerp(-18.0, 30.0, p)) if side == "R" else math.radians(lerp(-10.0, 18.0, p))
        k_pole = Vector((math.sin(knee_yaw) + sgn * 0.16, math.cos(knee_yaw), 0.10)).normalized()
        knee, ankle_solved, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], k_pole)
        reach_checks.append((f"leg.{side}", def_m))
        foot_yaw = math.radians(lerp(-16.0, 36.0, p)) if side == "R" else math.radians(16.0)
        toe = ankle_solved + Vector((math.sin(foot_yaw) * DIMS["foot_len"], math.cos(foot_yaw) * DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((math.sin(knee_yaw), math.cos(knee_yaw), 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_solved, Vector((math.sin(knee_yaw), math.cos(knee_yaw), 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_solved, toe, Vector((0, 0, 1)))

    _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032
    sh_L = sh_base + ch_x * DIMS["shoulder_half_w"]
    sh_R = sh_base - ch_x * DIMS["shoulder_half_w"]
    chest_front = -ch_z  # Points toward -X at KF0 and +X at KF10!

    pulley_world = Vector((-1.02, -0.08, 2.04))

    # Handle starts high in front of rotated chest toward -X pulley and chops down-across outside +X hip
    arc_yaw = math.radians(lerp(-64.0, 62.0, p))
    reach_r = 0.49
    h_cx = shift_x + reach_r * math.sin(arc_yaw)
    h_cy = 0.08 + reach_r * math.cos(arc_yaw)
    h_cz = lerp(1.70, 0.90, p)
    handle = Vector((h_cx, h_cy, h_cz))

    # Iteratively project handle inside intersection of BOTH arms' comfortable reach spheres!
    max_reach = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.93
    for _ in range(4):
        for sh_pt in (sh_L, sh_R):
            delta = handle - sh_pt
            if delta.length > max_reach:
                handle = sh_pt + delta.normalized() * max_reach

    grip_dir = (pulley_world - handle).normalized()
    # Two-hand stacked grip on single D-handle bar (+/-1.4 cm along handle axis)
    grip_ortho = grip_dir.cross(Vector((0, 0, 1)))
    if grip_ortho.length < 1e-4:
        grip_ortho = Vector((1, 0, 0))
    grip_ortho.normalize()
    wrists_target = {
        "L": handle + grip_ortho * 0.014 + Vector((0, 0, 0.010)),
        "R": handle - grip_ortho * 0.014 - Vector((0, 0, 0.010)),
    }

    contacts = []
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_L if side == "L" else sh_R
        w_t = wrists_target[side]
        pole = (ch_x * (sgn * 0.60) + chest_front * 0.25 + Vector((0, 0, -0.75))).normalized()
        elbow, w_s, def_m = solve_ik_3d(sh, w_t, DIMS["upper_arm"], DIMS["forearm"], pole)
        reach_checks.append((f"arm.{side}", def_m))
        hand_tip = w_s + grip_dir * (DIMS["hand"] * 0.72)
        front_hint = (chest_front + Vector((0, 0, 0.22))).normalized()
        set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, front_hint)
        set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, w_s, front_hint)
        set_pose_bone_world(arm_obj, f"hand.{side}", w_s, hand_tip, front_hint)
        # QA measures solved forearm tail directly against un-reclamped D-handle grip point!
        contacts.append((f"forearm.{side}", wrists_target[side]))

    props = project_cable_prop(scene, cam_obj, pulley_world, handle, pulley_depth_bias=0.68)
    extra_qa = {
        "chest_front_x": float(chest_front.x),
        "handle_x": float(handle.x),
    }
    return props, [handle.copy()], contacts, reach_checks, extra_qa


def pose_bench_press(scene, cam_obj, arm_obj, p):
    """Template T02 (Horizontal Push / Bench Press): elevated 3/4 view, unobstructed chest & head!"""
    z_pad = 0.44
    arch = 0.028 * p

    pelvis_h = Vector((0.0, 0.24, z_pad + 0.105))
    waist_pt = pelvis_h + Vector((0.0, -DIMS["pelvis_h"], 0.016 + arch * 0.5))
    mid_pt = waist_pt + Vector((0.0, -DIMS["spine_h"], 0.016 + arch * 0.5))
    sh_c = mid_pt + Vector((0.0, -DIMS["chest_h"], -0.020 - arch * 0.8))
    neck_t = sh_c + Vector((0.0, -DIMS["neck_h"], -0.010))
    head_t = neck_t + Vector((0.0, -DIMS["head_h"], -0.008))

    back_down = Vector((0.0, 0.0, -1.0))
    set_pose_bone_world(arm_obj, "pelvis", pelvis_h, waist_pt, back_down)
    set_pose_bone_world(arm_obj, "spine", waist_pt, mid_pt, back_down)
    set_pose_bone_world(arm_obj, "chest", mid_pt, sh_c, back_down)
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, back_down)
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, back_down)

    reach_checks = []
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = Vector((sgn * DIMS["hip_half_w"], 0.24, z_pad + 0.09))
        ankle = Vector((sgn * 0.165, 0.58, 0.058))
        knee, ankle_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.15, 0.65, 0.90)))
        reach_checks.append((f"leg.{side}", def_m))
        toe = ankle_s + Vector((sgn * 0.02, DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 0, 1)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_s, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_s, toe, Vector((0, 0, 1)))

    # Smooth J-curve bar path (top over shoulders -> bottom kissing lower chest)
    bar_y = lerp(-0.28, -0.15, p) + 0.018 * math.sin(p * math.pi)
    bar_z = lerp(1.09, 0.745, p)
    bar_center = Vector((0.0, bar_y, bar_z))

    grip_x = 0.34
    contacts = []
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = Vector((sgn * DIMS["shoulder_half_w"], sh_c.y + 0.03, z_pad + 0.130))
        grip_pt = Vector((sgn * grip_x, bar_y, bar_z))
        pole = Vector((sgn * 0.72, 0.50, -0.82)).normalized()
        elbow, wrist_s, def_m = solve_ik_3d(sh, grip_pt, DIMS["upper_arm"], DIMS["forearm"], pole)
        reach_checks.append((f"arm.{side}", def_m))
        hand_tip = wrist_s + Vector((0, 0, DIMS["hand"]))
        # Natural supine pressing roll so front-delts AND triceps remain visible from elevated 3/4!
        ua_front = Vector((-sgn * 0.25, -0.55, 0.80)).normalized()
        set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, ua_front)
        set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist_s, Vector((0, -0.25, 1.0)))
        set_pose_bone_world(arm_obj, f"hand.{side}", wrist_s, hand_tip, Vector((0, 1, 0)))
        contacts.append((f"forearm.{side}", grip_pt))

    props = project_barbell_props(scene, cam_obj, bar_center, Vector((1, 0, 0)))
    return props, [bar_center.copy()], contacts, reach_checks, {}


def pose_pullups(scene, cam_obj, arm_obj, p):
    """Template T04 (Vertical Pull / Pullups): true dead-hang reach (0mm gap) -> chest-to-bar peak!"""
    bar_z = 2.30
    grip_x = 0.335
    # Start shoulder at 1.795 so dead-hang dist(sh, bar) = 0.552m < 0.565m (ZERO reach shortfall!).
    # Peak shoulder reaches 2.305 with mild thoracic arch so upper chest meets bar_z=2.30!
    sh_z = lerp(1.795, 2.305, p)
    lean_y = lerp(0.0, -0.09, p)
    hip_z = sh_z - (DIMS["pelvis_h"] + DIMS["spine_h"] + DIMS["chest_h"])
    hip_y = lerp(0.02, 0.09, p)

    pelvis_h = Vector((0.0, hip_y, hip_z))
    waist_pt = Vector((0.0, lerp(hip_y, lean_y, 0.25), hip_z + DIMS["pelvis_h"]))
    mid_pt = Vector((0.0, lerp(hip_y, lean_y, 0.58), hip_z + DIMS["pelvis_h"] + DIMS["spine_h"]))
    sh_c = Vector((0.0, lean_y, sh_z))
    neck_t = Vector((0.0, lean_y - 0.015, sh_z + DIMS["neck_h"]))
    head_t = Vector((0.0, lean_y - 0.020, sh_z + DIMS["neck_h"] + DIMS["head_h"]))

    back_dir = Vector((0.0, -1.0, 0.0))
    set_pose_bone_world(arm_obj, "pelvis", pelvis_h, waist_pt, back_dir)
    set_pose_bone_world(arm_obj, "spine", waist_pt, mid_pt, back_dir)
    set_pose_bone_world(arm_obj, "chest", mid_pt, sh_c, back_dir)
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, back_dir)
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, back_dir)

    reach_checks = []
    knee_fwd_ang = math.radians(lerp(12.0, 26.0, p))
    shin_back_ang = math.radians(lerp(36.0, 62.0, p))
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = Vector((sgn * DIMS["hip_half_w"], hip_y, hip_z + 0.01))
        knee = hip + Vector((sgn * 0.015, DIMS["thigh"] * math.sin(knee_fwd_ang), -DIMS["thigh"] * math.cos(knee_fwd_ang)))
        ankle = knee + Vector((-sgn * 0.035, -DIMS["shin"] * math.sin(shin_back_ang), -DIMS["shin"] * math.cos(shin_back_ang)))
        toe_dir = Vector((0.0, math.cos(shin_back_ang), -math.sin(shin_back_ang))).normalized()
        toe = ankle + toe_dir * DIMS["foot_len"]
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle, toe, Vector((0, 0, 1)))

    contacts = []
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = Vector((sgn * DIMS["shoulder_half_w"], lean_y, sh_z - 0.032))
        grip_pt = Vector((sgn * grip_x, 0.0, bar_z))
        pole = Vector((sgn * 0.92, 0.25, -0.38)).normalized()
        elbow, wrist_s, def_m = solve_ik_3d(sh, grip_pt, DIMS["upper_arm"], DIMS["forearm"], pole)
        reach_checks.append((f"arm.{side}", def_m))
        hand_tip = wrist_s + Vector((0.0, 0.02, 0.04))
        ua_front = Vector((-sgn * 0.42, -0.32, 0.84)).normalized()
        set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, ua_front)
        set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist_s, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"hand.{side}", wrist_s, hand_tip, Vector((0, 1, 0)))
        contacts.append((f"forearm.{side}", grip_pt))

    return [], [Vector((0.0, lean_y, sh_z))], contacts, reach_checks, {}


def pose_rdl(scene, cam_obj, arm_obj, p):
    """Template T06 (Hip Hinge / RDL): hips drive far back, bar stays locked over mid-foot!"""
    # Shins stay nearly vertical (86 -> 96 deg); hips drive far posterior (thigh 94 -> 129 deg)
    a_shin = math.radians(lerp(86.0, 96.0, p))
    a_thigh = math.radians(lerp(94.0, 129.0, p))
    a_torso = math.radians(lerp(87.0, 23.0, p))
    a_head = math.radians(lerp(87.0, 21.0, p))

    ankle_y, ankle_z = 0.00, 0.060
    knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
    knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
    hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
    hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)

    t_dir = Vector((0.0, math.cos(a_torso), math.sin(a_torso)))
    back_normal = Vector((0.0, -math.sin(a_torso), math.cos(a_torso)))

    pelvis_h = Vector((0.0, hip_y, hip_z))
    waist_pt = pelvis_h + t_dir * DIMS["pelvis_h"]
    mid_pt = waist_pt + t_dir * DIMS["spine_h"]
    sh_c = mid_pt + t_dir * DIMS["chest_h"]
    neck_t = sh_c + t_dir * DIMS["neck_h"]
    h_dir = Vector((0.0, math.cos(a_head), math.sin(a_head)))
    head_t = neck_t + h_dir * DIMS["head_h"]

    set_pose_bone_world(arm_obj, "pelvis", pelvis_h, waist_pt, back_normal)
    set_pose_bone_world(arm_obj, "spine", waist_pt, mid_pt, back_normal)
    set_pose_bone_world(arm_obj, "chest", mid_pt, sh_c, back_normal)
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, back_normal)
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, Vector((0, -math.sin(a_head), math.cos(a_head))))

    toe_y = ankle_y + DIMS["foot_len"]
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hx = sgn * 0.115
        hip = Vector((hx, hip_y, hip_z))
        knee = Vector((hx, knee_y, knee_z))
        ankle = Vector((hx, ankle_y, ankle_z))
        toe = Vector((hx, toe_y, ankle_z))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle, toe, Vector((0, 0, 1)))

    # Textbook RDL bar path: exact 2-iteration contact solver so the bar literally glides down
    # the front of the thighs & shins (~18 mm bar-radius clearance, 0 floating, 0 clipping)!
    sh_y = sh_c.y - 0.02 * math.cos(a_torso)
    sh_z = sh_c.z - 0.02 * math.sin(a_torso)
    grip_x = 0.255
    arm_target_len = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.965
    dx_arm = grip_x - DIMS["shoulder_half_w"]

    def leg_front_at_z(z_val):
        if z_val >= knee_z:
            t_leg = clamp((z_val - knee_z) / max(1e-4, hip_z - knee_z), 0.0, 1.0)
            return lerp(knee_y, hip_y, t_leg) + lerp(0.055, 0.086, t_leg)
        t_leg = clamp((z_val - ankle_z) / max(1e-4, knee_z - ankle_z), 0.0, 1.0)
        return lerp(ankle_y, knee_y, t_leg) + lerp(0.034, 0.054, t_leg)

    bar_z = sh_z - arm_target_len * 0.98
    bar_y = leg_front_at_z(bar_z) + 0.018
    for _ in range(3):
        dy_arm = bar_y - sh_y
        dz_arm = math.sqrt(max(0.04, arm_target_len * arm_target_len - dy_arm * dy_arm - dx_arm * dx_arm))
        bar_z = sh_z - dz_arm
        bar_y = leg_front_at_z(bar_z) + 0.018
    bar_center = Vector((0.0, bar_y, bar_z))
    bar_leg_gap_m = abs(bar_y - leg_front_at_z(bar_z))

    contacts = []
    reach_checks = []
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = Vector((sgn * DIMS["shoulder_half_w"], sh_y, sh_z))
        grip_pt = Vector((sgn * grip_x, bar_y, bar_z))
        pole = Vector((sgn * 0.18, -1.0, 0.0)).normalized()
        elbow, wrist_s, def_m = solve_ik_3d(sh, grip_pt, DIMS["upper_arm"], DIMS["forearm"], pole)
        reach_checks.append((f"arm.{side}", def_m))
        hand_tip = wrist_s + Vector((0, 0, -DIMS["hand"]))
        set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist_s, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"hand.{side}", wrist_s, hand_tip, Vector((0, 1, 0)))
        contacts.append((f"forearm.{side}", grip_pt))

    props = project_barbell_props(scene, cam_obj, bar_center, Vector((1, 0, 0)))
    extra_qa = {"bar_y": float(bar_y), "toe_y": float(toe_y), "bar_leg_gap_mm": float(bar_leg_gap_m * 1000.0)}
    return props, [bar_center.copy()], contacts, reach_checks, extra_qa


# ---- STATIC 3D ARCHITECTURE PROPS ----

def build_static_props_bench(scene, cam_obj):
    out = []
    def proj_line(a, b, r, tone="dark"):
        x0, y0, z0 = project_pt(scene, cam_obj, Vector(a))
        x1, y1, z1 = project_pt(scene, cam_obj, Vector(b))
        w = project_radius(scene, cam_obj, (Vector(a) + Vector(b)) * 0.5, r) * 2.0
        return {"t": "beam", "tone": tone, "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w), q_depth((z0 + z1) * 0.5)]}

    for sgn in (-1.0, 1.0):
        out.append(proj_line((sgn * 0.56, -0.62, 0.01), (sgn * 0.56, -0.62, 1.18), 0.022, "mid"))
        out.append(proj_line((sgn * 0.56, -0.74, 0.01), (sgn * 0.56, -0.44, 0.01), 0.018, "mid"))
        out.append(proj_line((sgn * 0.56, -0.62, 0.94), (sgn * 0.56, -0.54, 0.94), 0.016, "dark"))

    for ly in (-0.42, 0.48):
        out.append(proj_line((0.0, ly, 0.01), (0.0, ly, 0.39), 0.024, "dark"))
        out.append(proj_line((-0.22, ly, 0.01), (0.22, ly, 0.01), 0.020, "dark"))
    out.append(proj_line((0.0, -0.42, 0.35), (0.0, 0.48, 0.35), 0.022, "dark"))

    corners_top = [
        Vector((-0.15, -0.58, 0.44)),
        Vector(( 0.15, -0.58, 0.44)),
        Vector(( 0.15,  0.62, 0.44)),
        Vector((-0.15,  0.62, 0.44)),
    ]
    corners_bot = [c - Vector((0, 0, 0.07)) for c in corners_top]
    all_c = [project_pt(scene, cam_obj, c) for c in (corners_top + corners_bot)]
    z_pad = sum(c[2] for c in all_c) / len(all_c)
    top_poly, side_poly, front_poly = [], [], []
    for c in corners_top:
        px, py, _ = project_pt(scene, cam_obj, c)
        top_poly.extend((q_coord(px), q_coord(py)))
    for c in (corners_top[1], corners_top[2], corners_bot[2], corners_bot[1]):
        px, py, _ = project_pt(scene, cam_obj, c)
        side_poly.extend((q_coord(px), q_coord(py)))
    for c in (corners_top[2], corners_top[3], corners_bot[3], corners_bot[2]):
        px, py, _ = project_pt(scene, cam_obj, c)
        front_poly.extend((q_coord(px), q_coord(py)))

    out.append({"t": "poly", "tone": "dark", "z": q_depth(z_pad + 0.04), "pts": side_poly})
    out.append({"t": "poly", "tone": "dark", "z": q_depth(z_pad + 0.04), "pts": front_poly})
    out.append({"t": "poly", "tone": "pad", "z": q_depth(z_pad + 0.03), "pts": top_poly})
    return out


def build_static_props_pullups(scene, cam_obj):
    out = []
    def proj_line(a, b, r, tone="dark"):
        x0, y0, z0 = project_pt(scene, cam_obj, Vector(a))
        x1, y1, z1 = project_pt(scene, cam_obj, Vector(b))
        w = project_radius(scene, cam_obj, (Vector(a) + Vector(b)) * 0.5, r) * 2.0
        return {"t": "beam", "tone": tone, "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w), q_depth((z0 + z1) * 0.5)]}

    for sgn in (-1.0, 1.0):
        out.append(proj_line((sgn * 0.68, 0.0, 0.02), (sgn * 0.68, 0.0, 2.32), 0.022, "mid"))
    out.append(proj_line((-0.72, 0.0, 2.30), (0.72, 0.0, 2.30), 0.020, "dark"))
    return out


def build_static_props_cable_tower(scene, cam_obj, towers):
    out = []
    for tx, ty, tz in towers:
        x0, y0, z0 = project_pt(scene, cam_obj, Vector((tx, ty, 0.02)))
        x1, y1, z1 = project_pt(scene, cam_obj, Vector((tx, ty, tz + 0.08)))
        w_post = project_radius(scene, cam_obj, Vector((tx, ty, tz * 0.5)), 0.026) * 2.0
        out.append({"t": "beam", "tone": "mid", "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w_post), q_depth((z0 + z1) * 0.5)]})
        fx0, fy0, fz0 = project_pt(scene, cam_obj, Vector((tx - 0.14, ty, 0.02)))
        fx1, fy1, fz1 = project_pt(scene, cam_obj, Vector((tx + 0.14, ty, 0.02)))
        out.append({"t": "beam", "tone": "mid", "d": [q_coord(fx0), q_coord(fy0), q_coord(fx1), q_coord(fy1), q_coord(w_post * 0.72), q_depth((fz0 + fz1) * 0.5)]})
        px, py, pz = project_pt(scene, cam_obj, Vector((tx, ty, tz)))
        pr = project_radius(scene, cam_obj, Vector((tx, ty, tz)), 0.044)
        out.append({"t": "pulley", "d": [q_coord(px), q_coord(py), q_coord(pr), q_depth(pz - 0.01)]})
    return out


# ---- STAGE-1 GATE EXERCISE MANIFEST ----

GATE_EXERCISES = [
    {
        "id": "arnold-dumbbell-press",
        "tier": "gate_hard",
        "template": "T01_overhead_press",
        "duration_ms": 2800,
        "tempo": [0.42, 0.14, 0.34, 0.10],
        "peak_phase": 0.48,
        "cam_loc": (1.28, 3.12, 1.44),
        "cam_target": (0.0, 0.04, 1.02),
        "cam_lens": 45.0,
        "pose_fn": pose_arnold_dumbbell_press,
        "static_props_fn": lambda s, c: [],
        "ground_span_world": (-0.65, 0.65),
    },
    {
        "id": "cable-crossover",
        "tier": "gate_hard",
        "template": "T03_cable_fly",
        "duration_ms": 2600,
        "tempo": [0.40, 0.14, 0.36, 0.10],
        "peak_phase": 0.46,
        "cam_loc": (1.58, 3.25, 1.48),
        "cam_target": (0.0, -0.02, 1.02),
        "cam_lens": 42.0,
        "pose_fn": pose_cable_crossover,
        "static_props_fn": lambda s, c: build_static_props_cable_tower(s, c, [(1.16, -0.38, 2.04), (-1.16, -0.38, 2.04)]),
        "ground_span_world": (-0.95, 0.95),
    },
    {
        "id": "standing-cable-wood-chop",
        "tier": "gate_hard",
        "template": "T11_rotational_core",
        "duration_ms": 2600,
        "tempo": [0.36, 0.14, 0.40, 0.10],
        "peak_phase": 0.42,
        "cam_loc": (0.72, 3.38, 1.38),
        "cam_target": (-0.16, 0.0, 1.02),
        "cam_lens": 44.0,
        "pose_fn": pose_wood_chop,
        "static_props_fn": lambda s, c: build_static_props_cable_tower(s, c, [(-1.02, -0.08, 2.04)]),
        "ground_span_world": (-0.92, 0.68),
    },
    {
        "id": "barbell-bench-press-medium-grip",
        "tier": "baseline",
        "template": "T02_horizontal_push",
        "duration_ms": 2400,
        "tempo": [0.42, 0.12, 0.34, 0.12],
        "peak_phase": 0.48,
        "cam_loc": (1.28, 1.98, 2.75),
        "cam_target": (0.0, -0.02, 0.64),
        "cam_lens": 45.0,
        "pose_fn": pose_bench_press,
        "static_props_fn": build_static_props_bench,
        "ground_span_world": (-0.85, 0.85),
    },
    {
        "id": "pullups",
        "tier": "baseline",
        "template": "T04_vertical_pull",
        "duration_ms": 2500,
        "tempo": [0.38, 0.14, 0.38, 0.10],
        "peak_phase": 0.45,
        "cam_loc": (0.58, -3.55, 1.44),
        "cam_target": (0.0, 0.0, 1.24),
        "cam_lens": 42.0,
        "pose_fn": pose_pullups,
        "static_props_fn": build_static_props_pullups,
        "ground_span_world": (-0.75, 0.75),
    },
    {
        "id": "romanian-deadlift",
        "tier": "baseline",
        "template": "T06_hip_hinge",
        "duration_ms": 2600,
        "tempo": [0.46, 0.10, 0.34, 0.10],
        "peak_phase": 0.50,
        "cam_loc": (2.68, -0.88, 1.22),
        "cam_target": (0.0, -0.04, 0.88),
        "cam_lens": 46.0,
        "pose_fn": pose_rdl,
        "static_props_fn": lambda s, c: [],
        "ground_span_world": (-0.75, 0.75),
    },
]


def _track_prop_bounds(prop, track_fn):
    t = prop["t"]
    if t == "poly":
        pts = prop["pts"]
        for i in range(0, len(pts), 2):
            track_fn(pts[i] / QUANT, pts[i + 1] / QUANT)
    elif t in ("beam", "bar", "cable", "handle"):
        d = prop["d"]
        track_fn(d[0] / QUANT, d[1] / QUANT)
        track_fn(d[2] / QUANT, d[3] / QUANT)
    elif t == "pulley":
        d = prop["d"]
        cx, cy, r = d[0] / QUANT, d[1] / QUANT, d[2] / QUANT
        track_fn(cx - r, cy - r)
        track_fn(cx + r, cy + r)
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
    aim_camera(cam_obj, spec["cam_loc"], spec["cam_target"], spec["cam_lens"])

    active_slugs = set(ex_meta["primary"]) | set(ex_meta["secondary"])
    target_muscles = None if export_all_muscles else active_slugs

    static_props = spec["static_props_fn"](scene, cam_obj)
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

    # Include ALL static props in framing bounds QA!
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

    for fi in range(N_KEYFRAMES):
        p = fi / float(N_KEYFRAMES - 1)
        dyn_props, g_pts, contacts, reach_checks, extra_qa = spec["pose_fn"](scene, cam_obj, arm_obj, p)

        # 1. Real IK reach deficit check (catches arms/legs too short to reach target!)
        for label, def_m in reach_checks:
            qa["max_ik_reach_deficit_mm"] = max(qa["max_ik_reach_deficit_mm"], def_m * 1000.0)

        # 2. Non-tautological solved forearm tail vs real 3D prop grip point contact check!
        for bone_name, target_grip_world in contacts:
            _, solved_tail, _, _, _, _ = bone_world_frame(arm_obj, bone_name)
            err_mm = (solved_tail - target_grip_world).length * 1000.0
            qa["max_solved_contact_err_mm"] = max(qa["max_solved_contact_err_mm"], err_mm)

        # 3. Exercise-specific biomechanical invariants
        if spec["id"] == "standing-cable-wood-chop" and fi in (0, N_KEYFRAMES - 1):
            # Chest anterior vector X MUST share sign with handle X at both wind-up & finish!
            cfx = extra_qa["chest_front_x"]
            hx = extra_qa["handle_x"]
            aligned = (cfx * hx) > 0.0
            qa["extra_checks"][f"kf{fi}_torso_faces_handle"] = aligned
            if not aligned:
                qa["failures"].append(f"Wood Chop KF{fi} torso facing wrong way (chest_x={cfx:.3f}, handle_x={hx:.3f})")

        if spec["id"] == "romanian-deadlift":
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
                qa["failures"].append(f"RDL KF{fi} bar past toes (bar_y={bar_y:.3f} > toe_y={toe_y:.3f})")
            if gap_mm > 65.0:
                qa["failures"].append(f"RDL KF{fi} bar floats {gap_mm:.1f}mm off leg (>65mm)")

        # Include ALL dynamic props in framing bounds QA!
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
            heel = fh - (ft - fh).normalized() * 0.045
            toe = ft + (ft - fh).normalized() * 0.025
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
        "floorY": q_coord(floor_y_norm),
        "gSpan": [q_coord(clamp(gx0, 0.08, 0.45)), q_coord(clamp(gx1, 0.55, 0.92))],
        "guides": guide_tracks,
        "sProps": static_props,
        "mMeta": muscle_meta,
        "frames": raw_frames,
    }

    # Strict QA checks (non-zero exit if any invariant fails!)
    qa["framing_ok"] = (
        qa["min_x"] >= 0.02 and qa["max_x"] <= 0.98 and
        qa["min_y"] >= 0.02 and qa["max_y"] <= 0.95
    )
    qa["reach_ok"] = qa["max_ik_reach_deficit_mm"] <= 2.0
    qa["contact_ok"] = qa["max_solved_contact_err_mm"] <= 3.0
    qa["primary_all_visible"] = all(v > 0.0005 for v in qa["primary_visible_area"].values())
    qa["secondary_all_visible"] = all(v > 0.0002 for v in qa["secondary_visible_area"].values())
    qa["muscle_patches_exported"] = len(muscle_meta)

    if not qa["framing_ok"]:
        qa["failures"].append(f"Framing out of [0.02..0.98, 0.02..0.95]: x=({qa['min_x']:.3f}..{qa['max_x']:.3f}), y=({qa['min_y']:.3f}..{qa['max_y']:.3f})")
    if not qa["reach_ok"]:
        qa["failures"].append(f"IK reach deficit {qa['max_ik_reach_deficit_mm']:.2f}mm > 2.0mm")
    if not qa["contact_ok"]:
        qa["failures"].append(f"Solved contact error {qa['max_solved_contact_err_mm']:.2f}mm > 3.0mm")
    if not qa["primary_all_visible"]:
        qa["failures"].append(f"Primary muscle visibility below threshold: {qa['primary_visible_area']}")
    if not qa["secondary_all_visible"]:
        qa["failures"].append(f"Secondary muscle visibility below threshold: {qa['secondary_visible_area']}")

    qa["passed"] = len(qa["failures"]) == 0
    return ex_data, qa


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    out_dir = os.path.join(repo_root, "assets", "exercise_demos")
    metrics_path = os.path.join(repo_root, "tools", "exercise_demos", "gate_metrics.json")
    exercises_json = os.path.join(repo_root, "assets", "exercises.json")
    # Default ON: export all camera-visible muscle patches across all 16 slugs so
    # runtime exercises.json muscle changes ALWAYS work dynamically with zero re-export!
    export_all_muscles = True

    i = 0
    while i < len(argv):
        if argv[i] == "--out-dir" and i + 1 < len(argv):
            out_dir = argv[i + 1]; i += 2
        elif argv[i] == "--metrics" and i + 1 < len(argv):
            metrics_path = argv[i + 1]; i += 2
        elif argv[i] == "--exercises" and i + 1 < len(argv):
            exercises_json = argv[i + 1]; i += 2
        elif argv[i] == "--active-only":
            export_all_muscles = False; i += 1
        elif argv[i] == "--all-muscles":
            export_all_muscles = True; i += 1
        else:
            i += 1

    with open(exercises_json, "r", encoding="utf-8") as f:
        ex_map = {e["id"]: e for e in json.load(f)["exercises"]}

    os.makedirs(out_dir, exist_ok=True)
    t_start = time.time()
    scene, arm_obj, cam_obj = build_armature()

    bundle = {
        "v": 1,
        "q": QUANT,
        "exercises": {},
    }
    metrics = {
        "blender_version": bpy.app.version_string,
        "keyframes_per_lift": N_KEYFRAMES,
        "quantization": QUANT,
        "export_all_muscles": export_all_muscles,
        "size_unit_note": "KiB = 1024 bytes; zlib-9 projections from 6 lifts (not measured APK build delta)",
        "per_lift": {},
    }

    any_failed = False
    for spec in GATE_EXERCISES:
        eid = spec["id"]
        ex_meta = ex_map[eid]
        t0 = time.time()
        ex_data, qa = export_exercise(scene, arm_obj, cam_obj, spec, ex_meta, export_all_muscles=export_all_muscles)
        elapsed_ms = round((time.time() - t0) * 1000.0, 1)

        # Write standalone lazy-loadable per-lift JSON (prevents 1.3+ MB UI-isolate decode at 103 lifts!)
        per_lift_str = json.dumps(ex_data, separators=(",", ":"))
        per_lift_path = os.path.join(out_dir, f"{eid}.json")
        with open(per_lift_path, "w", encoding="utf-8") as f:
            f.write(per_lift_str)

        # Also keep compact combined bundle for convenience/manifest
        bundle_entry = {k: v for k, v in ex_data.items() if k not in ("v", "q", "id")}
        bundle["exercises"][eid] = bundle_entry

        raw_bytes = per_lift_str.encode("utf-8")
        deflated_bytes = zlib.compress(raw_bytes, level=9)
        sha = hashlib.sha256(raw_bytes).hexdigest()[:12]

        metrics["per_lift"][eid] = {
            "tier": spec["tier"],
            "template": spec["template"],
            "name": ex_meta["name"],
            "primary": ex_meta["primary"],
            "secondary": ex_meta["secondary"],
            "export_ms": elapsed_ms,
            "raw_bytes": len(raw_bytes),
            "deflated_bytes": len(deflated_bytes),
            "sha256_12": sha,
            "qa": qa,
        }
        status = "PASS" if qa["passed"] else "FAIL"
        print(
            f"[Export {status}] {eid:34s} | raw={len(raw_bytes):6d} B | zlib9={len(deflated_bytes):5d} B "
            f"| reach_def={qa['max_ik_reach_deficit_mm']:.2f}mm | contact={qa['max_solved_contact_err_mm']:.2f}mm "
            f"| bounds=({qa['min_x']:.2f}..{qa['max_x']:.2f}, {qa['min_y']:.2f}..{qa['max_y']:.2f}) | sha={sha}"
        )
        if not qa["passed"]:
            any_failed = True
            for fail in qa["failures"]:
                print(f"    !! QA FAIL: {fail}")

    # Keep combined reference bundle outside assets/ so APK never ships duplicate JSONs!
    bundle_path = os.path.join(os.path.dirname(metrics_path), "demos_gate_bundle.json")
    bundle_str = json.dumps(bundle, separators=(",", ":"))
    with open(bundle_path, "w", encoding="utf-8") as f:
        f.write(bundle_str)

    bundle_bytes = bundle_str.encode("utf-8")
    bundle_zip = zlib.compress(bundle_bytes, level=9)
    total_ms = round((time.time() - t_start) * 1000.0, 1)

    n_lifts = len(metrics["per_lift"])
    avg_raw = sum(v["raw_bytes"] for v in metrics["per_lift"].values()) / n_lifts
    avg_zip = sum(v["deflated_bytes"] for v in metrics["per_lift"].values()) / n_lifts
    bundle_zip_per_lift = len(bundle_zip) / n_lifts

    metrics["bundle_total_raw_bytes"] = len(bundle_bytes)
    metrics["bundle_total_deflated_bytes"] = len(bundle_zip)
    metrics["bundle_sha256_12"] = hashlib.sha256(bundle_bytes).hexdigest()[:12]
    metrics["total_export_ms"] = total_ms
    metrics["avg_per_lift_raw_bytes"] = round(avg_raw, 1)
    metrics["avg_per_lift_per_file_zlib9_bytes"] = round(avg_zip, 1)
    metrics["avg_per_lift_bundled_zlib9_bytes"] = round(bundle_zip_per_lift, 1)
    metrics["projected_103_raw_kib"] = round((avg_raw * 103) / 1024.0, 1)
    metrics["projected_103_per_file_zlib9_kib"] = round((avg_zip * 103) / 1024.0, 1)
    metrics["projected_103_bundled_zlib9_kib"] = round((bundle_zip_per_lift * 103) / 1024.0, 1)
    metrics["projected_103_export_only_s"] = round((total_ms / n_lifts) * 103.0 / 1000.0, 2)
    metrics["all_qa_passed"] = not any_failed

    os.makedirs(os.path.dirname(metrics_path), exist_ok=True)
    with open(metrics_path, "w", encoding="utf-8") as f:
        json.dump(metrics, f, indent=2)

    print(
        f"\n[{'DONE - ALL QA PASSED' if not any_failed else 'FAILED QA'}] {n_lifts} lifts in {total_ms:.1f} ms -> {out_dir}\n"
        f"       Per-lift avg: {avg_raw:,.0f} B raw / {avg_zip:,.0f} B zlib-9 (bundle: {len(bundle_bytes):,} B raw / {len(bundle_zip):,} B zlib-9)\n"
        f"       103-lift zlib-9 projection: {metrics['projected_103_raw_kib']} KiB raw | "
        f"{metrics['projected_103_bundled_zlib9_kib']}–{metrics['projected_103_per_file_zlib9_kib']} KiB zlib-9 | "
        f"~{metrics['projected_103_export_only_s']}s Blender export-only"
    )
    if any_failed:
        sys.exit(1)


if __name__ == "__main__":
    main()

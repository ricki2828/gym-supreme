"""Shared Blender 4.0.2 3D mannequin rig, exact 2-bone IK, and 2D Ledger projections.

Provides:
- Athletic mannequin armature & camera setup
- Exact analytical 3D 2-bone IK with reach-deficit reporting
- Smooth twisting torso & sculpted head 2D silhouettes
- All-16 Gym Supreme anatomical muscle patches with 3D horizon clamping
- 3D-to-2D projection helpers for dynamic props (barbell, dumbbell, kettlebell,
  cable + D-handle, resistance band) and static studio equipment (flat/incline
  benches, squat rack, pull-up frame, dip station, cable towers, machines, box)
"""

import math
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


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def smoothstep(edge0, edge1, x):
    t = clamp((x - edge0) / max(1e-6, edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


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
    end = a + fwd * d
    return mid, end, reach_deficit


def clamp_reach(origin: Vector, target: Vector, max_len: float, min_len: float = 0.08) -> Vector:
    """Keep target strictly inside [min_len, max_len] sphere around origin."""
    delta = target - origin
    d = delta.length
    if d < 1e-6:
        return origin + Vector((0, min_len, 0))
    if d > max_len:
        return origin + delta * (max_len / d)
    if d < min_len:
        return origin + delta * (min_len / d)
    return target


def set_pose_bone_world(arm_obj, bone_name, head_world: Vector, tail_world: Vector,
                        z_hint_world: Vector):
    """Set exact Blender PoseBone world orientation and head/tail endpoints."""
    pb = arm_obj.pose.bones[bone_name]
    diff = tail_world - head_world
    if diff.length < 1e-6:
        diff = Vector((0.0, 0.0, -1.0))
    y_axis = diff.normalized()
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
    """Interpolate torso elliptical cross-section frame along pelvis->spine->chest."""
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
        return c, xa, ya, -za

    c0, x0, u0, f0 = eval_raw(b0, y0, cz0)
    c1, x1, u1, f1 = eval_raw(b1, y1, cz1)

    c = c0.lerp(c1, t)
    u = u0.lerp(u1, t).normalized()
    f = f0.lerp(f1, t)
    f_proj = f - u * f.dot(u)
    if f_proj.length < 1e-5:
        f_proj = x0.cross(u)
    f = f_proj.normalized()
    x = f.cross(u).normalized()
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
    """Project a parametric torso muscle patch with 3D horizon clamping."""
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
    """Project an 8-point parametric limb muscle patch with 3D dome wrapping."""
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


# ---- 3D PROJECTION HELPERS FOR DYNAMIC PROPS ----

# Lowest point (world z) of every held weight drawn since the last clear(); read by the QA gate.
WEIGHT_LOW_Z = []


def project_oriented_disc(scene, cam_obj, center: Vector, axis_normal: Vector, radius: float):
    """Project a 3D circular disc to a 2D ellipse."""
    n = axis_normal.normalized()
    WEIGHT_LOW_Z.append(center.z - radius * math.sqrt(max(0.0, 1.0 - n.z * n.z)))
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


def project_trap_bar_props(scene, cam_obj, center: Vector, half_w=0.33, half_d=0.30, plate_r=0.205):
    """Project a hex/trap bar frame + side sleeves & plates."""
    out = []
    # Front and back rails + left and right handles
    corners = [
        center + Vector((-half_w, -half_d, 0.0)),
        center + Vector(( half_w, -half_d, 0.0)),
        center + Vector(( half_w,  half_d, 0.0)),
        center + Vector((-half_w,  half_d, 0.0)),
    ]
    w_bar = project_radius(scene, cam_obj, center, 0.016) * 2.0
    for i in range(4):
        a = corners[i]
        b = corners[(i + 1) % 4]
        x0, y0, z0 = project_pt(scene, cam_obj, a)
        x1, y1, z1 = project_pt(scene, cam_obj, b)
        out.append({"t": "bar", "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w_bar), q_depth((z0 + z1) * 0.5)]})
    for sgn in (-1.0, 1.0):
        s0 = center + Vector((sgn * half_w, 0.0, 0.0))
        s1 = center + Vector((sgn * (half_w + 0.34), 0.0, 0.0))
        x0, y0, z0 = project_pt(scene, cam_obj, s0)
        x1, y1, z1 = project_pt(scene, cam_obj, s1)
        out.append({"t": "bar", "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w_bar), q_depth((z0 + z1) * 0.5)]})
        out.append({"t": "plate", "d": project_oriented_disc(scene, cam_obj, center + Vector((sgn * (half_w + 0.16), 0.0, 0.0)), Vector((1, 0, 0)), plate_r)})
    return out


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


def project_kettlebell_prop(scene, cam_obj, handle_world: Vector, bell_dir: Vector,
                            offset=0.135, bell_r=0.092):
    """Project a 3D kettlebell (handle arch + spherical iron bell body)."""
    bd = bell_dir.normalized()
    bell_center = handle_world + bd * offset
    WEIGHT_LOW_Z.append(bell_center.z - bell_r)
    hx, hy, hz = project_pt(scene, cam_obj, handle_world)
    bx, by, bz = project_pt(scene, cam_obj, bell_center)
    r_px = project_radius(scene, cam_obj, bell_center, bell_r)
    return {
        "t": "kb",
        "d": [
            q_coord(hx), q_coord(hy),
            q_coord(bx), q_coord(by),
            q_coord(r_px), q_depth((hz + bz) * 0.5 - 0.01),
        ],
    }


def project_band_prop(scene, cam_obj, p0: Vector, p1: Vector, z_bias=0.0):
    """Project a taut resistance band segment."""
    x0, y0, z0 = project_pt(scene, cam_obj, p0)
    x1, y1, z1 = project_pt(scene, cam_obj, p1)
    return {
        "t": "band",
        "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_depth((z0 + z1) * 0.5 + z_bias)],
    }


def project_cable_prop(scene, cam_obj, pulley_world: Vector, handle_world: Vector,
                       pulley_depth_bias=0.72, split_segments=False, include_handle=True):
    """Project a taut 3D cable line (single or 2-segment depth-sorted) + optional D-handle."""
    px, py, pz = project_pt(scene, cam_obj, pulley_world)
    hx, hy, hz = project_pt(scene, cam_obj, handle_world)
    out = []
    if split_segments:
        mid_world = pulley_world.lerp(handle_world, 0.58)
        mx, my, mz = project_pt(scene, cam_obj, mid_world)
        z_upper = pz * 0.72 + mz * 0.28
        z_lower = hz - 0.025
        out.append({"t": "cable", "d": [q_coord(px), q_coord(py), q_coord(mx), q_coord(my), q_depth(z_upper)]})
        out.append({"t": "cable", "d": [q_coord(mx), q_coord(my), q_coord(hx), q_coord(hy), q_depth(z_lower)]})
        if include_handle:
            out.append({"t": "handle", "d": [q_coord(hx), q_coord(hy), q_coord(px), q_coord(py), q_depth(hz - 0.03)]})
        return out
    z_cable = pz * pulley_depth_bias + hz * (1.0 - pulley_depth_bias)
    out.append({"t": "cable", "d": [q_coord(px), q_coord(py), q_coord(hx), q_coord(hy), q_depth(z_cable)]})
    if include_handle:
        out.append({"t": "handle", "d": [q_coord(hx), q_coord(hy), q_coord(px), q_coord(py), q_depth(hz - 0.015)]})
    return out


def project_cable_bar(scene, cam_obj, pulley_world: Vector, left_hand: Vector, right_hand: Vector,
                      overhang=0.10, is_rope=False):
    """Project a single cable leading to a straight bar or split V-rope between two hands."""
    mid = left_hand.lerp(right_hand, 0.5)
    ax = right_hand - left_hand
    if ax.length < 1e-4:
        ax = Vector((1, 0, 0))
    else:
        ax = ax.normalized()
    out = []
    if is_rope:
        # Cable meets apex 12cm toward pulley, then splits into two taut rope tails to each hand
        apex = mid + (pulley_world - mid).normalized() * 0.13
        out.extend(project_cable_prop(scene, cam_obj, pulley_world, apex, include_handle=False))
        for h_pt in (left_hand, right_hand):
            x0, y0, z0 = project_pt(scene, cam_obj, apex)
            x1, y1, z1 = project_pt(scene, cam_obj, h_pt)
            w = project_radius(scene, cam_obj, h_pt, 0.014) * 2.0
            out.append({"t": "bar", "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w), q_depth((z0 + z1) * 0.5 - 0.01)]})
        return out
    p0 = left_hand - ax * overhang
    p1 = right_hand + ax * overhang
    out.extend(project_cable_prop(scene, cam_obj, pulley_world, mid, include_handle=False))
    x0, y0, z0 = project_pt(scene, cam_obj, p0)
    x1, y1, z1 = project_pt(scene, cam_obj, p1)
    w = project_radius(scene, cam_obj, mid, 0.015) * 2.0
    out.append({"t": "bar", "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w), q_depth((z0 + z1) * 0.5 - 0.015)]})
    return out


# ---- STATIC 3D STUDIO ARCHITECTURE PROPS ----

def proj_beam(scene, cam_obj, a, b, r=0.020, tone="dark", z_bias=0.0):
    va, vb = Vector(a), Vector(b)
    x0, y0, z0 = project_pt(scene, cam_obj, va)
    x1, y1, z1 = project_pt(scene, cam_obj, vb)
    w = project_radius(scene, cam_obj, (va + vb) * 0.5, r) * 2.0
    return {"t": "beam", "tone": tone, "d": [q_coord(x0), q_coord(y0), q_coord(x1), q_coord(y1), q_coord(w), q_depth((z0 + z1) * 0.5 + z_bias)]}


def proj_box_pad(scene, cam_obj, corners_top, thickness=0.07, normal_dir=Vector((0, 0, -1)), z_bias=0.03):
    """Project a 3D padded cushion block (top surface + visible side skirts)."""
    corners_bot = [c + normal_dir.normalized() * thickness for c in corners_top]
    all_c = [project_pt(scene, cam_obj, c) for c in (corners_top + corners_bot)]
    z_pad = sum(c[2] for c in all_c) / len(all_c)
    top_poly = []
    for c in corners_top:
        px, py, _ = project_pt(scene, cam_obj, c)
        top_poly.extend((q_coord(px), q_coord(py)))

    out = []
    # Pick the two edges most facing the camera for side faces
    cam_pos = cam_obj.location
    edge_faces = []
    for i in range(4):
        j = (i + 1) % 4
        mid = (corners_top[i] + corners_top[j] + corners_bot[i] + corners_bot[j]) * 0.25
        dist = (cam_pos - mid).length
        edge_faces.append((dist, i, j))
    edge_faces.sort(key=lambda t: t[0])
    for _, i, j in edge_faces[:2]:
        poly = []
        for c in (corners_top[i], corners_top[j], corners_bot[j], corners_bot[i]):
            px, py, _ = project_pt(scene, cam_obj, c)
            poly.extend((q_coord(px), q_coord(py)))
        out.append({"t": "poly", "tone": "dark", "z": q_depth(z_pad + z_bias + 0.01), "pts": poly})
    out.append({"t": "poly", "tone": "pad", "z": q_depth(z_pad + z_bias), "pts": top_poly})
    return out


def build_static_props_flat_bench(scene, cam_obj, with_rack=True, y0=-0.58, y1=0.62, z_pad=0.44, half_w=0.15):
    out = []
    if with_rack:
        for sgn in (-1.0, 1.0):
            out.append(proj_beam(scene, cam_obj, (sgn * 0.56, y0 - 0.04, 0.01), (sgn * 0.56, y0 - 0.04, 1.18), 0.022, "mid"))
            out.append(proj_beam(scene, cam_obj, (sgn * 0.56, y0 - 0.16, 0.01), (sgn * 0.56, y0 + 0.14, 0.01), 0.018, "mid"))
            out.append(proj_beam(scene, cam_obj, (sgn * 0.56, y0 - 0.04, 0.94), (sgn * 0.56, y0 + 0.04, 0.94), 0.016, "dark"))

    ly0 = y0 + 0.16
    ly1 = y1 - 0.14
    for ly in (ly0, ly1):
        out.append(proj_beam(scene, cam_obj, (0.0, ly, 0.01), (0.0, ly, z_pad - 0.05), 0.024, "dark"))
        out.append(proj_beam(scene, cam_obj, (-0.22, ly, 0.01), (0.22, ly, 0.01), 0.020, "dark"))
    out.append(proj_beam(scene, cam_obj, (0.0, ly0, z_pad - 0.09), (0.0, ly1, z_pad - 0.09), 0.022, "dark"))

    corners_top = [
        Vector((-half_w, y0, z_pad)),
        Vector(( half_w, y0, z_pad)),
        Vector(( half_w, y1, z_pad)),
        Vector((-half_w, y1, z_pad)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, corners_top, thickness=0.07))
    return out


def build_static_props_incline_bench(scene, cam_obj, angle_deg=35.0, hinge_y=0.06, seat_z=0.44, back_len=0.82, seat_len=0.38):
    """Adjustable incline bench: seat forward (+Y), angled backrest toward -Y."""
    out = []
    ang = math.radians(angle_deg)
    back_dir = Vector((0.0, -math.cos(ang), math.sin(ang)))
    back_norm = Vector((0.0, -math.sin(ang), -math.cos(ang)))
    half_w = 0.15

    # Frame & legs
    out.append(proj_beam(scene, cam_obj, (0.0, hinge_y - 0.42, 0.01), (0.0, hinge_y + seat_len - 0.06, 0.01), 0.020, "dark"))
    out.append(proj_beam(scene, cam_obj, (-0.22, hinge_y - 0.42, 0.01), (0.22, hinge_y - 0.42, 0.01), 0.018, "dark"))
    out.append(proj_beam(scene, cam_obj, (-0.22, hinge_y + seat_len - 0.06, 0.01), (0.22, hinge_y + seat_len - 0.06, 0.01), 0.018, "dark"))
    out.append(proj_beam(scene, cam_obj, (0.0, hinge_y + seat_len - 0.08, 0.01), (0.0, hinge_y + seat_len - 0.08, seat_z - 0.04), 0.022, "dark"))
    out.append(proj_beam(scene, cam_obj, (0.0, hinge_y - 0.36, 0.01), (0.0, hinge_y - 0.36, seat_z - 0.04), 0.022, "dark"))
    out.append(proj_beam(scene, cam_obj, (0.0, hinge_y - 0.36, seat_z - 0.08), (0.0, hinge_y + seat_len - 0.08, seat_z - 0.08), 0.020, "dark"))
    # Strut to backrest
    back_mid = Vector((0.0, hinge_y, seat_z)) + back_dir * (back_len * 0.52)
    out.append(proj_beam(scene, cam_obj, (0.0, hinge_y - 0.36, seat_z - 0.06), back_mid + back_norm * 0.05, 0.018, "mid"))

    # Seat pad
    seat_corners = [
        Vector((-half_w, hinge_y, seat_z)),
        Vector(( half_w, hinge_y, seat_z)),
        Vector(( half_w, hinge_y + seat_len, seat_z)),
        Vector((-half_w, hinge_y + seat_len, seat_z)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, seat_corners, thickness=0.065))

    # Backrest pad
    b0 = Vector((0.0, hinge_y, seat_z))
    b1 = b0 + back_dir * back_len
    back_corners = [
        b0 + Vector((-half_w, 0.0, 0.0)),
        b0 + Vector(( half_w, 0.0, 0.0)),
        b1 + Vector(( half_w, 0.0, 0.0)),
        b1 + Vector((-half_w, 0.0, 0.0)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, back_corners, thickness=0.065, normal_dir=back_norm))
    return out


def build_static_props_pullups(scene, cam_obj, bar_z=2.30):
    out = []
    for sgn in (-1.0, 1.0):
        out.append(proj_beam(scene, cam_obj, (sgn * 0.68, 0.0, 0.02), (sgn * 0.68, 0.0, bar_z + 0.02), 0.022, "mid"))
    out.append(proj_beam(scene, cam_obj, (-0.72, 0.0, bar_z), (0.72, 0.0, bar_z), 0.020, "dark"))
    return out


def build_static_props_dip_station(scene, cam_obj, bar_z=1.34, half_w=0.295):
    out = []
    for sgn in (-1.0, 1.0):
        x = sgn * half_w
        out.append(proj_beam(scene, cam_obj, (x, -0.34, 0.02), (x, -0.34, bar_z), 0.022, "mid"))
        out.append(proj_beam(scene, cam_obj, (x, -0.44, 0.02), (x,  0.34, 0.02), 0.020, "mid"))
        out.append(proj_beam(scene, cam_obj, (x, -0.34, bar_z), (x, 0.24, bar_z), 0.020, "dark"))
    out.append(proj_beam(scene, cam_obj, (-half_w, -0.34, 0.22), (half_w, -0.34, 0.22), 0.018, "mid"))
    return out


def build_static_props_cable_tower(scene, cam_obj, towers):
    """towers: list of (tx, ty, tz) pulley coordinates."""
    out = []
    for tx, ty, tz in towers:
        top_z = max(1.65, tz + 0.08)
        out.append(proj_beam(scene, cam_obj, (tx, ty, 0.02), (tx, ty, top_z), 0.026, "mid"))
        out.append(proj_beam(scene, cam_obj, (tx - 0.14, ty, 0.02), (tx + 0.14, ty, 0.02), 0.018, "mid"))
        px, py, pz = project_pt(scene, cam_obj, Vector((tx, ty, tz)))
        pr = project_radius(scene, cam_obj, Vector((tx, ty, tz)), 0.044)
        out.append({"t": "pulley", "d": [q_coord(px), q_coord(py), q_coord(pr), q_depth(pz - 0.01)]})
    return out


def build_static_props_box(scene, cam_obj, y0=0.14, y1=0.66, height=0.42, half_w=0.26):
    out = []
    corners_top = [
        Vector((-half_w, y0, height)),
        Vector(( half_w, y0, height)),
        Vector(( half_w, y1, height)),
        Vector((-half_w, y1, height)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, corners_top, thickness=height - 0.01, z_bias=0.04))
    return out


def build_static_props_lat_pulldown(scene, cam_obj, pulley_pos=(0.0, 0.10, 2.18), seat_z=0.48):
    out = []
    px, py, pz = pulley_pos
    # Overhead boom + rear tower
    out.append(proj_beam(scene, cam_obj, (0.0, py + 0.56, 0.02), (0.0, py + 0.56, pz + 0.06), 0.028, "mid"))
    out.append(proj_beam(scene, cam_obj, (0.0, py + 0.56, pz + 0.04), (0.0, py - 0.06, pz + 0.04), 0.024, "mid"))
    out.append(proj_beam(scene, cam_obj, (-0.24, py + 0.56, 0.02), (0.24, py + 0.56, 0.02), 0.020, "mid"))
    # Seat & thigh restraint pad
    out.append(proj_beam(scene, cam_obj, (0.0, 0.0, 0.02), (0.0, 0.0, seat_z - 0.04), 0.024, "dark"))
    out.append(proj_beam(scene, cam_obj, (0.0, 0.0, 0.02), (0.0, py + 0.56, 0.02), 0.020, "dark"))
    out.append(proj_beam(scene, cam_obj, (-0.22, 0.28, seat_z + 0.20), (0.22, 0.28, seat_z + 0.20), 0.032, "dark"))
    seat_corners = [
        Vector((-0.16, -0.18, seat_z)),
        Vector(( 0.16, -0.18, seat_z)),
        Vector(( 0.16,  0.22, seat_z)),
        Vector((-0.16,  0.22, seat_z)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, seat_corners, thickness=0.06))
    p2x, p2y, p2z = project_pt(scene, cam_obj, Vector(pulley_pos))
    pr = project_radius(scene, cam_obj, Vector(pulley_pos), 0.045)
    out.append({"t": "pulley", "d": [q_coord(p2x), q_coord(p2y), q_coord(pr), q_depth(p2z - 0.01)]})
    return out


def build_static_props_machine_seat(scene, cam_obj, seat_z=0.48, back_angle_deg=82.0,
                                    chest_pad=False, stack_y=0.72, rear_frame=True):
    """Generic studio selectorized machine frame + seat + back or chest pad."""
    out = []
    # Base rail
    if rear_frame:
        out.append(proj_beam(scene, cam_obj, (0.0, -0.52, 0.02), (0.0, 0.36, 0.02), 0.022, "mid"))
        out.append(proj_beam(scene, cam_obj, (0.0, -0.52, 0.02), (0.0, -0.52, 1.56), 0.028, "mid"))
        out.append(proj_beam(scene, cam_obj, (-0.28, -0.52, 1.54), (0.28, -0.52, 1.54), 0.022, "mid"))
    else:
        out.append(proj_beam(scene, cam_obj, (0.0, -0.22, 0.02), (0.0, stack_y, 0.02), 0.022, "mid"))
        out.append(proj_beam(scene, cam_obj, (0.0, stack_y, 0.02), (0.0, stack_y, 1.52), 0.028, "mid"))

    out.append(proj_beam(scene, cam_obj, (0.0, 0.0, 0.02), (0.0, 0.0, seat_z - 0.04), 0.024, "dark"))
    seat_corners = [
        Vector((-0.16, -0.18, seat_z)),
        Vector(( 0.16, -0.18, seat_z)),
        Vector(( 0.16,  0.22, seat_z)),
        Vector((-0.16,  0.22, seat_z)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, seat_corners, thickness=0.06))

    if chest_pad:
        out.append(proj_beam(scene, cam_obj, (0.0, 0.24, 0.02), (0.0, 0.24, seat_z + 0.50), 0.022, "dark"))
        pad_c = [
            Vector((-0.14, 0.22, seat_z + 0.24)),
            Vector(( 0.14, 0.22, seat_z + 0.24)),
            Vector(( 0.14, 0.22, seat_z + 0.62)),
            Vector((-0.14, 0.22, seat_z + 0.62)),
        ]
        out.extend(proj_box_pad(scene, cam_obj, pad_c, thickness=0.06, normal_dir=Vector((0, 1, 0))))
    else:
        ang = math.radians(back_angle_deg)
        b_dir = Vector((0.0, -math.cos(ang), math.sin(ang)))
        b_norm = Vector((0.0, -math.sin(ang), -math.cos(ang)))
        b0 = Vector((0.0, -0.16, seat_z))
        b1 = b0 + b_dir * 0.72
        back_c = [
            b0 + Vector((-0.15, 0, 0)),
            b0 + Vector(( 0.15, 0, 0)),
            b1 + Vector(( 0.15, 0, 0)),
            b1 + Vector((-0.15, 0, 0)),
        ]
        out.extend(proj_box_pad(scene, cam_obj, back_c, thickness=0.06, normal_dir=b_norm))
    return out


def build_static_props_leg_press(scene, cam_obj):
    """45-degree angled leg press carriage frame & reclined seat."""
    out = []
    # Main sled rails running up at 42 deg from (0, 0.18, 0.25) to (0, 1.25, 1.25)
    for sgn in (-1.0, 1.0):
        x = sgn * 0.26
        out.append(proj_beam(scene, cam_obj, (x, 0.05, 0.16), (x, 1.18, 1.24), 0.022, "mid"))
        out.append(proj_beam(scene, cam_obj, (x, -0.58, 0.02), (x, 1.10, 0.02), 0.022, "mid"))
        out.append(proj_beam(scene, cam_obj, (x, 1.08, 0.02), (x, 1.08, 1.15), 0.022, "mid"))
    # Reclined backrest (45 deg) + low seat
    seat_c = [
        Vector((-0.18, -0.18, 0.34)),
        Vector(( 0.18, -0.18, 0.34)),
        Vector(( 0.18,  0.14, 0.34)),
        Vector((-0.18,  0.14, 0.34)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, seat_c, thickness=0.06))
    b0 = Vector((0.0, -0.18, 0.34))
    b_dir = Vector((0.0, -math.cos(math.radians(40.0)), math.sin(math.radians(40.0))))
    b_norm = Vector((0.0, -math.sin(math.radians(40.0)), -math.cos(math.radians(40.0))))
    b1 = b0 + b_dir * 0.72
    back_c = [
        b0 + Vector((-0.18, 0, 0)),
        b0 + Vector(( 0.18, 0, 0)),
        b1 + Vector(( 0.18, 0, 0)),
        b1 + Vector((-0.18, 0, 0)),
    ]
    out.extend(proj_box_pad(scene, cam_obj, back_c, thickness=0.06, normal_dir=b_norm))
    return out


# ---- COMMON SPINE & LIMB HELPER ----

def pose_standing_spine(arm_obj, pelvis_pos: Vector, lean_rad: float,
                        pelvis_yaw: float = 0.0, spine_yaw: float = 0.0,
                        chest_yaw: float = 0.0, head_yaw: float = 0.0,
                        head_pitch: float = 0.0, side_bend_rad: float = 0.0):
    """Pose an articulated 3D spine with optional pitch lean, axial twist, and lateral bend."""
    def yaw_back(yaw, lean, bend):
        cy, sy = math.cos(yaw), math.sin(yaw)
        cl, sl = math.cos(lean), math.sin(lean)
        v = Vector((-sy * cl, -cy * cl, sl))
        if abs(bend) > 1e-5:
            # Side bend around Y axis tilts local back slightly
            cb, sb = math.cos(bend), math.sin(bend)
            v = Vector((v.x * cb + v.z * sb, v.y, -v.x * sb + v.z * cb))
        return v.normalized()

    def seg_dir(lean, bend):
        return Vector((math.sin(bend), math.sin(lean) * math.cos(bend), math.cos(lean) * math.cos(bend))).normalized()

    d_pel = seg_dir(lean_rad * 0.7, side_bend_rad * 0.35)
    d_sp = seg_dir(lean_rad, side_bend_rad * 0.85)
    d_ch = seg_dir(lean_rad, side_bend_rad * 1.15)
    d_nk = seg_dir(lean_rad + head_pitch * 0.4, side_bend_rad * 1.15)
    d_hd = seg_dir(lean_rad + head_pitch, side_bend_rad * 1.15)

    waist = pelvis_pos + d_pel * DIMS["pelvis_h"]
    mid = waist + d_sp * DIMS["spine_h"]
    sh_c = mid + d_ch * DIMS["chest_h"]
    neck_t = sh_c + d_nk * DIMS["neck_h"]
    head_t = neck_t + d_hd * DIMS["head_h"]

    set_pose_bone_world(arm_obj, "pelvis", pelvis_pos, waist, yaw_back(pelvis_yaw, lean_rad * 0.7, side_bend_rad * 0.35))
    set_pose_bone_world(arm_obj, "spine", waist, mid, yaw_back(spine_yaw, lean_rad, side_bend_rad * 0.85))
    set_pose_bone_world(arm_obj, "chest", mid, sh_c, yaw_back(chest_yaw, lean_rad, side_bend_rad * 1.15))
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, yaw_back(lerp(chest_yaw, head_yaw, 0.5), lean_rad + head_pitch * 0.4, side_bend_rad * 1.15))
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, yaw_back(head_yaw, lean_rad + head_pitch, side_bend_rad * 1.15))
    return sh_c


def pose_standing_legs(arm_obj, pelvis_pos: Vector, reach_checks,
                       stance_x=0.165, stagger_y=0.0, ankle_z=0.060, knee_fwd_hint=1.0):
    """Standard standing or split-stance leg IK."""
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        ay = -stagger_y if side == "L" else stagger_y
        ankle = Vector((sgn * stance_x, ay, ankle_z))
        pole = Vector((sgn * 0.14, knee_fwd_hint, 0.08)).normalized()
        knee, ankle_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], pole)
        reach_checks.append((f"leg.{side}", def_m))
        toe = ankle_s + Vector((sgn * 0.03, DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((sgn * 0.14, 1.0, 0.0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_s, Vector((sgn * 0.14, 1.0, 0.0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_s, toe, Vector((0, 0, 1)))


def pose_seated_legs(arm_obj, pelvis_pos: Vector, reach_checks,
                     stance_x=0.165, foot_y=0.45, ankle_z=0.060, right_ankle_z=None, left_ankle_z=None):
    """Seated legs on bench or machine seat."""
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        az = left_ankle_z if (side == "L" and left_ankle_z is not None) else (
            right_ankle_z if (side == "R" and right_ankle_z is not None) else ankle_z
        )
        ankle = Vector((sgn * stance_x, foot_y, az))
        pole = Vector((sgn * 0.12, 0.72, 0.85)).normalized()
        knee, ankle_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], pole)
        reach_checks.append((f"leg.{side}", def_m))
        toe = ankle_s + Vector((sgn * 0.02, DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 0.2, 1.0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_s, Vector((0, 1.0, 0.0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_s, toe, Vector((0, 0, 1)))

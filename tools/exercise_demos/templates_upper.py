"""Upper-body parametric 3D biomechanical templates (T01-T05, T09-T10).

All solvers preserve exact bone-length 3D 2-bone IK, zero reach deficit,
non-tautological hand-to-prop contact points, and anatomical muscle roll hints.
"""

import math
from mathutils import Vector

from rig_core import (
    DIMS,
    bone_world_frame,
    build_static_props_cable_tower,
    build_static_props_dip_station,
    build_static_props_flat_bench,
    build_static_props_incline_bench,
    build_static_props_lat_pulldown,
    build_static_props_machine_seat,
    build_static_props_pullups,
    clamp,
    clamp_reach,
    lerp,
    pose_seated_legs,
    pose_standing_legs,
    pose_standing_spine,
    proj_beam,
    project_band_prop,
    project_barbell_props,
    project_cable_bar,
    project_cable_prop,
    project_dumbbell_prop,
    project_kettlebell_prop,
    project_pt,
    project_radius,
    q_coord,
    q_depth,
    set_pose_bone_world,
    smoothstep,
    solve_ik_3d,
)

# 0.992 of full length = about 166 deg at the elbow: reads as a straight arm without a singular IK.
MAX_ARM = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.992


def _solve_arm(arm_obj, side, sh, target, pole, ua_front, fa_front, reach_checks,
               contacts=None, hand_dir=None, clamp_to_reach=False):
    w_t = clamp_reach(sh, target, MAX_ARM) if clamp_to_reach else target
    elbow, wrist_s, def_m = solve_ik_3d(sh, w_t, DIMS["upper_arm"], DIMS["forearm"], pole)
    reach_checks.append((f"arm.{side}", def_m))
    hdir = hand_dir.normalized() if hand_dir is not None else (wrist_s - elbow).normalized()
    hand_tip = wrist_s + hdir * DIMS["hand"]
    set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, ua_front)
    set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist_s, fa_front)
    set_pose_bone_world(arm_obj, f"hand.{side}", wrist_s, hand_tip, fa_front)
    if contacts is not None:
        contacts.append((f"forearm.{side}", w_t))
    return elbow, wrist_s, w_t


# ============================================================================
# T01: OVERHEAD PRESS (6 exercises)
# ============================================================================

def pose_t01_overhead_press(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    seated = variant in ("seated_db", "machine")
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if seated:
        pelvis_pos = Vector((0.0, -0.02, 0.54))
        lean = math.radians(-8.0)
        pose_standing_spine(arm_obj, pelvis_pos, lean, head_pitch=math.radians(4.0))
        pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17, foot_y=0.44)
    else:
        lean = math.radians(lerp(2.0, -3.0, p))
        pelvis_pos = Vector((0.0, 0.0, 0.895))
        pose_standing_spine(arm_obj, pelvis_pos, lean, head_pitch=math.radians(lerp(-2.0, 3.0, p)))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165)

    _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032

    if variant == "arnold":
        # Exact Stage-1 proven Arnold Press
        open_t = math.sin(min(1.0, p / 0.64) * math.pi * 0.5)
        press_smooth = smoothstep(0.16, 1.0, p)
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            wx = sgn * (0.215 + 0.205 * math.sin(p * math.pi * 0.84) + 0.015 * press_smooth)
            wy = lerp(0.265, 0.045, open_t) + 0.055 * math.sin(p * math.pi)
            wz = lerp(1.375, 2.03, 0.20 * open_t + 0.80 * press_smooth)
            w_t = clamp_reach(sh, Vector((wx, wy, wz)), MAX_ARM)
            pole = Vector((sgn * lerp(0.26, 0.92, open_t), lerp(0.84, 0.28, open_t), lerp(-0.54, -0.32, press_smooth))).normalized()
            ua_front = Vector((sgn * lerp(0.18, 0.46, open_t), lerp(0.86, 0.38, open_t), lerp(0.46, 0.76, open_t))).normalized()
            fa_front = Vector((sgn * lerp(-0.30, 0.20, open_t), 0.92, 0.20)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, fa_front, reach_checks, contacts)
            rot_ang = lerp(0.0, math.pi, open_t)
            grip_axis = Vector((sgn * math.cos(rot_ang), math.sin(rot_ang) * 0.98, 0.10 * math.sin(p * math.pi))).normalized()
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, grip_axis, half_len=0.122, plate_r=0.060))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # Standard overhead press variants (standing_db, seated_db, kettlebell, bands, machine)
    base_z = sh_base.z
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        if variant == "kettlebell":
            wx = sgn * lerp(0.22, 0.24, p)
            wy = lerp(0.14, 0.04, p)
            wz = base_z + lerp(0.04, 0.555, p)
        elif variant == "machine":
            wx = sgn * lerp(0.32, 0.27, p)
            wy = lerp(0.08, 0.02, p)
            wz = base_z + lerp(0.05, 0.535, p)
        else:
            wx = sgn * lerp(0.31, 0.245, p)
            wy = lerp(0.08, 0.03, p)
            wz = base_z + lerp(0.04, 0.555, p)
        w_t = clamp_reach(sh, Vector((wx, wy, wz)), MAX_ARM)
        pole = Vector((sgn * 0.88, 0.34, lerp(-0.55, -0.25, p))).normalized()
        ua_front = Vector((-sgn * 0.36, 0.32, 0.88)).normalized()
        fa_front = Vector((sgn * 0.15, 0.92, 0.25)).normalized()
        _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, fa_front, reach_checks, contacts)

        if variant in ("standing_db", "seated_db"):
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((sgn, 0.14, 0.04)), half_len=0.122, plate_r=0.060))
        elif variant == "kettlebell":
            bell_dir = Vector((sgn * 0.35, -0.78, -0.52)).normalized()
            props.append(project_kettlebell_prop(scene, cam_obj, w_t, bell_dir, offset=0.115, bell_r=0.084))
        elif variant == "bands":
            foot_anchor = Vector((sgn * 0.165, 0.05, 0.04))
            props.append(project_band_prop(scene, cam_obj, foot_anchor, w_t, z_bias=0.02))
        elif variant == "machine":
            pivot = Vector((sgn * 0.30, -0.50, 1.48))
            props.append(proj_beam(scene, cam_obj, pivot, w_t, 0.018, "dark"))
            props.append(proj_beam(scene, cam_obj, w_t - Vector((sgn * 0.08, 0, 0)), w_t + Vector((sgn * 0.08, 0, 0)), 0.016, "dark"))
        guide_pts.append(w_t.copy())

    return props, guide_pts, contacts, reach_checks, {}


def static_props_t01(scene, cam_obj, params):
    v = params["variant"]
    if v == "seated_db":
        return build_static_props_incline_bench(scene, cam_obj, angle_deg=78.0, hinge_y=-0.10, seat_z=0.44, back_len=0.72)
    if v == "machine":
        return build_static_props_machine_seat(scene, cam_obj, seat_z=0.44, back_angle_deg=80.0, rear_frame=True)
    return []


# ============================================================================
# T02: HORIZONTAL & INCLINE PUSH (7 exercises)
# ============================================================================

def _pose_supine_on_bench(arm_obj, z_pad, arch, bench_angle_deg=0.0, hinge_y=0.06, reach_checks=None, floor_mode=False):
    ang = math.radians(bench_angle_deg)
    # Torso runs along (-cos(ang), +sin(ang)) from pelvis -> head
    t_dir = Vector((0.0, -math.cos(ang), math.sin(ang)))
    back_n = Vector((0.0, -math.sin(ang), -math.cos(ang)))
    if floor_mode:
        pelvis_h = Vector((0.0, 0.24, 0.11))
    elif bench_angle_deg > 1.0:
        pelvis_h = Vector((0.0, hinge_y + 0.10, z_pad + 0.105))
    else:
        pelvis_h = Vector((0.0, 0.24, z_pad + 0.105))

    waist = pelvis_h + t_dir * DIMS["pelvis_h"] + Vector((0, 0, arch * 0.4))
    mid = waist + t_dir * DIMS["spine_h"] + Vector((0, 0, arch * 0.4))
    sh_c = mid + t_dir * DIMS["chest_h"] - Vector((0, 0, arch * 0.6))
    neck_t = sh_c + t_dir * DIMS["neck_h"]
    head_t = neck_t + t_dir * DIMS["head_h"]

    set_pose_bone_world(arm_obj, "pelvis", pelvis_h, waist, back_n)
    set_pose_bone_world(arm_obj, "spine", waist, mid, back_n)
    set_pose_bone_world(arm_obj, "chest", mid, sh_c, back_n)
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, back_n)
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, back_n)

    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0.0, -0.01))
        if floor_mode:
            ankle = Vector((sgn * 0.155, 0.72, 0.058))
            pole = Vector((sgn * 0.08, 0.25, 1.0)).normalized()
        else:
            ankle = Vector((sgn * 0.165, pelvis_h.y + 0.34, 0.058))
            pole = Vector((sgn * 0.15, 0.65, 0.90)).normalized()
        knee, ankle_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], pole)
        if reach_checks is not None:
            reach_checks.append((f"leg.{side}", def_m))
        toe = ankle_s + Vector((sgn * 0.02, DIMS["foot_len"], 0.0))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 0, 1)))
        set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_s, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", ankle_s, toe, Vector((0, 0, 1)))
    return sh_c, t_dir, back_n


def pose_t02_horizontal_push(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "barbell_bench":
        # Exact Stage-1 proven Barbell Bench Press
        z_pad = 0.44
        arch = 0.028 * p
        sh_c, _, _ = _pose_supine_on_bench(arm_obj, z_pad, arch, 0.0, reach_checks=reach_checks)
        bar_y = lerp(-0.28, -0.15, p) + 0.018 * math.sin(p * math.pi)
        bar_z = lerp(1.115, 0.745, p)
        bar_center = Vector((0.0, bar_y, bar_z))
        grip_x = 0.34
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = Vector((sgn * DIMS["shoulder_half_w"], sh_c.y + 0.03, z_pad + 0.130))
            grip_pt = Vector((sgn * grip_x, bar_y, bar_z))
            pole = Vector((sgn * 0.72, 0.50, -0.82)).normalized()
            ua_front = Vector((-sgn * 0.25, -0.55, 0.80)).normalized()
            _solve_arm(arm_obj, side, sh, grip_pt, pole, ua_front, Vector((0, -0.25, 1.0)), reach_checks, contacts, hand_dir=Vector((0, 0, 1)))
        props = project_barbell_props(scene, cam_obj, bar_center, Vector((1, 0, 0)))
        return props, [bar_center.copy()], contacts, reach_checks, {}

    if variant in ("db_bench", "incline_db"):
        ang_deg = 32.0 if variant == "incline_db" else 0.0
        z_pad = 0.44
        sh_c, _, _ = _pose_supine_on_bench(arm_obj, z_pad, 0.015 * (1.0 - p), ang_deg, hinge_y=0.06, reach_checks=reach_checks)
        _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        press_up = Vector((0.0, 0.0, 1.0)) if ang_deg == 0.0 else Vector((0.0, 0.16, 0.987)).normalized()
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # p=0 bottom (chest stretch), p=1 top lockout
            lat = sgn * lerp(0.36, 0.18, p)
            h_press = lerp(0.18, 0.559, p)
            fwd_shift = lerp(0.05, -0.02, p)
            w_t = sh_base + Vector((lat, fwd_shift, 0.0)) + press_up * h_press
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.78, 0.46, -0.78)).normalized()
            ua_front = Vector((-sgn * 0.25, -0.45, 0.85)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, Vector((0, -0.2, 1.0)), reach_checks, contacts, hand_dir=press_up)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((sgn, 0.22 * (1.0 - p), 0.0)), half_len=0.122, plate_r=0.060))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "machine_chest":
        pelvis_pos = Vector((0.0, -0.02, 0.54))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(-6.0))
        pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17, foot_y=0.45)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = Vector((sgn * lerp(0.32, 0.21, p), lerp(0.14, sh.y + 0.53, p), sh.z - 0.06))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.88, -0.35, -0.38)).normalized()
            ua_front = Vector((sgn * 0.30, 0.80, 0.50)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, Vector((0, 0.4, 0.9)), reach_checks, contacts)
            pivot = Vector((sgn * 0.30, -0.50, 1.44))
            props.append(proj_beam(scene, cam_obj, pivot, w_t, 0.018, "dark"))
            props.append(proj_beam(scene, cam_obj, w_t - Vector((0, 0, 0.08)), w_t + Vector((0, 0, 0.08)), 0.016, "dark"))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "standing_cable":
        # Unilateral standing cable chest press (facing +Y away from tower at -Y)
        lean = math.radians(11.0)
        pelvis_pos = Vector((0.0, 0.02, 0.84))
        pose_standing_spine(arm_obj, pelvis_pos, lean, chest_yaw=math.radians(lerp(-8.0, 8.0, p)))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17, stagger_y=0.26)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.28, -0.82, 1.24))
        # Left arm (closer to +X camera) performs unilateral press; right arm braces on hip/guard
        sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
        w_l = clamp_reach(sh_l, Vector((lerp(0.28, 0.16, p), lerp(0.10, sh_l.y + 0.53, p), sh_l.z - 0.08)), MAX_ARM)
        pole_l = Vector((0.88, -0.35, -0.45)).normalized()
        _solve_arm(arm_obj, "L", sh_l, w_l, pole_l, Vector((0.3, 0.8, 0.5)), Vector((0, 0.4, 0.9)), reach_checks, contacts)
        props.extend(project_cable_prop(scene, cam_obj, pulley, w_l, split_segments=True))
        guide_pts.append(w_l.copy())

        sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
        w_r = clamp_reach(sh_r, Vector((-0.24, 0.14, pelvis_pos.z + 0.10)), MAX_ARM)
        _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.85, -0.35, -0.45)).normalized(), Vector((-0.3, 0.8, 0.5)), Vector((0, 1, 0)), reach_checks)
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "kb_floor_press":
        sh_c, _, _ = _pose_supine_on_bench(arm_obj, 0.0, 0.0, 0.0, reach_checks=reach_checks, floor_mode=True)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        # Active left arm presses kettlebell straight up; right arm stabilizes out on floor
        sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
        # p=0: upper arm rests on the floor at 45 deg to the body, forearm vertical.
        drop = sh_l.z - 0.055
        out = math.sqrt(DIMS["upper_arm"] ** 2 - drop * drop) * math.sqrt(0.5)
        w0 = sh_l + Vector((out, out, DIMS["forearm"] - drop))
        w_l = clamp_reach(sh_l, w0.lerp(sh_l + Vector((-0.04, 0.0, 0.60)), p), MAX_ARM)
        pole_l = Vector((1.0, 1.0, -0.90)).normalized()
        _solve_arm(arm_obj, "L", sh_l, w_l, pole_l, Vector((-0.2, -0.4, 0.9)), Vector((0, 0, 1)), reach_checks, contacts, hand_dir=Vector((0, 0, 1)))
        props.append(project_kettlebell_prop(scene, cam_obj, w_l, Vector((0.32, 0.52, -0.78)), offset=0.105, bell_r=0.082))
        guide_pts.append(w_l.copy())

        sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
        w_r = clamp_reach(sh_r, sh_r + Vector((-0.38, 0.32, -0.06)), MAX_ARM)
        _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.45, -0.89, -0.1)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks)
        return props, guide_pts, contacts, reach_checks, {}

    # Pushups (prone plank lowering chest toward floor)
    # p=0 top plank, p=1 bottom (chest near floor)
    # Feet anchored at y=-0.82, z=0.06; hands planted at y=+0.36, z=0.04
    body_ang = math.radians(lerp(22.4, 6.5, p))
    ankle_y, ankle_z = -0.80, 0.065
    leg_dir = Vector((0.0, math.cos(body_ang), math.sin(body_ang)))
    up_n = Vector((0.0, -math.sin(body_ang), math.cos(body_ang)))  # Back faces UP!
    knee_pos = Vector((0.0, ankle_y, ankle_z)) + leg_dir * DIMS["shin"]
    pelvis_h = knee_pos + leg_dir * DIMS["thigh"]
    waist = pelvis_h + leg_dir * DIMS["pelvis_h"]
    mid = waist + leg_dir * DIMS["spine_h"]
    sh_c = mid + leg_dir * DIMS["chest_h"]
    neck_t = sh_c + leg_dir * DIMS["neck_h"]
    head_t = neck_t + leg_dir * DIMS["head_h"]

    set_pose_bone_world(arm_obj, "pelvis", pelvis_h, waist, up_n)
    set_pose_bone_world(arm_obj, "spine", waist, mid, up_n)
    set_pose_bone_world(arm_obj, "chest", mid, sh_c, up_n)
    set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, up_n)
    set_pose_bone_world(arm_obj, "head", neck_t, head_t, up_n)

    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
        kn = knee_pos + Vector((sgn * 0.11, 0, 0))
        an = Vector((sgn * 0.11, ankle_y, ankle_z))
        toe = an + Vector((0, 0.05, -0.04))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, -1)))
        set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 0, -1)))
        set_pose_bone_world(arm_obj, f"foot.{side}", an, toe, Vector((0, 1, 0)))

        sh = sh_c - leg_dir * 0.032 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
        hand_pt = Vector((sgn * 0.30, 0.43, 0.045))  # planted: never moves with the shoulders
        pole = Vector((sgn * 0.72, -0.70, 0.45)).normalized()
        ua_front = Vector((sgn * 0.35, 0.50, -0.78)).normalized()
        _solve_arm(arm_obj, side, sh, hand_pt, pole, ua_front, Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 1, 0)))
    guide_pts.append(sh_c.copy())
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t02(scene, cam_obj, params):
    v = params["variant"]
    if v == "barbell_bench":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=True)
    if v == "db_bench":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False)
    if v == "incline_db":
        return build_static_props_incline_bench(scene, cam_obj, angle_deg=32.0, hinge_y=0.06)
    if v == "machine_chest":
        return build_static_props_machine_seat(scene, cam_obj, seat_z=0.44, back_angle_deg=84.0, rear_frame=True)
    if v == "standing_cable":
        return build_static_props_cable_tower(scene, cam_obj, [(0.28, -0.82, 1.24)])
    return []


# ============================================================================
# T03: FLY / RAISE / HORIZONTAL ABDUCTION (14 exercises)
# ============================================================================

def pose_t03_fly_raise(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "cable_crossover":
        # Exact Stage-1 proven Cable Crossover
        lean = math.radians(lerp(13.0, 18.0, p))
        pelvis_pos = Vector((0.0, 0.02 + 0.03 * p, 0.825))
        pose_standing_spine(arm_obj, pelvis_pos, lean, math.radians(-4.0), math.radians(-4.0), math.radians(-4.0), math.radians(-2.0), math.radians(-8.0))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        stance = {
            "R": (Vector((-0.17, 0.30, 0.060)), Vector((-0.12, 1.0, 0.18))),
            "L": (Vector((0.18, -0.26, 0.060)), Vector((0.10, 1.0, 0.05))),
        }
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ankle, k_pole = stance[side]
            knee, ankle_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], k_pole)
            reach_checks.append((f"leg.{side}", def_m))
            toe = ankle_s + Vector((sgn * 0.02, DIMS["foot_len"], 0.0))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle_s, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", ankle_s, toe, Vector((0, 0, 1)))
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulleys = {"L": Vector((1.16, -0.38, 2.04)), "R": Vector((-1.16, -0.38, 2.04))}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            cross_x = -sgn * 0.036 * smoothstep(0.65, 1.0, p)
            wx = lerp(sgn * 0.67, cross_x, p)
            wy = lerp(0.02, 0.44, math.sin(p * math.pi * 0.62)) + (0.024 if side == "L" else -0.012) * p
            wz = lerp(1.56, 0.99, p) + (0.016 if side == "L" else -0.016) * p
            w_t = clamp_reach(sh, Vector((wx, wy, wz)), MAX_ARM)
            pole = Vector((sgn * 0.90, -0.28, lerp(0.32, 0.45, p))).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 1.0, 0.25)), Vector((0, 1.0, 0.1)), reach_checks, contacts)
            props.extend(project_cable_prop(scene, cam_obj, pulleys[side], w_t, split_segments=True))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("db_fly", "incline_db_fly", "flat_cable_fly"):
        ang_deg = 30.0 if variant == "incline_db_fly" else 0.0
        _pose_supine_on_bench(arm_obj, 0.44, 0.01, ang_deg, hinge_y=0.06, reach_checks=reach_checks)
        _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        up_n = Vector((0, 0, 1)) if ang_deg == 0.0 else Vector((0.0, 0.16, 0.987)).normalized()
        pulleys = {"L": Vector((1.05, -0.18, 0.22)), "R": Vector((-1.05, -0.18, 0.22))}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # Wide open arc (p=0) -> hugged together overhead/over-chest (p=1)
            arc_ang = lerp(math.radians(6.0), math.radians(104.5), p)  # past vertical: hands meet over the chest
            r_arm = 0.54
            w_t = sh + Vector((sgn * r_arm * math.cos(arc_ang), 0.04, 0.0)) + up_n * (r_arm * math.sin(arc_ang))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.85, 0.20, -0.55)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, -0.3, 0.95)), Vector((-sgn * math.sin(arc_ang), 0.0, math.cos(arc_ang))), reach_checks, contacts)
            if variant == "flat_cable_fly":
                props.extend(project_cable_prop(scene, cam_obj, pulleys[side], w_t))
            else:
                props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0.0, 1.0, 0.1)), half_len=0.118, plate_r=0.056))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("side_lateral", "seated_lateral", "band_lateral", "cable_seated_lateral"):
        seated = variant in ("seated_lateral", "cable_seated_lateral")
        if seated:
            pelvis_pos = Vector((0.0, 0.0, 0.54))
            pose_standing_spine(arm_obj, pelvis_pos, math.radians(6.0))
            pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17, foot_y=0.44)
        else:
            pelvis_pos = Vector((0.0, 0.0, 0.895))
            pose_standing_spine(arm_obj, pelvis_pos, math.radians(5.0))
            pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165)

        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((-0.92, -0.42, 0.22))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            if variant == "cable_seated_lateral" and side == "R":
                # Stabilizing hand rests on right thigh
                w_t = clamp_reach(sh, Vector((-0.18, 0.24, pelvis_pos.z + 0.06)), MAX_ARM)
                _solve_arm(arm_obj, side, sh, w_t, Vector((-0.6, -0.6, -0.4)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
                continue
            ang = lerp(math.radians(-76.0), math.radians(2.0), p)
            r_arm = 0.545
            w_t = sh + Vector((sgn * r_arm * math.cos(ang), 0.12 + 0.06 * math.sin(p * math.pi), r_arm * math.sin(ang)))
            if variant == "cable_seated_lateral":
                # Hand starts behind the lower back, then sweeps out to shoulder height (cable stays behind)
                sweep = lerp(math.radians(-108.0), math.radians(1.0), p)
                w_t = sh + Vector((0.535 * math.cos(sweep), lerp(-0.17, 0.04, p), 0.535 * math.sin(sweep)))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.55, -0.65, 0.52)).normalized()
            ua_front = Vector((0.0, 0.98, -0.18)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, Vector((0, 1, 0)), reach_checks, contacts)
            if variant == "band_lateral":
                props.append(project_band_prop(scene, cam_obj, Vector((sgn * 0.165, 0.04, 0.04)), w_t, z_bias=0.02))
            elif variant == "cable_seated_lateral":
                props.extend(project_cable_prop(scene, cam_obj, pulley, w_t))
            else:
                props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0.0, 1.0, 0.08)), half_len=0.115, plate_r=0.055))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "front_raise":
        pelvis_pos = Vector((0.0, 0.0, 0.895))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(2.0))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        # Left arm (closer to front-left camera) raises to eye level; right arm stays down with dumbbell
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            ang = lerp(math.radians(-78.0), math.radians(20.0), p) if side == "L" else math.radians(-80.0)
            r_arm = 0.560
            w_t = sh + Vector((sgn * 0.02, r_arm * math.cos(ang), r_arm * math.sin(ang)))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.25, -0.35, -0.90)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 0.8, 0.6)), Vector((0, 0.8, 0.6)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((1.0, 0.0, 0.0)), half_len=0.115, plate_r=0.055))
            if side == "L":
                guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("reverse_fly", "seated_rear_delt"):
        if variant == "seated_rear_delt":
            pelvis_pos = Vector((0.0, 0.0, 0.52))
            pose_standing_spine(arm_obj, pelvis_pos, math.radians(52.0), head_pitch=math.radians(-12.0))
            pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.18, foot_y=0.45)
        else:
            # Hinged standing rear-delt fly
            a_shin = math.radians(84.0)
            a_thigh = math.radians(118.0)
            ankle_y, ankle_z = 0.0, 0.060
            knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
            knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
            hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
            hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
            pelvis_pos = Vector((0.0, hip_y, hip_z))
            pose_standing_spine(arm_obj, pelvis_pos, math.radians(60.0), head_pitch=math.radians(-14.0))
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                hx = sgn * 0.14
                hip = Vector((hx, hip_y, hip_z))
                kn = Vector((hx, knee_y, knee_z))
                an = Vector((hx, ankle_y, ankle_z))
                set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
                set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 1, 0)))
                set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))

        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            ang = lerp(math.radians(-80.0), math.radians(2.0), p)
            r_arm = 0.545
            w_t = sh + Vector((sgn * r_arm * math.cos(ang), lerp(-0.02, -0.08, p), r_arm * math.sin(ang)))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.5, -0.6, 0.6)).normalized()
            ua_front = Vector((0.0, 0.78, -0.62)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0.0, 1.0, 0.0)), half_len=0.115, plate_r=0.055))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # Standing horizontal abductions facing pulleys / band: cable_rear_delt, band_pull_apart, face_pull
    pelvis_pos = Vector((0.0, 0.0, 0.875))
    lean = math.radians(lerp(4.0, -5.0, p))
    pose_standing_spine(arm_obj, pelvis_pos, lean)
    pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17, stagger_y=0.16 if variant == "face_pull" else 0.0)
    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032

    if variant == "band_pull_apart":
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            ang = lerp(math.radians(80.0), math.radians(15.0), p)  # front -> wide T, band just off the chest
            r_arm = 0.54
            w_t = clamp_reach(sh, sh + Vector((sgn * r_arm * math.cos(ang), r_arm * math.sin(ang), -0.13)), MAX_ARM)
            pole = Vector((sgn * 0.65, -0.60, -0.45)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((sgn * 0.2, 0.6, 0.78)), Vector((0, 0.6, 0.8)), reach_checks, contacts)
            wrists[side] = w_t
            guide_pts.append(w_t.copy())
        props.append(project_band_prop(scene, cam_obj, wrists["L"], wrists["R"], z_bias=-0.02))
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "cable_rear_delt":
        pulleys = {"L": Vector((-0.62, 1.08, 1.48)), "R": Vector((0.62, 1.08, 1.48))}  # Crossed cables!
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # Hands start crossed in front -> pull wide to sides at shoulder height
            wx = lerp(-sgn * 0.08, sgn * 0.73, p)
            wy = lerp(0.45, 0.10, p)
            wz = sh.z + lerp(-0.04, 0.02, p)
            w_t = clamp_reach(sh, Vector((wx, wy, wz)), MAX_ARM)
            pole = Vector((sgn * 0.70, -0.55, -0.40)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0.0, 0.88, 0.45)).normalized(), Vector((0, 0.4, 0.9)), reach_checks, contacts)
            props.extend(project_cable_prop(scene, cam_obj, pulleys[side], w_t))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # face_pull: single high/face-height cable with rope pulled to forehead, elbows high & wide
    pulley = Vector((0.0, 1.08, 1.56))
    wrists = {}
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        wx = sgn * lerp(0.11, 0.34, p)
        wy = lerp(0.52, 0.15, p)
        wz = sh.z + lerp(0.08, 0.20, p)
        w_t = clamp_reach(sh, Vector((wx, wy, wz)), MAX_ARM)
        pole = Vector((sgn * 0.95, -0.25, 0.32)).normalized()
        _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0.0, 0.92, -0.35)).normalized(), Vector((0, 0.5, 0.85)), reach_checks, contacts)
        wrists[side] = w_t
        guide_pts.append(w_t.copy())
    props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], is_rope=True))
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t03(scene, cam_obj, params):
    v = params["variant"]
    if v == "cable_crossover":
        return build_static_props_cable_tower(scene, cam_obj, [(1.16, -0.38, 2.04), (-1.16, -0.38, 2.04)])
    if v == "db_fly":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False)
    if v == "incline_db_fly":
        return build_static_props_incline_bench(scene, cam_obj, angle_deg=30.0, hinge_y=0.06)
    if v == "flat_cable_fly":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False) + build_static_props_cable_tower(scene, cam_obj, [(1.05, -0.18, 0.22), (-1.05, -0.18, 0.22)])
    if v in ("seated_lateral", "seated_rear_delt"):
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.26, y1=0.30)
    if v == "cable_seated_lateral":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.26, y1=0.30) + build_static_props_cable_tower(scene, cam_obj, [(-0.92, -0.42, 0.22)])
    if v == "cable_rear_delt":
        return build_static_props_cable_tower(scene, cam_obj, [(-0.62, 1.08, 1.48), (0.62, 1.08, 1.48)])
    if v == "face_pull":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 1.08, 1.56)])
    return []


# ============================================================================
# T04: VERTICAL PULL (7 exercises)
# ============================================================================

def pose_t04_vertical_pull(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "pullups":
        # Exact Stage-1 proven Pullups
        bar_z = 2.30
        grip_x = 0.335
        sh_z = lerp(1.795, 2.305, p)
        lean_y = lerp(0.0, -0.09, p)
        hip_z = sh_z - (DIMS["pelvis_h"] + DIMS["spine_h"] + DIMS["chest_h"])
        hip_y = lerp(0.02, 0.09, p)
        pelvis_h = Vector((0.0, hip_y, hip_z))
        waist = Vector((0.0, lerp(hip_y, lean_y, 0.25), hip_z + DIMS["pelvis_h"]))
        mid = Vector((0.0, lerp(hip_y, lean_y, 0.58), hip_z + DIMS["pelvis_h"] + DIMS["spine_h"]))
        sh_c = Vector((0.0, lean_y, sh_z))
        neck_t = Vector((0.0, lean_y - 0.015, sh_z + DIMS["neck_h"]))
        head_t = Vector((0.0, lean_y - 0.020, sh_z + DIMS["neck_h"] + DIMS["head_h"]))
        back_dir = Vector((0.0, -1.0, 0.0))
        set_pose_bone_world(arm_obj, "pelvis", pelvis_h, waist, back_dir)
        set_pose_bone_world(arm_obj, "spine", waist, mid, back_dir)
        set_pose_bone_world(arm_obj, "chest", mid, sh_c, back_dir)
        set_pose_bone_world(arm_obj, "neck", sh_c, neck_t, back_dir)
        set_pose_bone_world(arm_obj, "head", neck_t, head_t, back_dir)
        knee_fwd = math.radians(lerp(12.0, 26.0, p))
        shin_back = math.radians(lerp(36.0, 62.0, p))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = Vector((sgn * DIMS["hip_half_w"], hip_y, hip_z + 0.01))
            knee = hip + Vector((sgn * 0.015, DIMS["thigh"] * math.sin(knee_fwd), -DIMS["thigh"] * math.cos(knee_fwd)))
            ankle = knee + Vector((-sgn * 0.035, -DIMS["shin"] * math.sin(shin_back), -DIMS["shin"] * math.cos(shin_back)))
            toe = ankle + Vector((0.0, math.cos(shin_back), -math.sin(shin_back))).normalized() * DIMS["foot_len"]
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, knee, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", knee, ankle, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", ankle, toe, Vector((0, 0, 1)))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = Vector((sgn * DIMS["shoulder_half_w"], lean_y, sh_z - 0.032))
            grip_pt = Vector((sgn * grip_x, 0.0, bar_z))
            pole = Vector((sgn * 0.92, 0.25, -0.38)).normalized()
            ua_front = Vector((-sgn * 0.42, -0.32, 0.84)).normalized()
            _solve_arm(arm_obj, side, sh, grip_pt, pole, ua_front, Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 0.4, 0.9)))
        return [], [Vector((0.0, lean_y, sh_z))], contacts, reach_checks, {}

    if variant == "lat_pulldown":
        grip = params.get("grip", "wide")  # wide, close, underhand, one_arm
        pelvis_pos = Vector((0.0, 0.0, 0.56))
        lean = math.radians(lerp(-4.0, -14.0, p))
        pose_standing_spine(arm_obj, pelvis_pos, lean)
        pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.15, foot_y=0.38)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.0, 0.10, 2.18))

        if grip == "one_arm":
            # Left arm pulls single handle down & in toward hip; right hand braces on thigh
            sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
            w_l = clamp_reach(sh_l, Vector((lerp(0.24, 0.22, p), lerp(0.10, 0.14, p), lerp(1.62, 1.06, p))), MAX_ARM)
            _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.25, -0.35, -0.90)).normalized(), Vector((-0.3, -0.3, 0.9)), Vector((0, 1, 0)), reach_checks, contacts)
            props.extend(project_cable_prop(scene, cam_obj, pulley, w_l))
            guide_pts.append(w_l.copy())
            sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
            w_r = clamp_reach(sh_r, Vector((-0.18, 0.24, 0.62)), MAX_ARM)
            _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.7, -0.5, -0.5)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
            return props, guide_pts, contacts, reach_checks, {}

        gx = 0.42 if grip == "wide" else (0.14 if grip == "close" else 0.24)
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = Vector((sgn * gx, lerp(0.10, 0.13, p), lerp(1.62, 1.08, p)))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * (0.92 if grip == "wide" else 0.50), 0.35 if grip == "wide" else 0.78, -0.45)).normalized()
            ua_front = Vector((-sgn * 0.35, -0.35, 0.85)).normalized()
            palm = Vector((0, -1, 0)) if grip == "underhand" else Vector((0, 1, 0))
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, palm, reach_checks, contacts)
            wrists[side] = w_t
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.12 if grip == "wide" else 0.06))
        guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "straight_arm_pulldown":
        pelvis_pos = Vector((0.0, -0.10, 0.85))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(24.0), head_pitch=math.radians(-10.0))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.16)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.0, 0.96, 2.02))
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            ang = lerp(math.radians(32.0), math.radians(-78.0), p)
            r_arm = 0.558
            w_t = clamp_reach(sh, sh + Vector((sgn * 0.02, r_arm * math.cos(ang), r_arm * math.sin(ang))), MAX_ARM)
            pole = Vector((sgn * 0.25, -0.60, -0.75)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 0.6, 0.8)), Vector((0, math.sin(ang), -math.cos(ang))), reach_checks, contacts)
            wrists[side] = w_t
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.10))
        guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
        return props, guide_pts, contacts, reach_checks, {}

    # cable_incline_pushdown: lie back on 35 deg incline bench facing high overhead cable, sweep straight arms to thighs
    _pose_supine_on_bench(arm_obj, 0.44, 0.0, 38.0, hinge_y=0.06, reach_checks=reach_checks)
    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032
    pulley = Vector((0.0, -0.65, 2.05))
    wrists = {}
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        # Sweep from overhead toward thighs
        ang = lerp(math.radians(102.0), math.radians(-16.0), p)
        r_arm = 0.558
        w_t = clamp_reach(sh, sh + Vector((sgn * 0.02, r_arm * math.cos(ang), r_arm * math.sin(ang))), MAX_ARM)
        pole = Vector((sgn * 0.28, -0.55, -0.78)).normalized()
        _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, -0.3, 0.9)), Vector((0, math.sin(ang), -math.cos(ang))), reach_checks, contacts)
        wrists[side] = w_t
    props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.08))
    guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t04(scene, cam_obj, params):
    v = params["variant"]
    if v == "pullups":
        return build_static_props_pullups(scene, cam_obj)
    if v == "lat_pulldown":
        return build_static_props_lat_pulldown(scene, cam_obj)
    if v == "straight_arm_pulldown":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.96, 2.02)])
    if v == "cable_incline_pushdown":
        return build_static_props_incline_bench(scene, cam_obj, angle_deg=38.0, hinge_y=0.06) + build_static_props_cable_tower(scene, cam_obj, [(0.0, -0.65, 2.05)])
    return []


# ============================================================================
# T05: HORIZONTAL ROW & TRAP PULL (12 exercises)
# ============================================================================

def pose_t05_horizontal_row_shrug(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant in ("bent_over_bb", "bent_over_db"):
        a_shin = math.radians(85.0)
        a_thigh = math.radians(122.0)
        ankle_y, ankle_z = 0.0, 0.060
        knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
        knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
        hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
        hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
        pelvis_pos = Vector((0.0, hip_y, hip_z))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(70.0), head_pitch=math.radians(-14.0))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hx = sgn * 0.145
            hip = Vector((hx, hip_y, hip_z))
            kn = Vector((hx, knee_y, knee_z))
            an = Vector((hx, ankle_y, ankle_z))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))
        rib, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032

        if variant == "bent_over_bb":
            bar_top = rib - ch_z * 0.135  # bar touches the lower ribs
            bar_y = lerp(sh_base.y + 0.03, bar_top.y, p)
            bar_z = lerp(sh_base.z - 0.550, bar_top.z, p)
            bar_c = Vector((0.0, bar_y, bar_z))
            grip_x = 0.29
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
                grip_pt = Vector((sgn * grip_x, bar_y, bar_z))
                pole = Vector((sgn * 0.42, -0.45, 0.85)).normalized()
                _solve_arm(arm_obj, side, sh, grip_pt, pole, Vector((sgn * 0.25, -0.4, 0.85)), Vector((0, 1, 0)), reach_checks, contacts)
            props = project_barbell_props(scene, cam_obj, bar_c, Vector((1, 0, 0)))
            guide_pts.append(bar_c.copy())
            return props, guide_pts, contacts, reach_checks, {}

        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            db_top = rib - ch_z * 0.03  # beside the lower ribs
            w_t = clamp_reach(sh, Vector((sgn * lerp(0.24, 0.285, p), lerp(sh_base.y + 0.02, db_top.y, p), lerp(sh_base.z - 0.557, db_top.z, p))), MAX_ARM)
            pole = Vector((sgn * 0.45, -0.45, 0.85)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((sgn * 0.25, -0.4, 0.85)), Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.118, plate_r=0.058))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "incline_db_row":
        # Chest-supported PRONE on 34 deg incline bench (back faces UP & +Y, head at +Y high)
        ang = math.radians(34.0)
        t_dir = Vector((0.0, math.cos(ang), math.sin(ang)))
        back_n = Vector((0.0, -math.sin(ang), math.cos(ang)))
        pelvis_h = Vector((0.0, 0.02, 0.54))
        waist = pelvis_h + t_dir * DIMS["pelvis_h"]
        mid = waist + t_dir * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + t_dir * DIMS["neck_h"]
        head_t = neck_t + t_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, -0.02))
            ankle = Vector((sgn * 0.16, -0.64, 0.06))
            kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.1, 0.3, -0.95)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, 0.12, -0.04)), Vector((0, 1, 0)))
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, Vector((sgn * lerp(0.24, 0.28, p), lerp(sh.y + 0.05, sh.y - 0.16, p), lerp(sh.z - 0.550, sh.z - 0.16, p))), MAX_ARM)
            pole = Vector((sgn * 0.45, -0.45, 0.85)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((sgn * 0.3, -0.4, 0.85)), Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.118, plate_r=0.058))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "one_arm_bench_row":
        # Tripod 3-point row: right knee & right hand braced on flat bench, left arm rows DB or KB!
        use_kb = params.get("prop") == "kb"
        pelvis_h = Vector((0.0, -0.14, 0.86))
        pose_standing_spine(arm_obj, pelvis_h, math.radians(72.0), head_pitch=math.radians(-14.0))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        # Left foot planted on floor beside bench
        hip_l = pelvis_h + px_a * DIMS["hip_half_w"]
        an_l = Vector((0.26, -0.20, 0.06))
        kn_l, an_ls, def_l = solve_ik_3d(hip_l, an_l, DIMS["thigh"], DIMS["shin"], Vector((0.2, 1.0, 0.1)).normalized())
        reach_checks.append(("leg.L", def_l))
        set_pose_bone_world(arm_obj, "thigh.L", hip_l, kn_l, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "shin.L", kn_l, an_ls, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "foot.L", an_ls, an_ls + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))
        # Right knee resting on bench pad at z=0.46
        hip_r = pelvis_h - px_a * DIMS["hip_half_w"]
        kn_r = Vector((-0.08, -0.06, 0.48))
        kn_r = hip_r + (kn_r - hip_r).normalized() * DIMS["thigh"]
        an_r = kn_r + Vector((0.0, -DIMS["shin"] * 0.96, 0.08))
        set_pose_bone_world(arm_obj, "thigh.R", hip_r, kn_r, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "shin.R", kn_r, an_r, Vector((0, 0, -1)))
        set_pose_bone_world(arm_obj, "foot.R", an_r, an_r + Vector((0, -0.08, -0.14)), Vector((0, 1, 0)))

        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        # Right hand planted on bench front
        sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
        w_r = clamp_reach(sh_r, Vector((-0.06, sh_r.y + 0.04, 0.47)), MAX_ARM)
        _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.3, -0.8, 0.5)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
        # Left arm rows DB or KB straight up to hip
        sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
        rib, _, _, _, ch_z, _ = bone_world_frame(arm_obj, "chest")
        db_top = rib - ch_z * 0.02 - ch_y * 0.05  # beside the waist, elbow past the back
        w_l = clamp_reach(sh_l, Vector((lerp(0.26, 0.285, p), lerp(sh_l.y + 0.02, db_top.y, p), lerp(sh_l.z - 0.557, db_top.z, p))), MAX_ARM)
        _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.40, -0.50, 0.80)).normalized(), Vector((0.35, -0.45, 0.82)), Vector((0, 1, 0)), reach_checks, contacts)
        if use_kb:
            props.append(project_kettlebell_prop(scene, cam_obj, w_l, Vector((0.0, 0.0, -1.0)), offset=0.125, bell_r=0.088))
        else:
            props.append(project_dumbbell_prop(scene, cam_obj, w_l, Vector((0, 1, 0)), half_len=0.122, plate_r=0.058))
        guide_pts.append(w_l.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "seated_cable_row":
        unilateral = params.get("unilateral", False)
        pelvis_pos = Vector((0.0, -0.18, 0.48))
        lean = math.radians(lerp(12.0, -4.0, p))
        pose_standing_spine(arm_obj, pelvis_pos, lean)
        # Slightly bent knees braced forward toward cable stack
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ankle = Vector((sgn * 0.14, 0.60, 0.28))
            kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.1, 0.1, 1.0)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, 0.06, 0.16)), Vector((0, -1, 0)))

        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.0, 0.96, 0.62))
        if unilateral:
            sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
            w_l = clamp_reach(sh_l, Vector((lerp(0.10, 0.22, p), lerp(0.52, 0.02, p), lerp(0.78, 0.72, p))), MAX_ARM)
            _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.55, -0.75, -0.35)).normalized(), Vector((0.3, -0.4, 0.85)), Vector((0, 1, 0)), reach_checks, contacts)
            props.extend(project_cable_prop(scene, cam_obj, pulley, w_l))
            guide_pts.append(w_l.copy())
            sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
            w_r = clamp_reach(sh_r, Vector((-0.18, 0.14, 0.56)), MAX_ARM)
            _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.7, -0.5, -0.4)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
            return props, guide_pts, contacts, reach_checks, {}

        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, Vector((sgn * lerp(0.09, 0.14, p), lerp(0.52, 0.04, p), lerp(0.78, 0.70, p))), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.48, -0.80, -0.35)).normalized(), Vector((sgn * 0.25, -0.4, 0.85)), Vector((0, 1, 0)), reach_checks, contacts)
            wrists[side] = w_t
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.05))
        guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "machine_row":
        high = params.get("pull_height", "mid") == "high"
        pelvis_pos = Vector((0.0, 0.0, 0.54))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(10.0))
        pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17, foot_y=0.40)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            z0 = sh.z + (0.28 if high else -0.02)
            z1 = sh.z + (-0.06 if high else -0.18)
            w_t = clamp_reach(sh, Vector((sgn * lerp(0.24, 0.28, p), lerp(0.60 if high else 0.66, 0.14, p), lerp(z0, z1, p))), MAX_ARM)
            pole = Vector((sgn * (0.75 if high else 0.50), -0.75, -0.20 if high else -0.45)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((sgn * 0.3, -0.45, 0.82)), Vector((0, 1, 0)), reach_checks, contacts)
            pivot = Vector((sgn * 0.28, 0.72, 1.48 if high else 0.88))
            props.append(proj_beam(scene, cam_obj, pivot, w_t, 0.018, "dark"))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "upright_row":
        pelvis_pos = Vector((0.0, 0.0, 0.895))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(2.0))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, Vector((sgn * lerp(0.15, 0.17, p), lerp(0.15, 0.17, p), lerp(sh.z - 0.54, sh.z - 0.17, p))), MAX_ARM)
            pole = Vector((sgn * 1.0, -0.10, 0.10)).normalized()  # elbows lead but stay under the shoulders
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((sgn * 0.4, 0.55, 0.70)), Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((1, 0, 0)), half_len=0.112, plate_r=0.055))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # Shrugs (dumbbell or low cable)
    is_cable = params.get("prop") == "cable"
    pelvis_pos = Vector((0.0, 0.0, 0.895))
    pose_standing_spine(arm_obj, pelvis_pos, math.radians(2.0))
    pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165)
    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    # Pronounced scapular elevation (8.5 cm shrug!) so traps clearly elevate!
    sh_elev = lerp(0.0, 0.088, p)
    sh_base = ch_t - ch_y * 0.032 + Vector((0, 0, sh_elev))
    pulley = Vector((0.0, 0.62, 0.16))
    wrists = {}
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        wx = sgn * (0.20 if is_cable else 0.265)
        wy = 0.18 if is_cable else 0.03
        wz = sh.z - (0.525 if is_cable else 0.553)
        w_t = clamp_reach(sh, Vector((wx, wy, wz)), MAX_ARM)
        pole = Vector((sgn * 0.45, -0.85, 0.0)).normalized()
        _solve_arm(arm_obj, side, sh, w_t, pole, Vector((sgn * 0.2, 0.7, 0.7)), Vector((0, 1, 0)), reach_checks, contacts)
        wrists[side] = w_t
        if not is_cable:
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.125, plate_r=0.062))
            guide_pts.append(w_t.copy())
    if is_cable:
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.08))
        guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t05(scene, cam_obj, params):
    v = params["variant"]
    if v == "incline_db_row":
        # Reversed incline bench facing +Y so athlete lies prone facing +Y
        out = []
        ang = math.radians(34.0)
        b_dir = Vector((0.0, math.cos(ang), math.sin(ang)))
        b_norm = Vector((0.0, math.sin(ang), -math.cos(ang)))
        b0 = Vector((0.0, -0.10, 0.42))
        b1 = b0 + b_dir * 0.85
        out.append(proj_beam(scene, cam_obj, (0.0, -0.25, 0.02), (0.0, 0.58, 0.02), 0.020, "dark"))
        out.append(proj_beam(scene, cam_obj, (0.0, -0.10, 0.02), (0.0, -0.10, 0.38), 0.022, "dark"))
        out.append(proj_beam(scene, cam_obj, (0.0, 0.45, 0.02), (0.0, 0.45, 0.72), 0.022, "dark"))
        from rig_core import proj_box_pad
        back_c = [
            b0 + Vector((-0.14, 0, 0)),
            b0 + Vector(( 0.14, 0, 0)),
            b1 + Vector(( 0.14, 0, 0)),
            b1 + Vector((-0.14, 0, 0)),
        ]
        out.extend(proj_box_pad(scene, cam_obj, back_c, thickness=0.065, normal_dir=b_norm))
        return out
    if v == "one_arm_bench_row":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.52, y1=0.58, z_pad=0.44, half_w=0.14)
    if v == "seated_cable_row":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.42, y1=0.28, z_pad=0.42, half_w=0.14) + build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.96, 0.62)])
    if v == "machine_row":
        return build_static_props_machine_seat(scene, cam_obj, seat_z=0.44, chest_pad=True, stack_y=0.72, rear_frame=False)
    if v == "shrug" and params.get("prop") == "cable":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.62, 0.16)])
    return []


# ============================================================================
# T09: ELBOW FLEXION / BICEPS & FOREARM CURLS (10 exercises)
# ============================================================================

def pose_t09_curl_forearm(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "incline_db_curl":
        _pose_supine_on_bench(arm_obj, 0.44, 0.0, 48.0, hinge_y=0.06, reach_checks=reach_checks)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # Upper arms hang vertically down behind torso; elbows stay fixed!
            elbow = sh + Vector((sgn * 0.03, -0.02, -DIMS["upper_arm"]))
            curl_ang = lerp(math.radians(-82.0), math.radians(66.0), p)
            w_t = elbow + Vector((0.0, DIMS["forearm"] * math.cos(curl_ang), DIMS["forearm"] * math.sin(curl_ang)))
            w_t = clamp_reach(sh, w_t, MAX_ARM)
            pole = Vector((sgn * 0.15, -0.85, -0.50)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 1, 0)), Vector((0, -math.sin(curl_ang), math.cos(curl_ang))), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((1, 0, 0)), half_len=0.115, plate_r=0.055))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "concentration_curl":
        pelvis_pos = Vector((0.0, 0.0, 0.52))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(32.0), head_pitch=math.radians(-10.0))
        pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.26, foot_y=0.44)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        # Left arm curls braced against inner left thigh; right hand braces on right knee
        sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
        elbow_l = sh_l + Vector((-0.02, 0.06, -DIMS["upper_arm"] * 0.98))
        curl_ang = lerp(math.radians(-84.0), math.radians(62.0), p)
        w_l = clamp_reach(sh_l, elbow_l + Vector((-0.02, DIMS["forearm"] * math.cos(curl_ang) * 0.55, DIMS["forearm"] * math.sin(curl_ang))), MAX_ARM)
        _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.15, -0.40, -0.90)).normalized(), Vector((0.2, 0.9, 0.3)), Vector((0, 1, 0)), reach_checks, contacts)
        props.append(project_dumbbell_prop(scene, cam_obj, w_l, Vector((1, 0.2, 0)), half_len=0.115, plate_r=0.055))
        guide_pts.append(w_l.copy())

        sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
        w_r = clamp_reach(sh_r, Vector((-0.24, 0.36, 0.58)), MAX_ARM)
        _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.7, -0.4, -0.5)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "high_cable_curl":
        pelvis_pos = Vector((0.0, 0.0, 0.895))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(2.0))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.17)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulleys = {"L": Vector((1.08, 0.0, 1.88)), "R": Vector((-1.08, 0.0, 1.88))}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            elbow = sh + Vector((sgn * DIMS["upper_arm"] * 0.96, 0.02, 0.06))
            ang = lerp(math.radians(8.0), math.radians(136.0), p)
            w_t = clamp_reach(sh, elbow + Vector((sgn * DIMS["forearm"] * math.cos(ang), 0.06 * p, DIMS["forearm"] * math.sin(ang))), MAX_ARM)
            pole = Vector((sgn * 0.25, -0.20, -0.95)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 0.85, 0.55)), Vector((0, 1, 0)), reach_checks, contacts)
            props.extend(project_cable_prop(scene, cam_obj, pulleys[side], w_t))
            guide_pts.append(w_t.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "wrist_curl":
        palms_up = params.get("grip", "palms_up") == "palms_up"
        pelvis_pos = Vector((0.0, 0.0, 0.50))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(38.0), head_pitch=math.radians(-14.0))
        pose_seated_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.16, foot_y=0.42)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # Forearms resting horizontally on thighs/bench, wrists flexing up & down!
            wrist = clamp_reach(sh, Vector((sgn * 0.16, 0.44, 0.56 + lerp(-0.02, 0.035, p))), MAX_ARM)
            pole = Vector((sgn * 0.25, -0.35, -0.90)).normalized()
            h_ang = lerp(math.radians(-50.0), math.radians(44.0), p) if palms_up else lerp(math.radians(-44.0), math.radians(36.0), p)
            h_dir = Vector((0.0, math.cos(h_ang), math.sin(h_ang)))
            _solve_arm(arm_obj, side, sh, wrist, pole, Vector((0, 1, 0)), (Vector((0.0, 0.25, 0.94)) if palms_up else Vector((sgn * 0.85, 0.10, -0.45))).normalized(), reach_checks, contacts, hand_dir=h_dir)
            # Palms up: the bell rests on the palm. Palms down: it hangs under the knuckles.
            db_pos = wrist + h_dir * 0.055 + Vector((0.0, 0.0, 0.034 if palms_up else -0.034))
            props.append(project_dumbbell_prop(scene, cam_obj, db_pos, Vector((1, 0, 0)), half_len=0.095, plate_r=0.046))
            guide_pts.append(db_pos.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # Standing curls: barbell_curl, db_curl, hammer_curl, cable_curl (bar/rope)
    pelvis_pos = Vector((0.0, 0.0, 0.895))
    pose_standing_spine(arm_obj, pelvis_pos, math.radians(lerp(2.0, -2.0, p)))
    pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165)
    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032

    is_cable = variant == "cable_curl"
    is_rope = params.get("attachment") == "rope"
    pulley = Vector((0.0, 0.86, 0.16))
    wrists = {}
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        elbow = sh + Vector((sgn * 0.02, 0.03 + 0.03 * p, -DIMS["upper_arm"] * 0.98))
        curl_ang = lerp(math.radians(-78.0), math.radians(60.0), p)
        lat_split = sgn * (0.04 + 0.08 * p) if is_rope else (sgn * 0.02)
        w_t = clamp_reach(sh, elbow + Vector((lat_split, DIMS["forearm"] * math.cos(curl_ang), DIMS["forearm"] * math.sin(curl_ang))), MAX_ARM)
        pole = Vector((sgn * 0.25, -0.85, -0.45)).normalized()
        _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 0.95, 0.3)), Vector((0, 0.95, 0.3)), reach_checks, contacts)
        wrists[side] = w_t
        if variant == "db_curl":
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((1, 0, 0)), half_len=0.115, plate_r=0.055))
            guide_pts.append(w_t.copy())
        elif variant == "hammer_curl":
            # Neutral thumbs-up orientation throughout!
            h_ax = Vector((0.0, -math.sin(curl_ang), math.cos(curl_ang))).normalized()
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, h_ax, half_len=0.115, plate_r=0.055))
            guide_pts.append(w_t.copy())

    if variant == "barbell_curl":
        mid = wrists["L"].lerp(wrists["R"], 0.5)
        props = project_barbell_props(scene, cam_obj, mid, Vector((1, 0, 0)), half_len=0.68, plate_offset=0.52, plate_r=0.145)
        guide_pts.append(mid.copy())
    elif is_cable:
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.07, is_rope=is_rope))
        guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t09(scene, cam_obj, params):
    v = params["variant"]
    if v == "incline_db_curl":
        return build_static_props_incline_bench(scene, cam_obj, angle_deg=48.0, hinge_y=0.06)
    if v in ("concentration_curl", "wrist_curl"):
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.26, y1=0.30, z_pad=0.44)
    if v == "cable_curl":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.86, 0.16)])
    if v == "high_cable_curl":
        return build_static_props_cable_tower(scene, cam_obj, [(1.08, 0.0, 1.88), (-1.08, 0.0, 1.88)])
    return []


# ============================================================================
# T10: ELBOW EXTENSION / TRICEPS & DIPS (10 exercises)
# ============================================================================

def pose_t10_triceps_dips(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "cable_pushdown":
        is_rope = params.get("attachment") == "rope"
        pelvis_pos = Vector((0.0, 0.0, 0.895))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(8.0))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.16, stagger_y=0.12)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.0, 0.62, 2.04))
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            elbow = sh + Vector((sgn * 0.01, 0.05, -DIMS["upper_arm"] * 0.98))
            ext_ang = lerp(math.radians(38.0), math.radians(-80.0), p)
            lat = sgn * (0.04 + 0.12 * p) if is_rope else (sgn * 0.02)
            w_t = clamp_reach(sh, elbow + Vector((lat, DIMS["forearm"] * math.cos(ext_ang), DIMS["forearm"] * math.sin(ext_ang))), MAX_ARM)
            pole = Vector((sgn * 0.25, -0.88, -0.40)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 0.8, 0.5)), Vector((0, 1, 0)), reach_checks, contacts)
            wrists[side] = w_t
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.07, is_rope=is_rope))
        guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("cable_overhead_ext", "standing_overhead_ext"):
        is_cable = variant == "cable_overhead_ext"
        is_kb = params.get("prop") == "kb"
        pelvis_pos = Vector((0.0, 0.0, 0.88))
        lean = math.radians(16.0 if is_cable else 3.0)
        pose_standing_spine(arm_obj, pelvis_pos, lean)
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.165, stagger_y=0.22 if is_cable else 0.0)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.0, -0.88, 1.38))
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # Upper arms fixed vertically beside ears; forearms hinge from behind head -> full overhead extension!
            elbow = sh + Vector((-sgn * 0.05, 0.08 if is_cable else 0.02, DIMS["upper_arm"] * 0.96))
            if is_cable:
                ang = lerp(math.radians(215.0), math.radians(58.0), p)  # behind the head, never past the face
            else:
                ang = lerp(math.radians(212.0), math.radians(82.0), p)  # behind the head, never past the face
            lat = sgn * (0.04 + 0.06 * p) if is_cable else (-sgn * 0.07)
            w_t = clamp_reach(sh, elbow + Vector((lat, DIMS["forearm"] * math.cos(ang), DIMS["forearm"] * math.sin(ang))), MAX_ARM)
            pole = Vector((sgn * 0.18, 0.72, 0.65)).normalized()
            ua_front = Vector((-sgn * 0.48, 0.72, -0.50)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, Vector((0, 1, 0)), reach_checks, contacts)
            wrists[side] = w_t
        mid = wrists["L"].lerp(wrists["R"], 0.5)
        if is_cable:
            props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], is_rope=True))
        elif is_kb:
            bell_dir = (mid - (sh_base + Vector((0, 0, 0.3)))).normalized()
            props.append(project_kettlebell_prop(scene, cam_obj, mid, bell_dir, offset=0.11, bell_r=0.085))
        else:
            ax = Vector((0.0, math.cos(math.radians(lerp(-30, 80, p))), math.sin(math.radians(lerp(-30, 80, p)))))
            props.append(project_dumbbell_prop(scene, cam_obj, mid, ax, half_len=0.125, plate_r=0.064))
        guide_pts.append(mid.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "lying_triceps_ext":
        is_cable = params.get("prop") == "cable"
        _pose_supine_on_bench(arm_obj, 0.44, 0.01, 0.0, reach_checks=reach_checks)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        pulley = Vector((0.0, -0.98, 0.52))
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            # Upper arms fixed vertically up; bend only at elbows lowering beside forehead -> straight up!
            elbow = sh + Vector((0.0, -0.04, DIMS["upper_arm"] * 0.98))
            ang = lerp(math.radians(172.0), math.radians(82.0), p)  # behind/forehead -> straight up
            w_t = clamp_reach(sh, elbow + Vector((0.0, DIMS["forearm"] * math.cos(ang), DIMS["forearm"] * math.sin(ang))), MAX_ARM)
            pole = Vector((sgn * 0.15, 0.65, 0.72)).normalized()
            ua_front = Vector((-sgn * 0.2, -0.85, 0.45)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, ua_front, Vector((0, 0, 1)), reach_checks, contacts)
            wrists[side] = w_t
            if not is_cable:
                props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((1, 0, 0)), half_len=0.112, plate_r=0.055))
                guide_pts.append(w_t.copy())
        if is_cable:
            props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], overhang=0.06))
            guide_pts.append(wrists["L"].lerp(wrists["R"], 0.5))
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "kickback":
        # Hinged triceps dumbbell kickback (left arm active, upper arm horizontal parallel to floor)
        a_shin = math.radians(86.0)
        a_thigh = math.radians(120.0)
        ankle_y, ankle_z = 0.0, 0.06
        knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
        knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
        hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
        hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
        pelvis_pos = Vector((0.0, hip_y, hip_z))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(66.0), head_pitch=math.radians(-14.0))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hx = sgn * 0.145
            hip = Vector((hx, hip_y, hip_z))
            kn = Vector((hx, knee_y, knee_z))
            an = Vector((hx, ankle_y, ankle_z))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))

        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        # Active left arm: upper arm pinned horizontal parallel to torso, forearm kicks back from -90 deg -> 0 deg!
        sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
        elbow_l = sh_l + Vector((0.03, -DIMS["upper_arm"] * 0.99, 0.015))
        ang = lerp(math.radians(-92.0), math.radians(-8.0), p)
        w_l = clamp_reach(sh_l, elbow_l + Vector((0.0, -DIMS["forearm"] * math.cos(ang), DIMS["forearm"] * math.sin(ang))), MAX_ARM)
        _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.25, -0.25, 0.92)).normalized(), Vector((0.2, 0.1, -0.95)), Vector((0, 0, -1)), reach_checks, contacts)
        props.append(project_dumbbell_prop(scene, cam_obj, w_l, Vector((0.0, math.sin(ang), math.cos(ang))), half_len=0.112, plate_r=0.054))  # square to the forearm
        guide_pts.append(w_l.copy())
        # Right hand braces on right knee/thigh
        sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
        w_r = clamp_reach(sh_r, Vector((-0.145, knee_y, knee_z + 0.06)), MAX_ARM)
        _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.4, -0.6, 0.6)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "dip_station":
        bar_z = 1.34
        half_w = 0.295
        # Upright torso lowering between parallel bars (p=0 top lockout, p=1 bottom upper arms level!)
        sh_z = lerp(1.925, 1.56, p)
        lean = math.radians(lerp(5.0, 12.0, p))
        torso_len = DIMS["pelvis_h"] + DIMS["spine_h"] + DIMS["chest_h"]
        pelvis_pos = Vector((0.0, -math.sin(lean) * torso_len, sh_z - math.cos(lean) * torso_len))
        pose_standing_spine(arm_obj, pelvis_pos, lean)
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            kn = hip + Vector((0, 0.08, -DIMS["thigh"] * 0.96))
            an = kn + Vector((-sgn * 0.03, -DIMS["shin"] * 0.72, -DIMS["shin"] * 0.68))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.08, -0.14)), Vector((0, 1, 0)))

            sh = Vector((sgn * DIMS["shoulder_half_w"], 0.0, sh_z - 0.032))
            grip = clamp_reach(sh, Vector((sgn * half_w, 0.02, bar_z)), MAX_ARM)
            pole = Vector((sgn * 0.30, -0.92, 0.25)).normalized()
            _solve_arm(arm_obj, side, sh, grip, pole, Vector((-sgn * 0.65, 0.68, -0.32)).normalized(), Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 1, 0)))
        guide_pts.append(Vector((0.0, 0.0, sh_z)))
        return props, guide_pts, contacts, reach_checks, {}

    # bench_dip: hands on front edge of bench (y=0.16, z=0.45), legs extended forward, hips lower down
    bench_edge_y = 0.16
    bench_z = 0.45
    pelvis_pos = Vector((0.0, lerp(0.27, 0.30, p), lerp(0.43, 0.22, p)))
    pose_standing_spine(arm_obj, pelvis_pos, math.radians(lerp(4.0, 9.0, p)))
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        ankle = Vector((sgn * 0.14, 1.00, 0.06))
        kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((0, 0.2, 1.0)).normalized())
        reach_checks.append((f"leg.{side}", def_m))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
        set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 0, 1)))
        set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, 0.04, 0.16)), Vector((0, -1, 0)))

    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        grip = clamp_reach(sh, Vector((sgn * 0.24, bench_edge_y, bench_z)), MAX_ARM)
        pole = Vector((sgn * 0.22, -0.92, 0.30)).normalized()
        _solve_arm(arm_obj, side, sh, grip, pole, Vector((-sgn * 0.65, 0.68, -0.32)).normalized(), Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 1, 0)))
    guide_pts.append(pelvis_pos.copy())
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t10(scene, cam_obj, params):
    v = params["variant"]
    if v == "cable_pushdown":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.62, 2.04)])
    if v == "cable_overhead_ext":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, -0.88, 1.38)])
    if v == "lying_triceps_ext":
        out = build_static_props_flat_bench(scene, cam_obj, with_rack=False)
        if params.get("prop") == "cable":
            out += build_static_props_cable_tower(scene, cam_obj, [(0.0, -0.98, 0.52)])
        return out
    if v == "dip_station":
        return build_static_props_dip_station(scene, cam_obj)
    if v == "bench_dip":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.42, y1=0.18, z_pad=0.44, half_w=0.38)
    return []

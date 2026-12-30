"""Lower-body & core parametric 3D biomechanical templates (T06-T08, T11-T12).

Covers hip hinges, squats/lunges/leg-press, glute/hamstring/quad/calf isolation,
rotational/lateral core, and floor/hanging core flexion & isometrics.
"""

import math
from mathutils import Vector

from rig_core import (
    DIMS,
    bone_world_frame,
    build_static_props_box,
    build_static_props_cable_tower,
    build_static_props_flat_bench,
    build_static_props_leg_press,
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
    project_trap_bar_props,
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
# T06: HIP HINGE & POSTERIOR CHAIN (6 exercises)
# ============================================================================

def pose_t06_hip_hinge(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "floor_hyperextension":
        # Prone superman/back extension on floor: lift chest & legs together!
        lift_t = p
        pelvis_pos = Vector((0.0, 0.0, 0.115))
        # Torso extends along +Y and arcs UP as p goes 0->1
        chest_ang = math.radians(lerp(4.0, 30.0, lift_t))
        leg_ang = math.radians(lerp(3.0, 24.0, lift_t))
        t_dir = Vector((0.0, math.cos(chest_ang), math.sin(chest_ang)))
        back_n = Vector((0.0, -math.sin(chest_ang), math.cos(chest_ang)))
        waist = pelvis_pos + Vector((0, math.cos(chest_ang * 0.4), math.sin(chest_ang * 0.4))) * DIMS["pelvis_h"]
        mid = waist + Vector((0, math.cos(chest_ang * 0.8), math.sin(chest_ang * 0.8))) * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + t_dir * DIMS["neck_h"]
        head_t = neck_t + t_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_pos, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)

        l_dir = Vector((0.0, -math.cos(leg_ang), math.sin(leg_ang)))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            kn = hip + l_dir * DIMS["thigh"]
            an = kn + l_dir * DIMS["shin"]
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, -0.10, -0.12)), Vector((0, 0, 1)))
            # Hands lightly by temples / reaching slightly forward
            sh = sh_c - t_dir * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
            w_t = clamp_reach(sh, neck_t + Vector((sgn * 0.22, 0.16, 0.06)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.9, -0.2, 0.4)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks)
        guide_pts.append(sh_c.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("rdl", "stiff_leg_db"):
        # Exact Stage-1 proven RDL analytical thigh/shin-grazing solver!
        is_db = variant == "stiff_leg_db"
        # Soft knees only: about 24 deg of bend at the bottom of the RDL, 15 deg stiff-legged.
        a_shin = math.radians(lerp(87.0, 92.0 if is_db else 94.0, p))
        a_thigh = math.radians(lerp(93.0, 107.0 if is_db else 118.0, p))
        a_torso = math.radians(lerp(87.0, 20.0, p))
        a_head = math.radians(lerp(87.0, 21.0, p))
        ankle_y, ankle_z = 0.00, 0.060
        knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
        knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
        hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
        hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
        t_dir = Vector((0.0, math.cos(a_torso), math.sin(a_torso)))
        back_n = Vector((0.0, -math.sin(a_torso), math.cos(a_torso)))
        pelvis_h = Vector((0.0, hip_y, hip_z))
        waist = pelvis_h + t_dir * DIMS["pelvis_h"]
        mid = waist + t_dir * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + t_dir * DIMS["neck_h"]
        h_dir = Vector((0.0, math.cos(a_head), math.sin(a_head)))
        head_t = neck_t + h_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)
        set_pose_bone_world(arm_obj, "head", neck_t, head_t, Vector((0, -math.sin(a_head), math.cos(a_head))))
        toe_y = ankle_y + DIMS["foot_len"]
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hx = sgn * 0.115
            hip = Vector((hx, hip_y, hip_z))
            kn = Vector((hx, knee_y, knee_z))
            an = Vector((hx, ankle_y, ankle_z))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, Vector((hx, toe_y, ankle_z)), Vector((0, 0, 1)))

        sh_y = sh_c.y - 0.02 * math.cos(a_torso)
        sh_z = sh_c.z - 0.02 * math.sin(a_torso)
        grip_x = 0.255
        arm_target_len = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.992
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
        bar_c = Vector((0.0, bar_y, bar_z))
        bar_leg_gap_m = abs(bar_y - leg_front_at_z(bar_z))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = Vector((sgn * DIMS["shoulder_half_w"], sh_y, sh_z))
            grip_pt = Vector((sgn * grip_x, bar_y, bar_z))
            _solve_arm(arm_obj, side, sh, grip_pt, Vector((sgn * 0.18, -1.0, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 0, -1)))
            if is_db:
                props.append(project_dumbbell_prop(scene, cam_obj, grip_pt, Vector((1, 0, 0)), half_len=0.118, plate_r=0.056))
        if not is_db:
            props = project_barbell_props(scene, cam_obj, bar_c, Vector((1, 0, 0)))
        extra_qa = {"bar_y": float(bar_y), "toe_y": float(toe_y), "bar_leg_gap_mm": float(bar_leg_gap_m * 1000.0)}
        return props, [bar_c.copy()], contacts, reach_checks, extra_qa

    if variant in ("barbell_deadlift", "trap_bar_deadlift"):
        is_trap = variant == "trap_bar_deadlift"
        # p=0 floor setup (plates resting on floor z=0.205), p=1 tall lockout!
        a_shin = math.radians(lerp(72.0 if is_trap else 76.0, 88.0, p))
        a_thigh = math.radians(lerp(154.0 if is_trap else 148.0, 94.0, p))
        a_torso = math.radians(lerp(42.0 if is_trap else 34.0, 87.0, p))
        ankle_y, ankle_z = 0.0, 0.060
        knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
        knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
        hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
        hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
        t_dir = Vector((0.0, math.cos(a_torso), math.sin(a_torso)))
        back_n = Vector((0.0, -math.sin(a_torso), math.cos(a_torso)))
        pelvis_h = Vector((0.0, hip_y, hip_z))
        waist = pelvis_h + t_dir * DIMS["pelvis_h"]
        mid = waist + t_dir * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + t_dir * DIMS["neck_h"]
        head_t = neck_t + t_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hx = sgn * (0.14 if is_trap else 0.13)
            set_pose_bone_world(arm_obj, f"thigh.{side}", Vector((hx, hip_y, hip_z)), Vector((hx, knee_y, knee_z)), Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", Vector((hx, knee_y, knee_z)), Vector((hx, ankle_y, ankle_z)), Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", Vector((hx, ankle_y, ankle_z)), Vector((hx, ankle_y + DIMS["foot_len"], ankle_z)), Vector((0, 0, 1)))

        sh_y = sh_c.y - 0.02 * math.cos(a_torso)
        sh_z = sh_c.z - 0.02 * math.sin(a_torso)
        grip_x = 0.33 if is_trap else 0.27
        bar_y = 0.04 if is_trap else lerp(0.145, 0.105, p)
        arm_len = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.99
        dx = grip_x - DIMS["shoulder_half_w"]
        dy = bar_y - sh_y
        dz = math.sqrt(max(0.05, arm_len * arm_len - dx * dx - dy * dy))
        bar_z = max(0.215, sh_z - dz)
        bar_c = Vector((0.0, bar_y, bar_z))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = Vector((sgn * DIMS["shoulder_half_w"], sh_y, sh_z))
            grip_pt = clamp_reach(sh, Vector((sgn * grip_x, bar_y, bar_z)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip_pt, Vector((sgn * 0.2, -1.0, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 0, -1)))
        props = project_trap_bar_props(scene, cam_obj, bar_c) if is_trap else project_barbell_props(scene, cam_obj, bar_c, Vector((1, 0, 0)))
        guide_pts.append(bar_c.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # pull_through: facing AWAY from low cable behind athlete (-Y), cable routed between legs!
    # p=0 hinged back (hands pulled back between legs), p=1 hips snapped forward upright!
    a_shin = math.radians(lerp(94.0, 87.0, p))
    a_thigh = math.radians(lerp(132.0, 93.0, p))
    a_torso = math.radians(lerp(28.0, 87.0, p))
    ankle_y, ankle_z = 0.0, 0.06
    knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
    knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
    hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
    hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
    t_dir = Vector((0.0, math.cos(a_torso), math.sin(a_torso)))
    back_n = Vector((0.0, -math.sin(a_torso), math.cos(a_torso)))
    pelvis_h = Vector((0.0, hip_y, hip_z))
    waist = pelvis_h + t_dir * DIMS["pelvis_h"]
    mid = waist + t_dir * DIMS["spine_h"]
    sh_c = mid + t_dir * DIMS["chest_h"]
    neck_t = sh_c + t_dir * DIMS["neck_h"]
    head_t = neck_t + t_dir * DIMS["head_h"]
    for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
        set_pose_bone_world(arm_obj, bn, h, t, back_n)
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hx = sgn * 0.21  # Wide stance so cable passes cleanly between legs
        set_pose_bone_world(arm_obj, f"thigh.{side}", Vector((hx, hip_y, hip_z)), Vector((hx, knee_y, knee_z)), Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", Vector((hx, knee_y, knee_z)), Vector((hx, ankle_y, ankle_z)), Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", Vector((hx, ankle_y, ankle_z)), Vector((hx, ankle_y + DIMS["foot_len"], ankle_z)), Vector((0, 0, 1)))
    pulley = Vector((0.0, -1.02, 0.22))
    wrists = {}
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_c - t_dir * 0.025 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
        w_t = clamp_reach(sh, Vector((sgn * 0.06, lerp(hip_y - 0.14, 0.16, p), lerp(hip_z - 0.18, hip_z - 0.05, p))), MAX_ARM)
        _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.25, -0.8, 0.4)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
        wrists[side] = w_t
    props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], is_rope=True))
    guide_pts.append(pelvis_h.copy())
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t06(scene, cam_obj, params):
    if params["variant"] == "pull_through":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, -1.02, 0.22)])
    return []


# ============================================================================
# T07: KNEE-DOMINANT SQUAT / LUNGE / STEP-UP / LEG PRESS (10 exercises)
# ============================================================================

def pose_t07_squat_lunge(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "leg_press":
        # Seated reclined 40 deg in leg-press carriage; p=0 knees tucked near chest, p=1 legs pressed straight!
        pelvis_h = Vector((0.0, -0.06, 0.42))
        back_ang = math.radians(40.0)
        t_dir = Vector((0.0, -math.cos(back_ang), math.sin(back_ang)))
        back_n = Vector((0.0, -math.sin(back_ang), -math.cos(back_ang)))
        waist = pelvis_h + t_dir * DIMS["pelvis_h"]
        mid = waist + t_dir * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + t_dir * DIMS["neck_h"]
        head_t = neck_t + t_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)

        sled_dir = Vector((0.0, math.cos(math.radians(42.0)), math.sin(math.radians(42.0))))
        sled_dist = lerp(0.30, 0.68, p)  # 0.68 keeps the feet on the plate at full extension
        foot_c = Vector((0.0, 0.16, 0.36)) + sled_dir * sled_dist
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            ankle = clamp_reach(hip, foot_c + Vector((sgn * 0.16, 0, 0)), (DIMS["thigh"] + DIMS["shin"]) * 0.96)
            kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.15, -0.65, 0.80)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 0.6, 0.8)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, -0.10, 0.14)), Vector((0, 1, 0)))
            # Hands grip side handles by seat
            sh = sh_c - t_dir * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
            grip = clamp_reach(sh, Vector((sgn * 0.24, 0.06, 0.40)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.3, -0.8, -0.5)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)

        # Footplate moving with feet
        fp_n = Vector((0.0, -math.sin(math.radians(42.0)), math.cos(math.radians(42.0))))
        p_bot = foot_c - fp_n * 0.18
        p_top = foot_c + fp_n * 0.28
        for sgn in (-1.0, 1.0):
            props.append(proj_beam(scene, cam_obj, p_bot + Vector((sgn * 0.24, 0, 0)), p_top + Vector((sgn * 0.24, 0, 0)), 0.022, "dark"))
        props.append(proj_beam(scene, cam_obj, p_bot + Vector((-0.24, 0, 0)), p_bot + Vector((0.24, 0, 0)), 0.022, "dark"))
        props.append(proj_beam(scene, cam_obj, p_top + Vector((-0.24, 0, 0)), p_top + Vector((0.24, 0, 0)), 0.022, "dark"))
        guide_pts.append(foot_c.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("split_squat", "forward_lunge", "rear_lunge"):
        # Unilateral lunge / split squat: left leg forward (+Y), right leg back (-Y)
        # Rear foot pivots on its ball (heel lifts as the knee drops); a stepping foot arcs off the floor.
        # The stepping foot lands by p=0.5, then the body lowers between two planted feet.
        stride = min(1.0, p / 0.5)
        drop = clamp((p - 0.05) / 0.95, 0.0, 1.0)
        step = 0.07 * math.sin(math.pi * stride)
        if variant == "split_squat":
            l_ank = Vector((0.15, 0.36, 0.06))
            r_ball = Vector((-0.15, -0.33, 0.03))
            heel = math.radians(lerp(30.0, 50.0, p))
            pelvis_pos = Vector((0.0, -0.02, lerp(0.77, 0.54, p)))
        elif variant == "forward_lunge":
            l_ank = Vector((0.15, lerp(0.02, 0.80, stride), 0.06 + step))
            r_ball = Vector((-0.15, 0.115, 0.03))
            heel = math.radians(lerp(10.0, 50.0, p))
            pelvis_pos = Vector((0.0, lerp(0.0, 0.40, stride), lerp(0.89, 0.54, drop)))
        else:  # rear_lunge
            l_ank = Vector((0.15, 0.06, 0.06))
            r_ball = Vector((-0.15, lerp(0.15, -0.63, stride), 0.03 + step))
            heel = math.radians(lerp(10.0, 50.0, p))
            pelvis_pos = Vector((0.0, lerp(0.02, -0.34, stride), lerp(0.89, 0.54, drop)))
        r_ank = r_ball + Vector((0.0, -math.cos(heel), math.sin(heel))) * DIMS["foot_len"]

        pose_standing_spine(arm_obj, pelvis_pos, math.radians(lerp(4.0, 12.0, p)))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        for side, sgn, ank in (("L", 1.0, l_ank), ("R", -1.0, r_ank)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ank_c = clamp_reach(hip, ank, (DIMS["thigh"] + DIMS["shin"]) * 0.965)
            kn, an_s, def_m = solve_ik_3d(hip, ank_c, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.08, 1.0, 0.12)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, (an_s + Vector((0, DIMS["foot_len"], 0))) if side == "L" else r_ball, Vector((0, 0, 1)))

        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, sh + Vector((sgn * 0.06, 0.02, -0.553)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.3, -0.9, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.118, plate_r=0.056))
        guide_pts.append(pelvis_pos.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "step_up":
        # Left foot planted on box (y=0.34, z=0.44); drive up from bottom (p=0) to standing tall on box (p=1)
        box_h = 0.42
        l_ank = Vector((0.14, 0.34, box_h + 0.06))
        # Trailing foot clears the box edge first, then travels over it.
        foot_up = lerp(0.06, box_h + 0.12, smoothstep(0.0, 0.55, p)) - 0.06 * smoothstep(0.75, 1.0, p)
        r_ank = Vector((-0.14, lerp(-0.18, 0.28, smoothstep(0.40, 1.0, p)), foot_up))
        pelvis_pos = Vector((0.0, lerp(-0.04, 0.30, p), lerp(0.84, box_h + 0.89, p)))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(lerp(18.0, 4.0, p)))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        for side, sgn, ank in (("L", 1.0, l_ank), ("R", -1.0, r_ank)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ank_c = clamp_reach(hip, ank, (DIMS["thigh"] + DIMS["shin"]) * 0.965)
            kn, an_s, def_m = solve_ik_3d(hip, ank_c, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.10, 1.0, 0.15)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, sh + Vector((sgn * 0.06, 0.0, -0.553)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.3, -0.9, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.118, plate_r=0.056))
        guide_pts.append(pelvis_pos.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # Bilateral Squats: barbell_squat, bodyweight_squat, db_squat, db_bench_squat, goblet_squat
    # p=0 standing tall, p=1 parallel squat depth!
    bench_stop = variant == "db_bench_squat"
    a_shin = math.radians(lerp(87.0, 66.0 if not bench_stop else 74.0, p))
    a_thigh = math.radians(lerp(94.0, 174.0 if not bench_stop else 164.0, p))
    torso_lean = math.radians(lerp(4.0, 28.0 if variant == "barbell_squat" else 20.0, p))
    ankle_y, ankle_z = 0.0, 0.060
    knee_y = ankle_y + DIMS["shin"] * math.cos(a_shin)
    knee_z = ankle_z + DIMS["shin"] * math.sin(a_shin)
    hip_y = knee_y + DIMS["thigh"] * math.cos(a_thigh)
    hip_z = knee_z + DIMS["thigh"] * math.sin(a_thigh)
    pelvis_pos = Vector((0.0, hip_y, hip_z))
    pose_standing_spine(arm_obj, pelvis_pos, torso_lean, head_pitch=-torso_lean * 0.35)
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hx = sgn * 0.165
        kn_x = sgn * lerp(0.165, 0.215, p)
        set_pose_bone_world(arm_obj, f"thigh.{side}", Vector((sgn * DIMS["hip_half_w"], hip_y, hip_z)), Vector((kn_x, knee_y, knee_z)), Vector((sgn * 0.15, 1, 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", Vector((kn_x, knee_y, knee_z)), Vector((hx, ankle_y, ankle_z)), Vector((sgn * 0.15, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", Vector((hx, ankle_y, ankle_z)), Vector((hx + sgn * 0.04, ankle_y + DIMS["foot_len"], ankle_z)), Vector((0, 0, 1)))

    _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032

    if variant == "barbell_squat":
        bar_c = sh_base + ch_z * 0.105 - ch_y * 0.015  # across the upper back, below the neck
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            grip = clamp_reach(sh, bar_c + Vector((sgn * 0.36, 0.0, 0.0)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.55, -0.60, -0.65)).normalized(), Vector((sgn * 0.3, 0.7, 0.6)), Vector((0, 1, 0)), reach_checks, contacts)
        props = project_barbell_props(scene, cam_obj, bar_c, Vector((1, 0, 0)))
        guide_pts.append(bar_c.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "bodyweight_squat":
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, sh + Vector((sgn * 0.02, lerp(0.18, 0.48, p), lerp(-0.46, 0.02, p))), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.25, -0.35, -0.90)).normalized(), Vector((0, 0.8, 0.6)), Vector((0, 1, 0)), reach_checks)
        guide_pts.append(pelvis_pos.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "goblet_squat":
        bell_pt = sh_base - ch_z * 0.22 + Vector((0, 0, -0.10))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            grip = clamp_reach(sh, bell_pt + Vector((sgn * 0.08, 0, 0.02)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.35, 0.25, -0.90)).normalized(), Vector((sgn * 0.2, 0.85, 0.5)), Vector((0, 1, 0)), reach_checks, contacts)
        props.append(project_kettlebell_prop(scene, cam_obj, bell_pt + Vector((0, 0, 0.04)), Vector((0, 0, -1)), offset=0.10, bell_r=0.086))
        guide_pts.append(pelvis_pos.copy())
        return props, guide_pts, contacts, reach_checks, {}

    # db_squat & db_bench_squat
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
        w_t = clamp_reach(sh, Vector((sgn * 0.275, sh.y + 0.04, max(0.18, sh.z - 0.553))), MAX_ARM)
        _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.3, -0.85, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
        props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.118, plate_r=0.056))
    guide_pts.append(pelvis_pos.copy())
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t07(scene, cam_obj, params):
    v = params["variant"]
    if v == "db_bench_squat":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.68, y1=-0.22, z_pad=0.44, half_w=0.22)
    if v == "step_up":
        return build_static_props_box(scene, cam_obj, y0=0.12, y1=0.64, height=0.42, half_w=0.26)
    if v == "leg_press":
        return build_static_props_leg_press(scene, cam_obj)
    return []


# ============================================================================
# T08: LOWER-BODY ISOLATION, BRIDGES & CALVES (10 exercises)
# ============================================================================

def pose_t08_lower_isolation(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant in ("barbell_hip_thrust", "glute_bridge"):
        is_thrust = variant == "barbell_hip_thrust"
        single_leg = params.get("unilateral", False)
        # Upper back pivot: on bench (z=0.48) for hip thrust, or on floor (z=0.11) for glute bridge
        sh_y, sh_z = -0.34, (0.48 if is_thrust else 0.115)
        hip_z = lerp(0.18, 0.52, p) if is_thrust else lerp(0.115, 0.39, p)
        torso_len = DIMS["pelvis_h"] + DIMS["spine_h"] + DIMS["chest_h"]
        dz = sh_z - hip_z
        dy = math.sqrt(max(0.04, torso_len * torso_len - dz * dz))
        hip_y = sh_y + dy
        t_dir = Vector((0.0, -dy / torso_len, dz / torso_len))  # pelvis -> chest
        back_n = Vector((0.0, -t_dir.z, t_dir.y))  # facing down/bench
        pelvis_h = Vector((0.0, hip_y, hip_z))
        waist = pelvis_h + t_dir * DIMS["pelvis_h"]
        mid = waist + t_dir * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + Vector((0, -0.06, 0.04))
        head_t = neck_t + Vector((0, -0.14, 0.14))
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)

        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            if single_leg and side == "L":
                # Left leg extended up in line with torso!
                ext_dir = Vector((0.0, 0.62, 0.78)).normalized()
                kn = hip + ext_dir * DIMS["thigh"]
                an = kn + ext_dir * DIMS["shin"]
                set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
                set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 0, 1)))
                set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.12, -0.10)), Vector((0, 1, 0)))
            else:
                ankle = Vector((sgn * 0.15, 0.58 if is_thrust else 0.54, 0.06))  # planted for the whole rep
                kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.08, 0.25, 1.0)).normalized())
                reach_checks.append((f"leg.{side}", def_m))
                set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
                set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 1, 0)))
                set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))

        if is_thrust:
            bar_c = pelvis_h + Vector((0, 0.03, 0.135))  # hip crease
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                sh = sh_c - t_dir * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
                grip = clamp_reach(sh, bar_c + Vector((sgn * 0.26, 0, 0)), MAX_ARM)
                _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.5, -0.3, -0.8)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks, contacts)
            props = project_barbell_props(scene, cam_obj, bar_c, Vector((1, 0, 0)), half_len=0.90, plate_offset=0.72, plate_r=0.19)
            guide_pts.append(bar_c.copy())
        else:
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                sh = sh_c - t_dir * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
                w_t = clamp_reach(sh, Vector((sgn * 0.30, 0.21, 0.055)), MAX_ARM)  # palms stay flat on the floor
                _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 1.0, 0, 0.15)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks)
            guide_pts.append(pelvis_h.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "leg_extension":
        unilateral = params.get("unilateral", False)
        pelvis_pos = Vector((0.0, -0.02, 0.56))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(-8.0))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        roller_pt = None
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            kn = hip + Vector((sgn * 0.03, DIMS["thigh"] * 0.99, 0.02))
            active = (not unilateral) or (side == "L")
            shin_ang = lerp(math.radians(-88.0), math.radians(-2.0), p) if active else math.radians(-88.0)
            an = kn + Vector((0.0, DIMS["shin"] * math.cos(shin_ang), DIMS["shin"] * math.sin(shin_ang)))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, -math.sin(shin_ang), math.cos(shin_ang))))
            toe_dir = Vector((0, -math.sin(shin_ang), math.cos(shin_ang)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + toe_dir * DIMS["foot_len"], Vector((0, 0, 1)))
            if side == "L":
                roller_pt = kn.lerp(an, 0.85) + toe_dir * 0.05  # front of the shin
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            grip = clamp_reach(sh, Vector((sgn * 0.24, 0.08, 0.50)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.35, -0.8, -0.45)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
        # Moving lever arm + ankle roller pad
        pivot = Vector((0.20, 0.42, 0.56))
        props.append(proj_beam(scene, cam_obj, pivot, roller_pt + Vector((0.06, 0, 0)), 0.018, "dark"))
        props.append(proj_beam(scene, cam_obj, Vector((-0.24, roller_pt.y, roller_pt.z)), Vector((0.24, roller_pt.y, roller_pt.z)), 0.036, "dark"))
        guide_pts.append(roller_pt.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "lying_leg_curl":
        # Prone on flat leg curl bench (face down along +Y, legs extending toward -Y)
        z_pad = 0.48
        pelvis_h = Vector((0.0, 0.0, z_pad + 0.09))
        t_dir = Vector((0.0, 1.0, 0.06)).normalized()
        back_n = Vector((0.0, -0.06, 1.0)).normalized()
        waist = pelvis_h + t_dir * DIMS["pelvis_h"]
        mid = waist + t_dir * DIMS["spine_h"]
        sh_c = mid + t_dir * DIMS["chest_h"]
        neck_t = sh_c + t_dir * DIMS["neck_h"]
        head_t = neck_t + t_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, back_n)

        curl_ang = lerp(math.radians(8.0), math.radians(118.0), p)  # straight -> curled to glutes!
        roller_pt = None
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, -0.02))
            kn = hip + Vector((0, -DIMS["thigh"] * 0.99, -0.03))
            an = kn + Vector((0, -DIMS["shin"] * math.cos(curl_ang), DIMS["shin"] * math.sin(curl_ang)))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, -math.sin(curl_ang), -math.cos(curl_ang))))
            # Foot turns with the shin (toes slightly pointed); the pad sits behind the ankle.
            shin_front = Vector((0, -math.sin(curl_ang), -math.cos(curl_ang)))
            foot_dir = (shin_front + (an - kn).normalized() * 0.45).normalized()
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + foot_dir * DIMS["foot_len"], (kn - an).normalized())
            if side == "L":
                roller_pt = kn.lerp(an, 0.85) - shin_front * 0.05
            sh = sh_c - t_dir * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
            grip = clamp_reach(sh, Vector((sgn * 0.24, sh.y + 0.14, z_pad - 0.14)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.5, 0.3, -0.8)).normalized(), Vector((0, 0, -1)), Vector((0, 0, -1)), reach_checks)
        pivot = Vector((0.20, -0.44, z_pad + 0.02))
        props.append(proj_beam(scene, cam_obj, pivot, roller_pt + Vector((0.06, 0, 0)), 0.018, "dark"))
        props.append(proj_beam(scene, cam_obj, Vector((-0.24, roller_pt.y, roller_pt.z)), Vector((0.24, roller_pt.y, roller_pt.z)), 0.036, "dark"))
        guide_pts.append(roller_pt.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "standing_kickback":
        is_band = params.get("prop") == "band"
        pelvis_pos = Vector((0.0, 0.0, 0.89))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(10.0))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        # Right leg planted; left leg kicks straight back (-Y) against low cable/band!
        hip_r = pelvis_pos - px_a * DIMS["hip_half_w"]
        kn_r, an_rs, def_r = solve_ik_3d(hip_r, Vector((-0.14, 0.0, 0.06)), DIMS["thigh"], DIMS["shin"], Vector((-0.05, 1.0, 0.05)).normalized())
        reach_checks.append(("leg.R", def_r))
        set_pose_bone_world(arm_obj, "thigh.R", hip_r, kn_r, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "shin.R", kn_r, an_rs, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "foot.R", an_rs, an_rs + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))

        hip_l = pelvis_pos + px_a * DIMS["hip_half_w"]
        kick_ang = lerp(math.radians(-6.0), math.radians(42.0), p)
        l_dir = Vector((0.0, -math.sin(kick_ang), -math.cos(kick_ang)))
        kn_l = hip_l + l_dir * DIMS["thigh"]
        an_l = kn_l + Vector((0.0, -math.sin(kick_ang + 0.10), -math.cos(kick_ang + 0.10))) * DIMS["shin"]
        set_pose_bone_world(arm_obj, "thigh.L", hip_l, kn_l, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "shin.L", kn_l, an_l, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, "foot.L", an_l, an_l + Vector((0, DIMS["foot_len"] * 0.85, -0.06)), Vector((0, 0, 1)))

        # Hands hold support upright at y=+0.66
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            grip = clamp_reach(sh, Vector((sgn * 0.06, 0.56, 1.24)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.4, -0.3, -0.85)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)

        anchor = Vector((0.0, 0.62, 0.14))
        if is_band:
            props.append(project_band_prop(scene, cam_obj, anchor, an_l))
        else:
            props.extend(project_cable_prop(scene, cam_obj, anchor, an_l, include_handle=False))
        guide_pts.append(an_l.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "standing_calf_raise":
        # Rise onto balls of feet (ankle rises 11cm, heel lifts dramatically!)
        lift = lerp(0.0, 0.115, p)
        pelvis_pos = Vector((0.0, 0.0, 0.895 + lift))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(2.0))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ankle = Vector((sgn * 0.145, 0.02 * p, 0.065 + lift))
            kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.05, 1.0, 0.05)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            toe = Vector((sgn * 0.145, DIMS["foot_len"], 0.055))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, toe, Vector((0, 0, 1)))
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_base + ch_x * (sgn * DIMS["shoulder_half_w"])
            w_t = clamp_reach(sh, sh + Vector((sgn * 0.06, 0.0, -0.553)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.3, -0.9, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
            props.append(project_dumbbell_prop(scene, cam_obj, w_t, Vector((0, 1, 0)), half_len=0.120, plate_r=0.058))
        guide_pts.append(Vector((0.145, 0.0, 0.065 + lift)))
        return props, guide_pts, contacts, reach_checks, {}

    # seated_one_leg_calf_raise: seated on bench, DB resting on left knee, left heel rises high!
    lift = lerp(0.0, 0.11, p)
    pelvis_pos = Vector((0.0, 0.0, 0.52))
    pose_standing_spine(arm_obj, pelvis_pos, math.radians(6.0))
    _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
    kn_l_world = None
    for side, sgn in (("L", 1.0), ("R", -1.0)):
        hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
        az = 0.065 + (lift if side == "L" else 0.0)
        ankle = Vector((sgn * 0.16, 0.44, az))
        kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.08, 0.72, 0.88)).normalized())
        reach_checks.append((f"leg.{side}", def_m))
        toe = Vector((sgn * 0.16, 0.44 + DIMS["foot_len"], 0.055))
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0.2, 1.0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", an_s, toe, Vector((0, 0, 1)))
        if side == "L":
            kn_l_world = kn
    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032
    db_pos = kn_l_world + Vector((0.0, -0.02, 0.095))
    sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
    w_l = clamp_reach(sh_l, db_pos, MAX_ARM)
    _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.4, -0.5, -0.75)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
    props.append(project_dumbbell_prop(scene, cam_obj, w_l, Vector((0, 0, 1)), half_len=0.112, plate_r=0.055))
    sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
    w_r = clamp_reach(sh_r, Vector((-0.18, 0.18, 0.56)), MAX_ARM)
    _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.6, -0.5, -0.5)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
    guide_pts.append(db_pos.copy())
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t08(scene, cam_obj, params):
    v = params["variant"]
    if v == "barbell_hip_thrust":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.76, y1=-0.26, z_pad=0.44, half_w=0.38)
    if v == "leg_extension":
        return build_static_props_machine_seat(scene, cam_obj, seat_z=0.48, back_angle_deg=80.0, rear_frame=True)
    if v == "lying_leg_curl":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.46, y1=0.72, z_pad=0.46, half_w=0.17)
    if v == "standing_kickback" and params.get("prop") == "band":
        # Rack: hands on the upper crossbar, band looped round the low one. No pulley.
        out = []
        for sgn in (-1.0, 1.0):
            out.append(proj_beam(scene, cam_obj, (sgn * 0.42, 0.62, 0.02), (sgn * 0.42, 0.62, 1.50), 0.024, "mid"))
        for z in (0.14, 1.24):
            out.append(proj_beam(scene, cam_obj, (-0.42, 0.62, z), (0.42, 0.62, z), 0.018, "dark"))
        return out
    if v == "standing_kickback":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.62, 0.14)])
    if v == "seated_one_leg_calf_raise":
        return build_static_props_flat_bench(scene, cam_obj, with_rack=False, y0=-0.26, y1=0.28, z_pad=0.44)
    return []


# ============================================================================
# T11: ROTATIONAL & LATERAL CORE (4 exercises)
# ============================================================================

def pose_t11_rotational_core(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "wood_chop":
        # Exact Stage-1 proven Standing Cable Wood Chop
        pelvis_yaw = math.radians(lerp(-24.0, 24.0, p))
        spine_yaw = math.radians(lerp(-46.0, 42.0, p))
        chest_yaw = math.radians(lerp(-68.0, 58.0, p))
        head_yaw = math.radians(lerp(-54.0, 46.0, p))
        lean = math.radians(lerp(4.0, 10.0, p))
        shift_x = lerp(-0.07, 0.09, p)
        pelvis_pos = Vector((shift_x, 0.0, lerp(0.855, 0.825, p)))
        pose_standing_spine(arm_obj, pelvis_pos, lean, pelvis_yaw, spine_yaw, chest_yaw, head_yaw, math.radians(lerp(8.0, -12.0, p)))
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ankle = Vector((sgn * 0.255, 0.02 if side == "L" else -0.02, 0.060))
            knee_yaw = math.radians(lerp(-18.0, 30.0, p)) if side == "R" else math.radians(lerp(-10.0, 18.0, p))
            k_pole = Vector((math.sin(knee_yaw) + sgn * 0.16, math.cos(knee_yaw), 0.10)).normalized()
            kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], k_pole)
            reach_checks.append((f"leg.{side}", def_m))
            foot_yaw = math.radians(lerp(-16.0, 36.0, p)) if side == "R" else math.radians(16.0)
            toe = an_s + Vector((math.sin(foot_yaw) * DIMS["foot_len"], math.cos(foot_yaw) * DIMS["foot_len"], 0.0))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((math.sin(knee_yaw), math.cos(knee_yaw), 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((math.sin(knee_yaw), math.cos(knee_yaw), 0)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, toe, Vector((0, 0, 1)))

        _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        sh_L = sh_base + ch_x * DIMS["shoulder_half_w"]
        sh_R = sh_base - ch_x * DIMS["shoulder_half_w"]
        chest_front = -ch_z
        pulley_world = Vector((-1.02, -0.08, 2.04))
        arc_yaw = math.radians(lerp(-64.0, 62.0, p))
        handle = Vector((shift_x + 0.49 * math.sin(arc_yaw), 0.08 + 0.49 * math.cos(arc_yaw), lerp(1.70, 0.90, p)))
        max_r = (DIMS["upper_arm"] + DIMS["forearm"]) * 0.93
        for _ in range(4):
            for sh_pt in (sh_L, sh_R):
                delta = handle - sh_pt
                if delta.length > max_r:
                    handle = sh_pt + delta.normalized() * max_r
        grip_dir = (pulley_world - handle).normalized()
        grip_ortho = grip_dir.cross(Vector((0, 0, 1)))
        grip_ortho = grip_ortho.normalized() if grip_ortho.length > 1e-4 else Vector((1, 0, 0))
        wrists_t = {
            "L": handle + grip_ortho * 0.014 + Vector((0, 0, 0.010)),
            "R": handle - grip_ortho * 0.014 - Vector((0, 0, 0.010)),
        }
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_L if side == "L" else sh_R
            pole = (ch_x * (sgn * 0.60) + chest_front * 0.25 + Vector((0, 0, -0.75))).normalized()
            f_hint = (chest_front + Vector((0, 0, 0.22))).normalized()
            _solve_arm(arm_obj, side, sh, wrists_t[side], pole, f_hint, f_hint, reach_checks, contacts, hand_dir=grip_dir)
        props = project_cable_prop(scene, cam_obj, pulley_world, handle, pulley_depth_bias=0.68)
        return props, [handle.copy()], contacts, reach_checks, {"chest_front_x": float(chest_front.x), "handle_x": float(handle.x)}

    if variant == "cable_russian_twist":
        # Seated on floor leaning slightly back (V-sit), rotating side to side with cable from -X!
        pelvis_pos = Vector((0.0, 0.0, 0.14))
        spine_yaw = math.radians(lerp(-34.0, 38.0, p))
        chest_yaw = math.radians(lerp(-54.0, 56.0, p))
        head_yaw = math.radians(lerp(-42.0, 44.0, p))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(-14.0), 0.0, spine_yaw, chest_yaw, head_yaw)
        _, _, px_a, _, _, _ = bone_world_frame(arm_obj, "pelvis")
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_pos + px_a * (sgn * DIMS["hip_half_w"])
            ankle = Vector((sgn * 0.14, 0.62, 0.08))
            kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.06, 0.1, 1.0)).normalized())
            reach_checks.append((f"leg.{side}", def_m))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, 0.04, 0.16)), Vector((0, -1, 0)))

        _, ch_t, ch_x, ch_y, ch_z, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        sh_L = sh_base + ch_x * DIMS["shoulder_half_w"]
        sh_R = sh_base - ch_x * DIMS["shoulder_half_w"]
        chest_front = -ch_z
        pulley = Vector((-1.02, 0.12, 0.56))
        arc_yaw = math.radians(lerp(-54.0, 56.0, p))
        handle = Vector((0.44 * math.sin(arc_yaw), 0.06 + 0.44 * math.cos(arc_yaw), 0.54))
        for _ in range(4):
            for sh_pt in (sh_L, sh_R):
                d = handle - sh_pt
                if d.length > MAX_ARM * 0.96:
                    handle = sh_pt + d.normalized() * (MAX_ARM * 0.96)
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_L if side == "L" else sh_R
            w_t = handle + Vector((0, 0, 0.012 if side == "L" else -0.012))
            pole = (ch_x * (sgn * 0.65) + Vector((0, 0, -0.75))).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, chest_front, chest_front, reach_checks, contacts)
        props = project_cable_prop(scene, cam_obj, pulley, handle)
        return props, [handle.copy()], contacts, reach_checks, {}

    if variant == "pallof_press":
        # Standing sideways to mid-height cable at -X; press straight forward (+Y) resisting rotation!
        pelvis_pos = Vector((0.0, 0.0, 0.855))
        pose_standing_spine(arm_obj, pelvis_pos, math.radians(5.0))
        pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.22)
        _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
        sh_base = ch_t - ch_y * 0.032
        sh_L = sh_base + ch_x * DIMS["shoulder_half_w"]
        sh_R = sh_base - ch_x * DIMS["shoulder_half_w"]
        pulley = Vector((-1.02, 0.14, 1.24))
        reach = math.sqrt((MAX_ARM - 0.002) ** 2 - DIMS["shoulder_half_w"] ** 2 - (abs(sh_base.z - 1.24) + 0.003) ** 2)
        handle = Vector((0.0, lerp(0.17, sh_base.y + reach, p), 1.24))  # chest -> straight arms
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_L if side == "L" else sh_R
            w_t = handle + Vector((0, 0, 0.003 if side == "L" else -0.003))
            pole = Vector((sgn * 0.85, -0.35, -0.45)).normalized()
            _solve_arm(arm_obj, side, sh, w_t, pole, Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
        props = project_cable_prop(scene, cam_obj, pulley, handle)
        return props, [handle.copy()], contacts, reach_checks, {}

    # db_side_bend: standing tall with 1 DB in left hand (+X), bending strictly laterally to +X and back upright!
    pelvis_pos = Vector((0.0, 0.0, 0.895))
    bend = math.radians(lerp(-4.0, 26.0, p))
    pose_standing_spine(arm_obj, pelvis_pos, 0.0, side_bend_rad=bend)
    pose_standing_legs(arm_obj, pelvis_pos, reach_checks, stance_x=0.175)
    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032
    # Left arm hangs vertically down with DB; right hand rests on hip/behind head
    sh_l = sh_base + ch_x * DIMS["shoulder_half_w"]
    w_l = clamp_reach(sh_l, sh_l + Vector((0.04, 0.0, -0.553)), MAX_ARM)
    _solve_arm(arm_obj, "L", sh_l, w_l, Vector((0.3, -0.9, 0.0)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
    props.append(project_dumbbell_prop(scene, cam_obj, w_l, Vector((0, 1, 0)), half_len=0.122, plate_r=0.060))
    guide_pts.append(w_l.copy())
    sh_r = sh_base - ch_x * DIMS["shoulder_half_w"]
    w_r = clamp_reach(sh_r, pelvis_pos - Vector((0.18, -0.02, -0.04)), MAX_ARM)
    _solve_arm(arm_obj, "R", sh_r, w_r, Vector((-0.9, -0.2, 0.2)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t11(scene, cam_obj, params):
    v = params["variant"]
    if v == "wood_chop":
        return build_static_props_cable_tower(scene, cam_obj, [(-1.02, -0.08, 2.04)])
    if v == "cable_russian_twist":
        return build_static_props_cable_tower(scene, cam_obj, [(-1.02, 0.12, 0.56)])
    if v == "pallof_press":
        return build_static_props_cable_tower(scene, cam_obj, [(-1.02, 0.14, 1.24)])
    return []


# ============================================================================
# T12: FLOOR & HANGING CORE FLEXION / ISOMETRIC (7 exercises)
# ============================================================================

def pose_t12_core_flexion(scene, cam_obj, arm_obj, p, params):
    variant = params["variant"]
    reach_checks = []
    props = []
    guide_pts = []
    contacts = []

    if variant == "cable_crunch":
        # Kneeling facing high cable pulley at +Y; hips stay fixed while ribs curl down toward thighs!
        pelvis_h = Vector((0.0, -0.14, 0.52))
        lean_p = math.radians(lerp(18.0, 48.0, p))
        lean_s = math.radians(lerp(22.0, 80.0, p))
        lean_c = math.radians(lerp(24.0, 112.0, p))
        def sdir(a): return Vector((0.0, math.sin(a), math.cos(a)))
        def bdir(a): return Vector((0.0, -math.cos(a), math.sin(a)))
        waist = pelvis_h + sdir(lean_p) * DIMS["pelvis_h"]
        mid = waist + sdir(lean_s) * DIMS["spine_h"]
        sh_c = mid + sdir(lean_c) * DIMS["chest_h"]
        neck_t = sh_c + sdir(lean_c + 0.12) * DIMS["neck_h"]
        head_t = neck_t + sdir(lean_c + 0.18) * DIMS["head_h"]
        for bn, h, t, b in (("pelvis", pelvis_h, waist, bdir(lean_p)), ("spine", waist, mid, bdir(lean_s)), ("chest", mid, sh_c, bdir(lean_c)), ("neck", sh_c, neck_t, bdir(lean_c)), ("head", neck_t, head_t, bdir(lean_c))):
            set_pose_bone_world(arm_obj, bn, h, t, b)

        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            kn = Vector((sgn * 0.14, 0.04, 0.07))
            kn = hip + (kn - hip).normalized() * DIMS["thigh"]
            an = kn + Vector((0, -DIMS["shin"], 0.0))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, -0.06, -0.10)), Vector((0, 1, 0)))

        pulley = Vector((0.0, 0.84, 1.88))
        wrists = {}
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            sh = sh_c - sdir(lean_c) * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
            w_t = clamp_reach(sh, neck_t + Vector((sgn * 0.14, 0.08, 0.08)), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.55, 0.55, -0.60)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts)
            wrists[side] = w_t
        props.extend(project_cable_bar(scene, cam_obj, pulley, wrists["L"], wrists["R"], is_rope=True))
        guide_pts.append(sh_c.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant in ("crunches", "reverse_crunch", "dead_bug"):
        # Supine on floor (pelvis around y=0, torso toward -Y, legs toward +Y)
        if variant == "crunches":
            pelvis_h = Vector((0.0, 0.12, 0.11))
            a_p = math.radians(lerp(2.0, 8.0, p))
            a_s = math.radians(lerp(4.0, 32.0, p))
            a_c = math.radians(lerp(6.0, 52.0, p))
            def td(a): return Vector((0.0, -math.cos(a), math.sin(a)))
            def bn(a): return Vector((0.0, -math.sin(a), -math.cos(a)))
            waist = pelvis_h + td(a_p) * DIMS["pelvis_h"]
            mid = waist + td(a_s) * DIMS["spine_h"]
            sh_c = mid + td(a_c) * DIMS["chest_h"]
            neck_t = sh_c + td(a_c + 0.12) * DIMS["neck_h"]
            head_t = neck_t + td(a_c + 0.18) * DIMS["head_h"]
            for bname, h, t, n in (("pelvis", pelvis_h, waist, bn(a_p)), ("spine", waist, mid, bn(a_s)), ("chest", mid, sh_c, bn(a_c)), ("neck", sh_c, neck_t, bn(a_c)), ("head", neck_t, head_t, bn(a_c))):
                set_pose_bone_world(arm_obj, bname, h, t, n)
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
                ankle = Vector((sgn * 0.15, 0.62, 0.06))
                kn, an_s, def_m = solve_ik_3d(hip, ankle, DIMS["thigh"], DIMS["shin"], Vector((sgn * 0.08, 0.2, 1.0)).normalized())
                reach_checks.append((f"leg.{side}", def_m))
                set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
                set_pose_bone_world(arm_obj, f"shin.{side}", kn, an_s, Vector((0, 1, 0)))
                set_pose_bone_world(arm_obj, f"foot.{side}", an_s, an_s + Vector((0, DIMS["foot_len"], 0)), Vector((0, 0, 1)))
                sh = sh_c - td(a_c) * 0.03 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
                w_t = clamp_reach(sh, head_t + Vector((sgn * 0.12, 0.06, -0.04)), MAX_ARM)
                _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.85, 0.3, 0.3)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks)
            guide_pts.append(sh_c.copy())
            return props, guide_pts, contacts, reach_checks, {}

        if variant == "reverse_crunch":
            # Upper torso flat on floor; hips & bent knees curl up toward chest!
            sh_c = Vector((0.0, -0.44, 0.115))
            pelvis_lift = lerp(0.0, 0.18, p)
            pelvis_h = Vector((0.0, lerp(0.14, 0.06, p), 0.11 + pelvis_lift))
            t_dir = (sh_c - pelvis_h).normalized()
            back_n = Vector((0.0, -t_dir.z, -t_dir.y)).normalized()
            waist = pelvis_h + t_dir * DIMS["pelvis_h"]
            mid = waist + t_dir * DIMS["spine_h"]
            sh_c2 = mid + t_dir * DIMS["chest_h"]
            neck_t = sh_c2 + Vector((0, -DIMS["neck_h"], 0.0))
            head_t = neck_t + Vector((0, -DIMS["head_h"], 0.0))
            for bname, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c2), ("neck", sh_c2, neck_t), ("head", neck_t, head_t)):
                set_pose_bone_world(arm_obj, bname, h, t, Vector((0, 0, -1)))
            th_ang = math.radians(lerp(66.0, 134.0, p))
            for side, sgn in (("L", 1.0), ("R", -1.0)):
                hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
                kn = hip + Vector((0, DIMS["thigh"] * math.cos(th_ang), DIMS["thigh"] * math.sin(th_ang)))
                an = kn + Vector((0, DIMS["shin"] * math.cos(th_ang - 1.55), DIMS["shin"] * math.sin(th_ang - 1.55)))
                set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, -math.sin(th_ang), math.cos(th_ang))))
                set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, -math.sin(th_ang - 1.55), math.cos(th_ang - 1.55))))
                set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.14, 0.06)), Vector((0, 0, 1)))
                sh = sh_c2 + Vector((sgn * DIMS["shoulder_half_w"], 0.03, 0))
                w_t = clamp_reach(sh, Vector((sgn * 0.28, 0.08, 0.06)), MAX_ARM)
                _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 1.0, 0, 0.15)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks)
            guide_pts.append(pelvis_h.copy())
            return props, guide_pts, contacts, reach_checks, {}

        # dead_bug: supine flat back, arms vertical, knees 90 deg -> extend the far leg & the near arm (opposite sides) out low!
        pelvis_h = Vector((0.0, 0.10, 0.115))
        waist = pelvis_h + Vector((0, -DIMS["pelvis_h"], 0))
        mid = waist + Vector((0, -DIMS["spine_h"], 0))
        sh_c = mid + Vector((0, -DIMS["chest_h"], 0))
        neck_t = sh_c + Vector((0, -DIMS["neck_h"], 0))
        head_t = neck_t + Vector((0, -DIMS["head_h"], 0))
        for bname, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bname, h, t, Vector((0, 0, -1)))
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            if side == "R":
                # Extends straight out low!
                t_a = math.radians(lerp(88.0, 14.0, p))
                s_a = math.radians(lerp(2.0, 10.0, p))
            else:
                t_a = math.radians(88.0)
                s_a = math.radians(2.0)
            kn = hip + Vector((0, DIMS["thigh"] * math.cos(t_a), DIMS["thigh"] * math.sin(t_a)))
            an = kn + Vector((0, DIMS["shin"] * math.cos(s_a), DIMS["shin"] * math.sin(s_a)))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.04, 0.16)), Vector((0, -1, 0)))

            sh = sh_c + Vector((sgn * DIMS["shoulder_half_w"], 0.03, 0.02))
            arm_ang = math.radians(lerp(90.0, 166.0, p)) if side == "L" else math.radians(90.0)
            w_t = clamp_reach(sh, sh + Vector((0, 0.555 * math.cos(arm_ang), 0.555 * math.sin(arm_ang))), MAX_ARM)
            _solve_arm(arm_obj, side, sh, w_t, Vector((sgn * 0.25, -0.3, -0.9)).normalized(), Vector((0, 0, 1)), Vector((0, 0, 1)), reach_checks)
            if side == "R":
                guide_pts.append(an.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "hanging_leg_raise":
        bar_z = 2.30
        sh_z = 1.795
        torso_len = DIMS["pelvis_h"] + DIMS["spine_h"] + DIMS["chest_h"]
        pelvis_h = Vector((0.0, lerp(0.0, -0.05, p), sh_z - torso_len))
        pose_standing_spine(arm_obj, pelvis_h, math.radians(lerp(0.0, -6.0, p)))
        leg_ang = math.radians(lerp(-88.0, 14.0, p))  # straight down -> past horizontal!
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            kn = hip + Vector((0, DIMS["thigh"] * math.cos(leg_ang), DIMS["thigh"] * math.sin(leg_ang)))
            an = kn + Vector((0, DIMS["shin"] * math.cos(leg_ang - 0.14), DIMS["shin"] * math.sin(leg_ang - 0.14)))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, -math.sin(leg_ang), math.cos(leg_ang))))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, -math.sin(leg_ang - 0.14), math.cos(leg_ang - 0.14))))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.10, 0.12)), Vector((0, 0, 1)))

            sh = Vector((sgn * DIMS["shoulder_half_w"], 0.0, sh_z - 0.032))
            grip = Vector((sgn * 0.28, 0.0, bar_z))
            _solve_arm(arm_obj, side, sh, grip, Vector((sgn * 0.5, 0.5, -0.5)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks, contacts, hand_dir=Vector((0, 0, 1)))
            if side == "L":
                guide_pts.append(an.copy())
        return props, guide_pts, contacts, reach_checks, {}

    if variant == "plank":
        # Isometric forearm plank with gentle breathing/bracing micro-lift (1.8cm)
        brace = 0.018 * p
        body_ang = math.radians(13.5 + 1.2 * p)
        ankle_y, ankle_z = -0.82, 0.065
        l_dir = Vector((0.0, math.cos(body_ang), math.sin(body_ang)))
        up_n = Vector((0.0, -math.sin(body_ang), math.cos(body_ang)))
        kn_c = Vector((0.0, ankle_y, ankle_z)) + l_dir * DIMS["shin"]
        pelvis_h = kn_c + l_dir * DIMS["thigh"] + Vector((0, 0, brace))
        waist = pelvis_h + l_dir * DIMS["pelvis_h"]
        mid = waist + l_dir * DIMS["spine_h"]
        sh_c = mid + l_dir * DIMS["chest_h"]
        neck_t = sh_c + l_dir * DIMS["neck_h"]
        head_t = neck_t + l_dir * DIMS["head_h"]
        for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
            set_pose_bone_world(arm_obj, bn, h, t, up_n)
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            hip = pelvis_h + Vector((sgn * DIMS["hip_half_w"], 0, 0))
            kn = kn_c + Vector((sgn * 0.11, 0, 0))
            an = Vector((sgn * 0.11, ankle_y, ankle_z))
            set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 0, -1)))
            set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.04, -0.05)), Vector((0, 1, 0)))

            sh = sh_c - l_dir * 0.032 + Vector((sgn * DIMS["shoulder_half_w"], 0, 0))
            elbow = Vector((sgn * 0.19, sh.y, max(0.065, sh.z - DIMS["upper_arm"])))
            wrist = elbow + Vector((-sgn * 0.03, DIMS["forearm"], 0.0))
            set_pose_bone_world(arm_obj, f"upper_arm.{side}", sh, elbow, Vector((0, 1, 0)))
            set_pose_bone_world(arm_obj, f"forearm.{side}", elbow, wrist, Vector((0, 0, 1)))
            set_pose_bone_world(arm_obj, f"hand.{side}", wrist, wrist + Vector((0, DIMS["hand"], 0)), Vector((0, 0, 1)))
        return props, [], contacts, reach_checks, {}

    # side_bridge: forearm side plank, front of the body to the +Y camera, head toward +X.
    # In this orientation the chest's local +X (side "L") points DOWN, so "L" is the support side.
    leg_len = DIMS["thigh"] + DIMS["shin"]
    torso_len = DIMS["pelvis_h"] + DIMS["spine_h"] + DIMS["chest_h"]
    line = math.radians(19.7)  # ankle-to-shoulder line that puts the planted elbow on the floor
    ank_pt = Vector((-0.78, 0.0, 0.115))
    sh_top = ank_pt + Vector((math.cos(line), 0.0, math.sin(line))) * (leg_len + torso_len)
    # Hips sag about 13 cm at p=0 and reach a straight line at p=1; elbow and feet stay planted.
    sh_pt = sh_top - Vector((0.03 * (1.0 - p) ** 2 + 2e-4, 0.0, 0.0))
    ln = Vector((math.cos(line), 0.0, math.sin(line)))
    low_top = sh_top - ln * 0.032 + Vector((ln.z, 0.0, -ln.x)) * DIMS["shoulder_half_w"]
    el_low = Vector((low_top.x, 0.0, low_top.z - DIMS["upper_arm"]))  # straight under the shoulder
    # The support shoulder stays one upper arm from the planted elbow while the torso tilts.
    for _ in range(12):
        pelvis_h, sh_pt, def_b = solve_ik_3d(ank_pt, sh_pt, leg_len, torso_len, Vector((0.0, 0.0, -1.0)))
        td = (sh_pt - pelvis_h).normalized()
        arm = sh_pt - td * 0.032 + Vector((td.z, 0.0, -td.x)) * DIMS["shoulder_half_w"] - el_low
        sh_pt = sh_pt - arm.normalized() * (arm.length - DIMS["upper_arm"])
    pelvis_h, sh_pt, def_b = solve_ik_3d(ank_pt, sh_pt, leg_len, torso_len, Vector((0.0, 0.0, -1.0)))
    reach_checks.append(("body", def_b))
    t_dir = (sh_pt - pelvis_h).normalized()
    back_n = Vector((0.0, -1.0, 0.0))
    waist = pelvis_h + t_dir * DIMS["pelvis_h"]
    mid = waist + t_dir * DIMS["spine_h"]
    sh_c = mid + t_dir * DIMS["chest_h"]
    neck_t = sh_c + t_dir * DIMS["neck_h"]
    head_t = neck_t + t_dir * DIMS["head_h"]
    for bn, h, t in (("pelvis", pelvis_h, waist), ("spine", waist, mid), ("chest", mid, sh_c), ("neck", sh_c, neck_t), ("head", neck_t, head_t)):
        set_pose_bone_world(arm_obj, bn, h, t, back_n)

    # Stacked legs, support side underneath
    l_dir = (ank_pt - pelvis_h).normalized()
    for side, zoff in (("L", -0.055), ("R", 0.055)):
        hip = pelvis_h + Vector((0, 0, zoff))
        kn = hip + l_dir * DIMS["thigh"]
        an = kn + l_dir * DIMS["shin"]
        set_pose_bone_world(arm_obj, f"thigh.{side}", hip, kn, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"shin.{side}", kn, an, Vector((0, 1, 0)))
        set_pose_bone_world(arm_obj, f"foot.{side}", an, an + Vector((0, 0.16, 0.02)), Vector((0, 0, 1)))

    _, ch_t, ch_x, ch_y, _, _ = bone_world_frame(arm_obj, "chest")
    sh_base = ch_t - ch_y * 0.032
    sh_low = sh_base + ch_x * DIMS["shoulder_half_w"]
    wr_low = el_low + Vector((0.0, DIMS["forearm"], 0.0))
    set_pose_bone_world(arm_obj, "upper_arm.L", sh_low, el_low, Vector((0, 1, 0)))
    set_pose_bone_world(arm_obj, "forearm.L", el_low, wr_low, Vector((0, 0, 1)))
    set_pose_bone_world(arm_obj, "hand.L", wr_low, wr_low + Vector((0, DIMS["hand"], 0)), Vector((0, 0, 1)))
    # Top hand rests on the top hip
    sh_up = sh_base - ch_x * DIMS["shoulder_half_w"]
    w_up = clamp_reach(sh_up, pelvis_h + Vector((0.05, 0.03, 0.17)), MAX_ARM)
    _solve_arm(arm_obj, "R", sh_up, w_up, Vector((0.1, -0.2, 0.95)).normalized(), Vector((0, 1, 0)), Vector((0, 1, 0)), reach_checks)
    guide_pts.append(pelvis_h.copy())
    return props, guide_pts, contacts, reach_checks, {}


def static_props_t12(scene, cam_obj, params):
    v = params["variant"]
    if v == "cable_crunch":
        return build_static_props_cable_tower(scene, cam_obj, [(0.0, 0.84, 1.88)])
    if v == "hanging_leg_raise":
        return build_static_props_pullups(scene, cam_obj)
    return []

"""Unified registry of all 12 parametric 3D biomechanical templates."""

from templates_upper import (
    pose_t01_overhead_press,
    pose_t02_horizontal_push,
    pose_t03_fly_raise,
    pose_t04_vertical_pull,
    pose_t05_horizontal_row_shrug,
    pose_t09_curl_forearm,
    pose_t10_triceps_dips,
    static_props_t01,
    static_props_t02,
    static_props_t03,
    static_props_t04,
    static_props_t05,
    static_props_t09,
    static_props_t10,
)
from templates_lower_core import (
    pose_t06_hip_hinge,
    pose_t07_squat_lunge,
    pose_t08_lower_isolation,
    pose_t11_rotational_core,
    pose_t12_core_flexion,
    static_props_t06,
    static_props_t07,
    static_props_t08,
    static_props_t11,
    static_props_t12,
)

TEMPLATES = {
    "T01_overhead_press":         (pose_t01_overhead_press,       static_props_t01),
    "T02_horizontal_push":        (pose_t02_horizontal_push,      static_props_t02),
    "T03_fly_raise":              (pose_t03_fly_raise,            static_props_t03),
    "T04_vertical_pull":          (pose_t04_vertical_pull,        static_props_t04),
    "T05_horizontal_row_shrug":   (pose_t05_horizontal_row_shrug, static_props_t05),
    "T06_hip_hinge":              (pose_t06_hip_hinge,            static_props_t06),
    "T07_squat_lunge":            (pose_t07_squat_lunge,          static_props_t07),
    "T08_lower_isolation":        (pose_t08_lower_isolation,      static_props_t08),
    "T09_curl_forearm":           (pose_t09_curl_forearm,         static_props_t09),
    "T10_triceps_dips":           (pose_t10_triceps_dips,         static_props_t10),
    "T11_rotational_core":        (pose_t11_rotational_core,      static_props_t11),
    "T12_core_flexion_isometric": (pose_t12_core_flexion,         static_props_t12),
}

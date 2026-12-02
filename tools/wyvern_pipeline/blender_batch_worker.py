"""Sequential non-destructive Blender (-b) batch auditor for all 9 Wyvern variants."""

from __future__ import annotations

import json
import math
import os
import sys
from pathlib import Path
from typing import Any

import bpy
import bmesh
from mathutils import Matrix, Quaternion, Vector

PIPE_DIR = Path(__file__).resolve().parent
if str(PIPE_DIR) not in sys.path:
    sys.path.insert(0, str(PIPE_DIR))

from paths_and_inventory import VARIANTS_ORDER, build_disk_inventory

FLIGHT_ACTION_NAME = "Skeleton.001|Skeleton|Wyvern_Flight_True_Physics_Baked"
FLIGHT_TEST_FRAMES = [1, 20, 40, 60, 80]
STRETCH_FRAMES = [1, 20, 40]
TARGET_TRIS_MIN = 12000
TARGET_TRIS_MAX = 15000


def vlen(a: Vector, b: Vector) -> float:
    return float((a - b).length)


def mat_rot_angle_deg(m1: Matrix, m2: Matrix) -> float:
    q1 = m1.to_quaternion().normalized()
    q2 = m2.to_quaternion().normalized()
    return float(math.degrees(q1.rotation_difference(q2).angle))


def find_armature() -> bpy.types.Object | None:
    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    if not arms:
        return None
    sk = next((a for a in arms if a.name == "Skeleton"), None)
    return sk or max(arms, key=lambda a: len(a.data.bones))


def find_bone_by_candidates(arm: bpy.types.Object, candidates: list[str]) -> str | None:
    bones = arm.data.bones
    for c in candidates:
        if c in bones:
            return c
    # Prefix/substring fallback
    for c in candidates:
        low = c.lower()
        for b in bones:
            if low in b.name.lower():
                return b.name
    return None


def is_vfx_or_hidden_mesh(obj: bpy.types.Object, arm: bpy.types.Object | None) -> bool:
    name_low = obj.name.lower()
    if any(k in name_low for k in ("fuego", "púa", "pua_", "particle", "pasted__", "smoke", "trail", "polvo", "psphere", "pplane", "esfera", "piedra_blinn", "icosphere")):
        return True
    ws = obj.matrix_world.to_scale()
    if min(abs(ws.x), abs(ws.y), abs(ws.z)) < 1e-4:
        return True
    # Keep named dragon anatomical meshes even if unskinned (e.g. Agua!), flag unskinned separately
    if any(k in name_low for k in ("cuerpo_", "cola_", "cuernos_")):
        return False
    has_arm_mod = any(m.type == "ARMATURE" and m.object == arm for m in obj.modifiers)
    if not has_arm_mod and len(obj.vertex_groups) == 0:
        return True
    return False


def bone_base_name(name: str) -> str:
    import re
    return re.sub(r"_\d+$", "", name)


def build_semantic_bone_map(cur_bones: dict[str, Any], ref_bones: dict[str, Any]) -> tuple[dict[str, str], list[str], list[str]]:
    """Map current rig bone -> Tierra/ref bone by exact name, then (base, parent_base)."""
    mapping: dict[str, str] = {}
    used_ref: set[str] = set()

    # Pass 1: exact names
    for bn in cur_bones:
        if bn in ref_bones:
            mapping[bn] = bn
            used_ref.add(bn)

    # Index unused ref bones by (base, parent_base) and by base alone
    ref_by_bp: dict[tuple[str, str | None], list[str]] = {}
    ref_by_base: dict[str, list[str]] = {}
    for rn, rb in ref_bones.items():
        if rn in used_ref:
            continue
        rb_base = bone_base_name(rn)
        rp_base = bone_base_name(rb["parent"]) if rb["parent"] else None
        ref_by_bp.setdefault((rb_base, rp_base), []).append(rn)
        ref_by_base.setdefault(rb_base, []).append(rn)

    # Pass 2: (base, parent_base)
    for bn, cb in cur_bones.items():
        if bn in mapping:
            continue
        bb = bone_base_name(bn)
        pb = bone_base_name(cb["parent"]) if cb["parent"] else None
        cands = ref_by_bp.get((bb, pb), [])
        for rn in cands:
            if rn not in used_ref:
                mapping[bn] = rn
                used_ref.add(rn)
                break

    # Pass 3: base name fallback
    for bn in cur_bones:
        if bn in mapping:
            continue
        bb = bone_base_name(bn)
        for rn in ref_by_base.get(bb, []):
            if rn not in used_ref:
                mapping[bn] = rn
                used_ref.add(rn)
                break

    unmapped_cur = sorted(bn for bn in cur_bones if bn not in mapping)
    unmapped_ref = sorted(rn for rn in ref_bones if rn not in used_ref)
    return mapping, unmapped_cur, unmapped_ref


def get_parent_chain(obj: bpy.types.Object) -> list[dict[str, Any]]:
    chain = []
    cur = obj.parent
    while cur is not None:
        chain.append(
            {
                "name": cur.name,
                "type": cur.type,
                "loc": [round(float(x), 6) for x in cur.location],
                "rot_deg": [round(math.degrees(x), 3) for x in cur.rotation_euler],
                "scale": [round(float(x), 8) for x in cur.scale],
            }
        )
        cur = cur.parent
    return chain


def collect_armature_data(arm: bpy.types.Object) -> dict[str, Any]:
    prev_mode = arm.data.pose_position
    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()

    bones_data = {}
    bone_order = []
    for b in arm.data.bones:
        bone_order.append(b.name)
        ml = b.matrix_local
        x_ax = Vector((ml[0][0], ml[1][0], ml[2][0])).normalized()
        y_ax = Vector((ml[0][1], ml[1][1], ml[2][1])).normalized()
        z_ax = Vector((ml[0][2], ml[1][2], ml[2][2])).normalized()
        bones_data[b.name] = {
            "parent": b.parent.name if b.parent else None,
            "length": round(float(b.length), 6),
            "head": [round(float(x), 6) for x in b.head_local],
            "tail": [round(float(x), 6) for x in b.tail_local],
            "axes": {
                "x": [round(float(v), 5) for v in x_ax],
                "y": [round(float(v), 5) for v in y_ax],
                "z": [round(float(v), 5) for v in z_ax],
            },
            "matrix_local_flat": [round(float(v), 6) for row in ml for v in row],
        }

    # Check if root bone or any bone has non-unit armature scale
    res = {
        "armature_name": arm.name,
        "bone_count": len(bone_order),
        "bone_order": bone_order,
        "arm_loc": [round(float(x), 6) for x in arm.location],
        "arm_rot_deg": [round(math.degrees(x), 3) for x in arm.rotation_euler],
        "arm_scale": [round(float(x), 8) for x in arm.scale],
        "arm_world_scale": [round(float(x), 8) for x in arm.matrix_world.to_scale()],
        "parent_chain": get_parent_chain(arm),
        "bones": bones_data,
    }
    arm.data.pose_position = prev_mode
    bpy.context.view_layer.update()
    return res


def audit_mesh_topology_and_weights(obj: bpy.types.Object, arm: bpy.types.Object | None) -> dict[str, Any]:
    mesh = obj.data
    polys = len(mesh.polygons)
    tris = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    verts_count = len(mesh.vertices)

    # Weight audit
    bone_names = {b.name for b in arm.data.bones} if arm else set()
    vg_names = {vg.index: vg.name for vg in obj.vertex_groups}
    unmapped_vgs = sorted(name for name in vg_names.values() if arm and name not in bone_names)

    unweighted = 0
    gt4 = 0
    max_inf = 0
    near_zero_weight_verts = 0
    for v in mesh.vertices:
        nonzero = [g for g in v.groups if g.weight > 1e-6]
        n_inf = len(nonzero)
        if n_inf == 0:
            unweighted += 1
        elif n_inf > 4:
            gt4 += 1
        if n_inf > max_inf:
            max_inf = n_inf
        tot = sum(g.weight for g in nonzero)
        if n_inf > 0 and abs(tot - 1.0) > 1e-2:
            near_zero_weight_verts += 1

    # BMesh topology audit in REST pose
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bm.edges.ensure_lookup_table()
    bm.faces.ensure_lookup_table()

    uv_layer = bm.loops.layers.uv.active
    zero_area = sum(1 for f in bm.faces if f.calc_area() < 1e-8)

    # Connected components
    visited = set()
    comps = []
    for f in bm.faces:
        if f.index in visited:
            continue
        st = [f]
        comp = []
        visited.add(f.index)
        while st:
            cur = st.pop()
            comp.append(cur)
            for e in cur.edges:
                for nf in e.link_faces:
                    if nf.index not in visited:
                        visited.add(nf.index)
                        st.append(nf)
        comps.append(comp)
    comps.sort(key=lambda c: -len(c))

    main_faces = set(comps[0]) if comps else set()
    loose_1face = sum(1 for c in comps if len(c) == 1)
    collapsed_2to4 = 0
    small_spike_islands = 0
    for c in comps[1:]:
        if 2 <= len(c) <= 4:
            vol = abs(sum(f.verts[0].co.dot(f.verts[1].co.cross(f.verts[2].co)) / 6.0 for f in c if len(f.verts) >= 3))
            if vol < 1e-4:
                collapsed_2to4 += 1
        elif 10 <= len(c) <= 200:
            small_spike_islands += 1

    # Duplicate faces (sorted vertex tuple)
    seen_ftups = set()
    dup_faces = 0
    for f in bm.faces:
        key = tuple(sorted(v.index for v in f.verts))
        if key in seen_ftups:
            dup_faces += 1
        else:
            seen_ftups.add(key)

    non_manifold_edges = sum(1 for e in bm.edges if len(e.link_faces) > 2)
    boundary_edges_total = sum(1 for e in bm.edges if e.is_boundary)
    main_boundary_edges = sum(1 for e in bm.edges if e.is_boundary and any(f in main_faces for f in e.link_faces))

    # Folded creases >= 120 deg
    sharp_ge120_main = 0
    sharp_ge120_sec = 0
    slivers = 0
    for f in bm.faces:
        a = f.calc_area()
        per = sum(e.calc_length() for e in f.edges)
        if a > 1e-10 and per > 1e-6 and (4.0 * math.sqrt(3.0) * a / (per * per)) < 0.03:
            slivers += 1
    for e in bm.edges:
        if len(e.link_faces) == 2:
            f0, f1 = e.link_faces[0], e.link_faces[1]
            if f0.normal.length > 1e-6 and f1.normal.length > 1e-6:
                ang = math.degrees(f0.normal.angle(f1.normal, 0.0))
                if ang >= 120.0:
                    if f0 in main_faces and f1 in main_faces:
                        sharp_ge120_main += 1
                    else:
                        sharp_ge120_sec += 1

    # Distinguish UV-seam boundary pairs vs genuine disconnected coincident cracks
    cell = 1e-2
    grid: dict[tuple[int, int, int], list[bmesh.types.BMVert]] = {}
    bverts = [v for v in bm.verts if any(e.is_boundary for e in v.link_edges)]
    for v in bverts:
        k = (int(round(v.co.x / cell)), int(round(v.co.y / cell)), int(round(v.co.z / cell)))
        grid.setdefault(k, []).append(v)

    coincident_boundary_pairs = 0
    uv_seam_coincident = 0
    crack_coincident_main = 0
    seen_pairs = set()
    for v in bverts:
        kx, ky, kz = int(round(v.co.x / cell)), int(round(v.co.y / cell)), int(round(v.co.z / cell))
        v_uvs = [tuple(round(x, 4) for x in l[uv_layer].uv) for l in v.link_loops] if uv_layer else []
        v_in_main = any(f in main_faces for f in v.link_faces)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for ov in grid.get((kx + dx, ky + dy, kz + dz), ()):
                        if ov.index <= v.index:
                            continue
                        pair = (v.index, ov.index)
                        if pair in seen_pairs:
                            continue
                        if (v.co - ov.co).length < 1e-3:
                            seen_pairs.add(pair)
                            coincident_boundary_pairs += 1
                            ov_uvs = [tuple(round(x, 4) for x in l[uv_layer].uv) for l in ov.link_loops] if uv_layer else []
                            ov_in_main = any(f in main_faces for f in ov.link_faces)
                            if uv_layer and set(v_uvs) != set(ov_uvs):
                                uv_seam_coincident += 1
                            elif v_in_main or ov_in_main:
                                crack_coincident_main += 1

    bm.free()

    # Materials & textures
    mats_info = []
    for mat in mesh.materials:
        if not mat:
            continue
        imgs = []
        if mat.use_nodes and mat.node_tree:
            for node in mat.node_tree.nodes:
                if node.type == "TEX_IMAGE" and node.image:
                    im = node.image
                    imgs.append(
                        {
                            "name": im.name,
                            "size": [int(im.size[0]), int(im.size[1])],
                            "colorspace": im.colorspace_settings.name,
                            "packed": im.packed_file is not None,
                            "filepath": im.filepath,
                        }
                    )
        mats_info.append(
            {
                "name": mat.name,
                "blend_method": getattr(mat, "blend_method", None),
                "surface_render_method": getattr(mat, "surface_render_method", None),
                "images": imgs,
            }
        )

    return {
        "name": obj.name,
        "polygons": polys,
        "triangles": tris,
        "vertices": verts_count,
        "uv_layers": len(mesh.uv_layers),
        "has_custom_normals": bool(mesh.has_custom_normals),
        "weights": {
            "vertex_groups": len(obj.vertex_groups),
            "unmapped_groups": unmapped_vgs,
            "unweighted_verts": unweighted,
            "verts_gt_4_influences": gt4,
            "max_influences": max_inf,
            "unnormalized_verts": near_zero_weight_verts,
        },
        "topology": {
            "connected_components": len(comps),
            "main_shell_faces": len(main_faces),
            "loose_1face_shards": loose_1face,
            "collapsed_2to4_shells": collapsed_2to4,
            "small_spike_islands_10to200": small_spike_islands,
            "degenerate_zero_area": zero_area,
            "sliver_tris": slivers,
            "duplicate_faces": dup_faces,
            "non_manifold_edges": non_manifold_edges,
            "boundary_edges_total": boundary_edges_total,
            "main_shell_boundary_edges": main_boundary_edges,
            "coincident_boundary_pairs": coincident_boundary_pairs,
            "uv_seam_coincident_pairs": uv_seam_coincident,
            "crack_coincident_main_pairs": crack_coincident_main,
            "folded_ge120_main": sharp_ge120_main,
            "folded_ge120_secondary": sharp_ge120_sec,
        },
        "materials": mats_info,
    }


def extract_fcurve_pose_vector(action: bpy.types.Action, frame: float, bones_subset: list[str]) -> dict[str, Any]:
    """Read local bone fcurves fast without depsgraph evaluation."""
    by_bone: dict[str, dict[str, list[float]]] = {}
    for fc in action.fcurves:
        dp = fc.data_path
        if not dp.startswith('pose.bones["'):
            continue
        end_q = dp.find('"]', 12)
        if end_q < 0:
            continue
        bname = dp[12:end_q]
        if bname not in bones_subset:
            continue
        prop = dp[end_q + 2 :].lstrip(".")
        if prop in ("location", "rotation_quaternion"):
            d = by_bone.setdefault(bname, {})
            arr = d.setdefault(prop, [0.0, 0.0, 0.0] if prop == "location" else [1.0, 0.0, 0.0, 0.0])
            if 0 <= fc.array_index < len(arr):
                arr[fc.array_index] = float(fc.evaluate(frame))
    return by_bone


def find_matching_segments(
    action: bpy.types.Action,
    arm: bpy.types.Object,
    semantic_to_tie: dict[str, str],
    ref_pack: dict[str, Any],
    start_f: int,
    end_f: int,
) -> dict[str, Any]:
    """Rest-independent fcurve world-delta scan across full Take 001 to find Idle1/Idle2/Run."""
    probe_tie = ["Cadera_01", "Pecho_1_022", "Cuello_2_026", "Cabeza_028", "Pierna_Der_02", "Pierna_Izq_012", "Hombro_Der_035"]
    tie_to_var = {tv: kv for kv, tv in semantic_to_tie.items()}
    bones_var = [tie_to_var[t] for t in probe_tie if t in tie_to_var and tie_to_var[t] in arm.data.bones]

    # Precompute R_bone (rotation of matrix_local in armature space) & baseline frame 2 quaternions
    R_rot = {}
    for bn in bones_var:
        R_rot[bn] = arm.data.bones[bn].matrix_local.to_3x3().to_4x4()

    v2 = extract_fcurve_pose_vector(action, 2.0, bones_var)
    q2_inv = {}
    for bn in bones_var:
        q = Quaternion(v2.get(bn, {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
        q2_inv[bn] = q.inverted()

    # Check Idle1 calmness (window with lowest neck/leg motion), Idle2 head-look burst, Run leg-stride burst
    t_deltas = ref_pack["tierra_clip_deltas"]
    # Compare coarse frames step=4 across full Take 001 (fast fcurve eval!)
    best_idle2 = (1e9, -1)
    best_run = (1e9, -1)
    idle2_target = t_deltas.get("Idle2_f388", {})
    run_target = t_deltas.get("Run_f1117", {})

    for f in range(max(1, start_f), min(end_f, 4750) + 1, 4):
        vf = extract_fcurve_pose_vector(action, float(f), bones_var)
        err_i2, cnt_i2 = 0.0, 0
        err_run, cnt_run = 0.0, 0
        for bn in bones_var:
            tb = semantic_to_tie[bn]
            qf = Quaternion(vf.get(bn, {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            q_delta_local = (q2_inv[bn] @ qf).to_matrix().to_4x4()
            # Armature-space delta matches Tierra delta up to arm_world rotation (both Sketchfab rigs have same arm world orientation!)
            w_delta = R_rot[bn] @ q_delta_local @ R_rot[bn].inverted()
            if tb in idle2_target:
                err_i2 += mat_rot_angle_deg(w_delta, idle2_target[tb])
                cnt_i2 += 1
            if tb in run_target:
                err_run += mat_rot_angle_deg(w_delta, run_target[tb])
                cnt_run += 1
        if cnt_i2 and (err_i2 / cnt_i2) < best_idle2[0]:
            best_idle2 = (err_i2 / cnt_i2, f)
        if cnt_run and (err_run / cnt_run) < best_run[0]:
            best_run = (err_run / cnt_run, f)

    return {
        "idle2_mid_peak": {"frame": best_idle2[1], "est_range": [best_idle2[1] - 50, best_idle2[1] + 50], "mean_rot_deg": round(best_idle2[0], 2)},
        "run_mid_peak": {"frame": best_run[1], "est_range": [best_run[1] - 8, best_run[1] + 8], "mean_rot_deg": round(best_run[0], 2)},
    }


def pose_motion_signature(action: bpy.types.Action, start_f: int, end_f: int, step: int = 4) -> list[tuple[int, float, float, float]]:
    """Compute cheap cadence signals: head_rot_delta, leg_motion, root_speed across take."""
    probe_bones = ["Cadera_01", "Cuello_1_025", "Cuello_2_026", "Cabeza_028", "Pierna_Der_02", "Pierna_Izq_012", "Hombro_Der_035"]
    prev = None
    out = []
    for f in range(start_f, end_f + 1, step):
        v = extract_fcurve_pose_vector(action, float(f), probe_bones)
        if prev is not None:
            head_q = Quaternion(v.get("Cabeza_028", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            phead_q = Quaternion(prev.get("Cabeza_028", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            neck_q = Quaternion(v.get("Cuello_2_026", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            pneck_q = Quaternion(prev.get("Cuello_2_026", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            leg_q = Quaternion(v.get("Pierna_Der_02", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            pleg_q = Quaternion(prev.get("Pierna_Der_02", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            wing_q = Quaternion(v.get("Hombro_Der_035", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            pwing_q = Quaternion(prev.get("Hombro_Der_035", {}).get("rotation_quaternion", [1, 0, 0, 0])).normalized()
            head_d = math.degrees(head_q.rotation_difference(phead_q).angle) + math.degrees(neck_q.rotation_difference(pneck_q).angle)
            leg_d = math.degrees(leg_q.rotation_difference(pleg_q).angle)
            wing_d = math.degrees(wing_q.rotation_difference(pwing_q).angle)
            out.append((f, head_d, leg_d, wing_d))
        prev = v
    return out


def eval_clip_stats(arm: bpy.types.Object, action: bpy.types.Action, f_start: int, f_end: int) -> dict[str, Any]:
    prev_act = arm.animation_data.action if arm.animation_data else None
    if not arm.animation_data:
        arm.animation_data_create()
    arm.animation_data.action = action
    arm.data.pose_position = "POSE"

    sample_fs = sorted({f_start, (f_start + f_end) // 2, f_end})
    world_poses = {}
    foot_zs = []
    cad_pos = {}
    for f in sample_fs:
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        world_poses[f] = {pb.name: (arm.matrix_world @ pb.matrix).copy() for pb in arm.pose.bones}
        if "Cadera_01" in world_poses[f]:
            cad_pos[f] = world_poses[f]["Cadera_01"].translation.copy()
        for fn in ("Pata_Der_05", "Pata_Izq_015", "Dedo_Der_2_2_09", "Dedo_Izq_2_2_019"):
            if fn in world_poses[f]:
                foot_zs.append(float(world_poses[f][fn].translation.z))

    max_pos_diff = 0.0
    max_rot_diff = 0.0
    for bn, m1 in world_poses[f_start].items():
        m2 = world_poses[f_end].get(bn)
        if m2:
            pd = (m1.translation - m2.translation).length
            rd = mat_rot_angle_deg(m1, m2)
            if pd > max_pos_diff:
                max_pos_diff = pd
            if rd > max_rot_diff:
                max_rot_diff = rd

    xz_drift = 0.0
    if f_start in cad_pos and f_end in cad_pos:
        xz_drift = math.hypot(cad_pos[f_end].x - cad_pos[f_start].x, cad_pos[f_end].y - cad_pos[f_start].y)

    arm.animation_data.action = prev_act
    return {
        "range": [f_start, f_end],
        "frames": f_end - f_start + 1,
        "loop_closure_max_pos_m": round(max_pos_diff, 5),
        "loop_closure_max_rot_deg": round(max_rot_diff, 3),
        "root_planar_drift_m": round(xz_drift, 5),
        "min_foot_z_m": round(min(foot_zs), 5) if foot_zs else None,
        "world_bones_start": world_poses[f_start],
    }


def collect_flight_pose_metrics(arm: bpy.types.Object, frames: list[int]) -> dict[str, Any]:
    out = {}
    r_tip_name = find_bone_by_candidates(arm, ["Ala_Der_4_4_051", "Ala_Der_3_4_047"])
    l_tip_name = find_bone_by_candidates(arm, ["Ala_Izq_3_4_072", "Ala_Izq_3_4_071"])
    r_claw2_name = find_bone_by_candidates(arm, ["Garra_Der_2_00", "Garra_Der_2_040"])
    l_claw2_name = find_bone_by_candidates(arm, ["Garra_Izq_2_060"])

    for f in frames:
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()

        def wp(bn: str | None) -> Vector | None:
            if not bn:
                return None
            pb = arm.pose.bones.get(bn)
            return (arm.matrix_world @ pb.matrix).translation.copy() if pb else None

        cad = wp("Cadera_01")
        hd = wp("Cabeza_028")
        jaw = wp("Mandivula_029")
        rw = wp(r_tip_name)
        lw = wp(l_tip_name)
        rc1 = wp("Garra_Der_1_039")
        rc2 = wp(r_claw2_name)
        lc2 = wp(l_claw2_name)
        rf = wp("Pata_Der_05")
        lf = wp("Pata_Izq_015")
        t7 = wp("Cola_7_082")

        pitch_deg = None
        if cad and hd:
            sd = hd - cad
            pitch_deg = round(math.degrees(math.atan2(sd.z, math.hypot(sd.x, sd.y))), 2)

        out[str(f)] = {
            "cad": [round(float(x), 4) for x in cad] if cad else None,
            "head": [round(float(x), 4) for x in hd] if hd else None,
            "jaw": [round(float(x), 4) for x in jaw] if jaw else None,
            "tail7": [round(float(x), 4) for x in t7] if t7 else None,
            "rw_tip": [round(float(x), 4) for x in rw] if rw else None,
            "lw_tip": [round(float(x), 4) for x in lw] if lw else None,
            "r_claw1": [round(float(x), 4) for x in rc1] if rc1 else None,
            "r_claw2": [round(float(x), 4) for x in rc2] if rc2 else None,
            "l_claw2": [round(float(x), 4) for x in lc2] if lc2 else None,
            "r_foot": [round(float(x), 4) for x in rf] if rf else None,
            "l_foot": [round(float(x), 4) for x in lf] if lf else None,
            "wingspan_m": round(vlen(rw, lw), 3) if (rw and lw) else None,
            "wing_asym_z_m": round(float(rw.z - lw.z), 3) if (rw and lw) else None,
            "wing_asym_absx_m": round(abs(float(rw.x)) - abs(float(lw.x)), 3) if (rw and lw) else None,
            "spine_pitch_deg": pitch_deg,
        }
    return out


def compute_mesh_edge_stretch(arm: bpy.types.Object, meshes: list[bpy.types.Object], frames_sample: list[int]) -> dict[str, Any]:
    rigged_meshes = [m for m in meshes if len(m.vertex_groups) > 0 and any(mod.type == "ARMATURE" for mod in m.modifiers)]
    if not rigged_meshes:
        return {}
    depsgraph = bpy.context.evaluated_depsgraph_get()
    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()
    rest_edges = {}
    for m in rigged_meshes:
        ev = m.evaluated_get(depsgraph).to_mesh()
        verts = ev.vertices
        rest_edges[m.name] = [(verts[e.vertices[0]].co - verts[e.vertices[1]].co).length for e in ev.edges]
        m.evaluated_get(depsgraph).to_mesh_clear()

    arm.data.pose_position = "POSE"
    res: dict[str, Any] = {}
    for f in frames_sample:
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        fstats = {}
        for m in rigged_meshes:
            ev = m.evaluated_get(depsgraph).to_mesh()
            verts = ev.vertices
            re = rest_edges[m.name]
            ratios = []
            gt_15 = 0
            gt_25 = 0
            for idx, e in enumerate(ev.edges):
                l0 = re[idx]
                if l0 < 1e-3:
                    continue
                l1 = (verts[e.vertices[0]].co - verts[e.vertices[1]].co).length
                r = l1 / l0
                ratios.append(r)
                if r > 1.5 or r < 0.5:
                    gt_15 += 1
                if r > 2.5 or r < 0.30:
                    gt_25 += 1
            m.evaluated_get(depsgraph).to_mesh_clear()
            ratios.sort()
            p99 = ratios[int(0.99 * (len(ratios) - 1))] if ratios else 1.0
            fstats[m.name] = {
                "max_stretch_ratio": round(float(max(ratios, default=1.0)), 3),
                "p99_stretch_ratio": round(float(p99), 3),
                "min_compress_ratio": round(float(min(ratios, default=1.0)), 3),
                "edges_gt_50pct": gt_15,
                "edges_extreme_gt_2_5x": gt_25,
            }
        res[str(f)] = fstats
    return res


def test_flight_transfer_nondestructive(
    arm: bpy.types.Object,
    active_meshes: list[bpy.types.Object],
    master_act: bpy.types.Action | None,
    ref_pack: dict[str, Any],
    hoy_blend_path: str,
    semantic_to_tie: dict[str, str],
) -> dict[str, Any]:
    """Non-destructive Prueba B compensated transfer test on representative flight frames."""
    if not arm or not master_act:
        return {"compatible": False, "reason": "missing_armature_or_master_action"}

    rigged_count = sum(1 for m in active_meshes if len(m.vertex_groups) > 0 and any(mod.type == "ARMATURE" for mod in m.modifiers))
    unskinned_meshes = [m.name for m in active_meshes if len(m.vertex_groups) == 0]

    # Capture calm Ref Frame 2 in variant's master action
    if not arm.animation_data:
        arm.animation_data_create()
    orig_act = arm.animation_data.action
    orig_loc, orig_rot, orig_sca = arm.location.copy(), arm.rotation_euler.copy(), arm.scale.copy()

    arm.animation_data.action = master_act
    arm.data.pose_position = "POSE"
    bpy.context.scene.frame_set(2)
    bpy.context.view_layer.update()
    W_var_ref2 = {pb.name: (arm.matrix_world @ pb.matrix).copy() for pb in arm.pose.bones}

    # Append ONLY Tierra flight action temporarily in memory
    if FLIGHT_ACTION_NAME not in bpy.data.actions:
        with bpy.data.libraries.load(hoy_blend_path, link=False) as (_df, dt):
            dt.actions = [FLIGHT_ACTION_NAME]
    raw_flight = bpy.data.actions.get(FLIGHT_ACTION_NAME)
    if not raw_flight:
        return {"compatible": False, "reason": "missing_tierra_flight_action"}

    obj_curves = [fc.data_path for fc in raw_flight.fcurves if "pose.bones" not in fc.data_path]

    # Reset pose & object transforms cleanly (strip object curves!)
    arm.animation_data.action = None
    arm.location = (0, 0, 0)
    arm.rotation_euler = (0, 0, 0)
    arm.scale = (1, 1, 1)
    for pb in arm.pose.bones:
        pb.location = Vector((0, 0, 0))
        pb.rotation_quaternion = Quaternion((1, 0, 0, 0))
        pb.scale = Vector((1, 1, 1))
    bpy.context.view_layer.update()

    # Build Prueba B compensation map using exact + semantic bone mapping
    W_t_ref2 = ref_pack["W_tierra_ref2"]
    W_t_flight = ref_pack["W_tierra_flight"]
    C_map = {}
    unmapped_bones = []
    for pb in arm.pose.bones:
        bo = pb.name
        bt = semantic_to_tie.get(bo)
        if bt and bt in W_t_ref2 and bt in W_t_flight[1] and bo in W_var_ref2:
            C_map[bo] = (bt, W_t_ref2[bt].inverted() @ W_var_ref2[bo])
        else:
            unmapped_bones.append(bo)

    act_test = bpy.data.actions.new(name="_TEMP_V045_FlightTest")
    arm.animation_data.action = act_test
    arm_wmat_inv = arm.matrix_world.inverted()

    for f in FLIGHT_TEST_FRAMES:
        W_var_arm = {}
        for pb in arm.pose.bones:
            bo = pb.name
            if bo in C_map:
                bt, C = C_map[bo]
                W_var_arm[bo] = arm_wmat_inv @ (W_t_flight[f][bt] @ C)

        def process_bone(bone_name: str) -> None:
            pb = arm.pose.bones[bone_name]
            R_bone = pb.bone.matrix_local
            if bone_name == "Cadera_01" and bone_name in W_var_arm:
                P_local = R_bone.inverted() @ W_var_arm[bone_name]
                loc, rot, _sca = P_local.decompose()
                pb.location = loc
                pb.rotation_quaternion = rot.normalized()
                pb.scale = Vector((1, 1, 1))
                pb.keyframe_insert(data_path="location", frame=f)
                pb.keyframe_insert(data_path="rotation_quaternion", frame=f)
            elif bone_name in W_var_arm and pb.parent:
                W_p_arm = W_var_arm.get(pb.parent.name)
                if W_p_arm is not None:
                    rest_rel = pb.parent.bone.matrix_local.inverted() @ R_bone
                    P_full = rest_rel.inverted() @ (W_p_arm.inverted() @ W_var_arm[bone_name])
                    rot = P_full.to_quaternion().normalized()
                    pb.location = Vector((0, 0, 0))
                    pb.rotation_quaternion = rot
                    pb.scale = Vector((1, 1, 1))
                    pb.keyframe_insert(data_path="rotation_quaternion", frame=f)
                    W_var_arm[bone_name] = W_p_arm @ rest_rel @ rot.to_matrix().to_4x4()
            else:
                pb.location = Vector((0, 0, 0))
                pb.rotation_quaternion = Quaternion((1, 0, 0, 0))
                pb.scale = Vector((1, 1, 1))
                pb.keyframe_insert(data_path="rotation_quaternion", frame=f)
                if pb.parent and pb.parent.name in W_var_arm:
                    rest_rel = pb.parent.bone.matrix_local.inverted() @ R_bone
                    W_var_arm[bone_name] = W_var_arm[pb.parent.name] @ rest_rel
            for ch in pb.children:
                process_bone(ch.name)

        root_b = find_bone_by_candidates(arm, ["Cadera_01"])
        if root_b:
            process_bone(root_b)

    for fc in act_test.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.update()

    metrics = collect_flight_pose_metrics(arm, FLIGHT_TEST_FRAMES)
    stretch = compute_mesh_edge_stretch(arm, active_meshes, STRETCH_FRAMES)

    # Loop continuity f1 vs f80 (remember Wyvern_Flight_True_Physics_Baked is 80-frame cycle f81==f1, so f80->f1 steps ~0.18m on wingtip in Tierra!)
    m1 = metrics["1"]
    m80 = metrics["80"]
    closure_errs = {}
    for k in ("cad", "head", "tail7", "rw_tip", "lw_tip", "r_foot"):
        if m1.get(k) and m80.get(k):
            closure_errs[k] = round(vlen(Vector(m1[k]), Vector(m80[k])), 4)

    t_metrics = ref_pack["tierra_flight_metrics"]
    tierra_pos_diffs = {}
    for fs in ("1", "20", "40"):
        diffs = {}
        for k in ("cad", "head", "tail7", "rw_tip", "lw_tip", "r_foot"):
            if metrics[fs].get(k) and t_metrics[fs].get(k):
                diffs[k] = round(vlen(Vector(metrics[fs][k]), Vector(t_metrics[fs][k])), 4)
        tierra_pos_diffs[fs] = diffs

    # Restore original scene state strictly in memory
    arm.animation_data.action = orig_act
    arm.location, arm.rotation_euler, arm.scale = orig_loc, orig_rot, orig_sca

    max_p99_stretch = max((st["p99_stretch_ratio"] for fr in stretch.values() for st in fr.values()), default=1.0)
    max_stretch = max((st["max_stretch_ratio"] for fr in stretch.values() for st in fr.values()), default=1.0)
    extreme_edges_total = sum(st["edges_extreme_gt_2_5x"] for fr in stretch.values() for st in fr.values())
    max_tierra_dev = max((d for fr in tierra_pos_diffs.values() for d in fr.values()), default=999.0)
    max_closure = max(closure_errs.values(), default=0.0)

    # Core limbs mapped check (only biological Tierra bones from original rig, ignoring hoy.blend helper Bone/Bone.00x and optional Garra_Der_2/Lengua)
    orig_tie_bones = set(ref_pack["tierra_orig_arm"]["bone_order"])
    core_missing_tie = [
        tb for tb in W_t_ref2
        if tb in orig_tie_bones and tb not in set(v[0] for v in C_map.values())
        and not any(x in tb for x in ("Garra_Der_2", "Lengua", "Ala_Der_2_1"))
    ]
    skin_ok = rigged_count > 0 and len(unskinned_meshes) == 0
    skeleton_ok = (len(core_missing_tie) == 0) and (max_tierra_dev < 0.25) and (max_closure < 0.25)
    compatible = skin_ok and skeleton_ok

    return {
        "compatible": compatible,
        "skeleton_transfer_compatible": skeleton_ok,
        "skinning_ready": skin_ok,
        "unskinned_meshes": unskinned_meshes,
        "object_curves_excluded": obj_curves,
        "mapped_bones": len(C_map),
        "unmapped_variant_bones": unmapped_bones,
        "core_missing_tierra_bones": core_missing_tie,
        "metrics_by_frame": metrics,
        "loop_step_f80_to_f1_m": closure_errs,
        "max_tierra_deviation_m": round(max_tierra_dev, 4),
        "tierra_pos_diffs_m": tierra_pos_diffs,
        "mesh_stretch": stretch,
        "max_p99_stretch_ratio": round(max_p99_stretch, 3),
        "max_edge_stretch_ratio": round(max_stretch, 3),
        "edges_extreme_gt_2_5x": extreme_edges_total,
    }


def classify_skeleton(
    arm_data: dict[str, Any],
    tierra_arm: dict[str, Any],
    oscuro_arm: dict[str, Any],
    unskinned_meshes: list[str],
) -> dict[str, Any]:
    def diff_against(ref: dict[str, Any]) -> dict[str, Any]:
        sem_map, extra_cur, missing_ref = build_semantic_bone_map(arm_data["bones"], ref["bones"])
        renamed_semantic = {cur: r for cur, r in sem_map.items() if cur != r}
        rot_diffs = {}
        len_ratios = {}
        parent_diffs = []
        for cur_b, ref_b in sem_map.items():
            bc = arm_data["bones"][cur_b]
            br = ref["bones"][ref_b]
            cur_p_sem = sem_map.get(bc["parent"]) if bc["parent"] else None
            if cur_p_sem != br["parent"]:
                parent_diffs.append({"bone": cur_b, "cur_parent": bc["parent"], "ref_parent": br["parent"]})
            mc = Matrix([bc["matrix_local_flat"][0:4], bc["matrix_local_flat"][4:8], bc["matrix_local_flat"][8:12], bc["matrix_local_flat"][12:16]])
            mr = Matrix([br["matrix_local_flat"][0:4], br["matrix_local_flat"][4:8], br["matrix_local_flat"][8:12], br["matrix_local_flat"][12:16]])
            deg = mat_rot_angle_deg(mc, mr)
            rot_diffs[cur_b] = round(deg, 2)
            if br["length"] > 1e-4:
                len_ratios[cur_b] = round(bc["length"] / br["length"], 4)
        gt5 = {k: v for k, v in rot_diffs.items() if v > 5.0}
        max_rot = max(rot_diffs.values(), default=0.0)
        mean_rot = sum(rot_diffs.values()) / max(1, len(rot_diffs))
        min_lr = min(len_ratios.values(), default=1.0)
        max_lr = max(len_ratios.values(), default=1.0)
        prop_outliers = {k: v for k, v in len_ratios.items() if abs(v - 1.0) > 0.05}
        return {
            "semantic_mapped": len(sem_map),
            "renamed_count": len(renamed_semantic),
            "renamed_sample": dict(list(renamed_semantic.items())[:15]),
            "semantic_missing_from_ref": missing_ref,
            "semantic_extra_in_cur": extra_cur,
            "parent_diffs": parent_diffs,
            "max_rest_rot_diff_deg": round(max_rot, 2),
            "mean_rest_rot_diff_deg": round(mean_rot, 2),
            "bones_rot_gt_5deg_count": len(gt5),
            "length_ratio_range": [round(min_lr, 4), round(max_lr, 4)],
            "proportion_outliers_gt5pct": prop_outliers,
            "semantic_map": sem_map,
        }

    vs_tie = diff_against(tierra_arm)
    vs_osc = diff_against(oscuro_arm)

    facial_bones = [b for b in arm_data["bone_order"] if any(k in b.lower() for k in ("cabeza", "mandi", "lengua", "parpado", "ojo", "boca", "hocico", "bigote"))]
    claw_r_bones = [b for b in arm_data["bone_order"] if "garra_der" in b.lower() or "ala_der_2_1" in b.lower() or "ala_der_2_2" in b.lower()]

    core_missing_tie = [b for b in vs_tie["semantic_missing_from_ref"] if not any(k in b for k in ("Lengua", "Garra_Der_2"))]
    # A = exact match to Tierra, B = exact match to Oscuro, C = core skeleton transferable via compensated matrices (even with semantic renames / facial/spike extras), D = structural/skinning blocker!
    if (
        len(vs_tie["semantic_missing_from_ref"]) == 0
        and len(vs_tie["semantic_extra_in_cur"]) == 0
        and vs_tie["renamed_count"] == 0
        and vs_tie["max_rest_rot_diff_deg"] < 2.0
        and not unskinned_meshes
    ):
        cls = "A"
    elif (
        len(vs_osc["semantic_missing_from_ref"]) == 0
        and len(vs_osc["semantic_extra_in_cur"]) == 0
        and vs_osc["renamed_count"] == 0
        and vs_osc["max_rest_rot_diff_deg"] < 2.0
        and not unskinned_meshes
    ):
        cls = "B"
    elif len(core_missing_tie) == 0 and len(vs_tie["parent_diffs"]) == 0 and not unskinned_meshes:
        cls = "C"
    else:
        cls = "D"

    # Strip large internal map from JSON output if desired? Keep compact: separate map in internal return or compact summary
    sem_tie_map = vs_tie.pop("semantic_map")
    vs_osc.pop("semantic_map", None)
    return {
        "class": cls,
        "facial_bones": facial_bones,
        "right_claw_and_ala21": claw_r_bones,
        "unskinned_dragon_meshes": unskinned_meshes,
        "vs_tierra_original": vs_tie,
        "vs_oscuro_original": vs_osc,
        "_semantic_to_tie": sem_tie_map,
    }


def build_reference_pack(hoy_path: str, tie_orig_path: str, osc_orig_path: str) -> dict[str, Any]:
    pack: dict[str, Any] = {}

    # 1. Tierra original rest pose
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.open_mainfile(filepath=tie_orig_path)
    t_orig_arm = find_armature()
    pack["tierra_orig_arm"] = collect_armature_data(t_orig_arm)

    # 2. Oscuro original rest pose
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.open_mainfile(filepath=osc_orig_path)
    o_orig_arm = find_armature()
    pack["oscuro_orig_arm"] = collect_armature_data(o_orig_arm)

    # 3. Hoy flight reference & Take 001 reference clips
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.open_mainfile(filepath=hoy_path)
    h_arm = find_armature()
    t_flight_act = bpy.data.actions[FLIGHT_ACTION_NAME]
    t_take_act = bpy.data.actions.get("Take 001")

    h_arm.animation_data.action = t_flight_act
    W_t_flight = {}
    for f in FLIGHT_TEST_FRAMES:
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        W_t_flight[f] = {pb.name: (h_arm.matrix_world @ pb.matrix).copy() for pb in h_arm.pose.bones}
    t_flight_metrics = collect_flight_pose_metrics(h_arm, FLIGHT_TEST_FRAMES)

    h_arm.animation_data.action = t_take_act
    bpy.context.scene.frame_set(2)
    bpy.context.view_layer.update()
    W_t_ref2 = {pb.name: (h_arm.matrix_world @ pb.matrix).copy() for pb in h_arm.pose.bones}

    # Reference rest-independent world deltas at Idle1 mid (50), Idle2 mid (388), Run mid (1117)
    delta_probes = ["Cadera_01", "Pecho_1_022", "Cuello_2_026", "Cabeza_028", "Pierna_Der_02", "Pierna_Izq_012", "Hombro_Der_035"]
    t_clip_deltas = {}
    for label, mf in (("Idle1_f50", 50), ("Idle2_f388", 388), ("Run_f1117", 1117)):
        bpy.context.scene.frame_set(mf)
        bpy.context.view_layer.update()
        t_clip_deltas[label] = {
            bn: ((h_arm.matrix_world @ h_arm.pose.bones[bn].matrix) @ W_t_ref2[bn].inverted()).copy()
            for bn in delta_probes
            if bn in W_t_ref2 and bn in h_arm.pose.bones
        }

    # Reference F-curve signatures for coarse shifted-clip search
    probe_f = ["Pierna_Der_02", "Pierna_Izq_012", "Pecho_1_022", "Cuello_2_026", "Cabeza_028", "Hombro_Der_035"]
    t_ref_sigs = {}
    for cname, cf in (("Idle1", 1.0), ("Idle2", 338.0), ("Run", 1109.0)):
        v = extract_fcurve_pose_vector(t_take_act, cf, probe_f)
        t_ref_sigs[cname] = {bn: v.get(bn, {}).get("rotation_quaternion", [1, 0, 0, 0]) for bn in probe_f}

    pack["W_tierra_flight"] = W_t_flight
    pack["W_tierra_ref2"] = W_t_ref2
    pack["tierra_flight_metrics"] = t_flight_metrics
    pack["tierra_hoy_arm"] = collect_armature_data(h_arm)
    pack["tierra_clip_deltas"] = t_clip_deltas
    pack["tierra_ref_sigs"] = t_ref_sigs
    return pack


def inspect_single_variant(variant: str, blend_path: str, ref_pack: dict[str, Any], hoy_path: str) -> dict[str, Any]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.open_mainfile(filepath=blend_path)
    scene = bpy.context.scene
    fps = round(float(scene.render.fps / scene.render.fps_base), 3)

    arm = find_armature()
    arm_data = collect_armature_data(arm) if arm else None

    active_meshes = []
    vfx_objects = []
    for o in sorted(bpy.data.objects, key=lambda x: x.name):
        if o.type == "MESH":
            if is_vfx_or_hidden_mesh(o, arm):
                vfx_objects.append({"name": o.name, "scale": [round(float(x), 8) for x in o.matrix_world.to_scale()], "tris": sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)})
            else:
                active_meshes.append(o)

    if arm:
        arm.data.pose_position = "REST"
        bpy.context.view_layer.update()

    mesh_reports = [audit_mesh_topology_and_weights(m, arm) for m in active_meshes]
    total_tris = sum(m["triangles"] for m in mesh_reports)
    total_verts = sum(m["vertices"] for m in mesh_reports)

    # Optimization budget to hit 12k..15k active tris
    if total_tris <= TARGET_TRIS_MAX:
        opt_budget = {"needed": False, "current_tris": total_tris, "target_tris": total_tris, "required_ratio": 1.0}
    else:
        opt_budget = {
            "needed": True,
            "current_tris": total_tris,
            "target_tris": 14000,
            "tris_to_remove": total_tris - 14000,
            "required_ratio": round(14000.0 / total_tris, 4),
        }

    # Actions inventory & selective animation clip audit
    actions_meta = []
    master_act = None
    for act in sorted(bpy.data.actions, key=lambda a: a.name):
        fr0, fr1 = int(round(act.frame_range[0])), int(round(act.frame_range[1]))
        actions_meta.append({"name": act.name, "range": [fr0, fr1], "fcurves": len(act.fcurves)})
        if act.name == "Take 001" or (master_act is None or (fr1 - fr0) > (int(master_act.frame_range[1]) - int(master_act.frame_range[0]))):
            if "Take" in act.name or master_act is None or (fr1 - fr0) > 500:
                master_act = act

    unskinned = [m.name for m in active_meshes if len(m.vertex_groups) == 0]
    skel_class = classify_skeleton(arm_data, ref_pack["tierra_orig_arm"], ref_pack["oscuro_orig_arm"], unskinned) if arm_data else None
    sem_tie_map = skel_class.pop("_semantic_to_tie", {}) if skel_class else {}

    anim_audit = {}
    if arm and master_act:
        fr0, fr1 = int(round(master_act.frame_range[0])), int(round(master_act.frame_range[1]))
        # Check standard candidate ranges first (if within master span)
        cands = {
            "Idle1": (1, 101),
            "Idle2": (338, 438),
            "Run": (1109, 1125),
        }
        for cname, (s_f, e_f) in cands.items():
            if fr0 <= s_f and e_f <= fr1:
                st = eval_clip_stats(arm, master_act, s_f, e_f)
                st.pop("world_bones_start", None)
                anim_audit[cname] = st

        # Rest-independent behavioral delta comparison vs Tierra at f50, f388, f1117 using semantic map
        arm.animation_data.action = master_act
        arm.data.pose_position = "POSE"
        bpy.context.scene.frame_set(2)
        bpy.context.view_layer.update()
        W_v_ref2 = {pb.name: (arm.matrix_world @ pb.matrix).copy() for pb in arm.pose.bones}
        tie_to_var = {tv: kv for kv, tv in sem_tie_map.items()}
        behavior_vs_tierra = {}
        for label, mf in (("Idle1_f50", 50), ("Idle2_f388", 388), ("Run_f1117", 1117)):
            if fr0 <= mf <= fr1:
                bpy.context.scene.frame_set(mf)
                bpy.context.view_layer.update()
                diffs = []
                for t_bn, t_delta in ref_pack["tierra_clip_deltas"].get(label, {}).items():
                    v_bn = tie_to_var.get(t_bn)
                    if v_bn and v_bn in arm.pose.bones and v_bn in W_v_ref2:
                        v_delta = (arm.matrix_world @ arm.pose.bones[v_bn].matrix) @ W_v_ref2[v_bn].inverted()
                        diffs.append(mat_rot_angle_deg(v_delta, t_delta))
                behavior_vs_tierra[label] = {
                    "mean_rot_delta_vs_tierra_deg": round(sum(diffs) / max(1, len(diffs)), 2),
                    "max_rot_delta_vs_tierra_deg": round(max(diffs, default=0.0), 2),
                }

        # Rest-independent coarse scan across entire master action to find shifted Idle2/Run ranges!
        shifted = find_matching_segments(master_act, arm, sem_tie_map, ref_pack, fr0, fr1)
        # If shifted Idle2 or Run found away from canonical frames, evaluate its closure & drift too!
        for cname, key in (("Idle2_detected", "idle2_mid_peak"), ("Run_detected", "run_mid_peak")):
            est_s, est_e = shifted[key]["est_range"]
            if est_s >= fr0 and est_e <= fr1:
                st = eval_clip_stats(arm, master_act, est_s, est_e)
                st.pop("world_bones_start", None)
                shifted[key]["eval"] = st

        anim_audit["master_action"] = master_act.name
        anim_audit["master_range"] = [fr0, fr1]
        anim_audit["behavior_vs_tierra_canonical"] = behavior_vs_tierra
        anim_audit["detected_segments"] = shifted

    flight_test = test_flight_transfer_nondestructive(arm, active_meshes, master_act, ref_pack, hoy_path, sem_tie_map)

    # Aggregate defect summary
    agg_defects = {
        "degenerate_zero_area": sum(m["topology"]["degenerate_zero_area"] for m in mesh_reports),
        "sliver_tris": sum(m["topology"]["sliver_tris"] for m in mesh_reports),
        "loose_1face_shards": sum(m["topology"]["loose_1face_shards"] for m in mesh_reports),
        "collapsed_2to4_shells": sum(m["topology"]["collapsed_2to4_shells"] for m in mesh_reports),
        "duplicate_faces": sum(m["topology"]["duplicate_faces"] for m in mesh_reports),
        "non_manifold_edges": sum(m["topology"]["non_manifold_edges"] for m in mesh_reports),
        "crack_coincident_main_pairs": sum(m["topology"]["crack_coincident_main_pairs"] for m in mesh_reports),
        "uv_seam_coincident_pairs": sum(m["topology"]["uv_seam_coincident_pairs"] for m in mesh_reports),
        "folded_ge120_main": sum(m["topology"]["folded_ge120_main"] for m in mesh_reports),
        "unweighted_verts": sum(m["weights"]["unweighted_verts"] for m in mesh_reports),
        "verts_gt_4_influences": sum(m["weights"]["verts_gt_4_influences"] for m in mesh_reports),
        "meshes_missing_custom_normals": sum(1 for m in mesh_reports if not m["has_custom_normals"]),
        "non_opaque_materials": sum(1 for m in mesh_reports for mat in m["materials"] if mat.get("blend_method") not in (None, "OPAQUE")),
    }

    return {
        "variant": variant,
        "blend_inspected": blend_path,
        "fps": fps,
        "armature": arm_data,
        "skeleton_classification": skel_class,
        "active_mesh_count": len(mesh_reports),
        "total_active_tris": total_tris,
        "total_active_verts": total_verts,
        "optimization_budget": opt_budget,
        "vfx_hidden_objects": vfx_objects,
        "meshes": mesh_reports,
        "defect_totals": agg_defects,
        "actions": actions_meta,
        "animations_audit": anim_audit,
        "flight_transfer_test": flight_test,
    }


def main() -> None:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []

    out_path = Path(argv[0]) if len(argv) >= 1 else (PIPE_DIR / "manifest.json")
    only_variants = set(argv[1].split(",")) if len(argv) >= 2 and argv[1] else None

    disk_inv = build_disk_inventory()
    hoy_path = disk_inv["variants"]["Tierra"]["work_or_flight_blend"]
    tie_orig_path = disk_inv["variants"]["Tierra"]["canonical_original_blend"]
    osc_orig_path = disk_inv["variants"]["Oscuro"]["canonical_original_blend"]

    ref_pack = build_reference_pack(hoy_path, tie_orig_path, osc_orig_path)

    variants_manifest = {}
    for var in VARIANTS_ORDER:
        if only_variants and var not in only_variants:
            continue
        v_disk = disk_inv["variants"][var]
        blend_target = tie_orig_path if var == "Tierra" else (osc_orig_path if var == "Oscuro" else v_disk["canonical_original_blend"])
        print(f"[V045 AUDIT] Inspecting {var}: {blend_target}", flush=True)
        v_blender = inspect_single_variant(var, blend_target, ref_pack, hoy_path)

        # If Tierra or Oscuro also has a work file, record lightweight work summary without overwriting canonical
        work_summary = None
        if var == "Oscuro" and v_disk["work_or_flight_blend"] and v_disk["work_or_flight_blend"] != blend_target:
            w_rep = inspect_single_variant("Oscuro_Work", v_disk["work_or_flight_blend"], ref_pack, hoy_path)
            work_summary = {
                "work_blend": v_disk["work_or_flight_blend"],
                "total_active_tris": w_rep["total_active_tris"],
                "defect_totals": w_rep["defect_totals"],
                "flight_compatible": w_rep["flight_transfer_test"]["compatible"],
            }

        variants_manifest[var] = {
            "disk": v_disk,
            "blender_original": v_blender,
            "blender_work_verified": work_summary,
        }

    manifest = {
        "schema_version": "V045_AUDIT_1.0",
        "dragons_root": disk_inv["dragons_root"],
        "unmapped_entries": disk_inv["unmapped_entries"],
        "obsolete_repo_references": disk_inv["obsolete_repo_references"],
        "tierra_flight_reference": {
            "hoy_blend": hoy_path,
            "action_name": FLIGHT_ACTION_NAME,
            "frames": 80,
            "fps": 24,
            "roblox_asset_id": "rbxassetid://96071143174783",
            "tierra_hoy_bones": ref_pack["tierra_hoy_arm"]["bone_count"],
        },
        "variants": variants_manifest,
    }

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[V045 AUDIT] Wrote manifest: {out_path}", flush=True)


if __name__ == "__main__":
    main()

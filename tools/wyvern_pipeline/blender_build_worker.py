"""Modular Blender batch build worker for Wyvern V046.

Processes authorized variants (Fuego, Bosque, Rayo, Viento, Hielo, Luz)
non-destructively from their original .blend files, producing:
  - Gran_Wyvern_<Variant>_Roblox_Work.blend
  - Gran_Wyvern_<Variant>_Roblox.fbx (rig + repaired/optimized meshes)
  - textures_roblox/ (1024px max maps, preserving emission & alpha)
  - roblox_clips/Wyvern<Variant>_{FlightLoop,Idle1,Idle2,Run}.fbx
  - Updates manifest.json['variants'][var]['blender_work_verified']
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

import bpy
import bmesh
from mathutils import Quaternion, Vector

PIPE_DIR = Path(__file__).resolve().parent
if str(PIPE_DIR) not in sys.path:
    sys.path.insert(0, str(PIPE_DIR))

from blender_batch_worker import (
    FLIGHT_ACTION_NAME,
    audit_mesh_topology_and_weights,
    build_reference_pack,
    build_semantic_bone_map,
    collect_armature_data,
    compute_mesh_edge_stretch,
    find_armature,
    find_bone_by_candidates,
    is_vfx_or_hidden_mesh,
    vlen,
)

CLIP_RANGES: dict[str, dict[str, tuple[int, int]]] = {
    "Fuego": {"Idle1": (1, 101), "Idle2": (339, 439), "Run": (1110, 1127)},
    "Hielo": {"Idle1": (1, 101), "Idle2": (339, 439), "Run": (1110, 1127)},
    "Viento": {"Idle1": (1, 101), "Idle2": (378, 478), "Run": (1066, 1092)},
    "Bosque": {"Idle1": (1, 101), "Idle2": (338, 438), "Run": (1109, 1125)},
    "Rayo": {"Idle1": (1, 101), "Idle2": (338, 438), "Run": (1109, 1125)},
    "Luz": {"Idle1": (1, 101), "Idle2": (338, 438), "Run": (1109, 1125)},
}

TARGET_TRIS = 14000
MAX_TEX_DIM = 1024


def load_full_flight_frames(hoy_blend_path: str) -> dict[int, dict[str, Any]]:
    """Sample world matrices of all Tierra bones across frames 1..80 once."""
    bpy.ops.wm.open_mainfile(filepath=hoy_blend_path)
    arm = find_armature()
    act = bpy.data.actions.get(FLIGHT_ACTION_NAME)
    if not arm or not act:
        raise RuntimeError(f"Missing Tierra flight action {FLIGHT_ACTION_NAME} in {hoy_blend_path}")
    if not arm.animation_data:
        arm.animation_data_create()
    arm.animation_data.action = act
    arm.data.pose_position = "POSE"
    frames_data: dict[int, dict[str, Any]] = {}
    for f in range(1, 81):
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        frames_data[f] = {pb.name: (arm.matrix_world @ pb.matrix).copy() for pb in arm.pose.bones}
    return frames_data


def transfer_full_flight_action(
    arm: bpy.types.Object,
    master_act: bpy.types.Action,
    ref_pack: dict[str, Any],
    full_tierra_flight: dict[int, dict[str, Any]],
    semantic_to_tie: dict[str, str],
    new_name: str,
) -> tuple[bpy.types.Action, int, list[str]]:
    """Bake 80-frame Prueba B compensated FlightLoop onto arm, stripping object curves."""
    if not arm.animation_data:
        arm.animation_data_create()
    arm.animation_data.action = master_act
    arm.data.pose_position = "POSE"
    bpy.context.scene.frame_set(2)
    bpy.context.view_layer.update()
    W_var_ref2 = {pb.name: (arm.matrix_world @ pb.matrix).copy() for pb in arm.pose.bones}

    arm.animation_data.action = None
    arm.location = (0, 0, 0)
    arm.rotation_euler = (0, 0, 0)
    arm.scale = (1, 1, 1)
    for pb in arm.pose.bones:
        pb.location = Vector((0, 0, 0))
        pb.rotation_quaternion = Quaternion((1, 0, 0, 0))
        pb.scale = Vector((1, 1, 1))
    bpy.context.view_layer.update()

    W_t_ref2 = ref_pack["W_tierra_ref2"]
    C_map = {}
    unmapped = []
    for pb in arm.pose.bones:
        bo = pb.name
        bt = semantic_to_tie.get(bo)
        if bt and bt in W_t_ref2 and bt in full_tierra_flight[1] and bo in W_var_ref2:
            C_map[bo] = (bt, W_t_ref2[bt].inverted() @ W_var_ref2[bo])
        else:
            unmapped.append(bo)

    act_out = bpy.data.actions.new(name=new_name)
    act_out.use_fake_user = True
    arm.animation_data.action = act_out
    arm_wmat_inv = arm.matrix_world.inverted()
    root_b = find_bone_by_candidates(arm, ["Cadera_01"])

    for f in range(1, 81):
        W_var_arm = {}
        for pb in arm.pose.bones:
            bo = pb.name
            if bo in C_map:
                bt, C = C_map[bo]
                W_var_arm[bo] = arm_wmat_inv @ (full_tierra_flight[f][bt] @ C)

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

        if root_b:
            process_bone(root_b)

    for fc in act_out.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.update()

    return act_out, len(C_map), unmapped


def extract_clip_action(
    arm: bpy.types.Object,
    master_action: bpy.types.Action,
    clip_name: str,
    f_start: int,
    f_end: int,
    strip_planar_root: bool = False,
) -> bpy.types.Action:
    """Bake a sub-range of master_action into a 1-based local cyclic Action."""
    if not arm.animation_data:
        arm.animation_data_create()
    arm.animation_data.action = master_action
    arm.data.pose_position = "POSE"

    new_act = bpy.data.actions.new(name=clip_name)
    new_act.use_fake_user = True
    n_frames = f_end - f_start + 1

    deps = bpy.context.evaluated_depsgraph_get()
    root_pb = arm.pose.bones.get("Cadera_01")
    root_x0 = root_y0 = 0.0
    if strip_planar_root and root_pb:
        bpy.context.scene.frame_set(f_start)
        deps.update()
        root_x0 = root_pb.location.x
        root_y0 = root_pb.location.y

    bone_names = [pb.name for pb in arm.pose.bones]
    samples: list[dict[str, tuple[Vector, Quaternion, Vector]]] = []
    for f in range(f_start, f_end + 1):
        bpy.context.scene.frame_set(f)
        deps.update()
        frame_data: dict[str, tuple[Vector, Quaternion, Vector]] = {}
        for bn in bone_names:
            pb = arm.pose.bones[bn]
            loc = pb.location.copy()
            if strip_planar_root and bn == "Cadera_01":
                loc.x = root_x0
                loc.y = root_y0
            rot = pb.rotation_quaternion.copy() if pb.rotation_mode == "QUATERNION" else pb.rotation_euler.to_quaternion()
            frame_data[bn] = (loc, rot, pb.scale.copy())
        samples.append(frame_data)

    for bn in bone_names:
        pb = arm.pose.bones[bn]
        pb.rotation_mode = "QUATERNION"
        dp_loc = f'pose.bones["{bn}"].location'
        dp_rot = f'pose.bones["{bn}"].rotation_quaternion'
        dp_scl = f'pose.bones["{bn}"].scale'
        fcs_loc = [new_act.fcurves.new(dp_loc, index=i) for i in range(3)]
        fcs_rot = [new_act.fcurves.new(dp_rot, index=i) for i in range(4)]
        fcs_scl = [new_act.fcurves.new(dp_scl, index=i) for i in range(3)]
        for idx in range(n_frames):
            kf_frame = float(idx + 1)
            loc, rot, scl = samples[idx][bn]
            for i in range(3):
                fcs_loc[i].keyframe_points.insert(kf_frame, loc[i], options={"FAST"})
                fcs_scl[i].keyframe_points.insert(kf_frame, scl[i], options={"FAST"})
            for i in range(4):
                fcs_rot[i].keyframe_points.insert(kf_frame, rot[i], options={"FAST"})

    for fc in new_act.fcurves:
        fc.update()
    return new_act


def get_mesh_components(bm: bmesh.types.BMesh) -> list[list[bmesh.types.BMFace]]:
    visited: set[int] = set()
    comps: list[list[bmesh.types.BMFace]] = []
    for f in bm.faces:
        if f.index in visited:
            continue
        stack = [f]
        comp: list[bmesh.types.BMFace] = []
        visited.add(f.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.edges:
                for nf in e.link_faces:
                    if nf.index not in visited:
                        visited.add(nf.index)
                        stack.append(nf)
        comps.append(comp)
    comps.sort(key=lambda c: -len(c))
    return comps


def repair_mesh_geometry(obj: bpy.types.Object) -> dict[str, int]:
    """Surgical bmesh repair in REST pose: removes zero-area, loose 1-face shards,
    and collapsed zero-volume 2-4 face shells without opening main-shell holes."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.faces.ensure_lookup_table()
    bm.edges.ensure_lookup_table()

    zero_faces = [f for f in bm.faces if f.calc_area() < 1e-10]
    if zero_faces:
        bmesh.ops.delete(bm, geom=zero_faces, context="FACES")

    bm.faces.ensure_lookup_table()
    comps = get_mesh_components(bm)
    bad_faces: list[bmesh.types.BMFace] = []
    for comp in comps[1:]:
        if len(comp) == 1:
            bad_faces.extend(comp)
        elif 2 <= len(comp) <= 4:
            vol = sum(
                f.verts[0].co.dot(f.verts[1].co.cross(f.verts[2].co)) / 6.0
                for f in comp
                if len(f.verts) >= 3
            )
            if abs(vol) < 1e-4:
                bad_faces.extend(comp)
    if bad_faces:
        bmesh.ops.delete(bm, geom=list(set(bad_faces)), context="FACES")

    orph = [v for v in bm.verts if not v.link_faces]
    if orph:
        bmesh.ops.delete(bm, geom=orph, context="VERTS")
    bmesh.ops.triangulate(bm, faces=bm.faces)

    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()

    if obj.vertex_groups:
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
        bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)

    return {"final_tris": len(obj.data.polygons)}


def is_protected_detail_mesh(name: str) -> bool:
    low = name.lower()
    return any(k in low for k in ("ojo", "cuerno", "pluma", "pelo"))


def optimize_meshes_selectively(
    active_meshes: list[bpy.types.Object],
    orig_norm_copies: dict[str, bpy.types.Object],
    target_tris: int = TARGET_TRIS,
) -> dict[str, Any]:
    total_before = sum(len(o.data.polygons) for o in active_meshes)
    protected_tris = sum(
        len(o.data.polygons) for o in active_meshes if is_protected_detail_mesh(o.name)
    )
    deformable = [o for o in active_meshes if not is_protected_detail_mesh(o.name)]
    deformable_tris = sum(len(o.data.polygons) for o in deformable)

    ratio = 1.0
    if total_before > target_tris and deformable_tris > 0:
        desired_def_tris = max(4000, target_tris - protected_tris)
        ratio = max(0.45, min(1.0, desired_def_tris / float(deformable_tris)))

    per_mesh = {}
    for obj in active_meshes:
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj

        if not is_protected_detail_mesh(obj.name) and ratio < 0.995:
            mod = obj.modifiers.new(name="V046_Decimate", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = ratio
            mod.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=mod.name)

        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.to_mesh(obj.data)
        bm.free()

        if obj.vertex_groups:
            bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
            bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)

        src = orig_norm_copies.get(obj.name)
        if src is not None:
            dt = obj.modifiers.new(name="V046_NormTransfer", type="DATA_TRANSFER")
            dt.object = src
            dt.use_loop_data = True
            dt.data_types_loops = {"CUSTOM_NORMAL"}
            dt.loop_mapping = "POLYINTERP_NEAREST"
            while obj.modifiers[0] != dt:
                bpy.ops.object.modifier_move_up(modifier=dt.name)
            bpy.ops.object.modifier_apply(modifier=dt.name)

        per_mesh[obj.name] = len(obj.data.polygons)

    for src in orig_norm_copies.values():
        bpy.data.objects.remove(src, do_unlink=True)

    return {
        "total_before": total_before,
        "total_after": sum(per_mesh.values()),
        "decimate_ratio_applied": round(ratio, 4),
        "per_mesh_tris": per_mesh,
    }


def prepare_textures_and_materials(
    active_meshes: list[bpy.types.Object],
    tex_out_dir: Path,
) -> list[dict[str, Any]]:
    tex_out_dir.mkdir(parents=True, exist_ok=True)
    saved_images: dict[str, dict[str, Any]] = {}

    for obj in active_meshes:
        keep_alpha = any(k in obj.name.lower() for k in ("pluma", "pelo"))
        for mat in obj.data.materials:
            if not mat:
                continue
            if not keep_alpha and hasattr(mat, "blend_method"):
                mat.blend_method = "OPAQUE"
            if mat.use_nodes and mat.node_tree:
                for node in mat.node_tree.nodes:
                    if node.type == "TEX_IMAGE" and node.image:
                        img = node.image
                        if img.name in saved_images:
                            continue
                        w, h = int(img.size[0]), int(img.size[1])
                        if w == 0 or h == 0:
                            continue
                        out_name = Path(img.filepath_raw).name if img.filepath_raw else f"{img.name}.png"
                        if not out_name.lower().endswith((".png", ".jpg", ".jpeg")):
                            out_name = f"{Path(out_name).stem}.png"
                        out_path = tex_out_dir / out_name

                        dup = img.copy()
                        new_w, new_h = w, h
                        if max(w, h) > MAX_TEX_DIM:
                            scale = MAX_TEX_DIM / float(max(w, h))
                            new_w = max(1, int(round(w * scale)))
                            new_h = max(1, int(round(h * scale)))
                            dup.scale(new_w, new_h)
                        dup.filepath_raw = str(out_path)
                        dup.file_format = "PNG"
                        dup.save()
                        bpy.data.images.remove(dup)

                        saved_images[img.name] = {
                            "file": str(out_path),
                            "name": out_name,
                            "orig_size": [w, h],
                            "final_size": [new_w, new_h],
                        }

    return list(saved_images.values())


def export_fbx_clean(
    filepath: Path,
    arm: bpy.types.Object,
    meshes: list[bpy.types.Object],
    action: bpy.types.Action | None = None,
) -> None:
    filepath.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    if action is None:
        for m in meshes:
            m.select_set(True)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.export_scene.fbx(
            filepath=str(filepath),
            use_selection=True,
            object_types={"ARMATURE", "MESH"},
            use_mesh_modifiers=True,
            mesh_smooth_type="FACE",
            add_leaf_bones=False,
            use_armature_deform_only=True,
            bake_anim=False,
            path_mode="COPY",
            embed_textures=True,
        )
    else:
        if not arm.animation_data:
            arm.animation_data_create()
        arm.animation_data.action = action
        f0, f1 = int(round(action.frame_range[0])), int(round(action.frame_range[1]))
        bpy.context.scene.frame_start = f0
        bpy.context.scene.frame_end = f1
        bpy.context.view_layer.objects.active = arm
        bpy.ops.export_scene.fbx(
            filepath=str(filepath),
            use_selection=True,
            object_types={"ARMATURE"},
            add_leaf_bones=False,
            use_armature_deform_only=True,
            bake_anim=True,
            bake_anim_use_all_actions=False,
            bake_anim_use_nla_strips=False,
            bake_anim_force_startend_keying=True,
            bake_anim_simplify_factor=0.0,
        )


def build_variant(
    variant: str,
    manifest: dict[str, Any],
    ref_pack: dict[str, Any],
    full_tierra_flight: dict[int, dict[str, Any]],
) -> dict[str, Any]:
    entry = manifest["variants"][variant]
    orig_blend = Path(entry["disk"]["canonical_original_blend"])
    var_dir = orig_blend.parent
    work_blend = var_dir / f"Gran_Wyvern_{variant}_Roblox_Work.blend"
    fbx_path = var_dir / f"Gran_Wyvern_{variant}_Roblox.fbx"
    tex_dir = var_dir / "textures_roblox"
    clips_dir = var_dir / "roblox_clips"

    print(f"[V046 BUILD] Opening {variant}: {orig_blend}", flush=True)
    bpy.ops.wm.open_mainfile(filepath=str(orig_blend))
    bpy.context.scene.render.fps = 24

    arm = find_armature()
    if not arm or not arm.animation_data or not arm.animation_data.action:
        raise RuntimeError(f"{variant}: missing Armature or master action")
    master_action = arm.animation_data.action
    master_action.use_fake_user = True

    active_meshes = []
    vfx_objs = []
    for obj in list(bpy.data.objects):
        if obj.type == "MESH":
            if is_vfx_or_hidden_mesh(obj, arm):
                vfx_objs.append(obj)
            else:
                active_meshes.append(obj)
    removed_vfx = [o.name for o in vfx_objs]
    for o in vfx_objs:
        bpy.data.objects.remove(o, do_unlink=True)

    # Semantic bone mapping to Tierra
    arm_data = collect_armature_data(arm)
    semantic_to_tie, _, _ = build_semantic_bone_map(
        arm_data["bones"], ref_pack["tierra_orig_arm"]["bones"]
    )

    # Stage 3: Full 80-frame Prueba B compensated FlightLoop
    flight_act, mapped_bones, unmapped_bones = transfer_full_flight_action(
        arm,
        master_action,
        ref_pack,
        full_tierra_flight,
        semantic_to_tie,
        new_name=f"Wyvern{variant}_FlightLoop",
    )

    # Stage 4: Extract Idle1, Idle2, Run from Take 001
    ranges = CLIP_RANGES[variant]
    idle1_act = extract_clip_action(arm, master_action, f"Wyvern{variant}_Idle1", *ranges["Idle1"], strip_planar_root=False)
    idle2_act = extract_clip_action(arm, master_action, f"Wyvern{variant}_Idle2", *ranges["Idle2"], strip_planar_root=False)
    run_act = extract_clip_action(arm, master_action, f"Wyvern{variant}_Run", *ranges["Run"], strip_planar_root=True)

    # Stage 5: REST pose surgical geometry repair
    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()

    orig_norm_copies: dict[str, bpy.types.Object] = {}
    for m in active_meshes:
        dup = m.copy()
        dup.data = m.data.copy()
        dup.name = f"_ORIG_NORM_{m.name}"
        dup.modifiers.clear()
        bpy.context.scene.collection.objects.link(dup)
        orig_norm_copies[m.name] = dup

    for m in active_meshes:
        repair_mesh_geometry(m)

    # Stage 6: Selective optimization + REST custom normal transfer
    opt_info = optimize_meshes_selectively(active_meshes, orig_norm_copies, TARGET_TRIS)

    # Stage 7: Materials & 1024px textures
    tex_info = prepare_textures_and_materials(active_meshes, tex_dir)

    # Stage 8: Switch back to POSE, validate topology & flight deformation
    arm.data.pose_position = "POSE"
    bpy.context.view_layer.update()

    post_defects = [audit_mesh_topology_and_weights(m, arm) for m in active_meshes]

    arm.animation_data.action = flight_act
    stretch = compute_mesh_edge_stretch(arm, active_meshes, [1, 20, 40])

    # Verify loop step f80 -> f1
    bpy.context.scene.frame_set(1)
    bpy.context.view_layer.update()
    p1 = {
        k: (arm.matrix_world @ arm.pose.bones[bn].matrix).to_translation().copy()
        for k, bn in (("cad", "Cadera_01"), ("head", "Cabeza_028"), ("rw_tip", "Ala_Der_4_4_051"))
        if bn in arm.pose.bones
    }
    bpy.context.scene.frame_set(80)
    bpy.context.view_layer.update()
    p80 = {
        k: (arm.matrix_world @ arm.pose.bones[bn].matrix).to_translation().copy()
        for k, bn in (("cad", "Cadera_01"), ("head", "Cabeza_028"), ("rw_tip", "Ala_Der_4_4_051"))
        if bn in arm.pose.bones
    }
    loop_step_m = {k: round(vlen(p1[k], p80[k]), 4) for k in p1 if k in p80}

    # Stage 9: Save work blend + export FBX rig & 4 clip FBXs
    bpy.ops.wm.save_as_mainfile(filepath=str(work_blend))
    export_fbx_clean(fbx_path, arm, active_meshes, action=None)
    clip_exports = {}
    for clip_key, act in (
        ("FlightLoop", flight_act),
        ("Idle1", idle1_act),
        ("Idle2", idle2_act),
        ("Run", run_act),
    ):
        clip_fbx = clips_dir / f"Wyvern{variant}_{clip_key}.fbx"
        export_fbx_clean(clip_fbx, arm, active_meshes, action=act)
        clip_exports[clip_key] = {
            "fbx": str(clip_fbx),
            "frames": int(round(act.frame_range[1] - act.frame_range[0] + 1)),
        }

    return {
        "variant": variant,
        "ok": True,
        "work_blend": str(work_blend),
        "fbx": str(fbx_path),
        "fbx_bytes": fbx_path.stat().st_size if fbx_path.exists() else 0,
        "removed_vfx": removed_vfx,
        "bone_count": len(arm.data.bones),
        "mapped_flight_bones": mapped_bones,
        "unmapped_flight_bones": unmapped_bones,
        "optimization": opt_info,
        "textures_prepared": tex_info,
        "post_defects_per_mesh": post_defects,
        "flight_loop_step_f80_to_f1_m": loop_step_m,
        "stretch": stretch,
        "clips": clip_exports,
    }


def main() -> int:
    argv = sys.argv
    if "--" not in argv:
        print("Usage: blender -b -P blender_build_worker.py -- <manifest.json> <Var1,Var2,...>")
        return 2
    args = argv[argv.index("--") + 1 :]
    manifest_path = Path(args[0])
    targets = [v.strip() for v in args[1].split(",") if v.strip()]

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    hoy_path = manifest["tierra_flight_reference"]["hoy_blend"]
    tie_orig = manifest["variants"]["Tierra"]["disk"]["canonical_original_blend"]
    osc_orig = manifest["variants"]["Oscuro"]["disk"]["canonical_original_blend"]

    ref_pack = build_reference_pack(hoy_path, tie_orig, osc_orig)
    full_tierra_flight = load_full_flight_frames(hoy_path)

    results = {}
    for var in targets:
        if var in ("Tierra", "Oscuro", "Agua"):
            print(f"[V046 BUILD] Skipping protected/excluded variant: {var}", flush=True)
            continue
        try:
            res = build_variant(var, manifest, ref_pack, full_tierra_flight)
            manifest["variants"][var]["blender_work_verified"] = res
            results[var] = {"ok": True, "tris": res["optimization"]["total_after"], "fbx": res["fbx"]}
            print(f"[V046 BUILD] OK {var}: {res['optimization']['total_before']} -> {res['optimization']['total_after']} tris", flush=True)
        except Exception as exc:
            import traceback
            traceback.print_exc()
            results[var] = {"ok": False, "error": str(exc)}
            manifest["variants"][var]["blender_work_verified"] = {"variant": var, "ok": False, "error": str(exc)}
            print(f"[V046 BUILD] FAIL {var}: {exc}", flush=True)

    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print("[V046 BUILD SUMMARY]", json.dumps(results, ensure_ascii=False), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

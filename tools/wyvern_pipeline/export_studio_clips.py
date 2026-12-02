"""Export ultra-compact, keyframe-reduced Roblox-space animation payloads from _Roblox_Work.blend.

Uses S_xz conjugation (Ry(180)):
  - Cadera_01: (-lx, ly, -lz), (-qx, qy, -qz, qw)
  - Child bone: (0, 0, 0), (-qx, qy, -qz, qw)
  - Keeps kf[0] and kf[-1] full for animated bones, and drops intermediate bone poses within 0.004 rad (~0.23 deg) of previous emitted pose.
  - Adds exact closing wrap keyframe on FlightLoop (including Rayo) so Roblox Loop=true has 0.0000 seam jump.
"""

from __future__ import annotations

import json
import math
from pathlib import Path
import bpy
from mathutils import Quaternion

VARIANTS = ["Fuego", "Bosque", "Rayo", "Viento", "Hielo", "Luz"]
DRAGONS_ROOT = Path(r"E:\Games\Dragons proyects")
OUT_DIR = Path(r"e:\Games\clone\roblox-openworld-codex\tools\wyvern_pipeline\studio_clips")


def to_roblox_pose(pb: bpy.types.PoseBone, is_root: bool) -> list[float]:
    loc, rot, _ = pb.matrix_basis.decompose()
    qx, qy, qz, qw = -rot.x, rot.y, -rot.z, rot.w
    if qw < 0.0:
        qx, qy, qz, qw = -qx, -qy, -qz, -qw
    if is_root:
        return [round(-loc.x, 4), round(loc.y, 4), round(-loc.z, 4), round(qx, 4), round(qy, 4), round(qz, 4), round(qw, 4)]
    return [0.0, 0.0, 0.0, round(qx, 4), round(qy, 4), round(qz, 4), round(qw, 4)]


def quat_dot(a: list[float], b: list[float]) -> float:
    return abs(a[3] * b[3] + a[4] * b[4] + a[5] * b[5] + a[6] * b[6])


def sample_frames_list(f_start: int, f_end: int, step: int) -> list[int]:
    frames = list(range(f_start, f_end, step))
    if not frames or frames[-1] != f_end:
        frames.append(f_end)
    return frames


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for var in VARIANTS:
        blend = DRAGONS_ROOT / f"Gran_Wyvern_{var}" / f"Gran_Wyvern_{var}_Roblox_Work.blend"
        bpy.ops.wm.open_mainfile(filepath=str(blend))
        arm = [o for o in bpy.data.objects if o.type == "ARMATURE"][0]
        if not arm.animation_data:
            arm.animation_data_create()
        arm.data.pose_position = "POSE"
        deps = bpy.context.evaluated_depsgraph_get()

        parent_map = {b.name: (b.parent.name if b.parent else "RootPart") for b in arm.data.bones}
        bone_names = [pb.name for pb in arm.pose.bones]

        clips_spec = [
            ("FlightLoop", f"Wyvern{var}_FlightLoop", 2, True, "Movement"),
            ("Idle1", f"Wyvern{var}_Idle1", 4, True, "Idle"),
            ("Idle2", f"Wyvern{var}_Idle2", 3, False, "Action"),
            ("Run", f"Wyvern{var}_Run", 1, True, "Movement"),
        ]

        var_payload = {"variant": var, "parent_map": parent_map, "clips": {}}
        for clip_key, act_name, step, looped, prio in clips_spec:
            act = bpy.data.actions.get(act_name)
            arm.animation_data.action = act
            f0 = int(round(act.frame_range[0]))
            f1 = int(round(act.frame_range[1]))
            frames = sample_frames_list(f0, f1, step)

            # Sample all frames cleanly
            raw = []
            for f in frames:
                bpy.context.scene.frame_set(f)
                deps.update()
                raw.append({bn: to_roblox_pose(arm.pose.bones[bn], bn == "Cadera_01") for bn in bone_names})

            # Keep only bones that are non-identity OR move across the clip
            active_bones = []
            for bn in bone_names:
                has_motion = any(
                    bn == "Cadera_01" or abs(fr[bn][3]) > 2e-4 or abs(fr[bn][4]) > 2e-4 or abs(fr[bn][5]) > 2e-4
                    for fr in raw
                )
                if has_motion:
                    active_bones.append(bn)

            # Build compact string-packed keyframes: "bn:x,y,z,qx,qy,qz,qw;..." (keeps kf0 & kfLast full; skips bones within 0.002 rad of last emitted)
            last_emitted: dict[str, list[float]] = {}
            kfs = []
            for idx, f in enumerate(frames):
                is_edge = (idx == 0 or idx == len(frames) - 1)
                packed_bones = []
                for bn in active_bones:
                    v = raw[idx][bn]
                    prev = last_emitted.get(bn)
                    keep = is_edge or (prev is None)
                    if not keep and prev is not None:
                        if bn == "Cadera_01":
                            pos_d = max(abs(v[0] - prev[0]), abs(v[1] - prev[1]), abs(v[2] - prev[2]))
                            keep = pos_d > 0.005 or quat_dot(v, prev) < 0.999985
                        else:
                            keep = quat_dot(v, prev) < 0.999985  # ~0.6 deg threshold
                    if keep:
                        last_emitted[bn] = v
                        if bn == "Cadera_01":
                            packed_bones.append(f"{bn}:{v[0]},{v[1]},{v[2]},{v[3]},{v[4]},{v[5]},{v[6]}")
                        else:
                            packed_bones.append(f"{bn}:0,0,0,{v[3]},{v[4]},{v[5]},{v[6]}")
                kfs.append([round((f - f0) / 24.0, 4), ";".join(packed_bones)])

            # Append exact loop wrap frame on FlightLoop for seamless closure (especially Rayo!)
            if clip_key == "FlightLoop" and len(kfs) >= 2:
                wrap_t = round((f1 - f0 + 1) / 24.0, 4)
                kfs.append([wrap_t, kfs[0][1]])

            var_payload["clips"][clip_key] = {
                "name": act_name,
                "loop": looped,
                "priority": prio,
                "kfs": kfs,
            }

        out_file = OUT_DIR / f"{var}_clips.json"
        out_file.write_text(json.dumps(var_payload, separators=(",", ":")), encoding="utf-8")
        print(f"[PACKED] {var}: {out_file.name} ({out_file.stat().st_size // 1024} KB)", flush=True)


main()

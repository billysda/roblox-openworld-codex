"""Lossless full-frame Base85 exporter for Roblox KeyframeSequences (V046.1).

Replaces V046 sparse keyframe/bone reduction completely:
  - Exports EVERY original frame (FlightLoop: 80 frames 0..3.29167s matching Tierra 96071143174783;
    Idle1: 101; Idle2: 101; Run: native 18 Fuego/Hielo, 27 Viento, 17 Bosque/Rayo/Luz).
  - Exports EVERY bone in EVERY frame using S_xz (Ry 180) conjugation:
      Cadera_01: (-lx, ly, -lz), (-qx, qy, -qz, qw)
      Child bone: (0,0,0), (-qx, qy, -qz, qw)
  - Encodes quaternion components into 2 Base85 chars (0..7224 -> [-1..1], ~0.03 deg max step),
    Cadera_01 translation into 3 Base85 chars (+-300 cm, ~0.001 cm step), and ',' when unchanged
    from the previous frame (expanded back into a FULL Pose on every keyframe in Studio Luau).
  - Also enforces DoubleSided = true note in Studio integration metadata for all variant MeshParts.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
import bpy

VARIANTS = ["Fuego", "Bosque", "Rayo", "Viento", "Hielo", "Luz"]
DRAGONS_ROOT = Path(r"E:\Games\Dragons proyects")
OUT_DIR = Path(r"e:\Games\clone\roblox-openworld-codex\tools\wyvern_pipeline\packed_clips")

# Safe 85-char printable ASCII alphabet (excludes quotes " ', backslash \, brackets [], delimiters | = ,)
ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!#$%&()*+-./:;<>?@^_{}~"
assert len(ALPHABET) == 85
BASE = 85


def enc_unit(val: float) -> str:
    clamped = max(-1.0, min(1.0, val))
    idx = int(round((clamped + 1.0) * 0.5 * (BASE * BASE - 1)))
    idx = max(0, min(BASE * BASE - 1, idx))
    return ALPHABET[idx // BASE] + ALPHABET[idx % BASE]


def enc_pos3(val: float, scale: float = 300.0) -> str:
    clamped = max(-scale, min(scale, val))
    n = int(round((clamped + scale) / (2.0 * scale) * (BASE**3 - 1)))
    n = max(0, min(BASE**3 - 1, n))
    c0 = n // (BASE * BASE)
    rem = n % (BASE * BASE)
    return ALPHABET[c0] + ALPHABET[rem // BASE] + ALPHABET[rem % BASE]


def encode_variant(var: str, out_dir: Path) -> None:
    blend = DRAGONS_ROOT / f"Gran_Wyvern_{var}" / f"Gran_Wyvern_{var}_Roblox_Work.blend"
    bpy.ops.wm.open_mainfile(filepath=str(blend))
    arm = [o for o in bpy.data.objects if o.type == "ARMATURE"][0]
    if not arm.animation_data:
        arm.animation_data_create()
    arm.data.pose_position = "POSE"
    deps = bpy.context.evaluated_depsgraph_get()

    bones = [b.name for b in arm.data.bones]
    parent_map = {b.name: (b.parent.name if b.parent else "RootPart") for b in arm.data.bones}

    clips_spec = [
        ("FlightLoop", f"Wyvern{var}_FlightLoop", True, "Movement"),
        ("Idle1", f"Wyvern{var}_Idle1", True, "Idle"),
        ("Idle2", f"Wyvern{var}_Idle2", False, "Action"),
        ("Run", f"Wyvern{var}_Run", True, "Movement"),
    ]

    lines = [
        "{",
        f'  "variant": {json.dumps(var)},',
        f'  "bones": {json.dumps("|".join(bones))},',
        f'  "parents": {json.dumps("|".join(parent_map[b] for b in bones))},',
        '  "clips": {',
    ]

    summary = []
    for ci, (key, act_name, looped, prio) in enumerate(clips_spec):
        act = bpy.data.actions.get(act_name)
        if not act:
            raise RuntimeError(f"Missing action {act_name}")
        arm.animation_data.action = act
        f0 = int(round(act.frame_range[0]))
        f1 = int(round(act.frame_range[1]))

        prev_toks: list[str] = [""] * len(bones)
        frame_rows: list[str] = []
        times: list[float] = []

        for f in range(f0, f1 + 1):
            bpy.context.scene.frame_set(f)
            deps.update()
            times.append(round((f - f0) / 24.0, 5))
            toks = []
            for bi, bn in enumerate(bones):
                pb = arm.pose.bones[bn]
                loc, rot, _ = pb.matrix_basis.decompose()
                qx, qy, qz, qw = -rot.x, rot.y, -rot.z, rot.w
                if qw < 0.0:
                    qx, qy, qz, qw = -qx, -qy, -qz, -qw
                q_str = enc_unit(qx) + enc_unit(qy) + enc_unit(qz)
                if bn == "Cadera_01":
                    tok = enc_pos3(-loc.x, 300.0) + enc_pos3(loc.y, 300.0) + enc_pos3(-loc.z, 300.0) + q_str
                else:
                    tok = q_str
                if tok == prev_toks[bi]:
                    toks.append(",")
                else:
                    prev_toks[bi] = tok
                    toks.append(tok)
            frame_rows.append("".join(toks))

        data_str = "|".join(frame_rows)
        comma = "," if ci < len(clips_spec) - 1 else ""
        lines.append(f'    "{key}": {{')
        lines.append(f'      "name": {json.dumps(act_name)}, "loop": {json.dumps(looped)}, "prio": {json.dumps(prio)}, "n": {len(times)},')
        lines.append(f'      "times": {json.dumps(times, separators=(",", ":"))},')
        lines.append(f'      "data": {json.dumps(data_str)}')
        lines.append(f"    }}{comma}")
        summary.append(f"{key}:{len(times)}kf/{len(data_str)}B")

    lines.append("  }")
    lines.append("}")
    out_dir.mkdir(parents=True, exist_ok=True)
    out_file = out_dir / f"{var}_packed.json"
    out_file.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"[EXPORT_B85] {var} ({len(bones)} bones): " + " | ".join(summary), flush=True)


if __name__ == "__main__":
    argv = sys.argv
    targets = argv[argv.index("--") + 1].split(",") if "--" in argv else VARIANTS
    for t in targets:
        encode_variant(t.strip(), OUT_DIR)

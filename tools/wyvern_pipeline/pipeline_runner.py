"""Modular, cached 10-stage batch pipeline runner for Wyvern variants (V045+).

Usage:
  python tools/wyvern_pipeline/pipeline_runner.py --mode audit --all
  python tools/wyvern_pipeline/pipeline_runner.py --mode dry-run --variant Fuego
  python tools/wyvern_pipeline/pipeline_runner.py --mode build --variant Fuego --execute
"""

from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path
from typing import Any

PIPE_DIR = Path(__file__).resolve().parent
if str(PIPE_DIR) not in sys.path:
    sys.path.insert(0, str(PIPE_DIR))

from paths_and_inventory import VARIANTS_ORDER, build_disk_inventory

BLENDER_EXE = Path(r"C:\Program Files\Blender Foundation\Blender 4.4\blender.exe")
DEFAULT_MANIFEST = PIPE_DIR / "manifest.json"
DEFAULT_CACHE = PIPE_DIR / ".pipeline_cache.json"

PIPELINE_STAGES = [
    "1_load_original",
    "2_validate_skeleton",
    "3_transfer_flight",
    "4_extract_idle_run",
    "5_repair_geometry",
    "6_optimize_selective",
    "7_prepare_materials_textures",
    "8_validate_deformations",
    "9_export_fbx_and_clips",
    "10_generate_dragon_profiles",
]


def file_fingerprint(path: str | None) -> str:
    if not path:
        return "none"
    p = Path(path)
    if not p.exists():
        return "missing"
    st = p.stat()
    raw = f"{p}:{st.st_size}:{int(st.st_mtime)}".encode("utf-8")
    return hashlib.sha256(raw).hexdigest()[:16]


def load_cache(cache_path: Path) -> dict[str, Any]:
    if cache_path.exists():
        try:
            return json.loads(cache_path.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {"variants": {}}


def save_cache(cache_path: Path, data: dict[str, Any]) -> None:
    cache_path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def run_blender_audit(manifest_path: Path, variants: list[str] | None) -> int:
    worker = PIPE_DIR / "blender_batch_worker.py"
    cmd = [
        str(BLENDER_EXE),
        "-b",
        "--factory-startup",
        "-P",
        str(worker),
        "--",
        str(manifest_path),
    ]
    if variants:
        cmd.append(",".join(variants))
    print("[PIPELINE] Running Blender batch audit:", " ".join(cmd), flush=True)
    proc = subprocess.run(cmd, check=False)
    return proc.returncode


def print_compact_table(manifest_path: Path) -> None:
    m = json.loads(manifest_path.read_text(encoding="utf-8"))
    print("\nVariant | Bones | Class | Tris | Texture Max | Flight | Def_MainFold/Crack/Gt4 | OptRatio")
    print("-" * 92)
    for var in VARIANTS_ORDER:
        entry = m["variants"].get(var)
        if not entry:
            continue
        bo = entry["blender_original"]
        arm = bo.get("armature") or {}
        sc = bo.get("skeleton_classification") or {}
        df = bo.get("defect_totals") or {}
        ob = bo.get("optimization_budget") or {}
        fl = bo.get("flight_transfer_test") or {}
        tex_sizes = [t["dimensions"] for t in entry["disk"].get("textures", []) if t.get("dimensions")]
        max_tex = max((max(sz) for sz in tex_sizes), default=0)
        print(
            f"{var:7s} | {arm.get('bone_count', 0):5d} | {sc.get('class', '?'):5s} | "
            f"{bo.get('total_active_tris', 0):6d} | {max_tex:11d} | "
            f"{str(fl.get('compatible')):6s} | "
            f"{df.get('folded_ge120_main', 0)}/{df.get('crack_coincident_main_pairs', 0)}/{df.get('verts_gt_4_influences', 0):5} | "
            f"{ob.get('required_ratio', 1.0):.3f}"
        )


def plan_stages_for_variant(variant: str, manifest_entry: dict[str, Any], cache_entry: dict[str, Any]) -> list[dict[str, Any]]:
    bo = manifest_entry["blender_original"]
    disk = manifest_entry["disk"]
    fp = file_fingerprint(disk.get("canonical_original_blend"))
    sc = (bo.get("skeleton_classification") or {}).get("class")
    ob = bo.get("optimization_budget") or {}
    df = bo.get("defect_totals") or {}

    plan = []
    for st in PIPELINE_STAGES:
        cached_ok = cache_entry.get("fingerprint") == fp and cache_entry.get("completed", {}).get(st) is True
        action = "run"
        note = ""
        if variant in ("Tierra", "Oscuro") and st not in ("1_load_original", "2_validate_skeleton"):
            action = "skip_baseline"
            note = "Ya integrado en V044"
        elif cached_ok:
            action = "cached_skip"
        elif st == "6_optimize_selective" and not ob.get("needed", False):
            action = "skip_within_budget"
            note = f"{ob.get('current_tris')} tris <= 15000"
        elif st == "5_repair_geometry":
            needs_fix = any(
                df.get(k, 0) > 0
                for k in (
                    "degenerate_zero_area",
                    "loose_1face_shards",
                    "collapsed_2to4_shells",
                    "duplicate_faces",
                    "non_manifold_edges",
                    "crack_coincident_main_pairs",
                    "folded_ge120_main",
                    "verts_gt_4_influences",
                    "meshes_missing_custom_normals",
                )
            )
            action = "run" if needs_fix else "skip_clean"
            note = "repair required" if needs_fix else "clean"
        elif st == "3_transfer_flight":
            note = f"class={sc} compensated_matrix"
        plan.append({"stage": st, "action": action, "note": note})
    return plan


def generate_dragon_profile_stub(variant: str, manifest_entry: dict[str, Any]) -> dict[str, Any]:
    bo = manifest_entry["blender_original"]
    arm = bo.get("armature") or {}
    bones = arm.get("bones") or {}
    scale = 0.051186606288

    # Estimate HeadIKEndEffectorOffsetDeg from Cabeza_028 rest axes vs Tierra/Oscuro
    cab = bones.get("Cabeza_028")
    head_y_pitch_deg = None
    est_ik_deg_x = 105.0
    if cab:
        y_ax = cab["axes"]["y"]  # bone head->tail in Blender Z-up
        # In Blender Z-up, -Y is forward; +Z is up -> pitch above horizon
        head_y_pitch_deg = round(math.degrees(math.atan2(y_ax[2], max(1e-6, -y_ax[1]))), 2)
        # Empirically calibrated: Tierra ~27.7 -> 112 deg, Oscuro ~-12 -> 105 deg
        est_ik_deg_x = round(112.0 if abs(head_y_pitch_deg) > 18.0 else 105.0, 1)

    # Resolve real tail bone names matching Cola_1..Cola_7 (variant suffix shifts in Bosque/Viento/Luz/Agua)
    tail_bones = []
    for i in range(1, 8):
        prefix = f"Cola_{i}_"
        found = next((bn for bn in bones if bn.startswith(prefix)), None)
        if found:
            tail_bones.append(found)

    return {
        "VariantId": variant,
        "DisplayName": f"Gran Wyvern {variant}",
        "WyvernModelName": f"GranWyvern{variant}",
        "VisualTemplateName": f"Wyvern{variant}VisualRig",
        "ExpectedRigScale": scale,
        "LocalKeyframeAssets": {
            "Idle1": f"Wyvern{variant}_Idle1",
            "Idle2": f"Wyvern{variant}_Idle2",
            "Run": f"Wyvern{variant}_Run",
            "FlightLoop": f"Wyvern{variant}_FlightLoop",
        },
        "MountParentBoneName": "Cuello_1_025",
        "MountFallbackBoneName": "Pecho_3_024",
        "HeadIKEndEffectorOffsetDeg_est": [est_ik_deg_x, 0.0, 0.0],
        "Cabeza_rest_pitch_deg": head_y_pitch_deg,
        "TailBoneNames": tail_bones or ["Cola_1_076", "Cola_2_077", "Cola_3_078", "Cola_4_079", "Cola_5_080", "Cola_6_081", "Cola_7_082"],
    }


def main() -> int:
    import math as _m
    globals()["math"] = _m

    ap = argparse.ArgumentParser(description="Wyvern V045 modular batch pipeline")
    ap.add_argument("--mode", choices=["audit", "dry-run", "build", "table"], default="dry-run")
    ap.add_argument("--variant", default="")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--manifest", default=str(DEFAULT_MANIFEST))
    ap.add_argument("--cache", default=str(DEFAULT_CACHE))
    ap.add_argument("--execute", action="store_true", help="Required for destructive build stages")
    args = ap.parse_args()

    manifest_path = Path(args.manifest)
    targets = VARIANTS_ORDER if args.all or not args.variant else [args.variant]

    if args.mode == "audit":
        rc = run_blender_audit(manifest_path, None if args.all or not args.variant else targets)
        if rc == 0 and manifest_path.exists():
            print_compact_table(manifest_path)
        return rc

    if not manifest_path.exists():
        print(f"Manifest missing: {manifest_path}. Run --mode audit first.", file=sys.stderr)
        return 2

    if args.mode == "table":
        print_compact_table(manifest_path)
        return 0

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    cache = load_cache(Path(args.cache))

    if args.mode == "dry-run":
        for v in targets:
            entry = manifest["variants"].get(v)
            if not entry:
                continue
            plan = plan_stages_for_variant(v, entry, cache["variants"].get(v, {}))
            stub = generate_dragon_profile_stub(v, entry)
            print(f"\n=== DRY-RUN {v} ===")
            for s in plan:
                print(f"  [{s['action']:18s}] {s['stage']} {('(' + s['note'] + ')') if s['note'] else ''}")
            print("  ProfileStub:", json.dumps(stub))
        return 0

    if args.mode == "build":
        if not args.execute:
            print("Refusing destructive build without --execute.", file=sys.stderr)
            return 3
        build_targets = [
            v for v in targets
            if v not in ("Tierra", "Oscuro", "Agua")
        ]
        if not build_targets:
            print("No build targets after excluding Tierra/Oscuro/Agua.")
            return 0
        worker = PIPE_DIR / "blender_build_worker.py"
        cmd = [
            str(BLENDER_EXE),
            "-b",
            "--factory-startup",
            "-P",
            str(worker),
            "--",
            str(manifest_path),
            ",".join(build_targets),
        ]
        print("[PIPELINE] Running Blender batch build:", " ".join(cmd), flush=True)
        proc = subprocess.run(cmd, check=False)
        if proc.returncode == 0 and manifest_path.exists():
            updated = json.loads(manifest_path.read_text(encoding="utf-8"))
            for v in build_targets:
                bw = updated["variants"].get(v, {}).get("blender_work_verified") or {}
                if bw.get("ok"):
                    fp = file_fingerprint(updated["variants"][v]["disk"].get("canonical_original_blend"))
                    cache["variants"][v] = {
                        "fingerprint": fp,
                        "completed": {st: True for st in PIPELINE_STAGES[:-1]},
                    }
            save_cache(Path(args.cache), cache)
        return proc.returncode

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

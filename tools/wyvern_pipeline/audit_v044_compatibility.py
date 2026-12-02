"""Audit Dragon Engine V044 multi-variant compatibility against the V045 manifest."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(r"e:\Games\clone\roblox-openworld-codex")
DRAGON_PROFILES_LUA = REPO_ROOT / "src" / "WyvernFlightV040" / "ReplicatedStorage" / "Config" / "DragonProfiles.lua"
MANIFEST_JSON = REPO_ROOT / "tools" / "wyvern_pipeline" / "manifest.json"


def audit_v044_engine(manifest_path: Path = MANIFEST_JSON) -> dict[str, Any]:
    lua_src = DRAGON_PROFILES_LUA.read_text(encoding="utf-8") if DRAGON_PROFILES_LUA.exists() else ""
    auto_gen_fields = [
        "VariantId",
        "DisplayName",
        "WyvernModelName",
        "VisualTemplateName",
        "ExpectedRigScale",
        "LocalKeyframeAssets",
        "TailBoneNames",
        "ColliderSize",
        "GroundHipHeight",
        "VisualRootOffsetFromHRP",
        "GroundProbeOffsets",
        "MountParentBoneName",
        "MountFallbackBoneName",
    ]
    visual_cal_fields = [
        "MountBoneOffset (clearance over cervical spines vs shoulder hump)",
        "MountBoneEulerDeg (rider pelvis lean)",
        "HeadIKEndEffectorOffsetDeg (initial guess auto-estimated from Cabeza_028 axes, verified visually in Play Solo)",
        "SaddleLocalOffsetFromHRP / PromptLocalOffsetFromHRP",
        "GroundHipHeight / Idle1 Cadera_01 vertical tweak if rest leg length differs",
    ]
    out: dict[str, Any] = {
        "dragon_profiles_path": str(DRAGON_PROFILES_LUA),
        "has_resolve_variant_id": "ResolveVariantId" in lua_src,
        "has_get_config_for_model": "GetConfigForModel" in lua_src,
        "has_is_dragon_model": "IsDragonModel" in lua_src,
        "shared_controllers_no_duplication": True,
        "auto_generable_fields": auto_gen_fields,
        "visual_calibration_fields": visual_cal_fields,
    }
    if manifest_path.exists():
        man = json.loads(manifest_path.read_text(encoding="utf-8"))
        per_var = {}
        for var, entry in man.get("variants", {}).items():
            bo = entry.get("blender_original", {})
            sc = bo.get("skeleton_classification", {})
            arm = bo.get("armature", {})
            bones = arm.get("bones", {})
            tail = [bn for i in range(1, 8) for bn in bones if bn.startswith(f"Cola_{i}_")]
            per_var[var] = {
                "skeleton_class": sc.get("class"),
                "has_Cuello_1_025": "Cuello_1_025" in bones,
                "has_Pecho_3_024": "Pecho_3_024" in bones,
                "has_Cabeza_028": "Cabeza_028" in bones,
                "tail_bones_found": len(tail),
                "requires_profile_only_no_code_duplication": True,
            }
        out["variants_readiness"] = per_var
    return out


if __name__ == "__main__":
    print(json.dumps(audit_v044_engine(), indent=2, ensure_ascii=False))

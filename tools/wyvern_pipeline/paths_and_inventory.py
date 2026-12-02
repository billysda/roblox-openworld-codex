"""Recursive inventory, metadata/license extraction, and stale-path checker for V045."""

from __future__ import annotations

import json
import os
import re
import struct
from pathlib import Path
from typing import Any

DRAGONS_ROOT = Path(r"E:\Games\Dragons proyects")
REPO_ROOT = Path(r"e:\Games\clone\roblox-openworld-codex")

VARIANTS_ORDER = [
    "Tierra",
    "Oscuro",
    "Fuego",
    "Agua",
    "Bosque",
    "Rayo",
    "Viento",
    "Hielo",
    "Luz",
]

VARIANT_DIRS: dict[str, list[Path]] = {
    "Tierra": [
        DRAGONS_ROOT / "Gran_Wyvern_Tierra_original",
        DRAGONS_ROOT / "gran-wyvern-tierra",
    ],
    "Oscuro": [DRAGONS_ROOT / "Gran_Wyvern_Oscuro"],
    "Fuego": [DRAGONS_ROOT / "Gran_Wyvern_Fuego"],
    "Agua": [DRAGONS_ROOT / "Gran_Wyvern_Agua"],
    "Bosque": [DRAGONS_ROOT / "Gran_Wyvern_Bosque"],
    "Rayo": [DRAGONS_ROOT / "Gran_Wyvern_Rayo"],
    "Viento": [DRAGONS_ROOT / "Gran_Wyvern_Viento"],
    "Hielo": [DRAGONS_ROOT / "Gran_Wyvern_Hielo"],
    "Luz": [DRAGONS_ROOT / "Gran_Wyvern_Luz"],
}


def read_image_dimensions(path: Path) -> list[int] | None:
    """Fast header-only PNG/JPEG/WEBP dimension reader without loading pixels."""
    try:
        with path.open("rb") as f:
            head = f.read(64)
            if len(head) >= 24 and head[:8] == b"\x89PNG\r\n\x1a\n":
                w, h = struct.unpack(">II", head[16:24])
                return [w, h]
            if len(head) >= 2 and head[:2] == b"\xff\xd8":
                f.seek(2)
                while True:
                    marker = f.read(2)
                    if len(marker) < 2:
                        return None
                    while marker[0] != 0xFF:
                        marker = marker[1:] + f.read(1)
                        if len(marker) < 2:
                            return None
                    while marker[1] == 0xFF:
                        marker = b"\xff" + f.read(1)
                    m = marker[1]
                    if m in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        data = f.read(7)
                        if len(data) < 7:
                            return None
                        h, w = struct.unpack(">HH", data[3:7])
                        return [w, h]
                    if m in (0xD8, 0xD9, 0x01) or (0xD0 <= m <= 0xD7):
                        continue
                    seg_len_b = f.read(2)
                    if len(seg_len_b) < 2:
                        return None
                    seg_len = struct.unpack(">H", seg_len_b)[0]
                    if seg_len < 2:
                        return None
                    f.seek(seg_len - 2, os.SEEK_CUR)
    except OSError:
        return None
    return None


def parse_model_info(info_path: Path) -> dict[str, Any]:
    if not info_path.exists():
        return {"present": False}
    try:
        data = json.loads(info_path.read_text(encoding="utf-8", errors="replace"))
    except Exception as exc:
        return {"present": True, "error": str(exc)}
    lic = data.get("license") or {}
    return {
        "present": True,
        "path": str(info_path),
        "name": data.get("name"),
        "uid": data.get("uid"),
        "user": (data.get("user") or {}).get("username"),
        "vertexCount_meta": data.get("vertexCount"),
        "faceCount_meta": data.get("faceCount"),
        "animationCount_meta": data.get("animationCount"),
        "license": {
            "label": lic.get("label"),
            "slug": lic.get("slug"),
            "free": lic.get("free"),
            "isCc": lic.get("isCc"),
            "needsAttribution": lic.get("needsAttribution"),
            "requirements": lic.get("requirements"),
        },
        "isAiRestricted": data.get("isAiRestricted"),
    }


def classify_variant_files(variant: str) -> dict[str, Any]:
    dirs = [d for d in VARIANT_DIRS.get(variant, []) if d.exists()]
    originals_blend: list[str] = []
    work_blends: list[str] = []
    fbxs: list[str] = []
    gltfs: list[str] = []
    textures: list[dict[str, Any]] = []
    metadata_files: list[str] = []
    scripts: list[str] = []
    duplicates_by_size: dict[int, list[str]] = {}
    license_info: dict[str, Any] = {"present": False}

    for root_dir in dirs:
        for dp, _dn, fn in os.walk(root_dir):
            for fname in sorted(fn):
                p = Path(dp) / fname
                low = fname.lower()
                sz = p.stat().st_size
                if low.endswith(".blend"):
                    if "original" in low or (variant != "Tierra" and low == f"gran_wyvern_{variant.lower()}.blend"):
                        originals_blend.append(str(p))
                    else:
                        work_blends.append(str(p))
                elif low.endswith(".blend1"):
                    work_blends.append(str(p))
                elif low.endswith(".fbx"):
                    fbxs.append(str(p))
                elif low.endswith((".gltf", ".glb")):
                    gltfs.append(str(p))
                elif low.endswith((".png", ".jpg", ".jpeg", ".webp", ".tga")):
                    dims = read_image_dimensions(p)
                    textures.append(
                        {
                            "path": str(p),
                            "name": fname,
                            "bytes": sz,
                            "dimensions": dims,
                            "rel": str(p.relative_to(root_dir)),
                        }
                    )
                elif low.endswith(".json"):
                    metadata_files.append(str(p))
                    if low == "model_info.json":
                        license_info = parse_model_info(p)
                elif low.endswith(".py"):
                    scripts.append(str(p))

                if low.endswith((".blend", ".fbx", ".gltf", ".glb", ".png")):
                    duplicates_by_size.setdefault(sz, []).append(str(p))

    exact_size_dups = [paths for paths in duplicates_by_size.values() if len(paths) > 1]

    # Pick canonical original & flight/work reference
    canonical_orig = originals_blend[0] if originals_blend else (work_blends[0] if work_blends else None)
    work_target = None
    if variant == "Tierra":
        hoy = DRAGONS_ROOT / "gran-wyvern-tierra" / "hoy.blend"
        work_target = str(hoy) if hoy.exists() else canonical_orig
    elif variant == "Oscuro":
        w = DRAGONS_ROOT / "Gran_Wyvern_Oscuro" / "Gran_Wyvern_Oscuro_Roblox_Work.blend"
        work_target = str(w) if w.exists() else canonical_orig

    return {
        "variant": variant,
        "dirs": [str(d) for d in dirs],
        "canonical_original_blend": canonical_orig,
        "work_or_flight_blend": work_target,
        "originals_blend": originals_blend,
        "work_and_backup_blends": work_blends,
        "fbx_count": len(fbxs),
        "fbx_files": fbxs,
        "gltf_glb_files": gltfs,
        "texture_count": len(textures),
        "textures": textures,
        "metadata_files": metadata_files,
        "scripts": scripts,
        "same_byte_size_groups": exact_size_dups,
        "license_metadata": license_info,
    }


def scan_obsolete_references() -> list[dict[str, Any]]:
    pat = re.compile(r"E:\\Games\\(?:gran-wyvern-tierra|Gran_Wyvern_Oscuro)[^\s\)\"'\]]*", re.I)
    hits: list[dict[str, Any]] = []
    for dp, _dn, fn in os.walk(REPO_ROOT):
        if ".git" in dp or "studio_snapshot" in dp:
            continue
        for fname in fn:
            if not fname.endswith((".md", ".py", ".lua", ".luau", ".json", ".ps1")):
                continue
            p = Path(dp) / fname
            try:
                lines = p.read_text(encoding="utf-8", errors="ignore").splitlines()
            except OSError:
                continue
            for idx, line in enumerate(lines, 1):
                for m in pat.finditer(line):
                    hits.append(
                        {
                            "file": str(p.relative_to(REPO_ROOT)),
                            "line": idx,
                            "ref": m.group(0),
                        }
                    )
    return hits


def build_disk_inventory() -> dict[str, Any]:
    extra_dirs = []
    if DRAGONS_ROOT.exists():
        known = {d for dlist in VARIANT_DIRS.values() for d in dlist}
        for child in sorted(DRAGONS_ROOT.iterdir()):
            if child not in known:
                extra_dirs.append(str(child))
    return {
        "dragons_root": str(DRAGONS_ROOT),
        "dragons_root_exists": DRAGONS_ROOT.exists(),
        "unmapped_entries": extra_dirs,
        "variants": {v: classify_variant_files(v) for v in VARIANTS_ORDER},
        "obsolete_repo_references": scan_obsolete_references(),
    }


if __name__ == "__main__":
    print(json.dumps(build_disk_inventory(), indent=2, ensure_ascii=False))

# V044 — Dragon Engine Multi-Variante & Integración Gran Wyvern Oscuro

- **Rama Git:** `feat/wyvern-v044-multi-variant-engine` (desde `feat/wyvern-v043-ambient-idle` `5e7be2c`)
- **PlaceId:** `100008359356261` (**Place no publicado**)
- **Estado actual:** **Fases 1–9 implementadas y verificadas en Roblox Studio (`Play Solo` -> `Edit` limpio).** Licencia comercial verificada (`Standard`, Sketchfab), defectos visuales post-optimización reparados quirúrgicamente en Blender (`Gran_Wyvern_Oscuro_Roblox_Work.blend`), auditoría comparativa HTTYD documentada, assets 3D/texturas importados en Studio (`MeshImporter` autorizado), `WyvernOscuroVisualRig` y `KeyframeSequence`s locales integrados, `Workspace.GranWyvernOscuro` colocado y calibrado junto a `Workspace.wyvernfbx`, y pruebas completas de vuelo/tierra/montura/coexistencia superadas con `0` errores Wyvern en consola. **Place sin publicar y animaciones locales sin subir permanentemente.**

---

## 1. Fase 1 & Auditoría Final Blender — Reparación visual quirúrgica (`Gran_Wyvern_Oscuro`)

- **Archivo original preservado intacto:** [Gran_Wyvern_Oscuro.blend](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro.blend) y [Wyvern_Grande_Oscuridad_NMP.png](file:///E:/Games/Gran_Wyvern_Oscuro/textures/Wyvern_Grande_Oscuridad_NMP.png) (`2048×2048`, intactos).
- **Licencia verificada (`E:\Games\Gran_Wyvern_Oscuro\model_info.json`):** Sketchfab `"label": "Standard"`, `"free": false`, `"isCc": false`, `"needsAttribution": false`, `"isAiRestricted": false`, derechos de uso mundial comercial o no comercial y obras derivadas bajo restricciones estándar.
- **Archivo definitivo de trabajo:** [Gran_Wyvern_Oscuro_Roblox_Work.blend](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro_Roblox_Work.blend) (Blender abierto sobre este archivo sin modificar objetos de escena ni luces extra).
- **Causa raíz y reparación V2 de parpadeos/reflejos post-optimización:**
  - Los triángulos `[866, 868, 870]` y `[12000, 12001]` eran `4` cáscaras colapsadas de `2` caras (`180.0°` diedro, `dot = -1.0`) procedentes de espinas laterales inferiores del cuello decimadas + `4` triángulos sueltos duplicados (`[12560..12563]`), junto a `50` pliegues `120°–179.57°` en cuerpo/alas/pelvis y `33` espinas caudales pinzadas (`130°–167°`), además de pérdida de normales divididas personalizadas (`CUSTOM_NORMAL`).
  - Reparación aplicada en pose `REST`: eliminación de `12` caras colapsadas/sueltas y `5` caras internas no-manifold, restauración de `4` pares de espinas cervicales (`ratio = 0.50`) y `33` espinas caudales (`ratio = 0.35`) bajo un único slot `Material.001`, colapso de los `50` pliegues (`main_sharp_ge120 = 0`, `boundary_edges = 0`, `mm_gt2 = 0`, `zero_a = 0`, `dups = 0`), restauración de `CUSTOM_NORMAL` vía `DATA_TRANSFER` antes de `Armature` y normalización/límite de pesos (`<= 4`).
- **FBX maestro reexportado y validado en `blender.exe -b` (`verify_fbx_reimport.py`):** [Gran_Wyvern_Oscuro_Roblox.fbx](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro_Roblox.fbx) — **`83` huesos**, **`14,637` triángulos** totales (`Cuerpo_Material_0: 12,871`, `Cola_Material_0: 1,251`, `Cuernos_Material_0: 295`, `Cuerpo_Ojos_0: 220`), `custom_norm = true`, `1` UVMap por malla y Normal Map `1024×1024`.

---

## 2. Auditoría de Optimización y Texturas HTTYD (`CMO ENTRENAR A TU DRAGN(5).rbxlx`)

- Inspeccionados en solo lectura los `7` modelos de `ReplicatedStorage/Assets/Dragons/Models`: `Nightfury` (`6` MeshParts, `81` huesos, `12,748` verts), `MonstrousNightmare` (`9`, `68`, `12,461`), `Gronckle` (`5`, `54`, `11,098`), `HideousZippleback` (`18`, `95`, `13,983`), `DeadlyNadder` (`4`, `96`, `15,422`), `Skrill` (`8`, `67`, `12,681`), `PotatoPotahto` (`1`, `3`, `422`). *(Las resoluciones exactas en píxeles de los `rbxassetid://` y el conteo de triángulos por malla de HTTYD son desconocidos desde `.rbxlx` al almacenar únicamente `VertexCount`.)*
- Mecanismos verificados: `RenderFidelity = 1 (Default)`, `SurfaceAppearance` PBR compartidos entre partes y monturas (`AlphaMode = 0` salvo `1` en partes puntuales de `HideousZippleback`), `31` huevos reutilizando `3` mallas base (`Egg_A/B/C_low`, `208` verts), `StreamingEnabled = true` (`800..1800`), culling cliente en `DragonRigReplicator._updateCull` (`> 4400` / `< 4000` st), LOD VFX en `DragonDynamics._updateVfxLod` (`< 500` / `< 1500` st) y `Lighting` (`EnvironmentDiffuseScale = 0.1`, `EnvironmentSpecularScale = 0.31`, `ShadowSoftness = 0`, `Technology = 3`).

---

## 3. Importación 3D en Studio, Animaciones Locales y Calibración (`GranWyvernOscuro`)

### Assets importados (`MeshImporter` en Roblox Studio)
- `Cuerpo_Material_0`: `MeshId = "rbxassetid://106193602132513"`
- `Cola_Material_0`: `MeshId = "rbxassetid://70401884837499"`
- `Cuernos_Material_0`: `MeshId = "rbxassetid://86225613362524"`
- `Cuerpo_Ojos_0`: `MeshId = "rbxassetid://77096455744253"`, `TextureID = "rbxassetid://85340628563229"`
- `SurfaceAppearance` compartido en cuerpo, cola y cuernos: `ColorMap = "rbxassetid://109429157401794"`, `NormalMap = "rbxassetid://97945990656745"`, `AlphaMode = Overlay`, `DoubleSided = true`.
- Plantilla armada en `ReplicatedStorage.WyvernV040.Assets.WyvernOscuroVisualRig` con `Scale = 0.05118660628795624`, **`83` huesos** (`Armature` compatible con `Tierra`), `RootPart` anclado e invisible, `MeshPart`s sin colisión y sin masa, `GroundFront/Back/Left/Right` y `Mount1_1` en `Cuello_1_025`.

### Animaciones locales `KeyframeSequence` (`ReplicatedStorage.WyvernV040.Assets`)
- Descubierta doble inversión Y180 (`conjY180`) + falta de envoltorio raíz `Pose("RootPart", Weight = 0)` en el primer volcado de `WyvernOscuro_FlightLoop`, y desfase de altura (`Cadera_01` rest `Y = 7.436 st` en Oscuro vs `2.986 st` en Tierra) en el retarget previo de suelo (`Idle1` flotaba `+7.6 st`).
- Corregido en Studio aplicando `conjY180` + `RootPart(Weight=0)` a `WyvernOscuro_FlightLoop` (`45` kf, `Loop = true`, `Movement`) — verificada coincidencia con Tierra `True_Physics_Baked` `< 0.02 st` — y retargeting topológico con `BindOffset(B)` (`Cabeza_028` `+29.2° X`) desde las secuencias Tierra en Studio:
  - `WyvernOscuro_Idle1`: `101` kf (`Loop = true`, `Idle`) — patas en suelo a `0.860–0.861 st` sobre `Y = 40.288` (idéntico a Tierra `0.863 st`).
  - `WyvernOscuro_Idle2`: `101` kf (`Loop = false`, `Action`) — comprobada reproducción ambiental sobre `Animator` (`0.871 st` pies).
  - `WyvernOscuro_Run`: `17` kf (`Loop = true`, `Movement`) — error FK `< 0.002 st` respecto a Tierra.

### Calibración anatómica y colocación en `Workspace`
- `Workspace.GranWyvernOscuro` colocado en `(-102.64, 44.19, 2.45)` sobre `Wyvern_Ground_Contact_Platform` junto a `Workspace.wyvernfbx` (`-131.64, 44.19, 6.45`), con `Wyvern_VariantId = "Oscuro"`, `Wyvern_IsDragon = true`, separación libre entre puntas de ala y respecto a `SpawnLocation`.
- `DragonProfiles.lua` (`Oscuro`): `MountBoneOffset = Vector3.new(0.0, 1.88, 0.78)` en `Cuello_1_025` (`57°, 0°, 0°`) para despejar limpia la espina cervical dorsal manteniendo asiento pegado al cuello; `HeadIKEndEffectorOffsetDeg = Vector3.new(105.0, 0.0, 0.0)`.

---

## 4. Pruebas integradas verificadas en Studio (`Play Solo`, post-última edición)

- **Reposo e Idle2 (`GranWyvernOscuro`):** pies apoyados en plataforma (`pataR_relY = 0.861 st`, `pataL_relY = 0.860 st` vs Tierra `0.863 st`), `WyvernV040_Idle1` peso `1.0`, reproducción `WyvernOscuro_Idle2` (`Action`, `0.871 st`), superficie limpia sin parpadeos/Z-fighting ni grietas observada en capturas (`v044_both_front`, `v044_oscuro_flight_chase`, `v044_oscuro_flight_close`).
- **Montura dinámica, `Run`, `FlightLoop`, `Boost`, `Hover`, `Dive`, `Landing`, `Dismount` y `FlightCamera V031`:**
  - `Mount1_1` en `Cuello_1_025`: `MOUNTED`, `playerSit = true`, animación `WyvernPlayerMountedAnim`, autoridad `CLIENT_DELEGATED`.
  - `GROUNDED_RUN`: `30 st/s`, track `WyvernV040_Run`, `mountDist = 1.14 st`.
  - Vuelo completo (`FLIGHT`): despegue a `FLIGHT`, `WyvernV040_FlightLoop` peso `1.0`, `BOOST` (`187.1 st/s`, roll `-32.8°`, cola elevada `cola7Y = 160.67` sobre `cadY = 148.20`), `HOVER` estable (`0 st/s`, `isHovering = true`), `DIVE` (`-61.8°` pitch, `105.4 st/s`, `diveSpeed = 55`), aterrizaje (`GROUNDED_IDLE`) y desmontura limpia (`UNMOUNTED`, `SERVER_V044`, `playerSit = false`).
- **Regresión `Tierra` (`wyvernfbx`) e intercambio:** cambio limpio Oscuro -> Tierra (`MOUNTED -> GROUNDED_RUN -> FLIGHT`), `2` dragones simultáneos (`totalMemMb = 4926.74 MB`), **`0` errores o advertencias Wyvern** en consola (`Client`/`Server`), Studio dejado en `Edit` limpio y Blender abierto en `Gran_Wyvern_Oscuro_Roblox_Work.blend`.

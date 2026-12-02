# 2026-12-02 — V048 — Patrulla aérea salvaje

- V048 se sincronizó en el Place `100008359356261`. `Workspace.DragonHabitats.Bosque_Test_01.AllowFlight` quedó en `true` con `MaxPopulation = 2`. Los controles de la prueba se usaron en Play. La configuración normal mantiene 30% de probabilidad de vuelo y 20 s de descanso mínimo.
- `DragonController:StepIntent` recibe rumbo en el mundo, velocidad objetivo, mando vertical y modo. La selección de la fuente ocurre en servidor. El motor conserva los actuadores, los límites físicos y la transición a suelo. El cliente consume los estados de vuelo con el `FlightLoop` existente.
- `DragonAutonomy` decide a ~2 Hz, hasta dos dragones por frame en orden rotatorio. `WildAirNavigation` prueba un volumen de despegue, sondea terreno y hasta siete rumbos locales, frena ante un bloqueo y valida el área de aterrizaje con cinco apoyos. En vuelo, salir del radio da prioridad al regreso. La población conserva histéresis y protege entidades montadas o con jugadores cerca.
- Un Heartbeat central sustituye el Heartbeat individual por entidad. Máximo de dos solicitudes terrestres `ComputeAsync` pendientes fuera del planificador. Se reutilizan los parámetros de sondeo por agente. Medición puntual Studio del navegador ante una pared en 12 llamadas consecutivas, mediana ~0,023 ms y máximo ~0,025 ms. La muestra cubre solo `Guide`, sin coste de física, renderizado o latencia.
- En Play Solo un Bosque pasó de reposo a despegue, patrulla (~34 studs de altura) y aterrizaje. El servidor conservó la autoridad física y el prompt de montura quedó deshabilitado. La patrulla terrestre avanzó 31,2 studs en 2,5 s. Una cubierta temporal bloqueó el despegue y una pared temporal desvió la elección de rumbo en una comprobación aislada. Un salvaje tuvo 10 descendientes físicos. Dos ejemplares coexistieron con IDs, rigs, Animator e IK visibles en el cliente.
- El regreso aéreo entró en WILD_RETURN y redujo la distancia de 116 a 52,9 studs, dentro del radio temporal de 58. Un primer caso desde un rumbo desfavorable se acercó de 80 a 62 studs, pero no cruzó su radio de 45 dentro de la ventana de 13 s.
- GranWyvernFuego montó y desmontó con el gancho de pruebas existente. Se comprobó autoridad del cliente mientras estaba montado, cinco conexiones de sesión y retorno a autoridad servidor con cero conexiones tras desmontar. Studio regresó a Edit sin publicar el Place.
- Tiempos aproximados en esta intervención (incluyen revisión y herramientas) de 2 min para auditoría, 6 min para implementación y 5 min para sincronización, comprobaciones y entrega. La naturalidad visual queda para revisión del usuario.

<details>
<summary>SHA-256 normalizado de Source en Studio</summary>

Cuatro scripts de servidor diferían de Git V047 en comentarios, formato y una local sin uso. Los nueve Sources V048 compilaron y su lectura posterior coincidió byte a byte tras normalizar saltos de línea.

| Ruta en Studio | V047 en Studio | V048 en Studio |
| --- | --- | --- |
| `ServerScriptService.WyvernV040.WildAirNavigation` | Nuevo | `362058c312b230dbff55da48db21269e4bc4845ea66811e7e6de96dd4fafe550` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.DragonController` | `58f7ccaf529629ada3260250d7ea46513486ed96972dfab862aacdccb9463b52` | `7c2b3ace3d78079d4baae7ca0484f1dfa1da3ef66b6eace20f9f575c354ab067` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.FlightPhysics` | `015e3d379d72e69777b7f3413f6c3e24d4b2edf228ed2577ed59cebc37e5c785` | `4f39c18b33ef00815349bddfe912d4e75e4cd86e28fdd9db1f506b1e27eb56b6` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.FlightVelocity` | `3aa8af54c22f8fa47cfba51a1969581b95058bcacf9e1c6629e9b0163bcf35ca` | `003ef188cecb5c4324dbc39fe8eb34be272a5b04a0f29fe432e549a84d73cb86` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.GroundLocomotion` | `3dde4121b0fb3a621cedafd13e6f26a6dc9072d368fbcaa637a33d9c985e2108` | `dd69e11f53aff38fb53e362f7093e412be09f92d295ba4d35905a176410fe477` |
| `ServerScriptService.WyvernV040.DragonAutonomy` | `a67774d117ec78d3c551cc38f13ca4676407ae09110c9bcc30beb53a38d644ec` | `a6a4e6ef81ea2ed779b468d8f5f93467a3a7d974f5173cdf55d1cad07fe466b4` |
| `ServerScriptService.WyvernV040.DragonPopulationService` | `d27aa1fc87a307f5bda54e14e48647c89239d35284632d451e81daf264d129a8` | `62402f5a75839785baecda515eaba6482d914432e1f77b3279107ddff999180d` |
| `ServerScriptService.WyvernV040.HabitatService` | `609d3a79e07ef77b2434a1f139c33f9cd318ffaa34d8cd76651cc33fdc7f726f` | `18719569963d342799c5ea26c25671b96812355ba7534eb9c1fb575aa05086a7` |
| `ServerScriptService.WyvernV040.WyvernBootstrap` | `5421f382d7a08954172685fb41ec6a9c4771b1246c2dfdf62a8c0a745fd09109` | `2c808d38a01530996402f65d910d31d410e50be57919c66570232018b683b9fe` |

</details>

---

# 2026-12-02 — V048 — Auditoría de V047 y política permanente

- **Base:** V047 local `01f8a5bc8d54ffcabdc0e1214b67251d41c1d771`, sin rama V047 en GitHub. `main` remoto en `75cfb7a2737ad682a35a4d3f4cd1f09e4e143109`. El clon Antigravity solo tenía archivos sin seguimiento, preservados en su sitio. V048 usa una copia de trabajo aislada.
- **Contrato existente:** población central cada 2 s con tope de 8, distancia mínima entre jugadores e histéresis. La fábrica crea entidades físicas ligeras y el cliente consume animaciones del perfil y elimina sus rigs al retirarse las entidades. La montura valida sesión y estado de propiedad en servidor. Propiedad, control, comportamiento y locomoción tienen atributos independientes.
- **Defectos:** `ComputeAsync` terrestre cede dentro del Heartbeat central. La IA escribe los mismos ejes que la montura y el bootstrap bloquea el despegue salvaje. La observación cercana elude su vencimiento. La retirada quita primero la entrada contable, incluso si la entidad está protegida, y los hábitats eliminados dejan entidades sin revisión. Existe un Heartbeat físico por dragón además del planificador central.
- **HTTYD:** los informes previos identifican seguimiento de mascota en `DragonAutonomy`, simulación/replicación cliente separada para `NpcDragon` y presupuestos de `SimulationGroups`/`SimulationScheduler`. La lógica territorial y aérea autoritativa del servidor queda sin confirmar en la exportación cliente. Se reutilizó la auditoría histórica y el principio de separar decisiones de física.
- **Tiempo aproximado:** 2 min de comprobación y auditoría. Play V048 pendiente en esta etapa.

---

# 2026-12-02 — V047 — Wild Dragon Habitat System (Blender intacto + Studio + Git)

- **Estado:** **Prototipo funcional implementado y verificado en Roblox Studio (`Play Solo` -> `Edit` limpio)** sobre rama `feat/wyvern-v047-wild-habitats` (desde `bc65421`, preservando la corrección de transparencia `AlphaMode = Transparency` en `Bosque`, `Rayo`, `Hielo` y `Tierra`). **Place no publicado**, **`Agua` excluida e intacta**. Pendiente de validación visual humana en Studio.
- **Hallazgos dirigidos de HTTYD (`place 75663528075786 CMO ENTRENAR A TU DRAGN(5).rbxlx`):**
  - `DragonAutonomy` (`ReplicatedStorage.Client.classes.Objects.Dragons.DragonRigReplicator.Physics.DragonAutonomy`) es solo seguimiento cliente de mascota (`WalkCatToPlayer`/`TeleportCatToPlayer` cuando `Mounted_<uid>` es falso), **no** IA salvaje territorial.
  - `ClientDragonNpc` + `ClientDragonNpcReplication` usan tag `NpcDragon` de `CollectionService` y carpeta `Workspace.NpcDragonCharacters` para separar NPCs salvajes/enemigos de dragones de jugador (`DragonReplicationClient` + `DragonOwnership`), con presupuestos por grupo en `SimulationGroups` / `SimulationScheduler` (`DragonNpcs` `MaxFrameTime = 0.00066`, `Distance = 2400..7000`).
  - La lógica autoritativa de spawn, territorio y población de servidor no está presente en el `.rbxlx` exportado por cliente (`UniversalSynSaveInstance`), por lo que en V047 se implementó la arquitectura autoritativa de servidor sobre nuestro motor V044.
- **Archivos tocados / creados:**
  - [DragonAttributes.lua](src/WyvernFlightV040/ReplicatedStorage/Shared/DragonAttributes.lua): añadidos `OwnershipState`, `ControlState`, `BehaviorState`, `OwnerUserId`, `HabitatId`, `Temperament`, `AllowFlight`, `ObserveTargetUserId`.
  - [DragonProfiles.lua](src/WyvernFlightV040/ReplicatedStorage/Config/DragonProfiles.lua): añadida fábrica única reutilizable `DragonProfiles.CreatePhysicalEntity(variantId, spawnCFrame, options)` (sin duplicar `VisualRig` ni `KeyframeSequence`).
  - [HabitatService.lua](src/WyvernFlightV040/ServerScriptService/HabitatService.lua): registro en `Workspace.DragonHabitats` + tag `DragonHabitat` y cálculo de distancia a la **región** (`GetRegionDistance`).
  - [DragonPopulationService.lua](src/WyvernFlightV040/ServerScriptService/DragonPopulationService.lua): administrador central cada `2.0 s`, tope global `8`, raycast + `GetPartBoundsInBox` (`Enum.RaycastFilterType.Exclude`) evitando aparecer frente al jugador, y retirada tras `DespawnGraceSeconds` conservando metadatos ligeros.
  - [DragonAutonomy.lua](src/WyvernFlightV040/ServerScriptService/DragonAutonomy.lua): máquina de estados `WILD_IDLE`, `WILD_WANDER`, `WILD_OBSERVE`, `WILD_RETURN`, `WILD_WAIT` a `~2 Hz` distribuidos (`budget = 2`/frame), movimiento directo y `PathfindingService` con cooldown `4 s` / máximo `2` reintentos solo ante bloqueo.
  - [WyvernBootstrap.server.lua](src/WyvernFlightV040/ServerScriptService/WyvernBootstrap.server.lua): integración central, separación `Wild`/`Tamed` y `Autonomous`/`Mounted`, bloqueo de montura en salvajes (`DT_NeckMountPrompt.Enabled = false` + validación servidor) manteniendo los `8` dragones originales montables.
  - [DragonIK.lua](src/WyvernFlightV040/StarterPlayerScripts/DragonIK.lua): prioridad a `Wyvern_ObserveTargetUserId` en `HeadIK` no montado.
  - Studio `Edit`: `Workspace.DragonHabitats.Bosque_Test_01` en `(750, 12, 750)` (`Size = 500, 24, 500`, invisible, anclado, sin colisión, `HabitatRadius = 250`, `ActivationDistance = 600`, `DeactivationDistance = 900`, `DespawnGraceSeconds = 30`, `MaxPopulation = 2`, `Temperament = "Passive"`, `AllowFlight = false`, `Enabled = true`).
- **Pruebas en `Play Solo` (`start_stop_play` -> `Edit` limpio):**
  - Fase 1 (`1` `Bosque` salvaje): inactivo en spawn (`wildCount=0` a `752` st `> 600`); aparición válida en `(810.7, 3.9, 639.3)` al acercarse; bloqueo de montura verificado (`PromptEn=false`, `Ctrl=Autonomous`, `MountState=UNMOUNTED`); `WILD_IDLE` -> `WILD_WANDER` (`maxMoved=9.9`, `WyvernV040_Run` `spd=0.53` en cliente); `WILD_OBSERVE` (`ObsTarget=10422653169`); `WILD_RETURN` activado al salir de `250` st (`290 -> 268.4` st); retirada por distancia (`DespawnTest despawned=true`).
  - Fase 2 (`2` `Bosque` salvajes): coexistencia (`count=2`, separación `264.1` st, `EntityId` independientes `Bosque_6a8a10f2` y `Bosque_756dffd7`, `DragonRig` y `WyvernHeadLookIK` en ambos en cliente; `ServerInst=1,785,672`, `ServerMem=5,543.8 MB`, `ClientInst=263,631`, `ClientMem=5,538.0 MB`).
  - Regresión de montura en `GranWyvernFuego`: `Mounted/MOUNTED -> Autonomous/UNMOUNTED`; `0` errores `[Wyvern*]` en consola.
- **Tiempos por etapa:** Investigación `~1.5 min` | Implementación `~5.5 min` | Validación y corrección `~9.5 min` (total `~16.5 min`).
- **Limitaciones conocidas:**
  - Durante la prueba manual de `WILD_RETURN`, mover `HumanoidRootPart` manualmente a `X=1040` (fuera del borde de la primera `Baseplate` en `X=1024`) destruyó ese modelo por caída al vacío; se verificó `WILD_RETURN` antes de la caída y se limpió antes de las pruebas de despawn y coexistencia.
  - `AllowFlight = false` en `Bosque_Test_01` (vuelo salvaje fuera del alcance mínimo actual).

---

# 2026-12-01 — V046.1 — Corrección del pipeline de animaciones multi-variante y membranas (Blender + Studio + Git)

- **Estado:** **Completado y verificado en Blender y Roblox Studio (`Play Solo` -> `Edit` limpio)** sobre rama `feat/wyvern-v044-multi-variant-engine` (**Place no publicado**, **animaciones locales sin publicar permanentemente**, **`Tierra`/`Oscuro` sin modificar**, **`Agua` excluida e intacta**). Pendiente de validación visual humana en Studio por el usuario.
- **Archivos tocados / limpiados:**
  - `tools/wyvern_pipeline/export_studio_clips.py` (reescrito como exportador Base85 full-frame/full-bone sin reducción dispersa)
  - `tools/wyvern_pipeline/manifest.json` (`schema_version = "V046.1_ANIMATION_PIPELINE_1.0"`, conteos reales de keyframes y notas de `DoubleSided`)
  - Eliminados temporales: `pack_full_clips_base90.py`, `tools/wyvern_pipeline/packed_clips/` y `ReplicatedStorage._V0461_Decoder*` en Studio.
  - Studio DataModel (`Edit`): Regeneradas las `24` `KeyframeSequence` locales de `Fuego`, `Bosque`, `Rayo`, `Viento`, `Hielo` y `Luz` en `ReplicatedStorage.WyvernV040.Assets`, más `DoubleSided = true` en todas sus `MeshPart` (`Fuego 4/4`, `Bosque 4/4`, `Rayo 4/4`, `Viento 6/6`, `Hielo 5/5`, `Luz 4/4`).
- **Causa raíz y qué cambió:**
  - **Poses perdidas en V046:** La reducción dispersa de keyframes (`step=2` en `FlightLoop`) y poda por umbral (`0.004 rad`) omitían poses de `Mandivula_029`, `Pata_Der_05`, `Cuello_1..3` y `Cabeza_028` en keyframes intermedios respecto a `Tierra` (`rbxassetid://96071143174783`, `80` kf completos).
  - **Exportación full-frame lossless:** `export_studio_clips.py` exporta todos los fotogramas y todos los huesos en cada fotograma (`FlightLoop` `80` kf `0..3.29167 s`, `Idle1` `101` kf, `Idle2` `101` kf, `Run` nativo: `18` Fuego/Hielo, `27` Viento, `17` Bosque/Rayo/Luz) usando conjugación `S_xz` y codificación Base85.
  - **Cierre y postura verificados en Studio `Edit`:** `t=0.00` == `t=3.29167` (`<0.1°`) en las 6 variantes, mandíbula cerrada estable (`~1°` de variación coherente con `Idle1`), `Pata_Der_05` y cuello completos en cada fotograma (`Fuego 84`, `Bosque 94`, `Rayo 84`, `Viento 85`, `Hielo 84`, `Luz 83` poses/kf), y `DoubleSided = true` en todas las mallas alares.
- **Pruebas en `Play Solo` (`start_stop_play` -> `Edit` limpio):**
  - Verificados los `8` dragones en runtime (`WyvernVisualRig` + `Oscuro` + `6` nuevas variantes; `AguaChildren=NONE`), `[WyvernV044]` y `[WyvernClientMain V044]` activos con `0` errores `[Wyvern*]` en Output.
  - Vuelo activo probado en `GranWyvernFuego` (`WyvernV040_FlightLoop` `len=3.29, w=1.00`, `WyvernHeadLookIK=true, w=0.65`, `jawDegX=5.5`, `patRDeg=(-20.9,8.9,-19.3)`, `cola1Z=-0.7`), además de `Idle2` en `GranWyvernLuz` e `Idle1` en `GranWyvernViento` (`len=4.17, w=1.00`, `jawDegX=-0.0`).
  - Limpieza final comprobada en `Edit`: `RS temp=0`, cero clones temporales en `Workspace`.
- **Qué falta probar / hacer:**
  - Validación visual directa en movimiento por el usuario en Roblox Studio (`HeadIK`, cola procedural, mandíbula, patas y membranas de las 6 variantes nuevas).
  - Mantener `Agua` excluida hasta futura fase autorizada.

---

# 2026-12-01 — V046 — Procesamiento por lotes e integración de seis variantes (Blender + Studio + Git)

- **Estado:** **Completado en Blender y Roblox Studio (`Play Solo` -> `Edit` limpio)** sobre rama `feat/wyvern-v044-multi-variant-engine` (**Place no publicado**, **animaciones locales sin publicar permanentemente**, **`Agua` excluida e intacta**). Pendiente de validación visual humana en Studio por el usuario.
- **Archivos tocados / creados:**
  - `src/WyvernFlightV040/ReplicatedStorage/Config/DragonProfiles.lua` (añadidos perfiles `Fuego`, `Bosque`, `Rayo`, `Viento`, `Hielo`, `Luz`, `ResolveVariantId` y `IsDragonModel` genéricos; controladores V044 compartidos sin duplicación)
  - `tools/wyvern_pipeline/blender_build_worker.py`, `tools/wyvern_pipeline/pipeline_runner.py` (`--mode build --execute`), `tools/wyvern_pipeline/export_studio_clips.py`, `tools/wyvern_pipeline/manifest.json` (`V046_BUILD_AND_STUDIO_1.0`) y `tools/wyvern_pipeline/.pipeline_cache.json`
  - Blender / Disco (`E:\Games\Dragons proyects\Gran_Wyvern_<Var>\`): `Gran_Wyvern_<Var>_Roblox_Work.blend`, `Gran_Wyvern_<Var>_Roblox.fbx`, `textures_roblox/` (`<= 1024 px`), `roblox_clips/Wyvern<Var>_{FlightLoop,Idle1,Idle2,Run}.fbx` (originales `.blend` y `Tierra`/`Oscuro`/`Agua` intactos).
  - Studio DataModel (`Edit`): `ReplicatedStorage.WyvernV040.Assets.Wyvern{Fuego,Bosque,Rayo,Viento,Hielo,Luz}VisualRig` (`Scale = 0.051186606288`), `24` `KeyframeSequence` locales (`Idle1` `101` kf, `Idle2` `101` kf, `Run` `17` kf, `FlightLoop` `46` kf con cierre suavizado `80/24 s == kf1`) y `6` entidades físicas en `Workspace` (`GranWyvernFuego`, `Bosque`, `Rayo`, `Viento`, `Hielo`, `Luz`) ordenadas en `Wyvern_Ground_Contact_Platform` / `Runway_Flat_Initial` (`Y = 44.1882`, separación mínima `>= 36` st respecto a las nuevas y `29.27` st entre `Tierra`/`Oscuro`).
- **Qué cambió:**
  - **Blender batch build:** Reparación `bmesh` en `REST`, reducción selectiva protegiendo ojos/cuernos/plumas/pelo (`13,997–13,999` tris activos), transferencia `DATA_TRANSFER` `CUSTOM_NORMAL`, exclusión de VFX ocultos, normalización `<= 4` pesos, downscale `1024x1024` NMP y transferencia de `Wyvern_Flight_True_Physics_Baked` vía Prueba B compensada.
  - **Retargeting exacto en Studio (`Ref2` Frame 2 + `S_xz`) y calibración:** Calibrado `HeadIKEndEffectorOffsetDeg` tras medir los ejes reales de `Cabeza_028` en `Idle1[1]` (`Fuego 100°`, `Bosque 101°`, `Rayo 136°`, `Viento 110°`, `Hielo 100°`, `Luz 125°`), `MountBoneOffset` (`(0, 1.74..1.88, 0.78..0.84)`), `DoubleSided + AlphaMode.Transparency` en `Viento` (`Plumas_5/6`) y `Hielo` (`Cuerpo_Pelo_0`), y suavizado de cierre de ciclo `Rayo_FlightLoop` (`kf 45 -> kf 46 == kf 1`).
  - **Pruebas en Play Solo:** Coexistencia simultánea de los `8` dragones (`wyvernfbx` + `Oscuro` + `6` nuevos), `8/8` prompts `E`, pies en tierra (`41.153–41.164 st`), `Idle1/Idle2` activos, montaje en `GranWyvernFuego` (`dist Mount1_1 = 0.999 st`) -> desmontaje (`sessionId = 1 -> Owner = 0`) -> montaje en `GranWyvernRayo` (`dist Mount1_1 = 1.002 st`, `sessionId = 2`) -> desmontaje limpio (`Owner = 0`) y `0` errores `[Wyvern*]` en consola (`Edit` total: `1,720,873` inst, `4,473.34 MB`; `PlayServer` con 8 dragones: `1,766,202` inst, `5,954.88 MB`; `PlayClient`: `243,128` inst, `5,976.06 MB`).
- **Qué falta probar / hacer:**
  - Validación visual directa del usuario sobre los 8 dragones en Roblox Studio (vuelo, `Idle2`, plumas de `Viento`, pelo de `Hielo`, espinas de `Bosque` y emisión opcional de `Fuego`: `Wyvern_Grande_Fuego_Emision.png` preparada en disco para `EmissiveMaskContent` manual si se desea brillo en grietas de lava, dado que `Import 3D` subió `ColorMap/NormalMap` y `upload_image` solo admite URLs `http/https`).
  - Integración futura de `Agua` (`Class D`, excluida por ahora).

---

# 2026-12-01 — Dragon Engine V045 — Auditoría automatizada por lotes de todas las variantes (Solo lectura)

- **Estado:** **Auditoría V045 completada (solo lectura / `--mode audit` y `--mode dry-run`, sin ejecución destructiva ni cambios en Roblox Studio, Tierra ni Oscuro)** sobre `feat/wyvern-v044-multi-variant-engine`.
- **Herramientas creadas en `tools/wyvern_pipeline/`:**
  - `paths_and_inventory.py` — inventario recursivo bajo `E:\Games\Dragons proyects`, lectura rápida de cabeceras de textura, licencias Sketchfab (`model_info.json`), detección de duplicados por tamaño en bytes y escaneo de referencias `E:\Games\...` obsoletas en el repositorio.
  - `blender_batch_worker.py` — auditoría secuencial no destructiva en `blender.exe -b --factory-startup` (familias de esqueleto `A/B/C/D`, emparejamiento semántico de huesos, separación geometría activa vs VFX, defectos topológicos `bmesh` distinguiendo costuras UV de grietas estructurales, presupuesto `12k–15k` triángulos, análisis de `Take 001` y prueba no destructiva de vuelo Prueba B con `Skeleton.001|Skeleton|Wyvern_Flight_True_Physics_Baked`, `80` fotogramas a `24 FPS`, `rbxassetid://96071143174783`).
  - `pipeline_runner.py` — orquestador cacheado en 10 etapas (`--mode audit|dry-run|build|table --variant X|--all`).
  - `audit_v044_compatibility.py` — verificación de `src/WyvernFlightV040/ReplicatedStorage/Config/DragonProfiles.lua` y sufijos dinámicos (`TailBoneNames` `Cola_1..Cola_7`, `Cuello_1_025`, `Pecho_3_024`, `Cabeza_028`).
  - `manifest.json` — manifiesto unificado generado (`schema_version = V045_AUDIT_1.0`).
- **Resumen verificado (`9` variantes):**
  - **Compatibilidad de vuelo (`8/9` listas vía Prueba B compensada):** `Tierra` (`Class A`, `83` huesos), `Oscuro` (`Class B`, `83`), `Fuego` (`C`, `83`), `Bosque` (`C`, `93`), `Rayo` (`C`, `83`), `Viento` (`C`, `84`), `Hielo` (`C`, `83`), `Luz` (`C`, `82`) transfieren sin pérdida con desviación máxima `0.0001–0.0006 m` (`Rayo` `0.2485 m` en punta alar por geometría natural del ala, cierre `0.1822 m`, `wingspan 14.406 m`) tras excluir las `9` fcurves de objeto (`location/rotation_euler/scale`).
  - **Bloqueador estructural único (`Agua`, `Class D`, `94` huesos):** Sus `4` mallas activas (`14,938` tris: `Cola_Material_0`, `Cuernos_Material_0`, `Cuerpo_Material_0`, `Cuerpo_Ojos1_0`) no tienen `vertex_groups` (`0`) ni modificador `ARMATURE`; únicamente el VFX oculto `pSphere1_lambert2_0` (`760` tris) está asociado a `Skeleton`. Requiere auto-skinning / transferencia de pesos desde `Tierra`/`Oscuro` antes de vuelo o exportación FBX.
  - **Animaciones (`Take 001`):** `Bosque` y `Luz` coinciden en `Idle1`/`Idle2` (`[338..438]`) / `Run` (`[1109..1125]`). `Fuego` y `Hielo` desplazan `Idle2` +1 fotograma a `[339..439]` (`0.00361 m`, `0.0°` de cierre) y `Run` a `[1110..1127]` (`Hielo` también cierra `[1079..1109]`). `Viento` (`4,712` frames) tiene timeline desplazado (`Run [1066..1092]`, ciclos de ~100 frames en `[378..478]`, `[478..579]`, `[580..680]`).
  - **Licencias y rutas obsoletas:** Las 8 carpetas con `model_info.json` (`Oscuro`, `Fuego`, `Agua`, `Bosque`, `Rayo`, `Viento`, `Hielo`, `Luz`) tienen licencia Sketchfab `Standard` (`free: false`, `isCc: false`, `needsAttribution: false`); `Tierra` no contiene `model_info.json` en disco. Detectadas `4` referencias `E:\Games\Gran_Wyvern_Oscuro\...` anteriores al traslado (en líneas antiguas de `STATUS.md` y `docs/wyvern/V044_MULTI_VARIANT_ENGINE.md`).
- **Qué falta probar / hacer (siguiente fase bajo autorización):**
  - Ejecutar el pipeline automatizado para preparar las 7 variantes restantes (incluyendo etapa previa de transferencia de pesos para `Agua` y calibración visual de `MountBoneOffset`, `HeadIKEndEffectorOffsetDeg` y `GroundHipHeight` en Roblox Studio), sin duplicar scripts del controlador V044.

---

# 2026-11-30 — V044 — Integración Final Gran Wyvern Oscuro + Coexistencia Multi-Variante (Studio + Blender + Git)

- **Estado:** **Completado y verificado en Roblox Studio (`Play Solo` -> `Edit` limpio)** sobre rama `feat/wyvern-v044-multi-variant-engine` (PlaceId `100008359356261`, **Place no publicado**, **animaciones locales sin subir permanentemente**). Blender abierto limpiamente en `E:\Games\Gran_Wyvern_Oscuro\Gran_Wyvern_Oscuro_Roblox_Work.blend`.
- **Documentación técnica completa:** Ver [V044_MULTI_VARIANT_ENGINE.md](docs/wyvern/V044_MULTI_VARIANT_ENGINE.md).
- **Archivos / Instancias trabajados:**
  - `src/WyvernFlightV040/ReplicatedStorage/Config/DragonProfiles.lua` (`MountBoneOffset = Vector3.new(0.0, 1.88, 0.78)` para `Oscuro`)
  - `docs/wyvern/V044_MULTI_VARIANT_ENGINE.md` y `STATUS.md`
  - Blender / Disco (`E:\Games\Gran_Wyvern_Oscuro\`): `Gran_Wyvern_Oscuro_Roblox_Work.blend` y `Gran_Wyvern_Oscuro_Roblox.fbx` (`83` huesos, `14,637` triángulos, `custom_norm = true`; originales `Gran_Wyvern_Oscuro.blend` y NMP `2048×2048` intactos).
  - Studio DataModel (`Edit`): `ReplicatedStorage.WyvernV040.Assets.WyvernOscuroVisualRig` (`Scale = 0.051186606288`, `83` huesos, `4` MeshParts `106193602132513`, `70401884837499`, `86225613362524`, `77096455744253` + `TextureID 85340628563229` + `SurfaceAppearance` PBR `ColorMap 109429157401794` / `NormalMap 97945990656745`), `WyvernOscuro_FlightLoop` (`45` kf), `WyvernOscuro_Idle1` (`101` kf), `WyvernOscuro_Idle2` (`101` kf), `WyvernOscuro_Run` (`17` kf), y `Workspace.GranWyvernOscuro` en `(-102.64, 44.19, 2.45)`.
- **Qué cambió:**
  - **Corrección final Blender + Licencia + HTTYD:** Verificada licencia comercial `Standard` en `model_info.json`. Reparadas `4` cáscaras colapsadas (`180°` en cuello inferior), `4` caras sueltas, `50` pliegues `>= 120°`, `33` espinas caudales pinzadas y normales `CUSTOM_NORMAL` (`14,637` tris finales). Documentada auditoría de texturas/optimización HTTYD (`7` dragones, `RenderFidelity = Default`, culling y VFX LOD; resoluciones/tris `rbxassetid://` desconocidos desde `.rbxlx`).
  - **Corrección matemática de animaciones Oscuro en Studio:** Añadida conjugación `conjY180` + envoltorio `Pose("RootPart", Weight = 0)` en `WyvernOscuro_FlightLoop` y retargeting topológico con `BindOffset(B)` (`Cabeza_028` `+29.2° X`) desde Tierra para `WyvernOscuro_Idle1`, `Idle2` y `Run`, dejando patas apoyadas en suelo (`0.860–0.861 st`) idénticas a Tierra (`0.863 st`).
  - **Calibración y pruebas Play Solo:** `Mount1_1 = (0, 1.88, 0.78)` sobre `Cuello_1_025`, verificación visual de superficies/vuelo/montura (`v044_both_front`, `v044_oscuro_flight_chase`, `v044_oscuro_flight_close`), `GROUNDED_IDLE -> Idle2 -> GROUNDED_RUN (30 st/s) -> FLIGHT -> BOOST (187.1 st/s, roll -32.8°) -> HOVER -> DIVE (-61.8°, 105.4 st/s) -> LANDING -> DISMOUNT (SERVER_V044)`, regresión Tierra (`wyvernfbx`), intercambio entre ambos dragones y `0` errores Wyvern en consola.
- **Qué falta probar / hacer:**
  - Aprobación visual humana directa en Studio por el usuario y, si lo decide en una fase posterior, publicación manual de las `KeyframeSequence`s locales (`WyvernOscuro_*`, `WyvernIdle1`, `WyvernPlayerMounted`) para uso en servidores publicados.
- **Riesgos conocidos:**
  - Al permanecer en local (`KeyframeSequence`), las animaciones locales se registran en cliente vía `KeyframeSequenceProvider:RegisterKeyframeSequence` hasta que el usuario decida subirlas como assets permanentes.

---

# 2026-11-29 — V044 — Dragon Engine Multi-Variante & Preparación Gran Wyvern Oscuro (Blender + Repo + Studio sync)

- **Estado:** Fases **1, 2, 3 (Blender + FBX validado), 4, 6 y 7** completadas y verificadas en Studio Play Solo (dejado en `Edit` limpio) en rama `feat/wyvern-v044-multi-variant-engine` desde `5e7be2c`. **Place no publicado**. **Pendiente de autorización explícita del usuario para subir los recursos 3D/texturas de `Gran_Wyvern_Oscuro_Roblox.fbx` a Roblox (`MeshImporter`, distinto de publicar el Place)** antes de ejecutar calibración anatómica en vivo (Fase 5) y pruebas de coexistencia Tierra + Oscuro (Fase 8).
- **Documentación técnica:** Ver [V044_MULTI_VARIANT_ENGINE.md](docs/wyvern/V044_MULTI_VARIANT_ENGINE.md).
- **Archivos tocados / creados:**
  - `src/WyvernFlightV040/ReplicatedStorage/Config/DragonProfiles.lua` (nuevo — perfiles `Tierra` y `Oscuro`)
  - `src/WyvernFlightV040/ReplicatedStorage/Shared/DragonAttributes.lua`
  - `src/WyvernFlightV040/ServerScriptService/WyvernBootstrap.server.lua` y `MountAuthority.lua`
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonRigReplicator.lua`, `DragonAnimations.lua`, `DragonMountSync.lua`, `DragonIK.lua`, `WyvernClientMain.client.lua`, `WyvernInput.lua`
  - `src/WyvernFlightV2/HybridV031/FlightCamera.client.lua` (detección mínima del dragón montado activo; parámetros cinematográficos intactos)
  - Blender / Disco (`E:\Games\Gran_Wyvern_Oscuro\`): [Gran_Wyvern_Oscuro_Roblox_Work.blend](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro_Roblox_Work.blend), [Gran_Wyvern_Oscuro_Roblox.fbx](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro_Roblox.fbx), `roblox_clips/WyvernOscuro_*.fbx`, `textures/Wyvern_Grande_Oscuridad_NMP_1024.png` (original `.blend` y normal `2048×2048` intactos).
- **Qué cambió:**
  - **Blender Oscuro optimizado y exportado:** Reducción selectiva de `23,186 -> 14,312` triángulos (`Cuerpo 12,839`, `Cola 958`, `Cuernos 295`, `Ojos 220`), `0` agujeros/no-manifold/degeneradas, `<= 4` pesos normalizados, `83` huesos preservados (incluyendo `Garra_Der_2_00`), Normal Map `1024×1024`, materiales `OPAQUE`, `19` nodos VFX excluidos de FBX, y extracción/validación de `WyvernOscuro_Idle1` (`1..101`), `WyvernOscuro_Idle2` (`1..101`), `WyvernOscuro_Run` (`1..17`, sin deriva horizontal global `0.00055 m` cierre) junto a `Wyvern_Oscuro_Flight_Transferred` (`1..80`, `24 FPS`).
  - **Motor multi-variante compartido V044:** Generalizados bootstrap servidor, cliente, replicador visual, caché local de animaciones (`KeyframeSequence`), montura, IK y cámara compartida sin duplicar controladores ni compartir estados entre instancias de dragón.
  - **Pruebas en Play Solo (Studio):** Regresión `Tierra` (`MOUNTED -> GROUNDED_RUN -> FLIGHT -> LANDING -> DISMOUNT`, `SanityStrikes = 0`) + prueba de coexistencia e intercambio de montura con `2` entidades independientes (`+13` inst, `+1.09 MB` servidor, `Owner` independiente, `0` errores Wyvern en `Output`).
- **Qué falta probar / hacer:**
  - Confirmación del usuario para subir los assets 3D y texturas de `Gran_Wyvern_Oscuro_Roblox.fbx` en Studio mediante `MeshImporter` (`WyvernOscuroVisualRig` + clips locales `WyvernOscuro_*`).
  - Tras importar: calibrar visualmente `Mount1_1`, `HeadIKEndEffectorOffsetDeg` (`105°` estimado por ejes reales), cola procedural, altura de reposo y `ColliderSize` de `GranWyvernOscuro` junto a `wyvernfbx`, más prueba conjunta Tierra + Oscuro (y multicliente opcional).
- **Riesgos conocidos:**
  - Mientras `WyvernOscuroVisualRig` no sea importado en `ReplicatedStorage.WyvernV040.Assets`, `DragonRigReplicator` omite con advertencia segura cualquier entidad `Oscuro` sin romper `Tierra`.

---

# 2026-11-29 — Gran Wyvern V043 — Ambient Idle & Animation Blending (sincronizado en Studio + Git)

- **Estado:** Implementado y verificado mediante pruebas rápidas automatizadas en **Studio (`Play Solo` -> `Edit` limpio)** sobre `Workspace.wyvernfbx` en rama `feat/wyvern-v043-ambient-idle` (desde `feat/wyvern-v042-dynamic-mount-ik` `17f11cd`). **Place no publicado**, **`WyvernIdle1` y `WyvernPlayerMounted` sin publicar**; requiere **prueba visual y aprobación humana** en viewport enfocado de Studio.
- **Documentación completa y guía de publicación manual:** Ver [V043_AMBIENT_IDLE_AND_BLENDING.md](docs/wyvern/V043_AMBIENT_IDLE_AND_BLENDING.md).
- **Archivos tocados:**
  - `src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua` (`9326` B, `CRC32 F134BFAE`, `SHA-256 724E7995...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonAnimations.lua` (`10837` B, `CRC32 322A0E08`, `SHA-256 AA3A5416...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonIK.lua` (`15661` B, `CRC32 182C9719`, `SHA-256 FC944115...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonDynamics.lua` (`6428` B, `CRC32 467A3838`, `SHA-256 60F005FC...`)
  - DataModel Studio (`Edit`): `ReplicatedStorage.WyvernV040.Assets.WyvernIdle1` (`KeyframeSequence`, `101` keyframes, `4.1667 s`, `Loop = true`, `Priority = Idle` editable), conservando intactas `idle1Dragon_Roblox_Level_Ground_Scene` (`299` kf) y `idle1Dragonfbx_Skeleton|Take 001` (`4578` kf) en `ServerStorage.RBX_ANIMSAVES.wyvernfbx`, así como `WyvernPlayerMounted` editable.
  - `docs/wyvern/V043_AMBIENT_IDLE_AND_BLENDING.md` y `STATUS.md`.
- **Qué cambió:**
  - **Recuperación y validación de `Idle1`:** Comprobado que `idle1Dragon_Roblox_Level_Ground_Scene` presentaba escala `1/100` de `Cadera_01` + corte en `f103` (`48.53°`) que hundía las patas `-1.79..-2.09` studs bajo el suelo; extraído el ciclo tranquilo original `Take[2..102]` (`101` frames, `4.1667 s`, cierre `0.02°`) de `idle1Dragonfbx_Skeleton|Take 001` aplicando únicamente la transformación rígida validada en `Idle2` (`Idle2[1].Cadera_01 * Take[339].Cadera_01:Inverse()`). Patas en suelo (`+0.873..+0.879 st` sobre `FloorY = 40.288`), `82/82` huesos y `Mount1_1` (`1.1°..5.0°` pitch, `maxDistHRP = 8.34 st`) estables.
  - **Sistema de reposo ambiental en `DragonAnimations`:** `Idle1` como reposo continuo base, disparo único de `Idle2` (`Looped = false`) cada `30..60 s` aleatorios (priorizado desmontado vía multiplicador `1.6x` cuando va montado), retorno suave `0.55 s` antes del fin de `Idle2`, e interrupción inmediata al moverse/correr/despegar.
  - **Compatibilidad IK dinámica (`DragonIK` / `DragonDynamics`):** Prefade `0.45 s` que atenúa `HeadIK` y cola antes de iniciar `Idle2`, cesión de cabeza/cuello a `Idle2` (`0.10x`), recuperación gradual al volver a `Idle1` y mayor respuesta IK en `Idle1` (`0.56` montado / `0.62` desmontado) sin modificar `FlightCamera.client.lua` (`F24A9047...`), `Scale = 0.051186606288` ni controladores físicos.
  - **Pruebas en Play Solo (con intervalo temporal corto restaurado luego a `30..60 s`):** `Idle1` base + patas en tierra (`HRP dY=0.0000`), `HeadIK OFF` (`0.000`) / `ON` mirando jugador (`SnoutDot=0.937`), ciclo `Idle1 -> PreFade (0.291) -> Idle2 (0.062) -> Idle1 (0.617)`, montura `Mount1_1` en `Idle1` (`0.0100 st / 0.07°`) e `Idle2` (`0.0794 st / 0.81°`), interrupción inmediata a `Run` (`0.35 s`), `FlightLoop` + cola (`+0.24 / -0.77 st`), desmontura limpia a `Idle1` (`SanityStrikes=0`, `Owner=nil`, `0` errores Wyvern en `Output`).
- **Qué falta probar:**
  - Verificación visual humana en viewport activo de Roblox Studio (`Idle1`, `Idle2` ambiental tras `30..60 s`, seguimiento de cabeza, montura, interrupción, vuelo y desmontura), ya que en esta sesión tras la reconexión las capturas remotas captaron la capa HUD sobre fondo de viewport inactivo sin refresco 3D.
  - Publicación manual de `WyvernIdle1` y `WyvernPlayerMounted` y asignación de sus IDs permanentes en `WyvernV040Config`.
- **Riesgos conocidos:**
  - Mientras `Animations.Idle1 == ""` o `RiderMountedAnimationId == ""`, las secuencias registradas con `KeyframeSequenceProvider:RegisterKeyframeSequence` son locales en Studio/cliente; para multijugador publicado requieren publicación como assets permanentes bajo el propietario del Place.

---

# 2026-11-29 — Gran Wyvern V042 — Dynamic Mount 6-DOF, Animación R15, Head IK & Cola Procedural (sincronizado en Studio + Git)

- **Estado:** Implementado y verificado mediante pruebas rápidas de telemetría y capturas de calibración en **Studio (`Play Solo` -> `Edit` limpio)** sobre `Workspace.wyvernfbx` en rama `feat/wyvern-v042-dynamic-mount-ik` (desde `feat/wyvern-v041-physical-visual-stability` `b36f6c5`). **Place no publicado** y **`WyvernPlayerMounted` sin publicar**; requiere **prueba visual y aprobación humana** en viewport enfocado de Studio.
- **Documentación completa y guía de publicación manual:** Ver [V042_DYNAMIC_MOUNT_IK.md](docs/wyvern/V042_DYNAMIC_MOUNT_IK.md).
- **Archivos tocados / eliminados:**
  - `src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua` (`8324` B, `CRC32 2299AE05`, `SHA-256 869C638B...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonIK.lua` (`14555` B, `CRC32 34A5823A`, `SHA-256 D8D427A7...`, sustituye a `DragonIKStub.lua`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonMountSync.lua` (`8571` B, `CRC32 77E1B221`, `SHA-256 703396FB...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonDynamics.lua` (`6309` B, `CRC32 5A8B9323`, `SHA-256 757E041C...`)
  - Eliminado: `src/WyvernFlightV040/StarterPlayerScripts/DragonIKStub.lua` (y `DragonIKStub` en Studio `StarterPlayerScripts.WyvernV040`).
  - DataModel Studio (`Edit`): `Mount1_1` (`Attachment`) bajo `ReplicatedStorage.WyvernV040.Assets.WyvernVisualRig...Cuello_1_025` (`Pos=(0, 1.62, 0.88)`, `EulerYXZ=(57°, 0, 0)`) y `ReplicatedStorage.WyvernV040.Assets.WyvernPlayerMounted` (`KeyframeSequence` R15 `Action` looped editable).
  - `docs/wyvern/V042_DYNAMIC_MOUNT_IK.md` y `STATUS.md`.
- **Qué cambió:**
  - **Montura dinámica 6-DOF:** Reemplazado el recorte vertical `deltaY * 0.55` (`±0.90 st`) de `DragonMountSync` por seguimiento completo de posición y rotación a `Mount1_1` en `Cuello_1_025` (descartado `Pecho_3_024` por inclinación hacia atrás de `+38.2°`), manteniendo `WyvernVisualRig.Scale = 0.051186606288`, soporte Config B (`WyvernRiderMountAttachment` bajo `hrp`) y fallback observador/Config A (reparentado a `DragonRig.RootPart`), más tope de seguridad `10.0 st`.
  - **Animación de jinete (`WyvernPlayerMounted`):** Secuencia R15 a horcajadas (`Action`, looped) reproducida por encima de `SitAnim` (`Core`) preservando `Humanoid.Sit = true`, con calibración lateral de piernas fuera de las escamas del cuello y limpieza al desmontar; carga local automática en Studio mientras `RiderMountedAnimationId == ""`.
  - **`IKControl` cabeza/cuello (`DragonIK.lua`):** `WyvernHeadLookIK` (`LookAt`, `Cuello_2_026 -> Cabeza_028`, `EndEffectorOffset = (112°, 0, 0)`, sin tocar `Cuello_1_025`), pesos por estado (`0.28..0.72`), guardia trasera (`42°`), resorte `CFrameSpring` y seguimiento desmontado hasta `45 st`. `FlightCamera` (`F24A9047...`, `25178` B) intacta.
  - **Cola procedural (`Cola_1_076..Cola_7_082`):** Aplicada en `PreSimulation` sobre ejes locales reales (`X` pitch, `Z` yaw) con heading XZ libre de acoplamiento Euler bajo alabeo y retorno a `FlightLoop` en Hover (`<= 12 st/s`).
  - **Smoke verificado tras última calibración:** `Idle2` sync `0.0683 st / 0.60°`; `GROUNDED_RUN` derecha sync `0.1513 st / c7Right=+6.61 st`; `FLIGHT_R` (`-34.2° roll`) `c7Right=+1.47 st` vs `FLIGHT_L` (`+34.3° roll`) `c7Right=-1.92 st`; `SanityStrikes = 0`; consola sin errores Wyvern. (Config A observador, `IK_BACK` y desmontura/unmounted completo `0.8 s` verificados en la pasada previa justo antes del último ajuste XZ de cola.)
- **Qué falta probar:**
  - Prueba visual y subjetiva manual del usuario en Roblox Studio (`Idle2`, `Run`, vuelo/alabeo, cámara trasera, Hover, desmontura con `X`, y prueba multicliente opcional para observadores).
  - Publicación manual de `WyvernPlayerMounted` y asignación de su `rbxassetid://...` en `RiderMountedAnimationId`.
- **Riesgos conocidos:**
  - Mientras `RiderMountedAnimationId` siga vacío (`""`), en servidores publicados reales la animación registrada en cliente con `RegisterKeyframeSequence` solo será visible localmente; para visibilidad multicliente publicada requiere publicar el asset e insertar su ID.
  - Si un jugador pulsa `X` justo tras vuelo rápido sin desacelerar, la validación de desmontura en servidor sigue sujeta a la velocidad/estado del controlador (`GROUNDED_*`).

---

# 2026-11-29 — Gran Wyvern V041 — Estabilidad Desmontado y Fidelidad HTTYD (sincronizado en Studio + Git)

- **Estado:** Implementado y verificado en **Studio (`Edit` limpio tras Play)** sobre `Workspace.wyvernfbx` en rama `feat/wyvern-v041-physical-visual-stability` (desde `feat/wyvern-v040-decoupled-architecture` `1647e08`). Place **no publicado**; requiere **prueba visual manual humana** en viewport enfocado de Studio.
- **Informe completo, causa raíz y mediciones antes/después:** Ver [V041_STABILITY_AND_HTTYD_FIDELITY.md](docs/wyvern/V041_STABILITY_AND_HTTYD_FIDELITY.md).
- **Archivos tocados:**
  - `src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua` (`eb966a4f...`)
  - `src/WyvernFlightV040/ReplicatedStorage/Shared/Motion/GroundLocomotion.lua` (`3dde4121...`)
  - `src/WyvernFlightV040/ServerScriptService/WyvernBootstrap.server.lua` (`0878fc0a...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonRigReplicator.lua` (`86c6e448...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/DragonRotation.lua` (`c33b645d...`)
  - `src/WyvernFlightV040/StarterPlayerScripts/WyvernClientMain.client.lua` (`dda0d071...`)
  - `ReplicatedStorage.WyvernV040.Assets.WyvernVisualRig` (`Scale = 0.051186606288`) & `Workspace.wyvernfbx.HumanoidRootPart` (`Y = 44.1882`, `Elasticity = 0.0`, `Friction = 0.85`).
  - `docs/wyvern/V041_STABILITY_AND_HTTYD_FIDELITY.md` y `STATUS.md`.
- **Qué cambió (Causa raíz resuelta):**
  - Causa raíz: `WyvernVisualRig` se había creado como `Model` nuevo con `Scale = 1.0000` en lugar de `0.051186606288` (`wyvernfbx:GetScale()`). Como `Animator` escala las traslaciones de `Pose.CFrame` por `Model:GetScale()`, `Idle2`/`Run`/`FlightLoop` amplificaban el movimiento FBX de `Cadera_01` a `19.536×`, elevando la malla `23..65` studs sobre el suelo con `42.08` studs de oscilación vertical por ciclo mientras el `HRP` físico seguía quieto (`d = 0.0000`).
  - Aplicada `Scale = 0.051186606288` al contenedor `WyvernVisualRig` sin alterar tamaños ni poses, más guarda en `DragonRigReplicator`, `CustomPhysicalProperties` (`Elasticity = 0.0, Friction = 0.85`), política de estados `Humanoid` estilo `HumanoidStatesClient` de HTTYD en servidor y cliente, `settleGroundedState()` en servidor al aparcar/desmontar, y helper único `applyVisualPivot` en `DragonRotation`.
  - Mediciones en Play Solo: `Cadera_01` en `Idle2` pasó de `63.89..105.97 (d=42.08)` a `45.07..47.23 (d=2.15)` sobre plataforma `Y=40.288`; `HRP` y `RigRoot` `d=0.0000` tanto al aparecer como tras desmontar en 2 ciclos Config B (`ClientDelegated`) y 1 ciclo Config A (`Server`).
  - `FlightCamera` V031 conservada intacta (`SHA-256 = f24a9047b5b31b4a2e99ca96b020b7cff4a7ef0abcc2be3f90a41ac2a18f1a0d`, `Enabled = true`).
- **Qué falta probar:**
  - Prueba manual interactiva humana en Studio Play (confirmación visual continua con teclado y ratón reales al caminar, despegar, aterrizar y desmontar).
- **Riesgos conocidos:**
  - En Config B si el jugador pulsa `X` inmediatamente en el mismo instante del toque terrestre antes de replicarse la desaceleración vertical (`|VelY| > 10`), `MountAuthority` puede rechazar una vez con `VERTICAL_VELOCITY` hasta estabilizar ~0.2 s después.

---

# 2026-11-29 — Gran Wyvern V040 — Decoupled Dragon Architecture (sincronizado en Studio + Git)

- **Estado:** Implementado en **Studio (`Edit` limpio verificado tras Play)** sobre `Workspace.wyvernfbx` en rama `feat/wyvern-v040-decoupled-architecture` (desde `feat/wyvern-flight-v032-seamless-landing` `e559cf6`). Place **no publicado**; requiere **prueba manual humana** (teclado/ratón/ratón libre en viewport enfocado).
- **Documentación y rollback:** Ver [V040_DECOUPLED_ARCHITECTURE.md](docs/wyvern/V040_DECOUPLED_ARCHITECTURE.md) (arquitectura, SHA-256 de los 20 scripts 100% emparejados Repo↔Studio, comparativa A/B, benchmark V032 vs V040, controles y reversión completa con `E:\Games\backups\wyvern_pre_v040_v032_backup\restore_v032_to_studio.luau` + `git checkout e559cf6`).
- **Archivos tocados:**
  - `src/WyvernFlightV040/...` (20 módulos/scripts en `ReplicatedStorage.WyvernV040`, `ServerScriptService.WyvernV040`, `StarterPlayerScripts.WyvernV040`).
  - `docs/wyvern/V040_DECOUPLED_ARCHITECTURE.md`
  - `STATUS.md`
- **Qué cambió:**
  - Separación físico-visual inspirada en HTTYD Roblox: `Workspace.wyvernfbx` reducido a `6` descendientes en `Edit` (`10` en runtime: `Humanoid` `HipHeight=2.50, AutoRotate=false, EvaluateStateMachine=true`, `HumanoidRootPart` calibrado `5.6x2.8x8.4` centrado en `X=-131.640015` `CollisionGroup="DragonBody"`, `DT_Root`, `WyvernPromptAttachment/DT_NeckMountPrompt`). El rig visual (`RootPart`, `82` huesos, `5` `MeshPart`s, `Animations` `Idle2=75734758471783` / `Run=100248502571220` / `FlightLoop=96071143174783`, `AnimationController/Animator`, `InitialPoses` + 4 sondas `Ground*`) vive en `ReplicatedStorage.WyvernV040.Assets.WyvernVisualRig` (`463` descendientes) y se instancia localmente por cliente con culling a `4000` st.
  - Preservación íntegra de `StarterPlayerScripts.WyvernFlightV2.FlightCamera` (`Enabled=true`, `SHA-256 = f24a9047b5b31b4a2e99ca96b020b7cff4a7ef0abcc2be3f90a41ac2a18f1a0d`) manteniendo atributos en `DT_Root` y `WyvernFlightV2.FlightAimState`; scripts V032 en conflicto deshabilitados (`Enabled=false`).
  - Montura autoritativa por `Attachment + RigidConstraint` sin `DT_NeckSeat`, aislamiento `Massless=true` + `CollisionGroup="DragonRider"` (`AssemblyMass=92.20` invariante), solo desmontura en tierra (`X`), limpieza ante muerte/desconexión/ancestry, giro estacionario en el sitio en tierra, vuelo modular (`Base + Dive + Boost`, Hover `0.00` deriva, aterrizaje dual natural A en picada `-22°..-62°` y B lento/Ctrl, cancelación con `Space`, protección de vuelo rasante `SKIM`).
  - Modo conmutable Config A (`Server`) vs Config B (`ClientDelegated` activo por defecto con `ServerSanityValidator` anti-velocidad y ventana deslizante anti-teleport). En vuelo activo Play Solo, Config B reduce `HeartbeatTimeMs` servidor `95%` (`0.39 -> 0.02 ms`) y `PhysicsStepTimeMs` `97%` (`0.63 -> 0.02 ms`), con `-88.5%` memoria servidor por dragón adicional (`+0.172 MB` vs `+1.496 MB`).
- **Qué falta probar:**
  - Prueba humana en viewport enfocado de Roblox Studio (sensación manual de cámara, ratón libre, Boost, aterrizajes y transición de animaciones en cliente real, y prueba multicliente real con dos clientes simultáneos).
- **Riesgos conocidos:**
  - En una prueba de humo rápida con terreno de borde abrupto al sur (`Z ~ 350`), una picada muy cercana al cambio de desnivel activó `impact_recovery` breve antes de estabilizar en `GROUNDED_IDLE`; calibrar subjetivamente `DiveLandMaxPitchDeg`/`ImpactMinDiveVy` tras prueba manual humana.

---

# 2026-11-28 — Gran Wyvern V032 — Seamless Flight & Landing (sincronizado en Studio + Git)

- **Estado:** Implementado en **Studio (`Edit` verificado tras Play)** y versionado en rama Git `feat/wyvern-flight-v032-seamless-landing` (creada desde `feat/wyvern-hybrid-mount-v031` `45f9862`). Place **no publicado**; requiere **prueba visual y de teclado/ratón manual** en viewport enfocado de Roblox Studio.
- **Archivos tocados:**
  - `src/WyvernFlightV2/FlightV032/FlightController.server.lua` -> `ServerScriptService.WyvernFlightV2.FlightController`
  - `src/WyvernFlightV2/FlightV032/FlightAnimationServerV022.server.lua` -> `ServerScriptService.WyvernFlightV2.FlightAnimationServerV022`
  - `src/WyvernFlightV2/FlightV032/Input.client.lua` -> `StarterPlayer.StarterPlayerScripts.WyvernFlightV2.Input`
- **Qué cambió:**
  - Eliminada la velocidad mínima forzada y el antiguo secuestro `APPROACH` por `Ctrl + raycast`.
  - Hover aéreo y frenado aerodinámico independiente del FPS (`W` suelta desacelera suavemente hasta `0.0` sin deriva en `FlightLoop`; `S` frena activamente; recuperación suave al retomar `W` e inercia en picados/alta velocidad).
  - `Ctrl` conservado como descenso manual estricto y soporte de descenso orientado por cabeceo/cámara sin disparar aterrizajes automáticos ni teclas nuevas (`G`).
  - Evaluador contextual conjunto de aterrizaje (`clearance`, velocidad horizontal real/objetivo, `verticalVel`, orientación pitch/roll, señal de intención por desaceleración, ausencia de ascenso y normal caminable + confirmación física e histéresis temporal), excluyendo el cuerpo del jinete en los raycasts (`RespectCanCollide=true`), con traspaso atómico a `HybridGroundV030` (`GROUNDED_RUN` + `Run` si se mantiene `W`; `GROUNDED_IDLE` + `Idle2` si está frenado).
  - Colchón de vuelo rasante a alta velocidad (`SKIM_CUSHION_CLEARANCE`) y recuperación `IMPACT` no dañina ante colisiones inevitables, más crossfades suavizados en `FlightAnimationServerV022` y textos HUD en `Input.client.lua`.
- **Qué falta probar:**
  - Prueba manual interactiva en Roblox Studio Play (sensación de Hover, picados, vuelo rasante, aterrizajes en llano/terreno irregular, transición `FlightLoop -> Run` con `W` sostenida, montura/desmontura V031).
- **Riesgos conocidos:**
  - Ajuste fino subjetivo de curvas (`HOVER_PASSIVE_EXP_RATE`, `AIRBRAKE_EXP_RATE`, `slowLandingApproach`, `SKIM_CUSHION_CLEARANCE`) tras la prueba manual de sensación de vuelo.

---

# 2026-11-28 — Gran Wyvern Hybrid Mount V031 (sincronizado en Studio + Git)

- **Estado:** Implementado en **Studio (`Edit` verificado tras Play)** y versionado en rama Git `feat/wyvern-hybrid-mount-v031` (base `feat/wyvern-hybrid-v030` `67d818479f4474fe112ebeeccd1cc7d9004013b0`; `main` en `75cfb7a2737ad682a35a4d3f4cd1f09e4e143109`). Place **no publicado**; requiere **prueba visual y de teclado/ratón manual** en viewport enfocado de Roblox Studio.
- **Archivos tocados (100% SHA-256 idénticos entre repo y Studio `Edit`):**
  - `src/WyvernFlightV2/HybridV031/FlightController.server.lua` -> `ServerScriptService.WyvernFlightV2.FlightController` (`43899` bytes, `1228` líneas, SHA-256 `8131dd4ae65b68217bd14bf6d9d57fe7eb2fc407475a30669cd3843da309b281`)
  - `src/WyvernFlightV2/HybridV031/FlightCamera.client.lua` -> `StarterPlayer.StarterPlayerScripts.WyvernFlightV2.FlightCamera` (`25178` bytes, `681` líneas, SHA-256 `f24a9047b5b31b4a2e99ca96b020b7cff4a7ef0abcc2be3f90a41ac2a18f1a0d`)
  - `src/WyvernFlightV2/HybridV031/Input.client.lua` -> `StarterPlayer.StarterPlayerScripts.WyvernFlightV2.Input` (`19767` bytes, `577` líneas, SHA-256 `dc58f661f0d601ec99644ee6ef5987e6fd81ece491f199b6950df12d566d115b`)
- **Qué cambió:**
  - Causa raíz resuelta: `FlightCamera` arrancaba con `customCameraEnabled = true`, bloqueaba ratón (`LockCenter`) a `0.5s`, forzaba `Scriptable`/`DT_Root` mediante `enforceScriptableCamera()` incluso desmontado y reescribía `CurrentCamera` en `RenderStepped` permanente; `Input` ataba controles en arranque (`Pass`) y emitía `FlightInput` continuo; `FlightController` auto-montaba y teletransportaba al cielo al iniciar sin validar ocupante/sesión.
  - Nueva arquitectura Hybrid Mount V031: FSM autoritativa única en servidor (`UNMOUNTED -> MOUNTING -> MOUNTED -> DISMOUNTING`) con `Wyvern_MountSessionId`, `DT_NeckSeat` (`Disabled=true, CanTouch=false` desmontado) + `DT_NeckMountPrompt` (`E`, `HoldDuration=0.15`, `MaxActivationDistance=14.0`, `RequiresLineOfSight=false`), aislamiento de peso/colisión del jinete (`Massless=true, CanCollide=false, CanTouch=false, CanQuery=false, CollisionGroup="DragonRider"`), captura CAS `Default+50` (`Sink`) exclusiva al estar montado, bloqueo de desmontura aérea (`AIRBORNE`), y limpieza idempotente ante `X`, muerte, respawn, pérdida de ocupante o salida de jugador.
  - Propiedades intactas en `Workspace.wyvernfbx` (`Edit`): `470` descendientes, `RigType=R15`, `EvaluateStateMachine=false`, `HipHeight=3.00`, `1 Animator`, `colParts=[HumanoidRootPart]`, `10 joints`, animaciones (`Idle2=75734758471783`, `Run=100248502571220`, `FlightLoop=96071143174783`), `HybridGroundV030` (`1760d0466b927f1c1c2bf487e06071ff9bdf3ecebb6f47cb333903b649ae8c8e`), `FlightAnimationServerV022` (`3bbecb832db9c6d3c64c968f705586da784b959f6174b72fbf24c22944635203`), y `WyvernFlightConfig` (`f8351d59bf637069d90b74ba136b0bb1cd43b09450c740c2b25ddce5a1143906`).
- **Qué falta probar / riesgos:**
  - Prueba humana en viewport enfocado de Roblox Studio con teclado y ratón reales (`E`, `WASD`, `Space`, `M`, clic izquierdo/derecho, `X` en tierra y en vuelo), ya que `VirtualInputManager` para `KeyCode.X` no disparó cuando la ventana cliente no tenía foco del sistema operativo en Cycle 7 (se validó mediante fallback directo a `DismountRequest`). Revisar sensación visual de cámara, transición tierra/vuelo y no regresión visual sobre sistemas externos (`Pasture`, `Homestead`, gallinas, ovejas).

---

# 2026-10-14 — R4.2 Organic Motion, preset MAX solicitado por usuario

- **Estado:** SOLO actualizado en rama GitHub de PR #53, **todavía NO aplicado/testeado en Studio**.
- **Issue #52:** el usuario vio R4.2 original y confirmó que los efectos eran demasiado sutiles; pidió **intensidad al máximo**.
- **Único Source de gameplay cambiado:** `src/WyvernFlightV2/R42/OrganicMotionConfigR42.lua` (preset extremo; sin tocar el LocalScript, R4.1, física, cámara ni controles). Tail 90° acumulados / sensibilidad 8°/s, neck 25°, head yaw 12° / pitch 6°, aleteo 0.65x–1.80x.
- **Documentación y rollback:** `docs/wyvern/R42_MAX_INTENSITY.md`. Antigravity debe respaldar config Studio existente, instalar sólo ese ModuleScript, comprobar poses y clipping en Play, y reportar. Si se deforma, reducir al mayor valor estable o restaurar config anterior. No fusionar PR antes de validación.

---

# Propuesta en desarrollo — WyvernFlightV2 R4.2 Organic Motion (2026-10-14)

- **Issue:** #52; **rama:** `feat/wyvern-r42-organic-motion` desde base `75cfb7a2737ad682a35a4d3f4cd1f09e4e143109`.
- **Nuevos Source completos en GitHub:** `src/WyvernFlightV2/R42/OrganicMotionR42.client.lua` (único LocalScript adicional) y `src/WyvernFlightV2/R42/OrganicMotionConfigR42.lua` (config ModuleScript adicional).
- **Cambios:** playback adaptativo del loop existente 0.85x–1.20x; 7 huesos de cola con retardo, 3 de cuello y 1 de cabeza con microgestos. No se modifica física/cámara/input de R4.1 ni se añade audio.
- **R4.1 intacta:** la prueba A/B consiste en deshabilitar el addon o `OrganicMotionEnabled=false` antes de Play. Al usuario le gusta el control actual R4.1; preservarlo es obligatorio.
- **PENDIENTE:** Antigravity debe guardar copia y SHA-256 de los scripts actuales de Studio (el snapshot Edit anterior es archivo histórico), comprobar los huesos/ejes reales, integrar **sólo dos instancias nuevas**, ejecutar pruebas en Play y documentar resultados. **GPT-6 no ha instalado ni probado el addon en Studio**. PR sin merge hasta autorización del usuario.
- **Guía:** `docs/wyvern/R42_ORGANIC_MOTION.md`. **Riesgos:** interacción de Bone.Transform con Animator, ejes locales aún sin calibrar, playback cambia la animación entera.

---

# ESTADO ACTUAL — Integración multiagente (2026-10-13)

**OpenWorld Codex exclusivamente.** Este bloque actualiza el estado del flujo de desarrollo, no la validación de gameplay. El resto del documento contiene historial previo (junio-julio de 2026) y puede referirse a versiones anteriores de Studio.

- Place identificado por Antigravity: `CodexAvanceTest` / `Lugar de Cazador32262: 06202026_3`, PlaceId `100008359356261`; captura en modo Edit, PlaceVersion reportada `202`.
- Snapshot real fusionado: PR #41, merge `a4881d5d71b4e77106204ba10923287c1f142a56`: 4.064 instancias representadas y 84 scripts Source en `docs/studio_snapshot/current/`. No incluye subárbol masivo `RBX_ANIMSAVES` ni voxel Terrain/mesh binario; no se modificó Studio al fusionar.
- Protocolo multiagente fusionado: PR #42, merge `c8d22b189739c86e2d639b8c4f80a70681b10d23`: `docs/agent_sync/PROTOCOL.md`, watcher remoto `tools/agent_sync/watch_repo.py`, reglas en `AGENTS.md`, y 84 enlaces del índice corregidos.
- **Tarea pendiente de Antigravity:** Issue #43: configurar y probar watcher local, comprobar SHA de código actual, reconciliar rutas Studio/repo y habilitar consultas de diferencias. No afirmar que esté instalado hasta respuesta del agente.
- GPT-6 programa y publica GitHub; Argon 4 Web entrega código/parches que Antigravity publica; versiones A/B se desarrollan en ramas diferentes desde el mismo SHA, y las ramas no se mezclan hasta decisión del usuario.
- **Protección:** `docs/studio_snapshot/current/scripts/` es archivo histórico exportado, no árbol de código canónico para inyección. No escribir en Studio ni reactivar legacy V1 sin autorización y backup.
- **Pruebas:** el informe de Antigravity reporta cero errores de Output y telemetría R4.1, pero requiere validación posterior del usuario en Play real. No equiparar capturas Edit con pruebas Play.

---

# STATUS.md

## Estado actual
ConfiguraciÃ³n inicial de flujo Codex + GitHub Issues.

## Último issue trabajado
Issue #3 `Auditar sincronizacion actual Roblox Studio <-> GitHub`.

## Cambios recientes
- 2026-07-21 16:04 -05:00: Se ejecuto la auditoria de sincronizacion de la Issue #3 contra `main`/GitHub usando hashes SHA-256 del `Source` real leido por MCP en `CodexAvanceTest` (`Place1`, `PlaceId 84364645709785`). Se creo `reports/CURRENT_SYNC_AUDIT.md`. Resultado: `NO SINCRONIZADO` con `19 MATCH`, `9 DIFFERENT`, `13 STUDIO_ONLY`, `12 REPO_ONLY` y `1 DUPLICATE_REPO_VERSION`. No se modifico gameplay ni Roblox Studio; solo lectura y documentacion.
- 2026-07-13 10:36 -05:00: Se completaron las tareas de análisis, documentación y riesgos 48-50 en `CODEX_QUEUE.md`. Se documentó en `ROBLOX_STRUCTURE.md` el ciclo de vida del proyectil visual local (`SlingshotEggProjectile`), la diferencia con la autoridad absoluta de servidor mediante raycast, y los riesgos relacionados a lag, desfase de origen e invisibilidad en multijugador. No se modificó Roblox Studio.
- 2026-06-16 21:58 -05:00: Se implemento Pastoreo por zonas v0 (`GrazingService`) sin alterar `Flock.lua` ni `Sheep.lua`.
- 2026-06-16 21:50 -05:00: Se ajusto Cfg.SheepPerFlock a 2 en Pasture.
- 2026-06-04 03:38 -05:00: Se completaron tareas seguras 45-47 de `CODEX_QUEUE.md`. Se documento que `HomeCfg.Debug.Slingshot` ayuda con `NoAmmo` y disparos exitosos, pero no registra todas las razones de rechazo de `FireResult`; no sustituye validaciones de ammo/remotes. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:36 -05:00: Se completaron tareas seguras 42-44 de `CODEX_QUEUE.md`. Se documento que `SlingshotController` actualiza `SlingshotEggAmmo` y proyectil local desde `FireResult`, pero no expone ni registra `FireResult.Reason`; esto puede dificultar QA sin observacion adicional. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:35 -05:00: Se completaron tareas seguras 39-41 de `CODEX_QUEUE.md`. Se documento la matriz de `FireResult.Reason` para `SlingshotService`, separando estados protegidos, cooldown, carga baja, falta de ammo, direccion invalida y exito. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:34 -05:00: Se completaron tareas seguras 36-38 de `CODEX_QUEUE.md`. Se documento `HomeCfg.Slingshot`: `AmmoItem = "Egg"`, `Cooldown = 0.45`, `MaxRange = 180`, `MaxChargeTime = 0.8`, `MinChargeToFire = 0.05`, y riesgos de confundir cooldown/carga/herramienta con fallos de ammo. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:31 -05:00: Se completaron tareas seguras 33-35 de `CODEX_QUEUE.md`. Se verifico que `SlingshotRemote` no existe en edit mode y que `Homestead.Main` lo crea o reutiliza junto con `FireRequest`, `FireResult` y `AmmoChanged`; se documento no crear remotes manualmente antes de Play. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:30 -05:00: Se completaron tareas seguras 30-32 de `CODEX_QUEUE.md`. Se documento que no hay UI visible dedicada a `SlingshotEggAmmo`; la municion actual se observa por atributo, `AmmoChanged`/`FireResult`, Storage muestra `Inventory.Egg` y los logs sirven solo como diagnostico. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:29 -05:00: Se completaron tareas seguras 27-29 de `CODEX_QUEUE.md`. Se documento que `Homestead.Monitor` reporta conteos globales (`EggCount`, `InventoryEggsTotal`) para diagnostico y no debe usarse como fuente canonica de municion por jugador. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:26 -05:00: Se completaron tareas seguras 24-26 de `CODEX_QUEUE.md`. Se reviso `CHECKLIST_TESTING.md` sin editarlo y se documento que el checklist todavia no distingue `EggCount`, `CollectedEggs`, `Inventory.Egg` y `SlingshotEggAmmo`. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:25 -05:00: Se completaron tareas seguras 21-23 de `CODEX_QUEUE.md`. Se documento la diferencia entre `EggCount`, `CollectedEggs`, `Inventory.Egg` y `SlingshotEggAmmo`, y los riesgos de UI/checklist antes de crear `EggStorage`. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:24 -05:00: Se completaron tareas seguras 18-20 de `CODEX_QUEUE.md`. Se documento como `AnimalService` crea `EggService` con el `InventoryService` compartido, como inyecta ese `EggService` en gallinas runtime, y que salida/reset/cambio de casa con huevos presentes requiere prueba en Play. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:19 -05:00: Se completaron tareas seguras 15-17 de `CODEX_QUEUE.md`. Se documento el flujo de recoleccion de huevos: `EggService` valida dueno, usa `Collected`, suma `InventoryService.Egg`, sincroniza `SlingshotEggAmmo`, baja `ActiveEggs` y destruye el huevo. No se modifico Roblox Studio ni scripts.
- 2026-06-04 03:15 -05:00: Se completaron tareas seguras 12-14 de `CODEX_QUEUE.md`. Se documentaron puntos de extension de Storage, ajustes sugeridos para `CHECKLIST_TESTING.md` segun el estado real `SlingshotEggAmmo`, y riesgos multiplayer de `SessionInventories` por `UserId`.
- 2026-06-04 03:14 -05:00: Se completaron tareas seguras 9-11 de `CODEX_QUEUE.md`. Se documento que `HomesteadStorageOpen` bloquea disparo/BattleMode en cliente y servidor, que el checklist todavia habla de `EggAmmo`/`EggStorage` mientras el sistema real usa `SlingshotEggAmmo`, y que `SlingshotController` tiene `WaitForChild` sin timeout para `SlingshotRemote`.
- 2026-06-04 03:12 -05:00: Se completaron tareas seguras 6-8 de `CODEX_QUEUE.md`. No se encontraron referencias exactas a `EggStorage` ni a `"EggAmmo"` independiente; se documento el analisis consolidado y riesgos de migracion en `ROBLOX_STRUCTURE.md`.
- 2026-06-04 03:10 -05:00: Se avanzo el flujo continuo usando `CODEX_QUEUE.md`. La tarea 1 quedo en `codex-review` porque requiere Play. Se completaron las tareas 2 y 3 con analisis de solo lectura sobre `SlingshotRemote`, `SlingshotEggAmmo` e `InventoryService.Egg`; no se modifico Roblox Studio.
- Se creo `CODEX_QUEUE.md` como cola local de trabajo continuo para Codex App + MCP en `CodexAvanceTest`.
- 2026-06-04 02:41 -05:00: Se inspecciono Roblox Studio usando MCP sobre el target `CodexAvanceTest`. El DataModel fue accesible. Se encontraron Homestead, Pasture, Storage, Gallina, EggTemplate, Honda/Slingshot y remotes principales; se actualizo `ROBLOX_STRUCTURE.md`.
- 2026-06-04 02:32 -05:00: Se intento inspeccionar Roblox Studio usando MCP. La instancia fue detectada, pero el DataModel no estuvo accesible; se creo `ROBLOX_STRUCTURE.md` con el bloqueo y pendientes de confirmacion.
- Se agregaron templates de GitHub Issues, Pull Request y documentacion de labels para el flujo Codex.
- Se creÃ³ estructura de reglas para Codex.
- Se definieron sistemas protegidos.
- Se definiÃ³ prioridad de estados del jugador.

## Sistemas sensibles
- Pasture: NO TOCAR sin autorizaciÃ³n explÃ­cita.
- CarryChicken: estable, sensible.
- Storage/UI: pendiente de conectar con huevos y municiÃ³n.
- Honda BattleMode: estable, sensible en transiciones.
- Death/Reset: prioridad mÃ¡xima.
- Homestead: permitido si el issue corresponde.

## Pendientes de prueba manual
- Pendiente probar en Play si `ReplicatedStorage.SlingshotRemote` se crea por `Homestead.Main` y si `SlingshotController` no queda esperando remotes.
- Pendiente confirmar diseno final: conservar `SlingshotEggAmmo` o migrar a `EggAmmo`; separar `EggStorage` de municion activa.
- Pendiente probar en Play si `AmmoChanged` sincroniza cliente y si disparar consume exactamente 1 `InventoryService.Egg`.
- Pendiente probar en Play si recoger un huevo propio suma exactamente 1 `InventoryService.Egg`, actualiza `SlingshotEggAmmo`, baja `ActiveEggs` y destruye el huevo.
- Pendiente probar en Play si otro jugador no puede recoger huevos ajenos.
- Pendiente probar en Play salida/reset/cambio de casa con huevos runtime presentes para confirmar que no quedan huevos huerfanos ni `ActiveEggs` desincronizado.
- Pendiente probar en Play que `Inventory.Egg` y `SlingshotEggAmmo` se mantienen alineados despues de recoger, abrir Storage y disparar.
- Pendiente decidir si `CHECKLIST_TESTING.md` debe describir estado actual (`SlingshotEggAmmo`) o diseno futuro (`EggAmmo`/`EggStorage`) antes de editarlo.
- Pendiente probar `/hs` en Play solo como diagnostico global; no usar `Inventory Eggs total` para validar municion individual.
- Pendiente confirmar si hace falta UI visible de municion o si `SlingshotEggAmmo` como atributo basta para pruebas internas.
- Pendiente confirmar en Play que `SlingshotRemote.FireRequest`, `FireResult` y `AmmoChanged` aparecen una sola vez y con clase `RemoteEvent`.
- Pendiente controlar `Cooldown = 0.45`, `MinChargeToFire = 0.05`, `MaxChargeTime = 0.8`, `MaxRange = 180` y herramienta equipada al probar disparo.
- Pendiente registrar `FireResult.Reason` durante pruebas manuales para distinguir `NoAmmo`, `Cooldown`, `LowCharge`, `NoHondaEquipped`, `StorageOpen`, `CarryingChicken` y `CharacterInvalid`.
- Pendiente confirmar si hace falta tarea futura para exponer `FireResult.Reason` al tester en UI o log local.
- Pendiente no depender solo de `HomeCfg.Debug.Slingshot`; actualmente no registra todas las razones de rechazo.

## Riesgos conocidos
- Codex puede romper sistemas existentes si un issue estÃ¡ mal escrito.
- Roblox Studio debe usarse para probar animaciones, UI, disparo y estados del jugador.
- En `CodexAvanceTest` ya existe municion `SlingshotEggAmmo` y disparo con huevos ligado a `InventoryService.Egg`; crear `EggAmmo` sin migracion clara puede duplicar estado.
- `EggStorage` no existe todavia como entidad separada; Storage/UI y Honda BattleMode son sensibles.
- En edit mode no existe `ReplicatedStorage.SlingshotRemote`; parece crearse por `Homestead.Main`, pero falta comprobarlo en Play.
- `SlingshotController` usa `WaitForChild` sin timeout para `SlingshotRemote` y sus remotes hijos; si `Homestead.Main` no corre a tiempo, el cliente puede quedar esperando.
- El inventario actual es de sesion por `UserId`; falta prueba multiplayer para confirmar aislamiento y consumo individual.
- La recoleccion de huevos actual entra directo a `InventoryService.Egg` y `SlingshotEggAmmo`; conectar `EggStorage` sin diseno puede duplicar o perder huevos.
- `EggService` usa `Collected` y `Destroy()` para evitar duplicados, pero falta probar doble activacion rapida del `ProximityPrompt` en Play.
- `CollectedEggs`, `Inventory.Egg`, `EggCount` y `SlingshotEggAmmo` pueden representar conteos distintos; antes de UI o Storage hay que definir cual es canonico para cada pantalla.
- `AnimalService:Release` y `HomeService:Release` destruyen runtime al salir/cambiar casa; falta confirmar el orden con huevos presentes.
- El checklist actual usa `EggAmmo`/`EggStorage` como nombres objetivo, pero el estado real todavia usa `Inventory.Egg` y `SlingshotEggAmmo`; una prueba manual mal nombrada puede validar el contador equivocado.
- `Homestead.Monitor` aparece como posible siguiente punto de revision porque reporta conteos globales; no usar valores globales como fuente canonica por jugador sin analisis.
- `InventoryService.GetSessionItemTotal("Egg")` suma huevos de todos los inventarios de sesion; usarlo para gameplay mezclaria municion entre jugadores.
- `Homestead.Monitor.EggCount` suma huevos activos de todas las casas; no representa municion disponible.
- No hay UI visible dedicada a municion; validar solo atributos o logs puede ocultar problemas de experiencia de jugador.
- Crear `SlingshotRemote` manualmente antes de Play puede ocultar un problema real de arranque o provocar conflicto de clases con `ensureFolder`/`ensureRemote`.
- Probar disparo sin controlar carga/cooldown/herramienta puede generar falsos diagnosticos de ammo.
- Si QA no observa `FireResult.Reason`, puede interpretar un bloqueo correcto como fallo de municion o de remoto.
- `SlingshotController` no parece mostrar la razon de fallo al jugador/tester; la ausencia de proyectil por si sola es evidencia debil.
- `HomeCfg.Debug.Slingshot` registra exito y `NoAmmo`, pero no cubre `Cooldown`, `LowCharge`, `StorageOpen`, `CarryingChicken`, `CharacterInvalid`, `NoHondaEquipped` ni `InvalidDirection`.

## Siguiente objetivo
Crear sistema de disparo usando huevos como municiÃ³n.
eports/explorer_snapshot.md, 
eports/dragon_bones.md, 
eports/active_scripts.md, 
eports/output_last_test.md, 
eports/mount_system_diagnosis.md, scripts/ServerScriptService/*, scripts/StarterPlayerScripts/*, patches/. Qu? cambi?: se exportaron scripts relacionados con Dragon/Flight/Mount/Collision/Sheep y reportes t?cnicos de DataModel/bones/mount. Qu? falta probar: Play manual para montar, caminar, despegar, volar y desmontar. Riesgos conocidos: no modificar Pasture/Homestead ni a?adir m?s l?gica a DragonFlightService.server.lua sin issue espec?fico.
- 2026-06-10: Snapshot tecnico del sistema Dragon exportado desde Roblox Studio MCP. Issue trabajado: solicitud directa del usuario, sin GitHub issue codex-ready. Archivos tocados: README.md, reports/*, scripts/ServerScriptService/*, scripts/StarterPlayerScripts/*, patches/. Que cambio: se exportaron scripts relacionados con Dragon, Flight, Mount, Collision y Sheep, mas reportes tecnicos de DataModel, bones y mount. Que falta probar: Play manual para montar, caminar, despegar, volar y desmontar. Riesgos conocidos: no modificar Pasture/Homestead ni anadir mas logica a DragonFlightService.server.lua sin issue especifico.

## Issue #2 - Snapshot CodexAvanceTest_Current

- 2026-06-16 21:17 -05:00: Se trabajo la Issue #2 `Preparar snapshot actual de CodexAvanceTest para revision`.
- Place inspeccionado: `CodexAvanceTest / Place1`, Studio en modo Edit, usando MCP de Roblox Studio.
- Archivos tocados: `STATUS.md`, `ROBLOX_STRUCTURE.md`, `CODEX_QUEUE.md`, `snapshots/CodexAvanceTest_Current/*`.
- Que cambio: se exportaron scripts actuales de `ServerScriptService.Homestead`, `StarterPlayer.StarterPlayerScripts` y `ServerScriptService.DragonRaidAutoTest` al snapshot local.
- Estado real documentado: el disparo con huevos ya existe como Fire v0 usando `InventoryService.Egg`, `SlingshotService`, `SlingshotController`, `SlingshotAnimateGuard` y atributo `SlingshotEggAmmo`.
- Sistemas encontrados: Pasture v1.2, Homestead v4 ChickenCarry, InventoryService, EggService, StorageService, SlingshotService, SlingshotController, SlingshotAnimateGuard, DragonRaidService y DragonRaidAutoTest.
- Que falta probar: no se hizo Play en esta tarea; falta prueba manual de recoger Egg, Storage, disparo Honda, consumo de Egg, bloqueos por CarryChicken/Storage y efectos de reset/death.
- Riesgos conocidos: DragonRaidAutoTest existe pero queda Disabled=true; DragonRaidService se conserva, pero no se ejecuta automaticamente; Fire v0 no tiene dano todavia; Honda sigue siendo Tool normal con Handle/RightGrip; el repo es snapshot, no fuente Rojo.

## Issue #3 - Auditoria de sincronizacion

- 2026-07-21 16:04 -05:00: Se trabajo la Issue #3 `Auditar sincronizacion actual Roblox Studio <-> GitHub`.
- Place inspeccionado: `CodexAvanceTest / Place1`, `PlaceId 84364645709785`, Studio en modo Edit, usando MCP de Roblox Studio.
- Archivos tocados: `reports/CURRENT_SYNC_AUDIT.md`, `STATUS.md`.
- Que cambio: se compararon todos los `Script`, `LocalScript` y `ModuleScript` del place activo contra `scripts/` y `snapshots/CodexAvanceTest_Current/` usando hashes SHA-256 del `Source` normalizado.
- Resultado: `NO SINCRONIZADO` con `19 MATCH`, `9 DIFFERENT`, `13 STUDIO_ONLY`, `12 REPO_ONLY` y `1 DUPLICATE_REPO_VERSION`.
- Que falta probar: no se exportaron ni reemplazaron scripts; sigue pendiente una tarea posterior para decidir que exportar o limpiar despues de revisar el informe.
- Riesgos conocidos: hay diferencias reales entre Studio y repo en Homestead y clientes; tambien hay restos `REPO_ONLY` del trabajo Dragon y una version conflictiva de `ServerScriptService.Pasture.M.Sheep`.

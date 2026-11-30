# V044 — Dragon Engine Multi-Variante & Preparación Gran Wyvern Oscuro

- **Rama Git:** `feat/wyvern-v044-multi-variant-engine` (desde `feat/wyvern-v043-ambient-idle` `5e7be2c`)
- **PlaceId:** `100008359356261` (**Place no publicado**)
- **Estado actual:** Fases **1, 2, 3 (Blender + FBX + validación)**, **4 (motor compartido multi-variante)** y **6/7 (arquitectura e integración de cámara compartida)** implementadas y verificadas. **Pendiente de autorización explícita del usuario para la subida de assets 3D/texturas de `Gran_Wyvern_Oscuro_Roblox.fbx` en Roblox Studio (`MeshImporter`, operación distinta de publicar el Place)** para completar las Fases 5 y 8 sobre la malla importada de Oscuro.

---

## 1. Fase 1 — Optimización geométrica y de texturas (Blender)

- **Archivo original preservado intacto:** [Gran_Wyvern_Oscuro.blend](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro.blend) (`298,429,653 B`, intacto en disco) y [Wyvern_Grande_Oscuridad_NMP.png](file:///E:/Games/Gran_Wyvern_Oscuro/textures/Wyvern_Grande_Oscuridad_NMP.png) (`2048×2048`, `8,588,452 B`, intacto).
- **Archivo definitivo de trabajo:** [Gran_Wyvern_Oscuro_Roblox_Work.blend](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro_Roblox_Work.blend) (`290,126,603 B`).
- **Reducción poligonal selectiva (`23,186 -> 14,312` triángulos, objetivo `13,000–15,000`):**
  - `Cuerpo_Material_0`: `20,101` tris (`10,680` verts) → **`12,839` tris (`7,049` verts)** (`sec_r = 0.16`, `main_r = 0.40`, protegiendo membranas alares `Ala_*`/`Garra_*`, cabeza/cuernos/lengua, articulaciones `maxWeight < 0.60`, costuras UV, línea media y bases de espinas).
  - `Cola_Material_0`: `2,570` tris (`1,454` verts) → **`958` tris (`648` verts)** (`sec_r = 0.18` sobre espinas caudales manteniendo bases y silueta de cola `606` tris).
  - `Cuernos_Material_0`: **`295` tris (`190` verts)** intacto.
  - `Cuerpo_Ojos_0`: **`220` tris (`122` verts)** intacto.
  - **Validación topológica y de pesos:** `0` agujeros abiertos en piel principal, `0` aristas no-manifold, `0` caras degeneradas, `0` vértices sin peso, `0` vértices con `> 4` influencias (pesos normalizados a `1.0`), Rest Pose intacta (`83` huesos).
- **Texturas y limpieza VFX:**
  - Normal Map reducido a `1024×1024`: [Wyvern_Grande_Oscuridad_NMP_1024.png](file:///E:/Games/Gran_Wyvern_Oscuro/textures/Wyvern_Grande_Oscuridad_NMP_1024.png) (`2,515,901 B`), asignado a `Material.001`.
  - Eliminados `4` bloques duplicados de `Ojo_Monstruoso_9.png.001..004`; `Material.001` y `Ojos` fijados a `OPAQUE` (`Alpha = 1.0`).
  - Los `19` objetos VFX invisibles (`Lanzallamas` `pasted__Fuego_1..12` y `Púas` `Púa_1..7`) quedan excluidos de las exportaciones FBX sin borrar fuentes.

---

## 2. Fase 2 y 3 — Animaciones extraídas y exportación FBX verificada

| Action (`24 FPS`) | Origen real verificado | Rango | Cierre (`max bone`) | Estado |
| :--- | :--- | :---: | :---: | :--- |
| `WyvernOscuro_Idle1` | `Take 001` Blender `[1..101]` (`Take[2..102]`) | `1..101` (`4.17 s`) | `0.00306 m` | Validada (`zero_eval = 0`, patas `Z=+0.0171 m`) |
| `WyvernOscuro_Idle2` | `Take 001` Blender `[338..438]` (`Take[339..439]`) | `1..101` (`4.17 s`) | `0.00310 m` | Validada (`zero_eval = 0`, patas `Z=+0.0171 m`) |
| `WyvernOscuro_Run` | `Take 001` Blender `[1109..1125]` | `1..17` (`0.67 s`) | **`0.00055 m`** | Deriva horizontal `-3.995 m` eliminada (ciclo en sitio) |
| `Wyvern_Oscuro_Flight_Transferred` | Conservada íntegra | `1..80` (`3.33 s`) | — | Activa en Blender, `335` F-curves |

- **FBX maestro para Roblox:** [Gran_Wyvern_Oscuro_Roblox.fbx](file:///E:/Games/Gran_Wyvern_Oscuro/Gran_Wyvern_Oscuro_Roblox.fbx) (`5,840,188 B`), reimportado y validado en `blender.exe -b`: `Skeleton` (`scale = 0.01`, **`83` huesos** conservando `Garra_Der_2_00` y `Ala_Der_2_1_040`), `4` mallas trianguladas (`14,308` tris tras reimportación FBX, `max_w = 4`), `1` UVMap por malla y texturas empaquetadas (`1024×1024` normal map + difuso + ojos).
- **Clips FBX independientes:** `E:\Games\Gran_Wyvern_Oscuro\roblox_clips\` (`WyvernOscuro_FlightLoop.fbx`, `WyvernOscuro_Idle1.fbx`, `WyvernOscuro_Idle2.fbx`, `WyvernOscuro_Run.fbx`).

---

## 3. Fase 4, 6 y 7 — Motor compartido multi-variante (`DragonProfiles`)

### Módulos creados/generalizados (`src/WyvernFlightV040/` + `FlightCamera`)
- **Nuevo registro:** `ReplicatedStorage/Config/DragonProfiles.lua` — define perfiles `Tierra` y `Oscuro` heredando de `WyvernV040Config`, manteniendo compatibilidad intacta para Tierra y calibración inicial de Oscuro (incluida corrección `HeadIKEndEffectorOffsetDeg = Vector3.new(105.0, 0.0, 0.0)` calculada desde ejes reales de `Cabeza_028` en `Idle1` respecto a Tierra).
- **Identidad y atributos:** `ReplicatedStorage/Shared/DragonAttributes.lua` (`VariantId`, `IsDragon`, `EntityId`).
- **Servidor multi-entidad:** `ServerScriptService/WyvernBootstrap.server.lua` y `MountAuthority.lua` — gestionan múltiples entidades independientes en `Workspace` (`wyvernfbx`, `GranWyvernOscuro`, dinámicas vía `ChildAdded`), sesiones globales únicas sin conflictos ni estado compartido, y bloqueo de doble montura simultánea.
- **Cliente multi-variante:**
  - `StarterPlayerScripts/DragonRigReplicator.lua`: resuelve perfil por dragón (`DragonProfiles.GetConfigForModel`), instancia `WyvernVisualRig` o `WyvernOscuroVisualRig` con culling y limpieza independientes.
  - `StarterPlayerScripts/DragonAnimations.lua` y `DragonMountSync.lua`: caché local por instancia `KeyframeSequence` (`cachedLocalAnimIds[kfs]`) soportando los 4 tracks (`Idle1`, `Idle2`, `Run`, `FlightLoop`) locales o por AssetId sin contaminar variantes.
  - `StarterPlayerScripts/DragonIK.lua`: soporte configurable de cadena caudal (`TailBoneNames`) y offsets de cabeza por variante.
  - `StarterPlayerScripts/WyvernClientMain.client.lua` y `WyvernInput.lua`: observación simultánea de todos los dragones en `Workspace`, asignación dinámica de física Config B, entradas y título de HUD al dragón actualmente montado.
  - `src/WyvernFlightV2/HybridV031/FlightCamera.client.lua`: ajuste mínimo exclusivo en `getWyvern()` y `ChildAdded` para detectar el dragón montado por el jugador local sin alterar física de cámara, inercia, sensibilidad ni FOV.

---

## 4. Pruebas automatizadas realizadas (Studio Play Solo)

- **Regresión `Tierra` (`Workspace.wyvernfbx`, `arch = V044`):** montura (`Owner = Cazador32262`), `GROUNDED_RUN` (`19.46 st/s`), despegue `FLIGHT` (`Y = 72.8`, `84.6 st/s`), deceleración hacia Hover (`33.5 st/s`), aterrizaje (`GROUNDED_IDLE` en `2.1 s`), desmontura limpia (`Owner = nil`, `SanityStrikes = 0`).
- **Coexistencia y cambio de dragón (`wyvernfbx` + entidad temporal `WyvernCoexistTest`):** ambos inicializados con `EntityId` propio (`Tierra_81f72c5d` y `Tierra_475815f6`); cambio de montura asignó `Owner = Cazador32262`, `SessionId = 2` a la segunda entidad dejando `wyvernfbx` en `Owner = nil / UNMOUNTED`.
  - Coste medido `1` dragón → `2` dragones: `+13` instancias servidor en `Workspace` (`4133 -> 4146`), `+1.09 MB` memoria total servidor (`4423.40 -> 4424.49 MB`), `HeartbeatTimeMs: 0.082 -> 0.090 ms`, `PhysicsStepTimeMs: 0.012 -> 0.050 ms`.
- **Consola (`Output`):** `0` errores o advertencias en scripts Wyvern V040/V044 ni en `FlightCamera` tras la corrección final de formato HUD en `WyvernInput.lua`.
- **Pendiente para cerrar Fases 3 (importación en Place), 5, 8 y 9 completo:** autorización del usuario para importar/subir las mallas y texturas de `Gran_Wyvern_Oscuro_Roblox.fbx` en Roblox Studio (`MeshImporter`), colocación de `GranWyvernOscuro` junto a Tierra, calibración final en Play (`Mount1_1`, `HeadIK`, cola, altura de reposo) y prueba conjunta Tierra + Oscuro.

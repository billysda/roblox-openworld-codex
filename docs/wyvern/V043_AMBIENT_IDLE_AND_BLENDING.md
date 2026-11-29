# Gran Wyvern V043 — Ambient Idle & Animation Blending

- **Rama Git:** `feat/wyvern-v043-ambient-idle` (desde `feat/wyvern-v042-dynamic-mount-ik` `17f11cd`)
- **PlaceId:** `100008359356261` | **Entidad:** `Workspace.wyvernfbx` | **Modo activo:** Config B (`ClientDelegated`)
- **Estado:** Implementado y verificado mediante telemetría automatizada en Studio Play Solo (dejado finalmente en `Edit` limpio). **Place no publicado**, **`WyvernIdle1` y `WyvernPlayerMounted` dejadas editables sin publicar**. Pendiente de confirmación visual manual humana en viewport enfocado de Studio.

---

## 1. Investigación y recuperación de `Idle1`

### Fuentes analizadas en `ServerStorage.RBX_ANIMSAVES.wyvernfbx` e historial del repositorio
1. **`idle1Dragonfbx_Skeleton|Take 001`** (`4578` keyframes, `190.7083 s`, `89` poses mapeando los `82` huesos de `WyvernVisualRig` + `5` nodos hoja FBX vacíos `Bone`, `Bone.001..Bone.004`):
   - Toma maestra FBX completa sin calibrar contra el plano horizontal de Roblox (`Cadera_01` oscila entre `(-166.95..-272.96)` y `(+163.02..+203.11)` con inclinación `-21.4°` respecto al suelo).
   - Al compararla fotograma a fotograma con la animación aprobada `Idle2` (`wyvern_idle2_from_hoy_Scene` / `rbxassetid://75734758471783`, extraída históricamente de **`Take[339..439]`**), se recuperó la transformación rígida exacta aplicada a `Cadera_01`: **`rootFix = Idle2[1].Cadera_01 * Take[339].Cadera_01:Inverse()`** (`+21.4°` de cabeceo en `X`, offset FBX `(0.00, -28.07, -49.18)` sobre escala `0.051186606288`).
2. **`idle1Dragon_Roblox_Level_Ground_Scene`** (`299` keyframes, `12.4167 s`, `Loop = false`):
   - Corresponde exactamente en rotaciones articulares a **`Take[2..300]`**, **pero** presentaba dos defectos heredados críticos documentados también en el historial (`idle2_orig_338_438_scaled` / `idle2_orig_338_438_exact` y `V041`):
     1. **Escala/altura de `Cadera_01` defectuosa:** `Cadera_01.Position` había sido dividida por `100` (`(0.012, -0.282, -0.419)`) manteniendo la inclinación cruda (`Rot = (3.6°, 0, 0)` frente a `25.6°` en `Idle2`). Al reproducirla directamente en Studio Play Solo sobre `WyvernVisualRig` (`Scale = 0.051186606288`), las patas se hundían **`-1.79` a `-2.09` studs por debajo de la plataforma `Y = 40.288`** (`Pata_Der_05 = 38.198..38.498`) y la cabeza bajaba `8` studs (`HeadY = 43.17`).
     2. **Corte de clip demasiado largo:** entre los fotogramas `Take[2..102]` (`4.1667 s`, `101` keyframes) el dragón respira suavemente en el sitio con cierre de loop casi exacto (`0.02°` / `0.003` st entre `Take[2]` y `Take[102]`), mientras que en `Take[103]` (`4.21 s`) ocurre un corte brusco de `48.53°` hacia otra acción con desplazamiento lateral, pasos y agachados de cuello hasta `-45.7°`.

### `Idle1` preparada y validada (`ReplicatedStorage.WyvernV040.Assets.WyvernIdle1`)
- Se conservaron **intactas** ambas fuentes originales en `ServerStorage.RBX_ANIMSAVES.wyvernfbx`.
- Se extrajo el ciclo **`Take[2..102]`** (`101` keyframes, **`4.1667 s`**, `Loop = true`, `Priority = Enum.AnimationPriority.Idle`) aplicando exclusivamente `rootFix` sobre `Cadera_01` (exactamente la misma corrección validada en `Idle2`).
- **Validación sobre `WyvernVisualRig` (`Scale = 0.051186606288`):**
  - Compatibilidad: `82 / 82` huesos del rig.
  - `Cadera_01`: `CadX = 0.000`, `CadY = [5.873..6.154]` st (respiración tranquila sin deriva global).
  - Contacto de patas: `Pata_Der_05 Y = [0.077..0.094]` y `Pata_Izq_015 Y = [0.078..0.093]` rel. `RootPart` (`+0.873..+0.879` st sobre `FloorY = 40.288`, idéntico a `Idle2`).
  - Puntas de ala: `R = 1.594`, `L = -0.224` rel. `RootPart` (por encima del suelo `-0.785`).
  - Amplitud suave de cabeza y cola: `HeadSpan = (0.69, 0.63, 0.30)` st (frente a `14.32` st en `Idle2`), `C7Span = (0.12, 0.45, 0.23)` st.
  - Montura `Mount1_1` (`Cuello_1_025`): `pitch = [1.1°..5.0°]`, `roll = [-3.0°..+3.8°]`, `maxDistHRP = 8.34 st` (`< 10.0 st`), punto inicial/final idéntico en `80` huesos al arranque de `Idle2`.

---

## 2. Sistema de reposo ambiental e integración IK (`DragonAnimations`, `DragonIK`, `DragonDynamics`)

1. **Blending en [DragonAnimations.lua](file:///e:/Games/clone/roblox-openworld-codex/src/WyvernFlightV040/StarterPlayerScripts/DragonAnimations.lua):**
   - `GROUNDED_IDLE` reproduce **`Idle1`** continuamente (`Looped = true`).
   - Un temporizador integrado en `Update(dt, ...)` dispara **`Idle2`** una sola vez (`Looped = false`, regreso automático `exitFade = 0.55 s` antes del fin del clip) tras intervalo aleatorio **`30.0..60.0 s`** configurable en [WyvernV040Config.lua](file:///e:/Games/clone/roblox-openworld-codex/src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua).
   - Prioriza `Idle2` ambiental desmontado multiplicando el intervalo por `AmbientIdleMountedIntervalMultiplier = 1.6` cuando hay jinete montado (`48..96 s` montado vs `30..60 s` desmontado).
   - Cualquier movimiento (`GROUNDED_RUN`, `TAKEOFF`, `FLIGHT` o velocidad horizontal `> 1.2 st/s`) suspende/reinicia el temporizador e interrumpe inmediatamente `Idle2` con crossfade suave (`AmbientIdleInterruptFadeSec = 0.22 s`).
2. **Compatibilidad dinámica de IK ([DragonIK.lua](file:///e:/Games/clone/roblox-openworld-codex/src/WyvernFlightV040/StarterPlayerScripts/DragonIK.lua) y [DragonDynamics.lua](file:///e:/Games/clone/roblox-openworld-codex/src/WyvernFlightV040/StarterPlayerScripts/DragonDynamics.lua)):**
   - **Fase `IDLE2_PRE` (`AmbientIdlePreFadeSec = 0.45 s`):** atenúa `headIKScale` (`1.0 -> 0.10`) y `tailScale` (`1.0 -> 0.20`) *antes* de iniciar `Idle2`, evitando tirones y cediendo el control a `Idle2` para sus giros amplios de cabeza y cola; al concluir `Idle2` recupera suavemente el peso hacia `Idle1`.
   - **En `Idle1`:** mayor respuesta IK sin perder respiración (`HeadIKWeightIdle1Mounted = 0.56`, `HeadIKWeightIdle1Unmounted = 0.62` con seguimiento vertical suave de jugador/cámara).
   - **Cola procedural:** moderada en tierra en reposo (`TailIdleMotionScale = 0.65`, atenuada a `20%` durante `Idle2`), omitiendo escrituras sobre `Bone.Transform` cuando `|yawZ|, |pitchX| < 1e-4` y manteniendo guardia anti-acumulación en `PreSimulation`. `Run` (`0.48`) y `FlightLoop` (`0.72` / Hover `0.65`) conservan su comportamiento V042.

---

## 3. Archivos modificados y paridad Repo ↔ Studio (`Edit`)

| Archivo / Módulo | Ruta Repo / Studio | Bytes | CRC32 | SHA-256 (LF) |
| :--- | :--- | :---: | :---: | :--- |
| `WyvernV040Config` | `src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua` ↔ `ReplicatedStorage.WyvernV040.Config.WyvernV040Config` | `9326` | `F134BFAE` | `724E79957FA40A65FBCA06EBBA494450840B76B9B78FA0F96E16A5B467496021` |
| `DragonAnimations` | `src/WyvernFlightV040/StarterPlayerScripts/DragonAnimations.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonAnimations` | `10837` | `322A0E08` | `AA3A5416BD8ECAD03051ADF23CA5F1EE99632932E2B1297F6B67D0746FF7213C` |
| `DragonIK` | `src/WyvernFlightV040/StarterPlayerScripts/DragonIK.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonIK` | `15661` | `182C9719` | `FC9441151D7CB1864D361B9613BCDFC21B9626DE68903AF569DAB882433DC269` |
| `DragonDynamics` | `src/WyvernFlightV040/StarterPlayerScripts/DragonDynamics.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonDynamics` | `6428` | `467A3838` | `60F005FC291753639C8BB95B99308412A1EB08112A5F8E10351436104181661E` |
| `DragonMountSync` *(intacta)* | `src/WyvernFlightV040/StarterPlayerScripts/DragonMountSync.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonMountSync` | `8571` | `77E1B221` | `703396FBCB887BD8A2FF97C308C7582B2CCA29CB1FAF17CB440E361C988738FC` |
| `FlightCamera` *(intacta)* | `src/WyvernFlightV2/HybridV031/FlightCamera.client.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernFlightV2.FlightCamera` | `25178` | `7E8596F8` | `F24A9047B5B31B4A2E99CA96B020B7CFF4A7EF0ABCC2BE3F90A41AC2A18F1A0D` |

---

## 4. Preparación para publicación manual (sin publicar aún)

Ninguna de las dos secuencias nuevas tiene `AssetId` permanente asignado (`Animations.Idle1 = ""`, `RiderMountedAnimationId = ""`); ambas quedan listas para publicación manual con la cuenta propietaria del juego (`75734758471783` / `100248502571220` / `96071143174783`):

1. **Publicar `Idle1`:**
   - **Ruta en Studio:** `ReplicatedStorage.WyvernV040.Assets.WyvernIdle1` (`KeyframeSequence`, `101` keyframes, `4.1667 s`, `Loop = true`, `Priority = Idle`).
   - En Studio (`Edit`), hacer clic derecho sobre `WyvernIdle1` → **Save/Export to Roblox...** (o abrirlo desde **Animation Editor** sobre una copia temporal del rig con `Scale = 0.051186606288`) y publicarlo con el propietario del Place conservando `Loop = true` y prioridad `Idle`.
   - Pegar el ID resultante en **`src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua`** y en Studio (`ReplicatedStorage.WyvernV040.Config.WyvernV040Config`):
     ```lua
     Idle1 = "rbxassetid://<ID_IDLE1>",
     ```
   - Conservar `WyvernIdle1` y las fuentes de `ServerStorage.RBX_ANIMSAVES.wyvernfbx` intactas como respaldo editable.
2. **Publicar `WyvernPlayerMounted`:**
   - **Ruta en Studio:** `ReplicatedStorage.WyvernV040.Assets.WyvernPlayerMounted` (`KeyframeSequence` R15, `Loop = true`, `Priority = Action`).
   - Exportar sobre un rig R15 y asignar su ID en `RiderMountedAnimationId = "rbxassetid://<ID_JINETE>"`.

---

## 5. Resultados de pruebas automatizadas y pendientes manuales

### Resultados en Studio Play Solo (intervalo temporal corto restaurado luego a `30..60 s`)
- **Pass 1 (Desmontado):** `InitAnim = Idle1`, `HRP dY = 0.0000`, patas sobre plataforma (`+0.879 / +0.873 st`); con IK OFF (`En = false, W = 0.000`), con IK ON mirando jugador a `20 st` (`En = true, SnoutDotPlayer = 0.937`); ciclo ambiental `Idle1 -> PreFade` (`PreMinW = 0.291`) `-> Idle2` (`Idle2MinW = 0.062`, barrido natural `8.20 st`) `-> Idle1` (`ReturnedIdle1 = true, RecoveredW = 0.617`).
- **Pass 2 (Montado -> Vuelo -> Desmontura):**
  - `MountedIdle1`: `anim = Idle1`, `WyvernPlayerMountedAnim` activa, `sync = 0.0100 st / 0.07°`, `ikW = 0.555`.
  - `MountedIdle2`: `sync = 0.0794 st / 0.81°`, `ikW = 0.069`.
  - Interrupción inmediata por movimiento (`InputOverride_Forward = 1`): transición a `Run` medida a los `0.35 s` (`runIKW = 0.475`, `runC7Right = +10.47 st`).
  - `FlightLoop`: `ikW = 0.720`, cola `c7Right = +0.24 st` vs `c7Left = -0.77 st`; aterrizaje a `LandedAnim = Idle1`.
  - Desmontura (`DismountRequest` + `0.9 s`): `UNMOUNTED/GROUNDED_IDLE`, `anim = Idle1`, `Sit = false`, cámara `Custom/Humanoid`, `mountedTrackLeft = false`, `Wyvern_SanityStrikes = 0`, servidor `Owner = nil`, `HRP_dY = 0.0000`.
- **Consola (`Output`):** `0` errores o advertencias en scripts Wyvern V040/V043 ni fallos de carga de animación.

### Prueba visual pendiente para aprobación humana
*(Nota: durante la sesión automatizada tras la reconexión de Studio las capturas de viewport captaron únicamente la capa HUD/GUI sin refresco de swapchain 3D en ventana minimizada/inactiva, por lo que toda verificación de geometría/patas/cabeza/cola se respaldó en telemetría exacta `Bone.TransformedWorldCFrame` dentro de Roblox Engine y requiere confirmación visual directa del usuario en viewport enfocado de Studio.)*

1. Observar en viewport activo de Studio `Idle1` en reposo desmontado (respiración, alas, patas en tierra y seguimiento suave de mirada al caminar alrededor del dragón).
2. Esperar el intervalo real `30..60 s` (o acortarlo momentáneamente) para confirmar visualmente la transición `Idle1 -> atenúa IK -> Idle2 -> retorno a Idle1`.
3. Montar con `E`, comprobar `Idle1`, transición a `Run`/`FlightLoop` interrumpiendo `Idle2`, cola procedural y desmontura con `X`.

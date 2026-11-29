# Gran Wyvern V042 — Dynamic 6-DOF Mount, R15 Rider Animation, Head Look IK & Procedural Tail

- **Rama Git:** `feat/wyvern-v042-dynamic-mount-ik` (creada desde `feat/wyvern-v041-physical-visual-stability` `b36f6c5`)
- **PlaceId:** `100008359356261` | **Entidad:** `Workspace.wyvernfbx` | **Modo activo:** Config B (`ClientDelegated`)
- **Estado:** Implementado y verificado mediante pruebas rápidas de telemetría y captura visual en Studio Play Solo (dejado finalmente en `Edit` limpio). **Place no publicado** y **`WyvernPlayerMounted` dejado editable sin publicar**. La aprobación visual y subjetiva final corresponde al usuario mediante prueba manual humana.

---

## 1. Resumen de arquitectura V042

Inspirada en el patrón de *How to Train Your Dragon* (HTTYD Roblox) manteniendo desacoplamiento físico-visual, integridad de cámara V031 y autoridad física de servidor:

1. **Montura dinámica 6-DOF (`DragonMountSync.lua`):**
   - Sustituye el límite vertical V041 (`deltaY * 0.55`, clamp `±0.90 st`) por seguimiento completo de **posición + orientación 6-DOF** contra el `Attachment Mount1_1` alojado bajo **`Cuello_1_025`** (`Pecho_3_024` queda únicamente como fallback por configuración).
   - **Por qué `Cuello_1_025` en lugar de `Pecho_3_024`:** en inspección FK previa sobre `Idle2`, `Run` y `FlightLoop`, `Pecho_3_024` inclinaba al jinete `+38.2°` hacia atrás en `Idle2` y `+34.0°` en `Run`, mientras `Cuello_1_025` con la rotación calibrada produce postura natural (`Idle2` suave, leve inclinación hacia adelante en `Run` y acompañamiento en alabeo aéreo).
   - En Config B local (`isClientDelegatedOwner`), calcula `hrpCF:ToObjectSpace(safeTargetCF)` aplicando únicamente a `WyvernRiderMountAttachment` bajo `wyvernfbx.HumanoidRootPart` (sin multiplicar doble escala `0.051186606288`, protegido por guardia anti-NaN y tope de seguridad `MountMaxDistanceFromHRPSecurity = 10.0` st).
   - En observadores remotos o Config A (`Server`), reparenta limpiamente `WyvernRiderMountAttachment` bajo `DragonRig.RootPart` con `rigRoot.CFrame:ToObjectSpace(safeTargetCF)`.
2. **Animación R15 de jinete (`WyvernPlayerMounted`):**
   - Creada `ReplicatedStorage.WyvernV040.Assets.WyvernPlayerMounted` (`KeyframeSequence`, `Loop = true`, `Priority = Enum.AnimationPriority.Action`, duración `2.40 s` con keyframes `0.00 / 1.20 / 2.40 s`).
   - Postura a horcajadas abierta alrededor del cuello (`Left/RightUpperLeg` `±39°` roll, `±20°` yaw, `+48°` pitch; `LowerLeg` `-58°`, `±5°`; brazos inclinados suavemente al frente sobre el nacimiento del cuello), con respiración sutil (`2.2°` en `UpperTorso`) y `HumanoidRootPart` con peso `0` (sin traslación raíz).
   - Mientras `Config.RiderMountedAnimationId == ""` (valor por defecto en pre-publicación), `DragonMountSync` la registra localmente en Studio mediante `KeyframeSequenceProvider:RegisterKeyframeSequenceAsync` / `RegisterKeyframeSequence`, reproduce sobre `SitAnim` (`Core`) sin romper `Humanoid.Sit = true` y la detiene/limpia completamente al desmontar.
3. **IK de cabeza y cuello (`DragonIK.lua`, `IKControl LookAt`):**
   - Sustituye `DragonIKStub.lua` (eliminado del repositorio y de Studio).
   - Cadena exclusiva `Cuello_2_026 -> Cabeza_028` (`Type = Enum.IKControlType.LookAt`, `SmoothTime = 0`, `Priority = 0`), **sin** escribir simultáneamente en `Cuello_1_025` (reservado al `Animator` y a `Mount1_1`).
   - Objetivo invisible, anclado y no colisionante `WyvernHeadLookTarget` (`CanCollide = false, CanQuery = false, CanTouch = false, Massless = true, CastShadow = false`).
   - Compensación de ejes FBX (`+X` derecha, `+Y` adelante por cuello, `-Z` vientre): `EndEffectorOffset = CFrame.Angles(math.rad(112.0), 0, 0)`.
   - Pesos conservadores por estado para preservar las animaciones originales (`HeadIKWeightIdle = 0.28`, `Run = 0.48`, `Flight = 0.72`, `Hover = 0.65`, `Diving = 0.28`, `Boost = 0.35`, `Unmounted = 0.32` dentro de `45` st), resorte `CFrameSpring`, límites (`±68°` yaw, `+35° / -42°` pitch), y guardia de cámara trasera (`HeadIKCameraBackAngleDeg = 42°` proyecta al frente y atenúa peso al `45%`).
   - Sin modificar `FlightCamera.client.lua` (únicamente lectura de `Workspace.CurrentCamera.CFrame`).
4. **Cola procedural en `PreSimulation` (`DragonIK.lua`):**
   - Cadena `Cola_1_076..Cola_7_082` con pesos crecientes normalizados hacia la punta, aplicando `CFrame.Angles(pitchX * w, 0, yawZ * w)` sobre `bone.Transform` con guardia anti-acumulación (`lastWritten == bone.Transform`).
   - Mapeo verificado sobre `RootPart` de `WyvernVisualRig`: `+X` local = derecha (Pitch), `+Y` local = eje caudal hacia la punta, `-Z` local = dorsal arriba (YawZ negativo gira la punta a `+X` derecha).
   - Uso de diferencia horizontal XZ (`dHeading`) e inclinación relativa en vector velocidad (`relVelY`) para evitar acoplamiento Euler/gimbal cuando el dragón alabea `±34°` en vuelo, y atenuación a pose original cuando `speed <= TailHoverMinSpeed (12 st/s)`.

---

## 2. Calibración aplicada tras inspección visual

- **Iteración 1 (observada en capturas laterales y 3/4 frente):** Con `MountBoneOffset = (0, 1.68, 0.53)`, `Euler = (59°, 0, 0)` y apertura de cadera `±23.8°`, el tronco superior encajaba bien pero la pelvis quedaba algo baja y las espinillas/zapatos (`X ≈ ±1.14 st`) recortaban ligeramente la cara lateral del cuello.
- **Iteración 2 calibrada (verificada en captura lateral):**
  - `Mount1_1` en `Cuello_1_025`: `Position = (0.000, 1.620, 0.880)`, `EulerYXZ = (57.0°, 0.0°, 0.0°)` (`MountBoneOffset` y `MountBoneEulerDeg` sincronizados en `WyvernV040Config.lua`).
  - `WyvernPlayerMounted`: piernas ensanchadas (`Left/RightUpperLeg` roll `±39°`, yaw `±20°`, pitch `+48°`; `LowerLeg` `-58°, ±5°`) llevando los pies a `X ≈ -1.47 / +1.64 st` completamente por fuera del cuello, y brazos ajustados (`UpperArm` pitch `18° / 17°`, `±14°`, `±12°`; `LowerArm` `42°, 0, ±12°`) apoyando manos sobre el inicio dorsal del cuello sin invadir cuernos/mandíbula.
- **Cola en vuelo alabeado:** se reemplazó `deltaRot:ToOrientation()` + `slipYawTerm` (que sufría cancelación por lag del resorte visual bajo alabeo) por heading horizontal XZ (`dHeading`) y ganancia `0.36`, logrando simetría verificada derecha/izquierda en vuelo (`+1.47 st` vs `-1.92 st`).

---

## 3. Archivos tocados y paridad verificada Repo ↔ Studio (`Edit`)

| Módulo / Archivo | Ruta Repo / Ruta Studio | Bytes | CRC32 | SHA-256 (LF) |
| :--- | :--- | :---: | :---: | :--- |
| `WyvernV040Config` | `src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua` ↔ `ReplicatedStorage.WyvernV040.Config.WyvernV040Config` | 8324 | `2299AE05` | `869C638B8865483D949B3A6483D1603BED39BC6AE856EDD197F4B47C0B626DE7` |
| `DragonIK` | `src/WyvernFlightV040/StarterPlayerScripts/DragonIK.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonIK` | 14555 | `34A5823A` | `D8D427A73155B75752D630DEB0924EF9AAA6B7D9E30F1E2D1B6299D35516203E` |
| `DragonMountSync` | `src/WyvernFlightV040/StarterPlayerScripts/DragonMountSync.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonMountSync` | 8571 | `77E1B221` | `703396FBCB887BD8A2FF97C308C7582B2CCA29CB1FAF17CB440E361C988738FC` |
| `DragonDynamics` | `src/WyvernFlightV040/StarterPlayerScripts/DragonDynamics.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernV040.DragonDynamics` | 6309 | `5A8B9323` | `757E041C94B5B6B3C8C10C224D3EB996A0C2ECE1F7D58B5ED88715DB19B910C8` |
| `FlightCamera` *(intacta)* | `src/WyvernFlightV2/HybridV031/FlightCamera.client.lua` ↔ `StarterPlayer.StarterPlayerScripts.WyvernFlightV2.FlightCamera` | 25178 | `7E8596F8` | `F24A9047B5B31B4A2E99CA96B020B7CFF4A7EF0ABCC2BE3F90A41AC2A18F1A0D` |

- Eliminado: `DragonIKStub.lua` (eliminado en Git y en Studio `StarterPlayerScripts.WyvernV040`).
- Verificado en `Edit`: `WyvernVisualRig:GetScale() == 0.051186606288`, `Mount1_1` en `Cuello_1_025`, `WyvernPlayerMounted` (`Loop = true`, `Priority = Action`).

---

## 4. Publicación manual de `WyvernPlayerMounted` (pendiente para el usuario)

`WyvernPlayerMounted` se dejó como `KeyframeSequence` editable sin publicar para respetar la regla de no publicar sin autorización:

1. Abrir **Roblox Studio** en el Place (`100008359356261`) en modo `Edit`.
2. Seleccionar un Rig R15 (ej. `Workspace.Player` o `Workspace.StarterCharacter`) o usar **Animation Editor** e importar desde la escena `ReplicatedStorage.WyvernV040.Assets.WyvernPlayerMounted` (o clic derecho sobre `WyvernPlayerMounted` → **Save/Export to Roblox...**).
3. Publicar la animación bajo la cuenta propietaria del juego (el mismo creador/grupo de `75734758471783` / `100248502571220` / `96071143174783`) conservando `Loop = true` y prioridad `Action`.
4. Copiar el ID numérico resultante y asignarlo en **`src/WyvernFlightV040/ReplicatedStorage/Config/WyvernV040Config.lua`** y en Studio (`ReplicatedStorage.WyvernV040.Config.WyvernV040Config`):
   ```lua
   RiderMountedAnimationId = "rbxassetid://<NUEVO_ID>",
   ```
5. Conservar `WyvernPlayerMounted` como fuente editable de respaldo bajo `ReplicatedStorage.WyvernV040.Assets`.

---

## 5. Resultados de pruebas rápidas y pruebas manuales pendientes

### Telemetría observada tras la última calibración (`DragonIK` `34A5823A`)
- **Montura en `Idle2`:** error de posición `0.0683 st` (`0.0190–0.0683 st` en pruebas), orientación `0.60°`; postura lateral verificada en captura visual sin penetración de piernas.
- **Carrera en tierra (`GROUNDED_RUN` giro derecha):** error de sync `0.1513 st`, desplazamiento lateral de punta de cola `Cola_7_082 = +6.61 st` (`+9.71–10.50 st` con mayor tiempo de giro).
- **Vuelo derecha (`FLIGHT_R`, `spd = 93.6`, `roll = -34.2°`, `hd = -48.5°/s`):** `Cola_7_082 = +1.47 st` (`rz` negativos progresivos).
- **Vuelo izquierda (`FLIGHT_L`, `spd = 129.7`, `roll = +34.3°`, `hd = +51.5°/s`):** `Cola_7_082 = -1.92 st` (`rz` positivos progresivos).
- **Consola y sanidad:** `Wyvern_SanityStrikes = 0`; 0 errores o advertencias en scripts Wyvern V040/V042.

### Cobertura en corrida previa a la última edición de cola
*(Verificada funcionalmente antes del último ajuste XZ-heading de cola; recomendable reconfirmar en prueba manual humana tras este ajuste):*
- Modo observador / Config A (`Wyvern_AuthorityMode = "Server"`): reparentado automático de `WyvernRiderMountAttachment` a `DragonRig.RootPart` (`posErr = 0.1462 st`, `angErr = 1.53°`) y retorno a `HumanoidRootPart`.
- `WyvernHeadLookIK`: giro izquierda/derecha, guardia de cámara trasera (`camYaw = +160°` proyectado al frente `Z = -0.95`, `ikW = 0.128`), y rastreo desmontado (`< 45 st` -> `W = 0.319`; `75 st` -> `W = 0.000`).
- Desmontura (`DismountRequest` con `sessionId` esperando `0.8 s`): estado `UNMOUNTED/GROUNDED_IDLE`, `Sit = false`, `UpDot = 1.000`, `WyvernPlayerMountedAnim` detenida, cámara restaurada a `Custom / Humanoid`, propiedad de red devuelta al servidor (`Owner = nil`), `dY = 0.0000` (sin rebote desmontado). *(En el smoke final a `0.5 s` tras vuelo de `130 st/s`, la consulta ocurrió antes de completarse la transición de aterrizaje/desmontura.)*

### Checklist pendiente para aprobación humana en Studio Play
1. Montar con `E`, girar la cámara suave y bruscamente (izquierda, derecha, mirando hacia atrás del dragón) y confirmar que la animación `Idle2` conserva su barrido orgánico y la cabeza sigue la mirada con naturalidad.
2. Evaluar visualmente en vista 3/4 y lateral el asiento del jinete (`Mount1_1`) en `Idle2`, `Run`, despegue, vuelo con alabeo y picada.
3. Probar transición `Vuelo -> Hover -> Desaceleración` y confirmar visualmente la suavidad de `Cola_1..7` al curvar y volver a la pose animada.
4. Desmontar con `X` en suelo quieto y tras carrera/aterrizaje, y verificar en otro cliente (Server+2 Players opcional) la vista de observador remoto y la sincronía tras publicar `WyvernPlayerMounted`.

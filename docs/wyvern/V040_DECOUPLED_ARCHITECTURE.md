# Gran Wyvern V040 — Decoupled Dragon Architecture (Config A & Config B)

**Branch:** `feat/wyvern-v040-decoupled-architecture` (desde `e559cf6` / `feat/wyvern-flight-v032-seamless-landing`)  
**PlaceId:** `100008359356261` (`Lugar de Cazador32262: 06202026_3`)  
**Estado:** Implementado en **Studio (`Edit` limpio verificado tras Play)**; Place **no publicado**. Requiere prueba manual interactiva humana (teclado, ratón real y cámara en viewport enfocado).  
**Modo activo por defecto:** **Config B (`ClientDelegated`)** — conmutación limpia a Config A (`Server`) mediante `WyvernV040Config.PhysicsAuthorityMode` o atributo `DT_Root:Wyvern_AuthorityMode`.

---

## 1. Desacoplamiento Estructural Físico-Visual

La arquitectura V040 separa por completo la entidad física replicada por red del rig esqueletal/visual instanciado en cliente (inspirado conceptualmente en la separación físico-visual de HTTYD Roblox, implementado con módulos propios compatibles con `FlightCamera.client.lua` V031):

```
Workspace.wyvernfbx (Entidad Física Ligera — 6 inst. Edit / 10 inst. Runtime)
├── Humanoid (R15, HipHeight=2.50, AutoRotate=false, EvaluateStateMachine=true, sin Animator)
├── HumanoidRootPart (Size=5.6 x 2.8 x 8.4, X=-131.640015, CollisionGroup="DragonBody")
│   ├── HumanoidRootWeld (WeldConstraint -> DT_Root)
│   ├── WyvernPromptAttachment (0, 4.2, -3.1) -> DT_NeckMountPrompt (ProximityPrompt [E])
│   └── [Runtime solo al simular] WyvernFlightAttachment + LinearVelocity + VectorForce + AlignOrientation
└── DT_Root (6 x 4 x 8, CanCollide=false, Massless=true — Hub de atributos para FlightCamera V031)

ReplicatedStorage.WyvernV040.Assets.WyvernVisualRig (Plantilla Cliente — 463 descendientes)
├── RootPart (Anchored=true al instanciarse, Massless=true, CanCollide/Touch/Query=false)
│   └── GroundFront (0,0,-6.0), GroundBack (0,0,6.5), GroundLeft (-3.2,0,0), GroundRight (3.2,0,0)
├── 5 MeshParts (Cuerpo_Ojos1_0, Cuernos_Material_0, Cuerpo_Material_0, Piedras_Material_0, Cola_Material_0) + SurfaceAppearance
├── 82 Bones + Motor6Ds + InitialPoses + AnimSaves
├── Animations (Idle2=75734758471783, Run=100248502571220, FlightLoop=96071143174783)
└── AnimationController -> Animator (migrado desde Humanoid)
```

### Calibración física y pivotes
- **Colisionador calibrado:** `HumanoidRootPart.Size = (5.6, 2.8, 8.4)` centrado bilateralmente sobre el eje X real de `RootPart` (`-131.640015`, corrigiendo el sesgo heredado de `+0.616` studs).
- **Plano de reposo en tierra:** `GroundHipHeight = 2.50` + mitad de altura (`1.40`) = `3.90` studs sobre el terreno, conservando el asiento visual del V032/Config A.
- **Compensación de pivote suelo vs vuelo:** En tierra `HumanoidRootPart` mantiene `Pitch = 0°` y `Roll = 0°` (solo Yaw erguido con `AlignOrientation` y `Humanoid.AutoRotate = false`, permitiendo giro estacionario en el sitio); `DragonRotation` adapta visualmente el rig en cliente usando 4 sondas (`GroundFront`, `GroundBack`, `GroundLeft`, `GroundRight`) mezclando suavemente mediante `pivotBlendSpring` entre suelo y vuelo.
- **Montura sin Seat nativo:** Se retiraron `DT_NeckSeat`, `DT_GroundCollider`, `DT_TorsoCollisionV022` y `DT_RootWeld`; el jinete se une por `Attachment` (`WyvernRiderMountAttachment`) + `RigidConstraint` (`WyvernRiderRigidConstraint`), aislado (`Massless = true`, `CanCollide/Touch/Query = false`, `CollisionGroup = "DragonRider"`), preservando `wyvernfbx.AssemblyMass = 92.20` constante con o sin jinete.

---

## 2. Protección de `FlightCamera.client.lua` (V031)

`StarterPlayerScripts.WyvernFlightV2.FlightCamera` permanece **100% sin modificar y habilitada** (`25178` bytes, `SHA-256 = f24a9047b5b31b4a2e99ca96b020b7cff4a7ef0abcc2be3f90a41ac2a18f1a0d`, `Enabled = true`):
- `DT_Root` conserva los atributos esperados (`Wyvern_MountState`, `Wyvern_RiderUserId`, `Wyvern_MountSessionId`, `Wyvern_MotionState`, `Wyvern_RunPhaseLocal`, `Wyvern_RunPhaseBase`, `Wyvern_RunPhaseRate`, `Wyvern_RunPhaseStamp`, `Wyvern_RunNominalSpeed`, `Flight_Roll`, `Flight_IsBoosting`, `Flight_BoostImpulseTick`).
- `WyvernInput` reutiliza `ReplicatedStorage.WyvernFlightV2.FlightAimState` y `Config.WyvernFlightConfig`.
- Los scripts legados V032 que entrarían en conflicto (`FlightController`, `FlightAnimationServerV022`, `Input`, `FlightAnimation`, `OrganicMotionR42`, `CollisionAudit`) están en `Enabled = false`.

---

## 3. Inventario de Módulos V040 (20 archivos — SHA-256 100% idéntico Repo ↔ Studio `Edit`)

| Destino en Studio | Archivo en Git (`src/WyvernFlightV040/...`) | Bytes | SHA-256 (`Studio == Repo`) |
|---|---|---:|---|
| `ReplicatedStorage.WyvernV040.Config.WyvernV040Config` | `ReplicatedStorage/Config/WyvernV040Config.lua` | 6174 | `e6948f0df946aee81262a6c083ea8afcf778196c639a8597c474fa76f7738cd4` |
| `ReplicatedStorage.WyvernV040.Shared.CFrameSpring` | `ReplicatedStorage/Shared/CFrameSpring.lua` | 2049 | `b801a9ade6c49357d7a7f2528a68dccf8386595a07cd61e437e4d6f76c971682` |
| `ReplicatedStorage.WyvernV040.Shared.DragonAttributes` | `ReplicatedStorage/Shared/DragonAttributes.lua` | 2501 | `1e833b7736b5b41fa1cc3f5cdec2074716b70194504848b360409941de226577` |
| `ReplicatedStorage.WyvernV040.Shared.GroundSensor` | `ReplicatedStorage/Shared/GroundSensor.lua` | 5027 | `896db4bf0b1b4b96646b32fc3f6ea1ddebf0b8b9620ed0c29245ce76dc66ab59` |
| `ReplicatedStorage.WyvernV040.Shared.Spring` | `ReplicatedStorage/Shared/Spring.lua` | 2221 | `be67340eb02fa5e05fa35e254742c48812160fc5c12ec356524fed171aa34378` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.DragonController` | `ReplicatedStorage/Shared/Motion/DragonController.lua` | 8342 | `58f7ccaf529629ada3260250d7ea46513486ed96972dfab862aacdccb9463b52` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.FlightPhysics` | `ReplicatedStorage/Shared/Motion/FlightPhysics.lua` | 15694 | `015e3d379d72e69777b7f3413f6c3e24d4b2edf228ed2577ed59cebc37e5c785` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.FlightVelocity` | `ReplicatedStorage/Shared/Motion/FlightVelocity.lua` | 5305 | `3aa8af54c22f8fa47cfba51a1969581b95058bcacf9e1c6629e9b0163bcf35ca` |
| `ReplicatedStorage.WyvernV040.Shared.Motion.GroundLocomotion` | `ReplicatedStorage/Shared/Motion/GroundLocomotion.lua` | 3436 | `f5e7138cb45b335899dc278b8a0abbb3b425a8b41bc90b1c0bfd49efb96f89a6` |
| `ServerScriptService.WyvernV040.MountAuthority` | `ServerScriptService/MountAuthority.lua` | 14783 | `54dc1c76879efd86f55748ce35d3b3a0adcd2622c1d81e98979ce62b35079ecc` |
| `ServerScriptService.WyvernV040.ServerSanityValidator` | `ServerScriptService/ServerSanityValidator.lua` | 6674 | `de58c22fcc917266ce1ec3d98cc7e6b179d7a9d0c1c0e0f49e5b671fb71dc75e` |
| `ServerScriptService.WyvernV040.WyvernBootstrap` | `ServerScriptService/WyvernBootstrap.server.lua` | 15690 | `3c6e5624682c9527021e9fdbdd6b817f2fe3cf9ac74cd7abb53e49c915d40d5e` |
| `StarterPlayerScripts.WyvernV040.DragonAnimations` | `StarterPlayerScripts/DragonAnimations.lua` | 5374 | `32386403d9f9fea32b9fe161779c4b4c297955688eac99427be7be3246a84085` |
| `StarterPlayerScripts.WyvernV040.DragonDynamics` | `StarterPlayerScripts/DragonDynamics.lua` | 5890 | `b5d7c6d507fc9cb4407a4ddf28402713c9b7b232af8044ca24d19f8f7c6421e1` |
| `StarterPlayerScripts.WyvernV040.DragonIKStub` | `StarterPlayerScripts/DragonIKStub.lua` | 3661 | `22486716eae0cbd82c890810de86c91eadbf0a2565d83da8306fae856ec18d4a` |
| `StarterPlayerScripts.WyvernV040.DragonMountSync` | `StarterPlayerScripts/DragonMountSync.lua` | 1797 | `ede88efd658cbcb23f602a2f7e86f833927010733cecdeb9093ff8ed5b705f71` |
| `StarterPlayerScripts.WyvernV040.DragonRigReplicator` | `StarterPlayerScripts/DragonRigReplicator.lua` | 3703 | `33332c5e64622972ab9fb88ceddaa4dd47510fc4b858bdbcb7e6ef1e60fd6a34` |
| `StarterPlayerScripts.WyvernV040.DragonRotation` | `StarterPlayerScripts/DragonRotation.lua` | 4106 | `df6f9104852d945724c59c0970161b2278fea06a3cb7ce94edacfae1d9c76707` |
| `StarterPlayerScripts.WyvernV040.WyvernClientMain` | `StarterPlayerScripts/WyvernClientMain.client.lua` | 10067 | `8243cbd0c7320b292cfd40550d6ba191813c9239b2be91761b80199840d79301` |
| `StarterPlayerScripts.WyvernV040.WyvernInput` | `StarterPlayerScripts/WyvernInput.lua` | 13441 | `bebc61c8a883e6cdb9f509bc855324131342a176ae4dd5a6194079024ab46efe` |

**Extensiones futuras preparadas:** `DragonIKStub.lua` (curvatura de cola y anticipación cuello/cabeza tras `Animator` en `PreSimulation`) y tabla de hooks en `DragonAnimations.lua` (`FlyIdle`, `FlyFlap`, `FlyGlide`, `FlyDive`) sin activar mecánicas no implementadas.

---

## 4. Comparativa Config A (`Server`) vs Config B (`ClientDelegated`)

Ambas configuraciones comparten los módulos `Shared.Motion.*` y **nunca corren simultáneamente**:

| Aspecto | Config A (`Server`) | Config B (`ClientDelegated`) — **Recomendada** |
|---|---|---|
| Propietario físico (`HRP:GetNetworkOwner()`) | `nil` (Servidor) | Jinete autenticado (`player`) mientras está montado; `nil` al desmontar/morir/salir |
| Latencia percibida de giro/vuelo/hover | Sujeta a ida/vuelta `FlightInput` (30 Hz) | **Instantánea en cliente** (`Heartbeat` local + constraints locales `WyvernClient*`) |
| Carga en servidor durante vuelo | `0.16 ms` Heartbeat / `0.15 ms` PhysStep | **`0.02 ms` Heartbeat / `0.02 ms` PhysStep** (**8× menos CPU**) |
| Seguridad anti-exploit | Autoridad física total en servidor | `ServerSanityValidator`: límites por estado (`MaxValidGroundSpeed = 54`, `MaxValidAirSpeed = 235`), cooldown de Boost, ventana de teleporte (`MaxTeleportGraceStuds = 14.0` + ventana deslizante `0.35s`), distancia de montaje (`MountPromptDistance + Margin`), desmontura solo en tierra |
| Observadores remotos | Leen `Rep_*` actualizados en servidor | Leen `Rep_*` validados por servidor (`ClientStateSync` 20 Hz + `ServerSanityValidator`); dueño lee atributos locales |

---

## 5. Benchmark Comparativo Medido en Roblox Studio Play Solo (V032 vs V040)

Mediciones reales tomadas vía `Stats`, `Workspace:GetRealPhysicsFPS()` y muestreo `Heartbeat`/`RenderStepped` (`1.0 s`) en el mismo Place (`100008359356261`) y entorno de prueba. *(Nota: en Play Solo, Roblox Studio limita a `30.0 FPS` cuando la ventana cliente no tiene foco y sube a `120.1 FPS` enfocada; la carga real de CPU/Física queda reflejada con precisión en `HeartbeatTimeMs` y `PhysicsStepTimeMs`).*

### 5.1 Huella Estática y Escalabilidad por Dragón Adicional (`+1 Wyvern` clonado temporalmente en Play)

| Métrica | V032 Legacy (`e559cf6`) | V040 Desacoplado (`Config A / B`) | Mejora V040 |
|---|---:|---:|---|
| Instancias físicas replicadas por servidor (`WyvDesc`) | `475` | **`10`** *(6 en Edit)* | **-97.9% (`47.5×` menos)** |
| Masa del ensamblaje físico servidor (`HRP.AssemblyMass`) | `20.4` *(sin `Humanoid` config calibrada)* | `92.2` *(constante con/sin jinete `Massless`)* | Masa estable aislada |
| Coste incremental servidor `+1 dragón` (`dInst` / `dMem`) | `+475` inst / **`+1.496 MB`** | `+11` inst / **`+0.172 MB`** | **-88.5% memoria servidor (`8.7×` menos)** |
| Coste visual cliente bajo demanda (`+1 WyvernVisualRig`) | Incluido en `475` obligatorios | `+464` inst / `+0.621 MB` *(solo dentro de culling `4000` st)* | Instanciación y culling locales |

### 5.2 Coste Dinámico en Play (Idle en suelo y Vuelo activo)

| Escenario | Servidor `HB_ms` | Servidor `PhysStep_ms` | Cliente `HB_ms` | Cliente `PhysStep_ms` | `DataSend` Cliente | Tracks `Animator` |
|---|---:|---:|---:|---:|---:|---:|
| **V032 Idle (Suelo)** | `0.06 ms` | `0.01 ms` | `0.22 ms` | `0.03 ms` | `0.6 Kbps` | `1` (`Idle2`) |
| **V040 Idle (Suelo)** | `0.11 ms` | `0.00 ms` | `0.19 ms` | *(no medido)* | `0.4 Kbps` | `1` (`Idle2`) |
| **V032 Vuelo Activo** | `0.39 ms` | `0.63 ms` | `0.33 ms` | `0.69 ms` | `3.7 Kbps` | `1` (`FlightLoop`) |
| **V040 Config A Vuelo** | **`0.16 ms`** | **`0.15 ms`** | `0.51 ms` | `0.29 ms` | `4.5 Kbps` | `1` (`FlightLoop`) |
| **V040 Config B Vuelo** | **`0.02 ms`** | **`0.02 ms`** | `0.80 ms` | `0.07 ms` | `4.6 Kbps` | `1` (`FlightLoop`) |

- **Vuelo V040 Config B vs V032:** reduce **`HeartbeatTimeMs` de servidor en 95%** (`0.39 -> 0.02 ms`) y **`PhysicsStepTimeMs` de servidor en 97%** (`0.63 -> 0.02 ms`).
- **Memoria base de proceso Play Solo:** ~`7.61–7.68 GB` totales de la sesión compartida del editor (incluye mapa completo, terreno y activos heredados del Place); durante el vuelo V032 aislado mostró `5.62 GB` al reabrir VM. Por ello, los deltas verificables apples-to-apples están en `HB_ms`, `PhysStep_ms`, `InstanceCount` y `+1 dragón` (`+1.496 MB` vs `+0.172 MB`).

---

## 6. Controles y Estados del Jugador

| Entrada | En Tierra (`GROUNDED_IDLE` / `GROUNDED_RUN`) | En Vuelo (`TAKEOFF` / `FLIGHT`) |
|---|---|---|
| **`E`** | Montar mediante `DT_NeckMountPrompt` (valida proximidad servidor) | — |
| **`W` / `S`** | Avanzar (trote `30` st/s) / — | Acelerar hacia crucero (`80`..`130` st/s) / frenado activo; soltar `W` decae a **Hover exacto (`0.00` deriva)** |
| **`A` / `D`** | Giro sobre el sitio o en marcha (`AutoRotate=false`, `75°/s`) | Alabeo hasta `35°` + guiñada coordinada con banking drag |
| **`Shift`** | Sprint terrestre (`39` st/s) | Boost aéreo con fases `START -> ACCELERATING -> SUSTAIN -> RELEASE -> RECOVERY` (`+50` st/s, cooldown `4s`) |
| **`Space`** | Despegue (`TAKEOFF` -> `FLIGHT`, `+16..18` st elevación) | Ascenso manual y cancelación inmediata de aterrizaje |
| **`Ctrl`** | — | Picada / descenso controlado (prioridad sobre cámara si está pulsado). En picada `-22°..-62°` hacia suelo caminable con `W` aterriza en `GROUNDED_RUN`; en Hover/lento o `Ctrl` moderado aterriza en `GROUNDED_IDLE` |
| **Ratón** | Cámara pesada `FlightCamera` V031 | `FlightAimState` orienta suavemente vuelo cuando no hay `Space`/`Ctrl` explícitos |
| **`R`** | — | Reset aéreo autoritativo en servidor (`SpawnPosition = (0, 300, 0)`) |
| **`X`** | Desmontura segura al costado (`SafeDismountCFrame`), limpia constraints y devuelve cámara | **Rechazada en aire** (`AIRBORNE`, mensaje en HUD) |

---

## 7. Hallazgos Críticos Corregidos Durante las Pruebas en Play

1. **Prioridad `Clear` de `Wyvern_TestInput*` y ventana `ResetCommand`:** `resetToAerialSpawn` concedía gracia después de `task.wait(0.05)` y no sincronizaba `Wyvern_ServerResetCF`, causando un falso strike `ground_speed_exceeded` en el primer frame aéreo. Corregido concediendo gracia antes de mover `HRP`, propagando `Wyvern_ServerResetCF` y comprobando reset al inicio del `Heartbeat` cliente.
2. **Evaluación de caída libre en `ServerSanityValidator` y teleports interpolados:** Usar `vel.Magnitude` en tierra penalizaba caminar por un desnivel (`40` st). Cambiado a velocidad horizontal `Vector3.new(vel.X, 0, vel.Z).Magnitude` en estados terrestres, y reforzada detección de teleports suavizados en NWO reduciendo `MaxTeleportGraceStuds = 14.0` + ventana deslizante `0.35s` (verificado atrapando salto cliente `+500 X` con `SanityStrikes=1`, `teleport_delta_exceeded`).
3. **Alcance y umbral de aterrizaje en picada:** `LandingRayLength` subió de `10.5` a `20.0` (habilitando el aviso HUD `<= 14` st) y `DiveLandMaxSpeed` de `95.0` a `195.0` para cubrir crucero (`130`) + picada (`+55`). Además `aimPitchCmd` ya no neutraliza `Space`/`Ctrl` cuando el usuario pulsa cabeceo manual explícito (`math.abs(verticalCmd) < 0.05`).

---

## 8. Procedimiento de Reversión / Rollback Completo a V032 (`e559cf6`) y Conmutación Config A ↔ B

### Conmutar entre Config B (`ClientDelegated`) y Config A (`Server`)
- En `ReplicatedStorage.WyvernV040.Config.WyvernV040Config`: cambiar `PhysicsAuthorityMode = "Server"` (Config A) o `"ClientDelegated"` (Config B), o en runtime cuando esté desmontado:
  ```lua
  Workspace.wyvernfbx.DT_Root:SetAttribute("Wyvern_AuthorityMode", "Server") -- o "ClientDelegated"
  ```

### Volver íntegramente a V032 (`commit e559cf6`)
El respaldo completo previo a V040 (JSON de 388 piezas + 82 huesos + 354 poses + 14 scripts con SHA-256) se conserva externamente en `E:\Games\backups\wyvern_pre_v040_v032_backup\`:
1. Con Roblox Studio en **`Edit`**, ejecutar en Studio Command Bar / MCP `execute_luau` el script:
   `E:\Games\backups\wyvern_pre_v040_v032_backup\restore_v032_to_studio.luau`
   (reconstituye `Workspace.wyvernfbx` a `470` descendientes con `DT_NeckSeat`, `DT_GroundCollider`, `DT_TorsoCollisionV022`, `DT_RootWeld`, desactiva `WyvernV040`, re-habilita `WyvernFlightV2.FlightController`, `FlightAnimationServerV022`, `Input`, `FlightAnimation`, `OrganicMotionR42` y `CollisionAudit`).
2. En el repositorio Git:
   ```powershell
   git checkout e559cf6
   ```

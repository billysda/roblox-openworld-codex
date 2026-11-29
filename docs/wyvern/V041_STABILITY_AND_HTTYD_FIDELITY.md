# Gran Wyvern V041 — Corrección de Estabilidad y Fidelidad Arquitectónica HTTYD

**Branch:** `feat/wyvern-v041-physical-visual-stability` (desde `feat/wyvern-v040-decoupled-architecture` `1647e08`)  
**PlaceId:** `100008359356261` (`Lugar de Cazador32262: 06202026_3`)  
**Estado:** Implementado y verificado en **Studio (`Edit` limpio tras Play)** en Config B (`ClientDelegated`, activa por defecto) y Config A (`Server`). Place **no publicado**. Requiere prueba manual humana en viewport enfocado para confirmación visual final en juego real.

---

## 1. Causa Raíz Demostrada del Rebote y Suspensión sobre el Terreno

La inspección simultánea física/visual y las capturas de pantalla en Play Solo demostraron que:

1. **Causa raíz principal (`Model:GetScale()` en `WyvernVisualRig`):**
   - El modelo original `Workspace.wyvernfbx` (y `ServerStorage.WYVERN_PRISTINE_ORIGINAL_BACKUP`) tiene **`Model:GetScale() = 0.051186606288`** (`1 / 19.53636`), y todas las animaciones permanentes (`Idle2 = 75734758471783`, `Run = 100248502571220`, `FlightLoop = 96071143174783`) contienen traslaciones FBX del hueso raíz **`Cadera_01`** en rango `-28..-55` (verificado en `ServerStorage.RBX_ANIMSAVES`: `wyvern_idle2_from_hoy_Scene KF1.CaderaPos = (1.17, -28.24, -49.91)`), ya que Roblox escala las traslaciones de `Pose.CFrame` por `Model:GetScale()`.
   - En **V040**, al crear `ReplicatedStorage.WyvernV040.Assets.WyvernVisualRig` mediante `Instance.new("Model")`, este quedó con **`Model:GetScale() = 1.0000`** mientras contenía los `MeshPart` y huesos ya escalados a `0.05118661`. En consecuencia, `AnimationController.Animator` aplicaba la traslación animada de `Cadera_01` a **`19.536×`** su magnitud real:
     - `Idle2`: `Cadera_01` oscilaba verticalmente **`42.08` studs** por ciclo (`Y = 63.89 .. 105.97` sobre plataforma `Y = 40.288`, es decir **`23` a `65` studs suspendido en el aire**).
     - `Run`: `Cadera_01` subía a `Y = 104.72 .. 118.51` (`d = 13.79` studs).
     - `FlightLoop`: `Cadera_01` subía a `Y = 99.78 .. 101.75` (`d = 1.97` studs).
   - Mientras tanto, `HumanoidRootPart` (`Y = 44.1882`, `d = 0.0000`), `DT_Root` (`Y = 42.9581`, `d = 0.0000`) y `DragonRig.RootPart` (`Y = 41.0730`, `d = 0.0000`) permanecían estáticos e inmóviles sobre `Wyvern_Ground_Contact_Platform` (`Y = 40.288`).
   - En el vídeo de ~6.6 s del usuario (`6.6 / 4.17s ≈ 1.58` ciclos de `Idle2`), la malla skinned deformada por `Cadera_01` se observaba suspendida muy por encima del suelo rebotando verticalmente una y otra vez.

2. **Factores secundarios de estabilidad corregidos con fidelidad HTTYD:**
   - **Propiedades físicas del colisionador (`Elasticity = 0.50` / `Friction = 0.20`):** `CustomPhysicalProperties` era `false`, provocando restitución elástica ante aterrizajes o caída inicial (`Edit` estaba en `Y = 45.0112`, `+0.82` st sobre el plano de reposo `44.1882`). Calibrado con `Density = 0.70`, `Friction = 0.85`, `Elasticity = 0.0` y spawn exacto en `Y = 44.1882`.
   - **Política de estados `Humanoid`:** Faltaba deshabilitar `FallingDown`, `Ragdoll`, `GettingUp`, `Swimming`, `Flying`, `PlatformStanding` y `StrafingNoPhysics` tanto en servidor como en cliente (Roblox no replica `SetStateEnabled` del servidor al cliente, causando que `FallDown=true` y `Ragdoll=true` permanecieran activos en cliente hasta `GroundLocomotion:Enter`). Aplicada la política de `HumanoidStatesClient` de HTTYD en servidor (`WyvernBootstrap`) y cliente (`WyvernClientMain` y `GroundLocomotion`).
   - **Orden de inicialización de `DragonMountSync`:** `DragonRigReplicator` clona y alinea `DragonRig.PrimaryPart` al `hrp.CFrame * VisualRootOffsetFromHRP` antes de construir `DragonDynamics`/`DragonMountSync` para capturar `restBoneLocalY` en el marco real del dragón.
   - **Evaluación de masa (`92.20` vs `20.412` en V032):** Verificado que `5.6 * 2.8 * 8.4 * 0.70 = 92.1984` frente a `3.6 * 1.8 * 4.5 * 0.70 = 20.412`. Se mantiene el volumen calibrado `5.6 x 2.8 x 8.4` con `Elasticity = 0.0` y `Friction = 0.85` porque evita hundimientos de patas/alas y el `VectorForce` antigravedad escala automáticamente con `AssemblyMass`.

---

## 2. Mediciones Antes (V040) vs Después (V041) en Roblox Studio Play

Suelo de referencia en spawn: `Workspace.Wyvern_Ground_Contact_Platform` (`Y = 40.288`), reposo calibrado `HumanoidRootPart` (`Y = 44.1882`, `HipHeight = 2.50`), suelo Baseplate tras vuelo (`Y = 0.000`, reposo `Y = 3.900`).

| Métrica medida en Play | V040 Antes (`RigScale = 1.0000`) | V041 Después (`RigScale = 0.05118661`) |
|---|---|---|
| `HRP.Position.Y` desmontado en spawn (`4.2s` / `2.2s`) | `44.1882..44.1882` (`d = 0.0000`) | `44.1880..44.1880` / `44.1882..44.1882` (`d = 0.0000`) |
| `DT_Root.Position.Y` desmontado | `42.9581..42.9581` (`d = 0.0000`) | `42.9581..42.9581` (`d = 0.0000`) |
| `DragonRig.RootPart.Y` desmontado | `41.0730..41.0730` (`d = 0.0000`) | `41.0728..41.0728` (`d = 0.0000`) |
| **`Cadera_01` (hueso raíz `Idle2`)** | **`63.89 .. 105.97` (`d = 42.08` st en aire)** | **`45.07 .. 47.23` (`d = 2.15` st respiración en suelo)** |
| **`Cadera_01` (`Run`)** | `104.72 .. 118.51` (`d = 13.79` st) | **`47.16 .. 47.87` (`d = 0.71` st)** |
| **`Cadera_01` (`FlightLoop`)** | `99.78 .. 101.75` (`d = 1.97` st) | **`46.91 .. 46.93` (`d = 0.02` st)** |
| Garras/Puntas de ala mínimas (`Ala_Izq_3_2_070`, `Pata_Der_05`) | Elevadas +23..+65 st sobre suelo | `40.881` / `41.160` sobre plataforma `Y = 40.288` |
| **Config B (`ClientDelegated`) Ciclo 1 post-desmontura (`2.2s`)** | *(rebotes visuales `d = 42.10` st `23.61..65.71`)* | `HRP = [3.8985..3.8985] (d = 0.0000)`, `Rig d = 0.0000`, `Cadera = [5.26..6.94] (d = 1.68 st)` |
| **Config B (`ClientDelegated`) Ciclo 2 post-desmontura (`2.0s`)** | — | `HRP = [3.9063..3.9063] (d = 0.0000)`, `Rig d = 0.0000`, `Cadera = [4.96..6.67] (d = 1.70 st)` |
| **Config A (`Server`) Ciclo 3 post-desmontura (`2.0s`)** | — | `HRP = [3.9063..3.9063] (d = 0.0000)`, `Rig d = 0.0000`, `Cadera = [4.79..6.95] (d = 2.15 st)` |

*(Nota observada durante las pruebas de ciclo: en Config B Ciclo 1, un intento inmediato de desmontura tras tocar tierra en un fotograma previo a que la velocidad vertical replicada bajase de `10` st/s devolvió `VERTICAL_VELOCITY` hasta estabilizar ~0.2 s después en `GROUNDED_IDLE`).*

---

## 3. Cambios Realizados y Hashes SHA-256 Verificados (Repo ↔ Studio `Edit`)

1. **`ReplicatedStorage.WyvernV040.Assets.WyvernVisualRig`**: reconstruida la envoltura `Model` preservando **`Scale = 0.051186606288`** (`WyvernVisualRig:ScaleTo` sobre shell vacío antes de reparentar los `463` descendientes, `0` variación en tamaños de `MeshPart` o huesos).
2. **`Workspace.wyvernfbx.HumanoidRootPart` / `DT_Root`**: calibrados en reposo exacto en `Edit` (`Y = 44.1882` / `42.9581`) con `CustomPhysicalProperties = (0.70, 0.85, 0.0, 1.0, 1.0)`.
3. **Scripts actualizados (6 archivos, paridad 100% SHA-256 Repo ↔ Studio):**

| Archivo (`src/WyvernFlightV040/...`) | Bytes | SHA-256 (`Studio == Repo`) | Cambio |
|---|---:|---|---|
| `ReplicatedStorage/Config/WyvernV040Config.lua` | 6616 | `eb966a4f6c20557ac035231bcf51f5015db32a3f94f00c657de2939620e6a0e9` | `ExpectedRigScale`, `ColliderPhysicalProperties` (`Elasticity=0`), `HumanoidAllowedStates` |
| `ReplicatedStorage/Shared/Motion/GroundLocomotion.lua` | 3840 | `3dde4121b0fb3a621cedafd13e6f26a6dc9072d368fbcaa637a33d9c985e2108` | `ApplyHumanoidStatePolicy` (patrón `HumanoidStatesClient` HTTYD) |
| `ServerScriptService/WyvernBootstrap.server.lua` | 16083 | `0878fc0a1e3c11a62a8cb7646d617712733b5094f65c6a87e7c4b772fd46506f` | `CustomPhysicalProperties`, política Humanoid en servidor y helper unificado `settleGroundedState()` |
| `StarterPlayerScripts/DragonRigReplicator.lua` | 4361 | `86c6e448b98508c5e77dfd7837c27c426cbb0be03486a79e8b2ae3c0058a31b0` | Guarda automática de `rigClone:GetScale() == wyvernModel:GetScale()` y alineación inicial antes de `DragonDynamics` |
| `StarterPlayerScripts/DragonRotation.lua` | 3966 | `c33b645d15a627bb27586db4604fc65440a229f744e80c0416e04ce344b2df11` | Helper único `applyVisualPivot` para evitar duplicación suelo/aire |
| `StarterPlayerScripts/WyvernClientMain.client.lua` | 10285 | `dda0d071eb7cc0928c37c85f88e080fde510ed421caeca4a3e697ffa440998c6` | Aplica `ApplyHumanoidStatePolicy` también en cliente (`watchWyvern`) |

- **`StarterPlayerScripts.WyvernFlightV2.FlightCamera`:** sin modificar (`25178` bytes, `Enabled = true`, SHA-256 `f24a9047b5b31b4a2e99ca96b020b7cff4a7ef0abcc2be3f90a41ac2a18f1a0d`).

---

## 4. Diferencias Arquitectónicas Restantes Respecto a HTTYD

1. **Propiedad y creación del `Humanoid`:** En el dump cliente/replicado de HTTYD (`68541afb-...`), cada dragón pertenece a un jugador bajo `WORLD_DRAGONS/<UserId>`, por lo que `DragonDynamics` crea el `Humanoid` **localmente solo cuando `IsLocalOwner` es true** y `DragonAutonomy` lo camina tras el dueño en cliente cuando está desmontado (`ServerScriptService` no es observable en el `.rbxlx` exportado de HTTYD, por lo que su lógica autoritativa de servidor para dragones sin dueño no puede confirmarse directamente). En nuestro juego el Gran Wyvern es único/compartido en el mundo, inicia sin jinete con `NetworkOwner = nil` y soporta además Config A (`Server`); por ello mantenemos **un único `Humanoid` compartido** controlado solo por servidor cuando está desmontado o en Config A y solo por el cliente dueño en Config B (evitando tener dos `Humanoid` activos simultáneamente).
2. **`DragonAutonomy` (seguimiento autónomo desmontado):** En nuestro juego el Wyvern desmontado permanece aparcado estacionario (`WalkSpeed`/`Move(Vector3.zero)`) con `ProximityPrompt [E]` en lugar de seguir al jugador como mascota autónoma.
3. **`PivotOffset` dinámico vs offset calibrado en `DragonRotation`:** HTTYD almacena `RootPart:GetAttribute("PivotOffset")` (`DeadlyNadder.RootPart.PivotOffset`) y `ModelRoot.PivotOffset` e interpola entre suelo y vuelo mediante `PivotOffset:Inverse()`; V041 mantiene la transformación equivalente sin doble altura en `applyVisualPivot` conservando compatibilidad de cámara `DT_Root` y compensando la escala `0.05118661` sin tocar los assets `Idle2`/`Run`/`FlightLoop`.
4. **Cámara:** Se conserva íntegramente la cámara pesada `FlightCamera.client.lua` V031 (`DT_Root` + `FlightAimState`) en lugar de `DragonMountCamera` de HTTYD.

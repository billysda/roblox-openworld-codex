# Gran Wyvern de Tierra — Hybrid v0.3, instalación condicionada

**Modelo exclusivo:** Workspace.wyvernfbx. Place 100008359356261.
**Estado:** módulo y generador de parche escritos; comprobación estática de anclas sobre referencia remota. **NO instalado ni probado en Studio.**
**Fuente real:** el Place vivo y el experimento Humanoid local (Config A), no el snapshot remoto antiguo. La rama local experiment/wyvern-humanoid-step-v025 y los arreglos recientes de cámara/Input/animación no aparecían en las ramas remotas al crear esta entrega. No sobrescribirlos.

## Objetivo

Reproducir exactamente la locomoción que el usuario aprobó con Humanoid R15, HipHeight=3.00, carrera 30 y sprint 39, y conservar vuelo R4.1/R4.2. Una sola criatura, un único Animator, una sola autoridad de movimiento.

- Grounded/recovery: Humanoid.EvaluateStateMachine=true; LinearVelocity y AlignOrientation deshabilitados, VectorForce de apoyo deshabilitado. Humanoid resuelve escalones, suelo y caída. No hay frenado Spherecast legado en carrera.
- Flight/approach/landing/takeoff: Humanoid.EvaluateStateMachine=false; vuelo existente conserva sus cálculos. Humanoid se activa al llegar a la altura de apoyo calibrada. Espacio inicia TAKEOFF con velocidad y rumbo reales.
- Si pierde suelo en tierra, no salta automáticamente al vuelo. El estado Ground Recovery mantiene Humanoid activo y gravedad natural.
- No destruir Humanoid al desmontar; la IA futura podrá usar el mismo sistema de tierra. Suspensión por distancia no implementada ni benchmark de memoria realizado.
- A/D dirige el avance con AutoRotate. **Giro en el sitio sin W no implementado** en este prototipo: no introducir otra fuerza de orientación que compita con Humanoid.

## Archivos

- src/WyvernFlightV2/HybridV030/HybridGroundV030.lua -> ModuleScript ServerScriptService.WyvernFlightV2.HybridGroundV030
- src/WyvernFlightV2/HybridV030/make_hybrid_candidate.py -> genera dos candidatos y diffs a partir de Source vivo, nunca modifica originales.
- Este README.

## Instalación por Antigravity (NO hacer pruebas largas)

1. Detener Play si está activo. Guardar copia completa recuperable del proyecto experimental y copia de trabajo aislada, verificando que contiene el verdadero wyvernfbx. No guardar/publicar sobre producción. Conservar el clon Humanoid validado como referencia de configuración (puede estar en un Place aparte).
2. Exportar una sola vez el Source actual de FlightController y FlightAnimationServerV022, y hashes de FlightCamera, Input, ambos FlightAimState, servidor animación, y módulos relevantes. No restaurar snapshots. Comprobar también scripts que referencien explícitamente AnimationController.Animator, por ejemplo código R4.2/OrganicMotion; si los hay, reportar antes de aplicar. La cámara y el Input corregidos NO se reescriben.
3. Ejecutar el generador sobre los archivos recién exportados:
   python src/WyvernFlightV2/HybridV030/make_hybrid_candidate.py --flight "<Source real de FlightController>" --animation "<Source real de FlightAnimationServerV022>" --out-dir "<directorio nuevo>"
   Requiere anclas exactas y genera FlightController.server.lua, FlightAnimationServerV022.server.lua y sus diffs. **Si falla, DETENER, entregar ambos Sources a ChatGPT y el error. No adaptar a ciegas ni repetir.** Los hashes impresos son del texto UTF-8 con saltos de línea normalizados, no de bytes de archivos originales.
4. En la copia del Place, aplicar al único Workspace.wyvernfbx la estructura física de la Config A que FUNCIONÓ en el clon. Copiar las propiedades, forma, dimensiones y transformaciones relativas verificadas de HumanoidRootPart y su unión al ensamble; no adivinar desplazamientos. Debe apuntar al mismo rumbo que DT_Root. El humanoide debe reconocer HRP como RootPart. Mantener DT_Root con su nombre, las mallas, RootPart, 82 huesos, Motor6D, DT_RootWeld y DT_NeckSeatWeld intactos. Config A observada: HRP 3.6×1.8×4.5, RootPriority=127, DT_Root.Massless=true; validar contra clon vivo. Todos los BaseParts visuales y demás colliders (incluidos DT_Root, antiguo DT_TorsoCollisionV022 y DT_GroundCollider) deben quedar sin colisión; HRP único collider sólido, también en vuelo en esta primera prueba. No destruir las piezas antiguas. Mantener propiedades del asiento/rider, no cambiar su weld.
5. Humanoid guardado en Edit: RigType=R15, HipHeight=3.00, RequiresNeck=false, AutomaticScalingEnabled=false, EvaluateStateMachine=false, Health>0, AutoRotate=true. Ajustar propiedades compatibles con Config A, sin cambiar tamaño ni posición por script al Play. Calibrar el offset HRP respecto a DT_Root a partir de la configuración que aprobó el usuario, revisando que las patas no queden elevadas al aumentar HipHeight. HRP centro en llano = HipHeight + Size.Y/2; el módulo calcula altura equivalente de DT_Root usando la relación medida. No añadir otro Humanoid al mismo dragón.
6. En Edit, mover el Animator EXISTENTE de AnimationController a Humanoid una sola vez, eliminar únicamente el AnimationController vacío tras confirmar referencias. No crear otro Animator. El candidato modifica solo la ruta del Animator en el servidor de animaciones vivo; preserva el registro temporal Studio y sus IDs/telemetría. Confirmar el cliente antiguo FlightAnimation sigue Disabled, y FlightAnimationServerV022 activo. Idle2/Run aún requieren IDs numéricos reales para publicar; no inventar ni publicar assets automáticamente. La prueba de Animator bajo Humanoid había quedado incompleta, por lo que la reproducción visual es pendiente del usuario.
7. Instalar el ModuleScript nuevo junto a FlightController y aplicar únicamente los dos candidatos revisados a sus destinos existentes. El antiguo GroundCollisionV022 deja de ser invocado, puede conservarse sin ejecutar. El script original de cámara/Input se vuelve Enabled en la copia integrada si estaban deshabilitados por el experimento; restaurar sus fuentes EXACTAS, sin reescribirlas.
8. Aislar/deshabilitar WyvernHumanoidTestHarness, WyvernHumanoidTestInput y retirar de Workspace el clon/pista de prueba en la copia integrada (guardarlos en respaldo/Place experimental si hacen falta). No dejar dos dragones o dos cámaras en la sesión del usuario. No destruir trabajos importantes.
9. **Finalizar en Edit. No iniciar Play para pruebas, no video_capture, no pruebas de vuelo o carrera, no ciclos de diagnóstico.** Hacer solo una comprobación breve de instalación en Edit: modelo único, un Animator bajo Humanoid, HRP editable, estado de scripts y hashes, candidato instalado. Si algo no coincide, reportar el primer bloqueo y detenerse. El usuario realiza todas las pruebas reales.
10. Entregar ruta de copia, hashes antes/después, diff, cambios de estructura y bloqueos si existen. Versionar los Sources efectivos en una rama de integración después de revisar, no merge ni publish.

## Aceptación MANUAL del usuario

- F5: vuelo inicial, mouse aim, W/S, boost, cámara y jinete.
- Ctrl: aproximación y aterrizaje; Idle2 y cámara libre.
- W / Shift+W: Run 30/39, escalar el borde real Terrain, escalón de 2/3 studs, pared alta que bloquee, no vuelo accidental, no flotación.
- A/D durante carrera; cámara orbital no gira el cuerpo. Soltar W -> Idle2.
- Space: despegue y vuelta a R4.1/R4.2; repetir aterrizaje. Si hay error, aportar una captura/Output o un video breve si el usuario decide.
- No considerar versión aprobada hasta confirmación visual. Riesgos específicos: diferente raíz/masa/contactos puede modificar respuesta del vuelo, animator bajo Humanoid puede necesitar adaptación de pistas, HipHeight y offset pueden elevar garras, cámara aim de transición y colisión HRP en vuelo requieren comprobación.

## Fuentes
https://create.roblox.com/docs/reference/engine/classes/Humanoid
https://create.roblox.com/docs/reference/engine/classes/Animator

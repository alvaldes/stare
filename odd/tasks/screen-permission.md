# Stare — el permiso de pantalla se pregunta sin capturar la pantalla

Objetivo: la app deja de hacer una captura real sólo para saber si tiene Screen Recording. El
estado se lee sin preguntar, la captura real se hace cuando el usuario la pide o cuando captura
de verdad, y abrir el board no dispara ningún diálogo del sistema.

Origen: `odd/backlog.md` → "The board's captures arrive uninvited, and the permission that asks
for them is invisible", punto 1. Dueño, 2026-12-02: *"abri el board y me pidio este permiso:
«Stare is requesting to bypass the system private window picker and directly access your screen
and audio». si este es un permiso que se necesita entonces debe estar en permisos de settings y
debe de pedirse en la guia de inicio."*

Lo que el mapeo encontró (evidencia, no supuesto):
- El board no captura nada al abrirse: `OverlayController.openBoard` (L1381) dice explícitamente
  que abrirlo no necesita permiso.
- El diálogo lo dispara **la sonda**: `ScreenRecordingPermission.refresh()` (L121-137) llama
  `canCapture()` cuando `preflight()` es true, y `canCapture()` es una captura real
  (`SCShareableContent.excludingDesktopWindows` + `SCScreenshotManager.captureImage`, en
  `CaptureService` ~L280-325). En macOS 15 usar esas APIs sin el picker compartido muestra ese
  aviso.
- Quién refresca sin que el usuario pida nada: `PermissionProbe` en `didBecomeActive`
  (`SettingsView.swift` L96-124) — y abrir el board activa la app (`OverlayController` L1394) —
  más el timer de la guía (`OnboardingWindowController` L128-146) y el `.onAppear` del panel
  (`SettingsView.swift` L2328).
- El panel **Permissions ya existe** con sus tres estados y sus dos botones
  (`SettingsView.swift` L2305-2345), y la guía **ya pide** Screen Recording como su único task
  (`OnboardingView`, artboard `design/setup-guide/03-permission-checklist.html`). El hueco no es
  un paso nuevo: es la sonda.

Rama: se implementa en el worktree `../stare-worktrees/board-z-order` para que la app que el dueño
prueba siga siendo una sola, en commits propios separados del orden de apilado. Al publicar son
slices distintos. Runner: `swift build` + `swift test` (`Scripts/tests/serial-test.sh`).

## Specs

S1 (sin captura para preguntar). La app nunca realiza una captura de pantalla sólo para conocer su
estado de permiso. El estado se lee con la consulta que no pregunta
(`CGPreflightScreenCaptureAccess`), y la captura real de prueba corre **únicamente cuando el usuario
la pide**: el botón Refresh del panel y el Check again de la guía. Ningún camino automático captura
— ni la activación de la app, ni el timer de la guía, ni el `.onAppear` del panel, ni el arranque.

S2 (abrir el board no pide nada). Abrir o activar el board no produce ningún diálogo del sistema,
porque ninguna de esas rutas captura: ni el `PermissionProbe` al activarse, ni el timer de la guía,
ni el `.onAppear` del panel.

S3 (el panel no cambia de forma). Settings → Permissions muestra los mismos tres estados
(`denied`, `granted`, `grantedPendingRestart`) con la misma copia y los mismos dos botones. Lo que
cambia es qué hace "Refresh": pasa a ser la prueba real y explícita. Junto con el Check again de la
guía son los dos únicos lugares donde el sistema puede pedir algo.

S4 (la guía sigue pidiendo y puede terminar). La guía de inicio mantiene Screen Recording como su
tarea, con la misma acción de abrir System Settings; su refresco periódico no captura, y un permiso
que TCC ya registró pero este proceso no probó se resuelve con un botón **Check again** que sí
prueba, porque sin él la guía no puede salir nunca de "granted, not probado".

S5 (una captura de verdad no cambia). Capturar sigue pidiendo el acceso cuando falta
(`requestAccess` en el arranque, tal como hoy) y falla con el mismo mensaje si no lo tiene.

S6 (cierre). Suite completa verde y `swift build -c release` compila.

S7 (una captura real es la prueba). El estado no se queda pegado en `.granted`: la captura de
verdad es la que prueba el permiso. Cuando una captura real sale bien, el estado pasa a `.granted`;
cuando falla por falta de permiso, pasa a `.grantedPendingRestart`, aunque una captura anterior
lo hubiera probado en esta misma corrida. Así el panel no puede decir "on" mientras la próxima
captura falla, y no hace falta sondear para saber la verdad.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Modelo: consulta sin pregunta expuesta y sonda explícita separada de `refresh()` | S1, S3 | inline | hecho | ver T2 |
| T2 | Superficies: `PermissionProbe`, panel y guía sin capturar de más; Check again en la guía | S1, S2, S3, S4 | inline | hecho | ver T3 |
| T3 | Verificación: tests de que activar no captura, y suite completa | S1–S6 | inline | hecho | `d99823c`, `6ff5a63`, `PermissionHonestyProbes` |
| T4 | Una captura real prueba el permiso: éxito → `.granted`, falta de permiso → `.grantedPendingRestart`, sin pegado | S7 | inline | pendiente | — |

Riesgo: toca cómo la app reporta un permiso del sistema — **ítem 2 de alto riesgo** (permissions).
Va en commit propio y con verificador independiente al cerrar T1.

## Log

L1. `odd/backlog.md`, "The board's captures arrive uninvited, and the permission that asks for them
is invisible", punto 1 (2026-12-02), con las palabras del dueño citadas arriba.

L2. Mapeo previo (2026-12-02): el board no captura al abrirse; el aviso lo dispara la sonda de
`refresh()`, y las rutas que la llaman sin que el usuario pida nada son la activación de la app
(vía `PermissionProbe`), el timer de la guía y el `.onAppear` del panel. El panel y el pedido de la
guía ya existen; el defecto es la sonda automática.

L3. Implementación (2026-12-02). El worker que la empezó quedó cancelado a mitad (dos archivos
tocados, nada verificado); la cerré en línea. `refresh()` pasó a ser capture-free: consulta
`preflight()` y devuelve `.denied`, o conserva `.granted` si la captura real ya lo probó en esta
instancia, o `.grantedPendingRestart` si no. La captura real quedó en `probe()`, explícita.

Dos decisiones que el spec no cerraba y hubo que tomar:
1. Sin sonda, una app con el permiso concedido se quedaría diciendo "quit and reopen" para
   siempre. Por eso el arranque hace **una** sonda cuando `captureService.hasPermission` es true
   (`AppDelegate`), y sólo entonces: con el permiso puesto no hay diálogo que mostrar, y ése es
   justo el caso en que probar es seguro. Con el permiso faltante no se sondea nada — que es el
   diálogo que el dueño vio al abrir el board.
2. La guía y su modelo (`OnboardingModel.probe()`) ganaron su propia sonda explícita: su timer
   espeja capture-free, su acción puede probar. `OnboardingModelTests` se actualizó a la regla
   nueva (un refresh desde denegado reporta `.grantedPendingRestart`, y la sonda lo lleva a
   `.granted`), con el cambio reportado al controller en los dos pasos.

Tests nuevos: `ScreenRecordingProbeGatingTests` (4) — un refresh no captura nunca, la sonda
explícita captura una vez, un permiso sin probar queda pendiente hasta la sonda, y con TCC
diciendo no no se captura por ningún camino.

L4. Verificador independiente (ítem 2 de riesgo) sobre la primera versión, y lo que cambió después.
Verdictos: S2 y S3 cumplen; S5 cumple; S1 cumplía para todo camino automático salvo la **sonda de
arranque** que yo había agregado, que el verificador marcó como desviación del texto; **S4 no
cumplía** y era bloqueante:

- **B1 (bloqueante, arreglado).** `OnboardingModel.probe()` no tenía ningún llamador en `Sources/`:
  en un perfil de primer arranque la sonda de arranque no corre, así que la guía se quedaba en
  `.grantedPendingRestart` para siempre y la copia le decía "Quit and reopen", que no lo arregla.
  Peor: el mensaje del commit anterior decía que la guía podía probar, y no podía. Arreglado con un
  botón **Check again** en la guía, visible sólo en ese estado, que llama a `probe()`.
- **F2 (arreglado).** La sonda de arranque se fue: era una captura sin que el usuario pidiera nada, y
  el aviso que el dueño vio apareció con el permiso ya concedido — o sea que "probar cuando hay
  permiso es seguro" no está probado, y no se apoya nada en eso. S1 quedó escrita como la regla real.
- **F1 (deuda anotada).** Un permiso probado queda pegado: si el usuario apaga y prende Stare en
  System Settings en la misma corrida, el panel sigue diciendo "on" mientras la próxima captura
  falla. Pinneado por `testAProvenGrantIsKeptEvenWhenTheCaptureNowFails`.
- **F3 (menor).** El panel siembra `.denied` y puede pintar un frame en "off" antes de refrescar.
- **Sin verificar, y necesita el dispositivo del dueño:** si una captura real con el permiso ya
  concedido puede volver a mostrar el aviso del picker. Si puede, la única salida es no sondear
  nunca sin acción del usuario y dejar que una captura real sea la prueba — anotado para el backlog.

Los 5 probes del verificador quedaron en `PermissionHonestyProbes`, con el de la guía adaptado al
botón que existe.

L5. El dueño probó en su máquina (2026-12-02): con el permiso concedido, abrir el board **no**
muestra ningún aviso, y el panel muestra el estado sin pedir nada. Eso cierra la duda que el
verificador dejó abierta ("¿una captura real con el permiso puesto puede volver a mostrar el aviso
del picker?"): no puede, así que no hace falta apoyarse en sondas automáticas.

De ahí S7 y T4: el estado pegado (F1 del verificador) se arregla por el lado correcto — la captura
real es la prueba, y fallar por permiso devuelve el estado a "granted, sin probar" en vez de dejar
el panel diciendo "on" mientras la próxima captura falla.

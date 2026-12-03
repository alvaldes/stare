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
(`CGPreflightScreenCaptureAccess`), y la captura real de prueba corre únicamente cuando el usuario
la pide explícitamente (el botón de refrescar del panel) o cuando captura de verdad.

S2 (abrir el board no pide nada). Abrir o activar el board no produce ningún diálogo del sistema,
porque ninguna de esas rutas captura: ni el `PermissionProbe` al activarse, ni el timer de la guía,
ni el `.onAppear` del panel.

S3 (el panel no cambia de forma). Settings → Permissions muestra los mismos tres estados
(`denied`, `granted`, `grantedPendingRestart`) con la misma copia y los mismos dos botones. Lo que
cambia es qué hace "Refresh": pasa a ser la prueba real, explícita, y es el único lugar donde el
sistema puede pedir algo.

S4 (la guía sigue pidiendo). La guía de inicio mantiene Screen Recording como su tarea, con la
misma acción de abrir System Settings, y su refresco periódico tampoco captura.

S5 (una captura de verdad no cambia). Capturar sigue pidiendo el acceso cuando falta
(`requestAccess` en el arranque, tal como hoy) y falla con el mismo mensaje si no lo tiene.

S6 (cierre). Suite completa verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Modelo: consulta sin pregunta expuesta y sonda explícita separada de `refresh()` | S1, S3 | inline | hecho | ver T2 |
| T2 | Superficies: `PermissionProbe`, panel, guía y arranque sin capturar de más | S1, S2, S3, S4 | inline | hecho | ver T3 |
| T3 | Verificación: tests de que activar no captura, y suite completa | S1–S6 | inline | pendiente | — |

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

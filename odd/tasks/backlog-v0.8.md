# Stare v0.8 — lo que salió de probar la app integrada v0.7

Objetivo: registrar textualmente lo que el owner encontró probando el build integrado de v0.7, y separar lo que se arregla ya de lo que necesita una sesión propia.
Estado: abierto. R1-R3, R5, R6 y R8 son unidades de esta tanda; R4 y R7 esperan su sesión.

## Specs

R1. "la card de la captura flotando tiene que pasar por mas valores de opacidad, ahora solo tiene 2 visible completamente y casi invisible pero con el scrool debe de controlarse el % de opacidad intermedio entre esos 2 estados." — el pin flotante se lleva a cualquier opacidad intermedia con el scroll, no sólo entre dos estados. Hoy el dueño ve dos: completamente visible y casi invisible.

R2. "J esta bien asi con las bandas" — las celdas del historial quedan con letterbox. Cerrado, no se toca.

R3. "el pin de la capture card es independite del de float por eso se pusieron los 2 btnes, cuando se presione pin no debe sacar tambien float solo pinerar si el usuario quiere float que toque el btn de float." — el botón de pin de la capture card pinnea y nada más: no flota. Flotar es del botón de flotar.

R4. "el background aun necesita ser pulido pero esto para una session aparte anotalo en el backlog." — la herramienta de fondo necesita pulido, en sesión aparte.

R5. "no veo la lupa en la pizzarra, analiza porque debe ser el mismo sistema para captura de guia y lupa para todo asi es consistente y cumple lo que settings tiene." — la guía y la lupa son un solo sistema para todas las capturas, pizarra incluida, y respetan lo que Settings tiene configurado.

R6. "⌘⇧0 sin guía y lupa" — el gesto de reconocer texto no muestra ninguna de las dos en el build integrado, aunque el cambio de T10 lo dio por hecho.

R7. "G: el inset y el marco se revisa cuando se pula el background en su session porque esto lleva mas trabajo" — el inset y el marco del backdrop se revisan junto con R4.

R8. "al intentar poner cmd+shift+3 como shortcut para captura de area no me deja. eso no deberia pasar si debe dejar solo que pun un info de que recuerde desactivar el de por defecto de mac y di donde se hace." — la app acepta `⌘⇧3` como atajo de captura de área y avisa que hay que desactivar el atajo equivalente de macOS, diciendo dónde.

## Tasks

| ID | Tarea | Specs | Ruta | Commit |
| --- | --- | --- | --- | --- |
| T1 | Opacidad continua del pin con el scroll | R1 | worker | — |
| T2 | Pin y flotar independientes en la capture card | R3 | worker | — |
| T3 | La guía y la lupa son un solo sistema, pizarra incluida, y respetan Settings | R5, R6 | worker | — |
| T4 | `⌘⇧3` aceptado como atajo, con el aviso de macOS y dónde desactivarlo | R8 | worker | — |
| T5 | Pulido de la herramienta de fondo y del inset/marco (sesión aparte) | R4, R7 | — | — |

## Log

L1. Reporte del owner probando el build integrado, textual y completo: "la card de la captura flotando tiene que pasar por mas valores de opacidad, ahora solo tiene 2 visible completamente y casi invisible pero con el scrool debe de controlarse el % de opacidad intermedio entre esos 2 estados. / J esta bien asi con las bandas / el pin de la capture card es independite del de float por eso se pusieron los 2 btnes, cuando se presione pin no debe sacar tambien float solo pinerar si el usuario quiere float que toque el btn de float. / el background aun necesita ser pulido pero esto para una session aparte anotalo en el backlog. pero buen trabajo hasta ahora. / no veo la lupa en la pizzarra, analiza porque debe ser el mismo sistema para captura de guia y lupa para todo asi es consistente y cumple lo que settings tiene. / ⌘⇧0 sin guía y lupa / G: el inset y el marco se revisa cuando se pula el background en su session porque esto lleva mas trabajo / al intentar poner cmd+shift+3 como shortcut para captura de area no me deja. eso no deberia pasar si debe dejar solo que pun un info de que recuerde desactivar el de por defecto de mac y di donde se hace."

L2. R1 corrige la lectura de B6 que se tomó en v0.7: allí se interpretó "dos pasos" como ausencia de fade de aparición y se agregó un fade de entrada y salida (commit `ae3ae47`). Lo que el dueño pedía era el control de opacidad intermedia con el scroll. El fade queda — no molesta — pero no era el pedido.

L3. T3/R6 medido (worker): el árbol integrado SÍ pinta guía y lupa durante el arrastre de ⌘⇧0 — una sonda con entrega real de eventos a la ventana del panel (`window.sendEvent` de mouseDown/drag y render del bitmap) muestra 2 reglas y píxeles de lupa sobre el código tal cual está en `integration/v0.7`. Los tres sospechosos declarados se midieron así:

- Guía sólo desde que el arrastre empieza: CONFIRMADO como la divergencia real — `TextSelectionWindow.swift` guardaba `guides`/`loupePlan` con `phase == .dragging` y `draw(_:)` sólo pintaba chrome en el caso `.dragging`, así que la fase de invitación (donde el gesto vive más tiempo, del atajo al primer clic) no mostraba NADA siguiendo el puntero, mientras el brazo de ⇧S muestra la cruz desde el armado (S4). Es la única divergencia medible del chrome del OCR frente a los otros gestos.
- El frame congelado de la lupa: la captura existe (`fetchSurfaceFrame`, captura del display al abrir) y llega asincrónica — puede simplemente llegar tarde al gesto; fase-dependiente, no una ausencia estructural.
- Un valor de Settings que lo tape: NO — la surface del OCR no leía ninguna preferencia en absoluto (el defecto era el opuesto: pintaba sin escuchar Settings).

L4. T3/R5 medido: el board NUNCA tuvo lupa por diseño del alcance de S11 — las canvases del board no recibían wiring del freeze (`onAreaSelectionFrame` nil ⇒ `frozenAreaBase` nil ⇒ sin lupa), y una captura de display del board mentiría (la captura excluye las ventanas propias: fotografiaría el escritorio, no la página). La guía sí pintaba ya en el board — heredada del `OverlayView`, detrás de `state.showAreaGuides`, que en el board y el overlay es el mismo `EditorState` que refleja Settings.

L5. T3 cerrado (worker, superficies acotadas): un solo sistema de chrome para las cuatro rutas — la guía y la lupa salen de `AreaCaptureGuides` y `AreaCaptureLoupe` y el gate de Settings en todas:

- `OverlayView` (⇧S y ⌘⇧4): sus dos pases duplicados (`drawAreaGuides`/`drawAreaLoupe`, la deuda L4 de v0.7) ahora llaman `AreaCaptureGuides.paint` y `AreaCaptureLoupe.paint`; la geometría se pide una sola vez y `loupePlan` queda expuesta para observarse a nivel "los rects que se van a dibujar".
- OCR (⌘⇧0): la surface recibe el mismo `CapturePreference` pasado por `TextRecognitionFlow` (inicializador con provider, default `.standard`), y `AppDelegate` construye el flujo con el provider real del único preferences owner de la app (paso aprobado por el parent); el chrome existe desde la apertura (seeding del puntero por pantalla + tracking de `mouseMoved`/`mouseExited` sobre el panel, que ahora acepta moves) y pinta guía y lupa también sobre el velo de invitación, como el brazo de ⇧S.
- Board (⇧S pizarra): las canvases del board piden el mismo frame congelado por la MISMA prop `onAreaSelectionFrame`, que el controlador sirve con la composición de la página propia (fondo + capa de imagen extraída a `boardPageComposition`/`boardAreaBase`, reutilizada por `captureBoardMarks` — sin Screen Recording, sin stock: la página no puede cambiar mientras el arrastre tiene el puntero). Los marks NO van en la base: se pintan vivos encima durante el drag, como en el video del overlay (la base congelada del ⇧S tampoco los trae).
- Queda a propósito: la memoria del área recordada (`isAreaCaptureCanvas`, ahora flag explícito que el controlador pone sólo en las canvases de display) sigue fuera del board — su espacio de vista se mueve con el pan/zoom de la página y un rect recordado enmarcaría otro contenido después de un pan (el alcance S11 del recuerdo, mantenido mientras el chrome unifica).

L6. RED antes del arreglo, observado: `testTheChromeFollowsThePointerFromTheOpenBeforeAnyClick` falló con reglas vacías en invitación y sin lupa; `testTheOCRChromeGatesOnTheThreadedPreferenceLikeEveryOtherCapture` falló con la lupa y la guía pintando con cada switch en OFF; `testABoardAreaDragFreezesOnThePageContentAndMagnifiesItThroughTheSharedLoupe` falló sin freeze ask en las canvases del board. Los tests nuevos observan píxeles renderizados y rects reales (`loupePlan`), no flags internos; el del OCR entrega eventos por la ventana real (`window.sendEvent`) en la fase de arrastre.

L7. Preservación: las suites píxel de la guía (S5), la lupa (S5) y el freeze pasan sin cambios; el board de asignaciones (`isAreaCaptureCanvas`) movió el helper de test a `view.isAreaCaptureCanvas = true` en `AreaCaptureLoupeViewTests` — mismas aserciones, construcción explícita. Suite completa 1714 tests, 0 fallos (StareTests 690 + StareCoreTests 1024); `swift build -c release` compila.

L8. La última pieza del OCR respetando Settings quedó aplicada con la ampliación aprobada por el parent: `AppDelegate.swift` construye `TextRecognitionFlow(client:)` con `capturePreference: { [preferences] in preferences.capture }` — el toggle de Settings ahora gobierna la guía y la lupa del gesto de ⌘⇧0 como gobierna las de los otros tres gestos.

# Stare — pulido del editor de capturas (E9–E11): accesibilidad, costo del fondo y layout de la ventana

Objetivo: implementar el diseño del mockup https://claude.ai/artifact/H34NpBj6MBuCSi1odgwSXQ (v3). **Estado: en implementación desde 2026-12-02** en el worktree `../stare-worktrees/editor-polish`, rama `design/editor-polish` desde `main` (`18a6b1a`). Va **después** de `odd/tasks/editor-redesign.md` (E1–E8), ya integrado en `main`: S1 etiqueta controles que ese doc agrega (chevrons de estilo E6, control de zoom E7, Pin to screen E8).
Rama sugerida: `design/editor-polish` en un worktree `../stare-worktrees/editor-polish` desde `main` con E1–E8 ya integrado. Estrategia de entrega: `ask-on-risk`. Runner: `swift build` + `swift test` en el worktree; `swift build -c release` al cerrar.

## Specs

Superficie principal: `Sources/Stare/ToolbarView.swift` (botones de herramienta ~L874, colores ~L952, undo/redo/clear ~L966–985), `Sources/Stare/EditorBackgroundPanel.swift` ("Show less ^" L224, `.help("\(kind.rawValue) \(index + 1)")` L290, sliders), `Sources/Stare/CaptureEditor.swift` (`.popover` sobre `chromeToolbar` L668–674, `preferredSize` L286–300, `composedGround` y `groundCache` L1284–1308, `draw` ~L1555–1578, carga de wallpaper en copy/save ~L3100). Tests existentes: `Tests/StareTests/CaptureEditor*Tests.swift` (`CaptureEditorBackdropTests.swift` para el fondo).

S1 (E9, etiquetas). Todo control del editor tiene etiqueta de accesibilidad legible; la tecla va en el hint, no en la etiqueta.
- Herramientas: "Arrow", "Rectangle"… con estado seleccionado; hint "Key A." (la tecla del usuario, editor-redesign S5) y, si tiene menú de estilo, "Has a style menu: Open head."
- Colores: "Red colour", hint "Key 1.". Acciones: "Background" (hint "Key G. Opens the background panel."), "Copy" (hint "Command C. Copies the edited image."), "Pin to screen", "Save", "Undo Arrow"/"Redo …" (con el nombre del paso de editor-redesign S3), "Clear all marks".
- Los controles nuevos de E1–E8 también: el chevron de estilo ("Rectangle style"), el control de zoom ("Zoom out", "Zoom in", y la lectura "Zoom, Fit" / "Zoom, 250%" con la acción de volver a fit).
- Panel de fondo: swatches "Gradient 3 of 12" (singular del tipo + posición de total, en vez de "Gradients 3"); "Show less ^" pasa a "Show less" con un chevron como imagen.
- Hoy VoiceOver lee nombres de SF Symbols ("arrow.up.right, button") o solo "button".

S2 (E9, marcas). D3 cerrada: "2" → **las marcas también**.
- El canvas expone cada marca como elemento de accesibilidad con etiqueta "<tipo>, <color>[, filled], N of M" (p. ej. "Rectangle, red, filled, 2 of 3"; "Numbered step 1, blue, 3 of 3"), en el orden en que se dibujaron, con su frame en pantalla (respetando zoom y pan).
- Acciones: Select (equivale a seleccionarla con el Cursor) y Delete (un paso de undo, como borrarla a mano). Las capas de imagen pegadas también aparecen ("Pasted image, 1 of 1"), con las mismas acciones.
- El canvas sin marcas se anuncia como "Capture, <ancho>×<alto>". La lista se actualiza al dibujar, borrar, deshacer y rehacer.

S3 (E9, Reduce Motion). Con Reduce Motion activo, zoom y pan saltan al estado final sin animar, y los paneles y menús del editor aparecen con fundido en vez de deslizarse. Hoy nada en el editor lo consulta.

S4 (E10, costo del fondo). D4 cerrada: "1." → **preview a tamaño de pantalla mientras se arrastra**.
- Primero medir: un signpost (`os_signpost`) alrededor de la composición del fondo y una medición del tiempo por paso de slider con una captura 5K (5120×2880), registrada en el Log de este doc. El hallazgo es inferido del código (la caché se invalida con cada paso porque se indexa por el estilo exacto, y la composición es a resolución completa dentro de `draw`, en el main thread).
- Si un paso supera 16 ms: mientras un slider se arrastra, la composición corre al tamaño en píxeles del canvas; al soltar se compone una vez a resolución completa. Copy, Save y Save As usan **siempre** la composición a resolución completa (test que lo pruebe con píxeles).
- Siempre (aunque la medición dé bien): el wallpaper se carga una vez por ruta y se reutiliza en `draw`, Copy y Save (hoy Copy y Save lo vuelven a leer de disco, ~L3100).
- Si la medición da por debajo de 16 ms, no se agrega la preview y el Log dice el número.

S5 (E11, layout).
- El popover de Background se ancla al botón Background, no a todo el bar (hoy `.popover` cuelga de `chromeToolbar`, L672), así que la flecha apunta a ese botón. `G` sigue abriéndolo y cerrándolo.
- Tamaño mínimo de la ventana: `contentMinSize` = ancho del bar (`chrome.fittingSize.width`) × (alto del bar + 200 pt de canvas). La ventana nunca queda más angosta que su bar ni con un canvas de menos de 200 pt.

S6. Nada más cambia: todo lo de `odd/tasks/editor-redesign.md`, el aspecto visual de los controles, el resultado de Copy/Save, y la barra flotante del overlay (que comparte `ToolbarView`: las etiquetas nuevas también la benefician, pero su comportamiento no cambia). Suite verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Etiquetas y hints en bar, panel de fondo y controles nuevos; "Show less"; swatches | S1, S6 | inline | hecho | `8652373`, `44048c6` |
| T2 | Marcas y capas como elementos de accesibilidad con Select/Delete | S2, S6 | inline | hecho | `9f136e1` |
| T3 | Reduce Motion en zoom, pan y paneles | S3, S6 | inline | hecho | `060820e`, `08ac686` |
| T4 | Medir; preview a tamaño de pantalla si hace falta; caché del wallpaper por ruta | S4, S6 | inline | pendiente | — |
| T5 | Popover anclado al botón y tamaño mínimo de ventana | S5, S6 | inline | pendiente | — |

Ruta: inline en todas. T2 es la más grande (árbol de accesibilidad propio en el NSView del canvas): su propio commit.
Riesgo: T4 cambia cómo se compone la imagen que se guarda y copia (ítem 6: una regresión de calidad en el archivo guardado no la ve nadie si el test no compara píxeles) → test de píxeles a resolución completa y verificación independiente al cerrar T4. T1 toca `ToolbarView`, compartido con el overlay (ítem 3) → test de que el overlay mantiene su comportamiento. El resto, `Risk: none` salvo lo que encuentre el implementador.

## Log

L1. "si y anota E9-E11 para cuando terminemos este canva crear uno para estos 3" (2026-12-01). Origen: auditoría del editor (ver `odd/tasks/editor-redesign.md` L1–L2). Canvas publicado: https://claude.ai/artifact/H34NpBj6MBuCSi1odgwSXQ.

L2. D3 cerrada (2026-12-01): "2" → las marcas también son accesibles, no solo los controles. S2 escrito.

L3. D4 cerrada (2026-12-01): "1." → preview a tamaño de pantalla mientras se arrastra, condicionada a medir primero. S4 escrito.

L4. "aprobado el canvas sigue" (2026-12-01). Diseño aprobado; entrada en `odd/backlog.md`. Siguiente paso del implementador: terminar `editor-redesign.md`, después crear la rama/worktree y arrancar por T1.

L5. Arranque, decisión del owner (2026-12-02), textual: "en lo que el otro agente hace sus cosas con el modelo de excalidrow nosotros podemos empezar a trabajar en otra cosa del backlog en un worktree separado" — y de las tres entradas abiertas del backlog eligió **Editor polish E9–E11**. Hecho: worktree `../stare-worktrees/editor-polish`, rama `design/editor-polish` desde `main` (`18a6b1a`), implementación inline por tarea, empezando por T1. El worktree `board-z-order` (el orden de apilado, el modelo Excalidraw) es de otro agente: esta sesión no lo toca. Nota operativa medida: `Scripts/tests/serial-test.sh` toma el lock `/tmp/stare-swift-test.lock`, así que las suites de los dos worktrees se serializan — el `swift build` no.

L6. T1 cerrado en `8652373`. RED observado: `swift build --build-tests` falló (exit 1) con `cannot find 'EditorAccessibility' in scope` en las nueve aserciones del test nuevo — la forma honesta de RED cuando el pedido es una superficie que no existe (el precedente de `backlog-v0.8.md` L12/L15). GREEN: `EditorAccessibilityLabelsTests`, 9 tests, 0 fallos. Suite completa **1952 tests, 0 fallos** (StareTests 897 + StareCoreTests 1055), exit 0 bajo `Scripts/tests/serial-test.sh`; los nueve `failed` del log son ruido de sandbox de macOS (`sandbox_extension_consume`), no tests. Arreglo: una sola pieza de verdad para las dos cadenas — `Sources/Stare/EditorAccessibility.swift`, el idioma de `EditorBackgroundPanelSpec` y `StatusBarMenuSpec` — cableada en la barra, en el panel de fondo y en las acciones del editor. Detalle por control:

- Herramientas: nombre legible (`Arrow`) y la tecla en el hint con el mapa del usuario (`Key W.` si la rebindeó), más "Has a style menu: Open head." cuando esa barra dibuja el chevron; el estado seleccionado va por trait, no por texto.
- Colores: `Red colour` + `Key 1.`.
- Acciones: `Background`/`Key G. Opens the background panel.`, `Copy`/`Command C. Copies the edited image.`, `Pin to screen`, `Save`; `Undo Arrow`/`Redo Clear All` con el nombre del paso (editor-redesign S3), `Clear all marks` y `Done`.
- Las dos células AppKit que imprimían la tecla en el NOMBRE se partieron: el spotlight leía `Spotlight (D) · right-click shows the shape: Shadow` y el chevron `Arrow (A) · chevron or right-click shows the styles` como etiquetas; ahora son `Spotlight` y `Rectangle style`, con la clave y la cláusula en `setAccessibilityHelp`.
- Panel de fondo: `Gradient 3 of 20` — singular del tipo y su lugar del total de la categoría (`fills.count`, no un número fijo ni el `rawValue`) — y `Show less` con el chevron como imagen, sin caret en el texto.
- S6: los tooltips no se movieron (`toolTooltip`, `historyHelp` y los `help` de cada acción quedan palabra por palabra) y la barra flotante del overlay, que comparte `ToolbarView`, conserva su comportamiento — sólo se beneficia de las etiquetas.
- A propósito sin cablear: el control de zoom. No es SwiftUI — se dibuja en `CaptureEditorCanvas` (`zoomControlRects`) y esa vista no tiene ningún andamiaje `NSAccessibility` —, así que sus tres cadenas (`Zoom out`, `Zoom in`, `Zoom, Fit`/`Zoom, 250%` con la acción de volver a fit) quedan escritas y fijadas en el spec y se cablean en **T2**, donde nace el árbol del canvas con los frames que respetan zoom y pan. Construir dos veces ese mecanismo sería el defecto.
- Deuda que esta unidad no cierra: el crop, los botones de página, el gripper y el `⁞` no están en S1; quedan con nombre derivado del `help` y sin hint (el `⁞` es el único que ya tenía `.accessibilityLabel`).

L7. T1 volvió del **verificador independiente** (ítem 3: `ToolbarView` lo comparte la barra del overlay) con tres requisitos de S1 sin cumplir y dos deltas de S6. Arreglados en `44048c6`, antes del cierre:

- **El zoom no era un diferimiento defendible.** El verificador confirmó el hecho — el control se dibuja (`zoomControlRects`, `drawZoomControl`, hit-test en `mouseDown`) y esa vista no tenía ningún andamiaje `NSAccessibility` — pero rechazó la conclusión: S1 nombra el control y ninguna tarea lo recogía, así que el requisito quedaba sin dueño. Ahora `CaptureEditorCanvas.accessibilityChildren()` publica las tres regiones —`Zoom out`, la lectura `Zoom, Fit`/`Zoom, 250%`, `Zoom in`— construidas desde la MISMA `zoomControlRects` que leen el dibujo y la prensa, con el mismo gate del crop (armado, no hay control ni elementos), frame en coordenadas de pantalla y `accessibilityPerformPress` llamando a `zoomOut`/`resetViewport`/`zoomIn`: la ruta de ⌘+/⌘−/⌘0, nunca un segundo estado. RED: la sonda del verificador sobre el árbol previo no encontraba ningún elemento.
- **La cláusula del menú de estilo era texto muerto**: `styleHint` llamaba a `toolHint` con el default `hasStyleMenu: false` y el único `true` de `toolAccessibilityHint` era inalcanzable, porque Rectangle/Ellipse/Arrow entran por la rama de la célula de estilo. Como el chevron vive DENTRO de la célula de la herramienta, ese hint es el único hogar de la cláusula: ahora la incluye, con test.
- **El `?? help` metía la tecla en el NOMBRE** de células que nadie renombró (los botones de página del overlay y del board pasaban a leerse "Previous page (⌘←)"). Label y hint se adjuntan sólo cuando el llamador los nombra (`.explicitAccessibility`), así una célula sin renombrar conserva exactamente la accesibilidad que tenía (S6) y ningún hint vacío se anuncia.
- **Deltas de S6**: el tooltip del swatch pasó de `gradient 3` a `Gradient 3 of 20` — es la cadena que S1 mandaba corregir, se queda —; y el estado **plegado** había ganado un `chevron.down` que la línea base no dibujaba: el chevron ahora sale sólo desplegado, y plegado quedan las palabras solas como antes.
- **Duplicación**: `clearHelp: "Clear all marks"` en `CaptureEditor` pasó a `EditorAccessibility.clearLabel` — mismos bytes, un solo lugar.

Suite completa **1954 tests, 0 fallos** (StareTests 899 + StareCoreTests 1055), exit 0 bajo `Scripts/tests/serial-test.sh`. Tests nuevos del zoom: `testTheDrawnZoomRegionsAnswerWithTheirNames` y `testTheZoomRegionsPressThroughTheCanvasOwnRoute`.

Lo que queda sin verificar, dicho y no tapado: el verificador no pudo determinar si el nombre de la acción partida de Save (`.accessibilityLabel` en el representable, mientras sus hijos AppKit ya se llaman "Save (menu: Save As…)" y "More save actions") se superpone o se duplica ante VoiceOver — eso sólo lo cierra una lectura con VoiceOver de verdad. Y la célula de estilo puede llevar UN solo nombre: se eligió "Rectangle style" con la clave y la cláusula en el hint, en vez del nombre pelado de la herramienta.

L8. T2 cerrado en `9f136e1`. RED observado: `swift build --build-tests` falló (exit 1) con las superficies ausentes — `type 'EditorAccessibility' has no member 'markLabel'` (y lo mismo para `pastedImageLabel`, `captureLabel`, `selectActionName`, `deleteActionName`) y `value of type 'CaptureEditorCanvas' has no member 'contentAccessibilityFrames'`. GREEN: `EditorMarksAccessibilityTests`, 8 tests, 0 fallos. Suite completa **1962 tests, 0 fallos** (StareTests 907 + StareCoreTests 1055), exit 0 bajo `Scripts/tests/serial-test.sh`.

Lo que publica el árbol: los elementos del contenido van ANTES de las regiones del zoom, y salen de la MISMA traveía de `accessibilityChildren()`. Marcas en orden de dibujo, con la etiqueta `"<tipo>, <tinta>[, filled], N of M"` (las numeradas hablan `Numbered step 1`), su frame en pantalla mapeado por el mismo `displaySpace` que lee el pase de dibujo (zoom y pan viajan adentro) y las acciones **Select** y **Delete**. Capas pegadas en orden z, como `Pasted image, N of M`. La lista se calcula del estado vivo en cada travesía: dibujar, borrar, deshacer y rehacer son respuestas de la próxima pregunta, nunca de una caché. El canvas vacío se anuncia como `Capture, <ancho>×<alto>` y baja a contenedor en cuanto tiene contenido, para que VoiceOver no hable dos veces. La subclase de elemento se hizo crecer, no se bifurcó: `CanvasAccessibilityButton` sigue siendo la única superficie de prensa y ahora también contesta `accessibilityCustomActions`.

Decisiones de la unidad que conviene revisar:
- **`N of M` cuenta por tipo**: las marcas se cuentan entre marcas y las capas entre capas (los dos ejemplos de S2 encajan; la alternativa sería una lista combinada). El total de capas sigue el orden z, o sea el de pegado.
- **El gate del anuncio vacío cuenta a la capa como contenido**: con marcas O capas la urna baja a contenedor. Leído literal, "sin marcas" podría querer decir que el anuncio sigue con capas solas; se eligió el árbol coherente, y es una línea si el dueño prefiere lo otro.
- **La tensión de S2, escrita y no tapada**: S2 pide Delete como "un paso de undo, exactamente como borrarla a mano", pero en esta app el borrado a mano de una marca no asienta ningún paso (`session.remove(id:)`, "removal is not undoable here"), así que la acción es idéntica a la ruta de la mano y HOY NO ES DESHACIBLE. Hacerla deshacible es un cambio de la ruta a mano —decisión del dueño—, no algo que la acción de accesibilidad pueda inventar por su cuenta. En las capas sí lo es, porque ahí el ⌫ ya asienta un paso del único journal (y está testeado).

Límites honestos de lo que este arnés observa: no se publica ninguna notificación `NSAccessibility` de cambio de layout al dibujar o elegir, así que la latencia de refresco en vivo de VoiceOver no es observable headless (la lista se calcula fresca en cada travesía, que es lo que los tests fijan); y el `SelectionPreview` de un arrastre no mueve el frame de su elemento hasta que el mouseUp lo confirma.

L9. T3 cerrado en `060820e` + `08ac686` (la segunda es la corrección que pidió el verificador). RED observado: `swift build --build-tests` falló (exit 1) con `type 'EditorAccessibility' has no member 'ReduceMotion'`, `… no member 'backgroundPanelAnimates'` y `value of type 'CaptureEditorContent' has no member 'fixedReduceMotion'`. GREEN de la unidad: `EditorReduceMotionTests`, 9 tests. Suite completa **1971 tests, 0 fallos** en la unidad y **1974** con la corrección (StareTests 919 + StareCoreTests 1055).

Lo que se midió ANTES de escribir, y que cambió el alcance: **el editor no anima el zoom ni el pan**. Los tres caminos (`applyZoom`, `pan(byPointerDelta:)`, `resetViewport`) escriben el viewport y redibujan; no hay un solo `NSAnimationContext`, `withAnimation` ni `.animation(` en `CaptureEditor.swift`, `ToolbarView.swift`, `EditorBackgroundPanel.swift`, `EditorState.swift` ni `StareCore`. Así que la mitad de S3 sobre zoom y pan queda cumplida "gratis", y lo que se clavó son dos tests que fijan ese ritmo — no se agregó ni se sacó animación (S6). El panel de fondo era la ÚNICA superficie que el editor anima por su cuenta: su `.popover` de SwiftUI, que no expone ninguna perilla de ritmo.

El seam: `EditorAccessibility.ReduceMotion` (`.system` lee el `NSWorkspace` vivo en el momento de uso; `.fixed(_:)` es la mano del test) y la decisión pura `backgroundPanelAnimates(with:)`. El panel pasó a presentarse con un `NSPopover` propio cuyo `animates` contesta esa decisión: con Reduce Motion prendido aparece en el lugar en vez de deslizarse; apagado, la animación del sistema queda como estaba.

El verificador encontró una **regresión real de S6** y dos huecos de test, todo cerrado en `08ac686`:
- El cierre escribía el campo al FINAL del `didClose` (~0,2 s de animación), donde el `.popover` de SwiftUI lo escribía al pedirse. Medido: abierto → cerrar (lo que hace un clic afuera) → `G` durante el asentado leía un campo todavía en `true`, lo bajaba y **se tragaba el abrir**; la línea base terminaba abierta. Ahora el campo baja al pedirse el cierre: `popoverShouldClose` desengancha y escribe, `popoverDidClose` sólo desarma. Este SDK **no consulta el delegate** en un `close()` programático (medido con una sonda aparte: sólo `willClose`/`didClose`), así que la ruta programática pasa por `BackgroundPanelPopover`, que reporta el pedido; el campo se guarda a sí mismo, así el cierre disparado por el estado nunca re-entra.
- `EditorChrome.capture` quedó sin lector desde que el pop se mudó al contenido, y su comentario seguía afirmando que el valor se le entregaba a la herramienta de fondo: propiedad, argumentos y comentario, fuera.
- Tests nuevos: la regresión de arriba (RED observado primero, con el texto exacto del fallo), el default de producción contra el ajuste vivo del sistema, y el anclaje del pop más la altura propia del panel.
- **Límite honesto**: en una máquina con Reduce Motion APAGADO el test del default de producción no se puede poner en RED cableando producción a `.fixed(false)` — `NSWorkspace.accessibilityDisplayShouldReduceMotion` es de sólo lectura, no hay forma sancionada de invertirlo desde un test —, así que ese test sólo se prueba a sí mismo donde el ajuste está prendido. Queda dicho acá en vez de dejar creer que está cubierto.

**Lo que NO está cumplido de S3, y necesita tu decisión**: S3 pide que los paneles aparezcan "con fundido". Lo que hay es "aparece en el lugar, sin movimiento". `animates` es la única perilla de `NSPopover`, y con el mismo chrome, el mismo anclaje y el mismo cierre que S6 exige, un fade no es alcanzable; un fade real pide otra superficie (`NSPanel`/overlay con transición de opacidad), que es justamente lo que S6 prohíbe. Tampoco es cierto del todo que lo que se sacó fuera "deslizarse": un popover del sistema crece/fundea desde el anclaje. Dos caminos: (a) ajustar la redacción de S3 a lo que la plataforma permite, o (b) aceptar el cambio de superficie y su costo. Recomendación: (a), con esta nota como razón. Mientras tanto, la cláusula queda **sin cumplir tal como está escrita**, no "cumplida".

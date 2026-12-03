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
| T4 | Medir; preview a tamaño de pantalla si hace falta; caché del wallpaper por ruta | S4, S6 | inline | hecho | `e45b3fe` |
| T5 | Popover anclado al botón y tamaño mínimo de ventana | S5, S6 | inline | hecho | `df5d762` |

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

L10. T4 cerrado en `e45b3fe`. RED observado: `swift build --build-tests` falló (exit 1) con las superficies nuevas ausentes — `value of type 'CaptureEditorCanvas' has no member 'wallpaperLoader'`, `'composedGround' is inaccessible due to 'private' protection level`, `no member 'groundPreviewScaleMeasurement'`, `no member 'groundTuningWind'`, y `value of tuple type '(surface:…, layout:…) has no member 'scale'`.

**LA MEDICIÓN** (lo que S4 pide registrar acá). Cómo se produjo: benchmark compilado con `swiftc -O` contra el producto release (`swift build -c release --product StareCore`), en Apple M2 Pro (10 núcleos), macOS 27.0.1, sin avisos térmicos; fixture de captura sintética 5120×2880 (base cálida con bandas de 13 px cada 97 px para que el remuestreo sea representativo) y wallpaper sintético 2560×1440 escrito como PNG real con ImageIO; por paso, UNA llamada a `CaptureBackdrop.composed` — exactamente la que hace `draw` por paso, porque la caché del ground está indexada por el estilo exacto y cada movimiento de dial la pierde —, con 2 pasos de calentamiento previos. Una corrida en debug dio lo mismo (~205–212 ms por paso): el costo es rasterización de CoreGraphics, no del Swift.

- wallpaper + sombra, padding 0→128 (33 pasos): media **215,40 ms**, máximo 225,57 — 33/33 por encima del presupuesto.
- wallpaper + sombra, esquinas 0→64 (17 pasos): media 207,47, máximo 215,66 — 17/17.
- wallpaper, inset 0→128 (33 pasos): media 210,66, máximo 213,67 — 33/33.
- wallpaper, dial de sombra 0→1 (33 pasos): media 207,36, máximo 214,88 — 33/33.
- degradado + sombra, padding 0→128: media 175,66, máximo 184,56 — 33/33.
- blurred + sombra, padding 0→128: media 218,37, máximo **297,81** — 33/33.

Contra los 16 ms de un frame a 60 Hz: entre **10× y 14×** por paso. La decisión que S4 condicionaba queda tomada por el número: la preview se agrega.

Piezas sueltas a 5K (mejor de 5, release): contexto 5376×3136 + blit 1:1 **6,68 ms**; relleno de wallpaper **96,23**; relleno de degradado 60,55; capa del halo de sombra (contexto scratch + path borroneado) **104,74**; blit de la captura con clip redondeado 11,15. Disco: `CaptureBackdropImage.load` del PNG 2560×1440 — **2,61 ms en frío, 0,19 y 0,14 en caliente**. O sea que la cláusula "siempre" del caché no era por el costo de leer: era por releerlo en cada paso de dibujo y en cada Copy.

Costo de la preview con el seam que se entregó (release, peor caso: wallpaper + inset 96 + esquinas 24 + sombra, captura 5K): escala 1,00 = 215,80 ms; 0,45 = 58,00; 0,40 = 42,64; 0,35 = 32,60; 0,30 = 23,76. Una captura 5K en una ventana de ~1200×800 pt con backing 2 cae en escala ≈0,45.

Lo que se entregó, y por qué:
- **La señal es el arrastre de verdad**, no un temporizador: `EditorState.isTuningBackdrop`, escrito por el único `Slider` del panel vía `onEditingChanged` y por nada más (aplicar un preset o elegir un wallpaper son botones, no diales, y no lo tocan), leído primero por el canvas. El heurístico que había crecido en una primera pasada —una "ventana de ajuste" de ~0,12 s armada por cualquier cambio de dial— **se eliminó entero**: `isBackdropTuning`, `groundTuningWind`, `GroundTuning`, `noteBackdropStyleChange`, el contador de generación y el `DispatchWorkItem` de asentado ya no existen (grep vacío). Un mecanismo, un escritor.
- El soltar asienta a resolución completa; Copy, Save y Save As componen fresco a resolución completa **siempre** (`composedImage()` no recibe `scale`), y eso no descansa en una bandera sino en la forma del código.
- El wallpaper se lee una vez por ruta en un banco por canvas, compartido por draw, Copy y Save.
- Firma del intervalo `os_signpost` rodeando cada composición del backdrop (`OSSignposter`, subsistema `com.alvaldes.stare`, categoría `backdrop`): el instrumento queda puesto para volver a medir.

Lo que el verificador independiente (obligatorio acá por el ítem 6: una regresión de calidad en el archivo guardado no la ve nadie sin test de píxeles) encontró y se cerró:
- **La prueba de bytes idénticos no se movió**: 5 capturas × 5 fondos × 8 juegos de diales = 200 casos, SHA-256 sobre los datos del `CGImage` contra `git archive 1af3e3e`: **0 líneas distintas**, y los 195 casos no nulos con `layout.canvas` integral. A `scale == 1` la aritmética es idéntica, no "equivalente": `width = max(1, Int(ceil(canvas×1)))` con canvas entero, `bent == false` (no hay `scaleBy`), y el rect del canvas en las mismas coordenadas.
- **Un test que mentía sobre su nombre**: la prueba de la garantía leía la caché con escala 1, o sea sin preview caliente. Ahora arma el arrastre y afirma primero que el ground retenido ES una preview 0,25, y recién después compara los bytes entregados contra una composición completa independiente.
- **Descubrimiento del halo**: este SDK dibuja el blur y el offset de una sombra en píxeles de DISPOSITIVO, así que el contexto curvado de la preview llevaba el path pero no el halo (masa 22.447 contra 32.036 del downscale honesto, y el centroide corrido). Se arregló escalando blur y offset con las mismas razones del path; la diferencia media contra un downscale honesto bajó de 2,57 a 0,68 a escala 0,5 (y de 3,13 a 1,60 a 0,25), con un control sin sombra en 0,62/1,19. A escala 1 el guard (`matrix.a != 1 || matrix.d != 1`) devuelve las constantes intactas, y ningún camino entregado puede alcanzar el helper con un CTM no identidad.
- **El flag no puede sobrevivir al panel**: se desactiva en la única ruta de cierre (`moveBackgroundPop(to: false)`) y en `popoverDidClose`, ambos guardados para que un cierre sin arrastre no escriba nada, con test.

Límites honestos: la escala de la preview necesita la ventana viva (sin backing scale contesta nil y compone a resolución completa — es comportamiento de ventana, y los tests la manejan por el seam inyectado); el `onEditingChanged` de la propia gesta de SwiftUI no es observable sin jerarquía viva, así que se fija por la bandera y el canvas, no con un test vacío; y el guard del helper lee sólo `a`/`d`, invariante que hoy sostiene el hecho de que la única transformación no identidad que ese contexto puede ver es la del propio `composed` — queda anotado como deuda, junto con la rama "over background", que reimplementa la misma regla inline en vez de llamar al helper y por eso puede desincronizarse.

Suite completa **1982 tests, 0 fallos** (StareTests 927 + StareCoreTests 1055), exit 0 bajo `Scripts/tests/serial-test.sh`; `swift build -c release` compila (32,5 s).

L11. **T5 cerrado en `df5d762`. La feature E9–E11 queda con sus cinco tareas cerradas.** RED observado: la construcción del piso falló compilando (`value of type 'CaptureEditorContent' has no member 'minimumContentSize'`) y el anclaje falló midiendo — `XCTAssertNotEqual failed: ("(0.0, 0.0, 958.0, 54.0)") is equal to ("(0.0, 0.0, 958.0, 54.0)") — the pop anchors to the Background button's own cell — never the whole bar again`.

Lo que se entregó, y cómo se sabe que está bien:
- **El anclaje.** El popover apunta a la celda de 26×26 de la acción Background, no a la barra entera. El rect sale del layout de la propia barra (un `GeometryReader` en esa única celda reporta al chrome, que lo pasa del espacio `.global` de SwiftUI al del chrome), y la conversión tiene un detalle que costó medir: en este SDK `.global` mide desde el FRAME de la ventana, barra de título incluida (46 = 32 de barra + 14 de la celda), así que el volteo va contra `window.frame.height` y no contra el rect del contenido. El verificador lo comprobó con una proyección propia e independiente: **delta 0**. Y con dos mutaciones que lo ponen en rojo si alguien se equivoca: volver al anclaje de la barra entera (958 contra 26) y voltear contra `contentLayoutRect` (midY 59 contra 27, exactamente los 32 pt de la barra de título). Sin barra de título (ventana borderless) el mismo anclaje cae en el mismo lugar, y ahora hay test — es el caso del que cuelga toda la observación del SDK.
- **El redimensionado.** Angostar la ventana re-reporta la celda (la barra se aprieta y la celda se corre), y el anclaje la sigue en vez de quedarse en el origen viejo: medido y con test.
- **El piso.** `contentMinSize` = ancho de la barra por (alto de la barra + 200 pt de canvas): en la ventana real da (958, 254), AppKit deriva `minSize` (958, 286) con la barra de título, y en el piso el canvas tiene exactamente 200 pt.
- **S6.** `ToolbarAction.anchorsPop` es neutral respecto de la superficie (el struct compartido no aprende sobre el panel de una sola), y el verificador midió que la barra del overlay renderiza **byte por byte idéntica** con y sin el modificador, en procesos separados.

Deudas que quedan anotadas y NO codeadas, porque hoy son inalcanzables y no quiero código especulativo en un cierre:
- El piso se asigna una vez, en el init, y no se relee: si algún día la barra del editor cambia de alto o de ancho, el piso queda viejo. Hoy la paleta es fija y el alto de la barra es la constante 54.
- `backgroundAnchorRect` se guarda en coordenadas del chrome pero se convierte con el `window.frame.height` del momento del reporte: si el ALTO del chrome cambiara sin que la celda se mueva, el rect quedaría viejo (no hay `onChange` para eso). Misma familia que lo anterior.
- Un tercer caso de la misma familia, que el verificador tampoco cubrió: la celda reporta cuando SwiftUI vuelve a evaluar la vista, así que un re-layout del chrome que no re-renderice SwiftUI dejaría el rect guardado viejo. Alcanzable sólo por cirugía manual de frames, que nadie hace hoy.
- De T4, dos deudas ya escritas en L10: el guard del halo lee sólo `a`/`d` del CTM (invariante que hoy sostiene que la única transformación no identidad es la del propio `composed`), y la rama "over background" reimplementa la regla de la razón inline en vez de llamar al helper, así que las dos copias pueden desincronizarse.

Y las dos tensiones de spec que siguen esperando decisión del dueño, ya anotadas: la palabra "fundido" de S3 (lo que hay es "aparece en el lugar, sin movimiento") y el "un paso de undo" de S2 para borrar una marca (hoy el borrado a mano no asienta paso, así que la acción de VoiceOver es idéntica a la mano y tampoco es deshacible).

Suite completa **1985 tests, 0 fallos** (StareTests 930 + StareCoreTests 1055), exit 0 bajo `Scripts/tests/serial-test.sh`; `swift build -c release` compila (33,35 s).

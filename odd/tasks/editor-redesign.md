# Stare — rediseño del editor de capturas (E1–E8): cierre seguro, Clear deshacible, redo, feedback, atajos, estilos, zoom y nombres

Objetivo: implementar el diseño del mockup https://claude.ai/artifact/F1d5VyRqFeWYGmdzg2zbG4 (v3: auditoría E1–E8, editor propuesto en vivo, estados). **Estado: diseño aprobado (2026-12-01), listo para implementar. Registrado en `odd/backlog.md`.** E9–E11 quedan fuera: tienen su propio canvas aparte.
Rama sugerida: `design/editor` en un worktree `../stare-worktrees/editor` desde `main`. Estrategia de entrega: `ask-on-risk`. Runner: `swift build` + `swift test` en el worktree; `swift build -c release` al cerrar.

## Specs

Superficie principal: `Sources/Stare/CaptureEditor.swift` (ventana ~L101–300, `keyDown` ~L2814–2892, save/copy ~L368–493 y ~L3100–3196, Clear ~L3021–3027, journal `clearMarkHistory` ~L1110), `Sources/Stare/EditorState.swift` (`toolShortcuts = .standard` L63), `Sources/Stare/ToolbarView.swift` (botones de herramienta ~L874, colores ~L952, undo/redo/clear ~L742–749 y ~L966–985, menú del spotlight ~L1260–1277), `Sources/Stare/AppDelegate.swift` (menú de la app ~L361–406), `Sources/Stare/OverlayView.swift` (teclas `9`/`0` ~L1812–1827), `Sources/StareCore/Stroke.swift` (`ArrowHeadStyle` L8, `lineWidth` ~L195). Tests existentes: `Tests/StareTests/CaptureEditor*Tests.swift`, `EditorSaveInPlaceTests.swift`, `EditorWindowCloseTests.swift`.

S1 (E1). Cerrar no pierde trabajo. D1 cerrada: "1" → **Ask**.
- La ventana sabe si hay ediciones sin guardar (marcas, crop, fondo, capas pegadas) desde el último Save, Save As exitoso o la apertura. Con cambios: el botón rojo muestra el punto (`isDocumentEdited`) y el título agrega "— Edited".
- Con cambios sin guardar, Esc (sin selección), ⌘W y el botón rojo abren la hoja estándar de macOS: título "Save the changes to “<file>”?", detalle "If you don't save, your marks are lost.", botones Save (por defecto), Don't Save, Cancel. Save usa el mismo camino que ⌘S (editor-save-in-place S2); si ese camino abre el panel de Save As y el usuario cancela, la ventana no se cierra.
- Sin cambios, Esc/⌘W/rojo cierran directo, como hoy. Esc con algo seleccionado sigue deseleccionando primero.

S2 (E2). Clear all se puede deshacer.
- El tachito limpia todas las marcas como **un solo paso** de undo; ⌘Z las devuelve todas. Hoy `session.clear()` vacía las pilas y `record.clearMarkHistory()` saca los pasos de marcas del journal: el nuevo Clear tiene que ser una entrada del journal (convive con los pasos de payload: crops y canvas) en vez de borrar historia.
- Mensaje en la pastilla: "Cleared N marks" (singular "Cleared 1 mark") con un link "Undo".
- Tooltip "Clear all marks", sin tecla (hoy dice "Clear all (esc)" y en el editor Esc cierra). Deshabilitado sin marcas.
- La barra flotante del overlay comparte `ToolbarView`: su tooltip y su comportamiento de Clear no cambian salvo que el implementador confirme que el texto "(esc)" también es falso ahí.

S3 (E3). Redo y un menú Edit real.
- ⇧⌘Z rehace (hoy `case "z"` en `keyDown` ~L2862 no mira Shift y deshace).
- Menú Edit en la app con Undo ⌘Z, Redo ⇧⌘Z, Copy ⌘C, Paste ⌘V. Con el editor al frente actúan sobre el editor; en otras ventanas (campos de texto de Settings) siguen el responder chain estándar.
- Undo y Redo se deshabilitan con su pila vacía y nombran el paso: "Undo Arrow", "Redo Clear All" (botón, tooltip y menú).

S4 (E4). Copy y Save As avisan.
- Copy muestra "Copied to the clipboard".
- Save As muestra "Saved to <carpeta>/<archivo>" al éxito y un error en rojo con causa al fallar ("Couldn't save to Desktop: the disk is full"); se elimina el `try?` silencioso (~L3196).
- ⌘C copia la imagen editada cuando no hay una capa seleccionada.
- Misma pastilla que Save (abajo al centro, 2.4 s; la de Clear se queda 4 s por el link).

S5 (E5). El editor lee los atajos del usuario.
- Las teclas de herramienta resuelven contra el mapa de Settings, no contra `.standard`. Lo demás de T8/S6 se mantiene: el editor sigue con su propia herramienta y color, desacoplados de las preferencias del overlay.
- Los tooltips muestran la tecla del usuario ("Arrow (W)" si la reasignó).
- Si una tecla del usuario choca con una tecla propia del editor (`G` fondo, dígitos de color, `9`, `0`), gana la del usuario, como en el overlay (comentario ~L1813: "a rebound tool entry keeps winning over a plain digit").

S6 (E6). Estilo de figuras y flecha sin espacio nuevo. D2 cerrada: "inline pero no crees un espacio nuevo pongo en un desplegable como con save. tambien hay que poner una opcion para las figuras rellenas o sin rellenos pero esto no se como lo hariamos porque es algo diferente que el arrow".
- Rectangle, Ellipse y Arrow llevan un chevron chiquito dentro de la esquina inferior derecha de su propio botón (el bar no se ensancha). Click en el chevron o click derecho en el botón abre un menú, como el chevron de Save y el menú del spotlight.
- Rectangle y Ellipse: "Outline" / "Filled" (tecla `9`). Arrow: "Open head" / "Filled head" (tecla `0`). Elegir una opción también arma esa herramienta.
- Un solo valor de relleno compartido por Rectangle y Ellipse (el mismo `shapesFilled` que `9` cambia en el overlay); el ícono de los dos botones se dibuja relleno cuando está activo. El ícono de Arrow muestra la punta elegida.
- `9` y `0` funcionan en el editor igual que en el overlay, y `session.begin` (~L2251) pasa el relleno y la punta a la marca.
- Fuera de alcance: grosor de trazo (hoy fijo por herramienta en `Stroke.lineWidth`) y forma del spotlight (una sola forma ofrecida).

S7 (E7). Zoom visible.
- Control abajo a la derecha del canvas: "−", lectura, "+". La lectura dice "Fit" a 1× y el porcentaje relativo al tamaño encajado en otro caso ("250%"); click en la lectura vuelve a fit (igual que ⌘0). Rango 1×–8× (`EditorViewport`).
- Supuesto: el porcentaje es relativo al encaje, no a píxeles reales.

S8 (E8). Nombres alineados con el resto de la app.
- El ítem de menú "Save Editor" pasa a "Save" ⌘S; debajo "Save As…" ⇧⌘S; "Close Editor" pasa a "Close" ⌘W.
- Botón "Pin to screen" (ícono pin) después de Copy: fija la imagen editada (compuesta) en pantalla por el mismo camino que la card (`OverlayController.pinImage` L813 / `PinnedImageWindow.pin` L741). Pastilla "Pinned to screen". También en el menú File.
- Tooltip de Save: "Save (⌘S) · overwrites <file>". El comportamiento de Save no cambia (editor-save-in-place S2).

S9. Nada más cambia: un solo bar arriba, el set de herramientas (sin Text ni Laser), Save que sobrescribe en sitio, presets de fondo, la pastilla de estado, Crop con Return/Esc, ⌘V y drag-and-drop de imágenes, `[`/`]`/⌫ sobre capas. Suite verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | ⇧⌘Z rehace; menú Edit; Undo/Redo deshabilitados y con nombre del paso | S3, S9 | inline | hecho | 9e90172 |
| T2 | Clear como un paso del journal, pastilla con Undo, tooltip y deshabilitado | S2, S9 | inline | hecho | 5db2744 |
| T3 | Seguimiento de cambios, punto y "— Edited", hoja Save/Don't Save/Cancel en Esc/⌘W/rojo | S1, S9 | inline | hecho | d6710f6 |
| T4 | Feedback de Copy y Save As (éxito y error), ⌘C | S4, S9 | inline | hecho | 87f3b80 |
| T5 | Menús de estilo en Rectangle/Ellipse/Arrow, teclas 9/0, íconos según estilo | S6, S9 | inline | hecho | 2f468e9 |
| T6 | Mapa de atajos del usuario en el editor y en sus tooltips | S5, S9 | inline | hecho | 6346e43 |
| T7 | Control de zoom | S7, S9 | inline | hecho | c5be458 |
| T8 | Nombres de menú, Pin to screen, tooltip de Save | S8, S9 | inline | hecho | d2a9335 |

Ruta: inline en todas; casi todas tocan `CaptureEditor.swift` y `ToolbarView.swift`, así que no hay superficies disjuntas para escritores en paralelo. Orden sugerido: T1 → T2 → T3 primero (son los que hoy pierden trabajo), después el resto.
Riesgo: T3 decide cuándo se descartan ediciones y cuándo se sobrescribe el original (ítem 1 de alto riesgo) → verificación independiente al cerrar T3. T1 agrega un menú Edit a toda la app y T6 cambia el ruteo de teclas que comparte con el overlay (ítem 3: código compartido) → test de no-regresión del overlay en cada uno. El resto, `Risk: none` salvo lo que encuentre el implementador.

## Log

L1. "ahora siguiendo con el mismo principio de disennar y planificar vamos a trabajar en el editor de stare" — pedido original (2026-12-01). Auditoría hecha desde el código (E1–E11). Verificados a mano: ⇧⌘Z deshace (`CaptureEditor.swift` ~L2862) y el tooltip "Clear all (esc)" (`ToolbarView.swift` L749).

L2. "si y anota E9-E11 para cuando terminemos este canva crear uno para estos 3" (2026-12-01). Alcance de este doc: E1–E8. E9 (accesibilidad), E10 (recomposición del fondo a resolución completa) y E11 (anclaje del popover de Background, tamaño mínimo de ventana) van a un canvas propio.

L3. D1 cerrada (2026-12-01): "1" → Ask (hoja estándar Save / Don't Save / Cancel). S1 escrito.

L4. D2 cerrada (2026-12-01): "inline pero no crees un espacio nuevo pongo en un desplegable como con save. tambien hay que poner una opcion para las figuras rellenas o sin rellenos pero esto no se como lo hariamos porque es algo diferente que el arrow" → chevron en la esquina de cada botón con su propio menú; relleno compartido por Rectangle y Ellipse como en el overlay. Mockup v3. S6 escrito.

L5. "aprobado el canvas sigue" (2026-12-01). Diseño aprobado; entrada arriba de `odd/backlog.md`. Siguiente paso del implementador: crear la rama/worktree y arrancar por T1. Siguiente paso del diseño: canvas de E9–E11.

L6. Implementación de T1–T8 en `design/editor` (worktree `../stare-worktrees/editor`), commits `9e90172` (T1), `5db2744` (T2), `d6710f6` (T3), `87f3b80` (T4), `2f468e9` (T5), `6346e43` (T6), `c5be458` (T7), `d2a9335` (T8) y el arreglo `8c971e6`. La suite completa queda verde (1049 tests) y `swift build -c release` compila. Dos defectos propios encontrados por los tests antes de cerrar: el editor abría con Undo habilitado sobre un journal vacío, y el control de zoom de T7 tapaba la esquina inferior derecha del marco de crop (lo cazó `CaptureCropFrameTests`, que falló en la corrida completa y pasó al esconder el control mientras el crop está armado).

L7. Cierre seguro, segunda vuelta: el verificador independiente encontró un blocker en T3 (S1) —borrar una marca ya guardada no marcaba el documento como sucio, así que Esc/⌘W/el botón rojo cerraban sin hoja y descartaban el borrado en silencio— y el dueño sumó la cuarta salida. `7ed23eb` arregla el blocker en la raíz (el borrador republica la huella en cada remoción real, como el resto de los sitios de mutación; también se publica el arrastre de capas) y suma A3 (el nombre que la hoja promete se congela al presentarla) y A4 (un segundo ⌘W con la hoja arriba no encola otra). `A5` quedó dentro: ⌘Q pide con la misma hoja, ventana por ventana, `.terminateLater` hasta que todas contesten, y no pregunta nunca por trabajo que no existe. A1 (dibujar y borrar deja el documento sucio con un paso de undo aunque los píxeles coincidan con la apertura) sigue abierto y reportado.

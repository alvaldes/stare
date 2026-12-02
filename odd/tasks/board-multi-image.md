# Stare — varias imágenes por página en el whiteboard

Objetivo: una página del board deja de tener **una** capa de imagen y pasa a tener **varias**, apiladas, cada una con su colocación y su selección. Hoy pegar otra captura borra la anterior porque el modelo tiene un solo slot.

Rama: `design/board-images` en el worktree `../stare-worktrees/board-images` desde `main`. Runner: `swift build` + `swift test` (por `Scripts/tests/serial-test.sh`). Al cerrar: `swift build -c release`.

## Specs

Superficie: `Sources/StareCore/WhiteboardPages.swift` (`BoardPage.image` L449, `paste` L624, `movePageImage`/`placePageImage`/`restorePageImage`), `Sources/Stare/WhiteboardView.swift` (`isBoardImageSelected` L487, `grabBoardImage` L~536, `deleteBoardImageIfSelected`, `removePageImageOnEscape`, `mouseDown` L967, `draw` del layer, `noteBoardImageEdit`, `restorePageImage`), `Sources/StareCore/BoardImage.swift` (`BoardImage`), y los tests `Tests/StareTests/BoardImageLayerTests.swift`, `BoardImageUndoTests.swift`, `BoardPasteboardTests.swift`.

S1 (varias). Pegar **agrega** una capa; no reemplaza. `⌘V`, un drop y un pick del historial usan la misma ruta (`WhiteboardView.pasteImage`), así que los tres acumulan. Una página sin capas sigue comportándose como hoy.

S2 (selección). La capa recién pegada queda seleccionada (borde azul). Un click sobre una capa selecciona **la de arriba que contenga el punto**. Un press que no agarra ninguna capa suelta la selección (regla que ya existe en `mouseDown`: no la rompas).

S3 (borrar). `⌫`/Delete con una capa seleccionada borra **esa** capa y ninguna otra. Sin selección, `⌫` sigue actuando sobre las marcas como hoy.

S4 (mover y redimensionar). El arrastre y los grips actúan sobre la capa seleccionada, con los mismos clamps en espacio de página de hoy.

S5 (orden y dibujo). Las capas se dibujan en orden de pegado (la última arriba), encima del color de página y debajo de las marcas, y cada una conserva su `BoardImage.rect` y su transformación.

S6 (undo). Cada pegado, borrado, movimiento y resize es **un** paso del stream de undo que ya existe (`onBoardImageEdited`), y deshacer restaura el stack exacto (todas las capas de la página, no sólo una). No agregues un segundo sistema de undo.

S7 (lo que no cambia). Las convenciones ⌥ de arrastre y resize, que Esc limpia la página (marcas **y todas las capas** de imagen, como hoy limpia la única), que cambiar de página no mezcla capas, que la imagen es valor de sesión y no se persiste (`persisted`), y que una capa nunca se dibuja fuera del área visible por culpa de un clamp.

S8 (cierre). `swift test` completo verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Modelo: `BoardPage.images`, `paste` que agrega, APIs por índice, `restorePageImages` | S1, S6, S7 | inline | hecho | `0d4d0bd` |
| T2 | Vista: dibujo de todas las capas, hit-test de arriba, selección, ⌫, gestos por capa | S2, S3, S4, S5 | inline | hecho | `a3b5e82`, `06f0766`, `6815250`, `afd0410`, `ee2a448` |
| T3 | Undo: el paso lleva el stack de la página y lo restaura entero | S6 | inline | hecho | `0d4d0bd`, `aeaf066` |
| T4 | Tests existentes adaptados + tests nuevos de acumulación, borrado por capa y orden | S1–S8 | inline | hecho | `aeaf066` |

Estado reconciliado el 2026-12-02 contra `main`: las cuatro tareas están mergeadas en
`d70d79f` y el worktree `../stare-worktrees/board-images` ya no existe. Verificado por
código (`BoardPage.images: [BoardImage]`, `paste` que agrega, `restorePageImages`) y por
tests (`Tests/StareTests/BoardImageLayerTests.swift`, `BoardImageUndoTests.swift`,
`BoardPasteboardTests.swift`). Esta tabla decía "pendiente" por desactualización, no
porque faltara trabajo.

Riesgo: T1 cambia el tipo público `BoardPage.image` de StareCore, que consumen la vista, el undo y los tests — ítem 3 de alto riesgo (contrato que otros consumen) → verificador independiente al cerrar T1.

## Log

L1. "si e pega pero al pegar otra se borra la anterior" (2026-12-02). Pedido original: varias imágenes por página. Hoy `BoardPage` documenta "One image per page: pasting again replaces it".

L2. "la imagen nunca pierde el borde azul de edicion aunque no este el foco en esa marca" (2026-12-02). Arreglado aparte en `mouseDown` (un press que no agarra la capa suelta la selección), con test en `BoardPasteboardTests`. S2 lo conserva.

L3. Reconciliación (2026-12-02): T1–T4 se marcaron "pendiente" hasta hoy, pero el trabajo
estaba mergeado desde `d70d79f`. Las cuatro quedan en "hecho" con sus commits. Lo que
queda abierto del hilo board es de `odd/backlog.md`, no de este doc: el orden de apilado
(decidido: modelo Excalidraw explícito, ver `odd/tasks/board-z-order.md`) y que las
imágenes no sobreviven a un cierre de la app.

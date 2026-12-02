# Stare — rediseño del panel de historial (⌥⇧I): hover, metadata, confirmaciones y thumbnails

Objetivo: implementar el diseño del mockup https://claude.ai/artifact/DkdyYgDUxgEhDrXeJHhgP4 (auditoría H1–H8 + panel propuesto en vivo + estados de la celda). **Estado: diseño aprobado (2026-12-01), listo para implementar. Registrado en `odd/backlog.md`.**
Rama sugerida: `design/history-panel` en un worktree `../stare-worktrees/history-panel` desde `main`. Estrategia de entrega: `ask-on-risk`. Runner: `swift build` + `swift test` en el worktree; `swift build -c release` al cerrar.

## Specs

Superficie principal: `Sources/Stare/CaptureHistoryPanel.swift` (`CaptureHistoryPanelContent` ~L849, `CaptureHistoryCell` ~L1123, `CaptureHistoryPanelModel` menú/armado ~L595–750). Pick: `OverlayController.deliverHistoryPick` (L909). Tests existentes: `Tests/StareTests/CaptureHistoryPanelTests.swift`.

S1 (H1). El panel dice qué hace el click. Hoy el click/Return copia al clipboard (o pega en el board si hay board activo, `HistoryPickDestination`) y cierra el panel sin decir nada. Un pie del sheet muestra "Click to copy · drag to share · right-click for more"; con board activo, "Click to paste on the board". El comportamiento del pick no cambia.

S2 (H2). Estado de hover en la celda: fondo suave detrás de la celda y el thumbnail escala a 1.02; aparecen el tamaño en píxeles y un botón × de borrar pequeño arriba a la derecha del thumbnail. Ese × usa el mismo armado de dos clicks que el Delete del menú (`armedForDelete`). Respeta Reduce Motion (sin escala).

S3 (H3). Línea de metadata con dos estilos. D1 cerrada: "me gustan las 2 opciones asi que por defecto el de agrupar por dia pero con la opcion de pasar a hora relativa."
- Agrupado (default): encabezados de sección "Today", "Yesterday", luego fecha corta ("Sat 28 Nov"); cada celda muestra solo la hora.
- Relativo: cada celda muestra "12 min ago", "3 h ago", "Yesterday", "3 days ago"; sin secciones.
En ambos, el tamaño en píxeles ("2880×1800") se ve solo en hover o en la celda seleccionada, alineado a la derecha de la línea.

S10. Un solo valor guardado, editable desde el panel y desde Settings. "Y en settings decidir cual es el default o cual es el actual para que persista y se sincronice con el del historial en amgbos sentidos."
- Persistencia: un campo nuevo en `HistoryPreference` (`Sources/StareCore/AppPreferences.swift` ~L384), p. ej. `dateStyle: HistoryDateStyle` (`.groupedByDay` | `.relative`), con default `.groupedByDay`. Decodificación tolerante como `thumbnailSize`: si falta la clave o el valor es desconocido, vale `.groupedByDay` y el resto del documento no falla.
- Panel: un switch de dos íconos en el header, entre el contador y Clear (calendario = "Grouped by day", reloj = "Relative time", con tooltip). Cambiarlo escribe la preferencia, no un estado local del panel.
- Settings: una fila "Capture dates" en la card Previews de `HistoryPreviewsCard` (`Sources/Stare/SettingsHistoryPane.swift` ~L173), debajo de "Thumbnail size", con un picker de las dos opciones y el detalle "How the history labels each capture. The switch in the panel header changes this too."
- Sincronía en los dos sentidos: los dos controles leen y escriben el mismo valor de `PreferencesModel`. Con el panel y Settings abiertos a la vez, cambiar uno actualiza el otro sin reabrir nada. Hoy el panel solo **lee** la preferencia con un closure al abrirse (`thumbnailSize: () -> Double`, `CaptureHistoryPanel.swift` ~L516–531), así que necesita también un camino de escritura y observar los cambios mientras está abierto.
- Supuesto (interpretación de "el default o el actual"): es un único valor, no un default separado de un estado actual. Lo que eligió el usuario por última vez, en cualquiera de los dos lugares, es lo que se ve la próxima vez que se abre el panel.

S4 (H4). Delete armado: la celda entera se tiñe de rojo (fondo + borde de 2 pt) y la línea de metadata se reemplaza por el texto de confirmación. La cápsula que hoy tapa el thumbnail se elimina; la imagen queda entera a la vista.

S5 (H5). Clear con dos pasos, igual que Delete: el primer click arma (botón rojo, texto "Clear N captures"), el segundo borra. Esc, una flecha, un pick o un click en otra celda desarman. Hoy un solo click borra todas las capturas guardadas, archivos incluidos.

S6 (H6). El ítem "Float" del menú contextual pasa a llamarse "Pin to screen", el mismo nombre que usa la capture card. La acción no cambia.

S7 (H7). El pie del sheet lista las teclas: "←→↑↓ move · ↩ copy · esc close" (con board activo, "↩ paste"). Esc con algo armado (Delete o Clear) primero desarma; un segundo Esc cierra el panel.

S8 (H8). Thumbnails decodificados una vez: un thumbnail reducido al ancho de la celda × escala de pantalla (ImageIO `CGImageSourceCreateThumbnailAtIndex` o equivalente), cacheado por id de entrada y revisión del archivo. Una reescritura en sitio (editor-save-in-place) tiene que seguir llegando a la celda: la caché se invalida con la misma revisión que hoy re-keyea el grid (`model.revision`). El drag-out y el pick siguen usando la imagen completa.

S9. Nada más cambia: el sheet con solo las esquinas de arriba redondeadas, el letterbox 4:3 (`CaptureHistoryThumbnail`), el contador "3 / 10", la selección azul, el drag-out (con el payload que tenga `main` en ese momento), el orden del menú, la altura 0.42 y la preferencia de tamaño de thumbnail. Suite verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Hover de la celda, × con armado, celda armada en rojo sin cápsula | S2, S4, S9 | inline | hecho | 3f473e8 |
| T2 | Clear en dos pasos y Esc que desarma | S5, S7, S9 | inline | hecho | 3f473e8 |
| T3 | Pie con hints de click/teclas (variante board) y "Pin to screen" en el menú | S1, S6, S7, S9 | inline | hecho | 3f473e8 |
| T4 | Dos estilos de metadata, tamaño solo en hover/selección, preferencia `dateStyle` con switch en el panel y fila en Settings sincronizados | S3, S10, S9 | inline | hecho | 94149c0 |
| T5 | Thumbnails reducidos y cacheados, invalidados por revisión | S8, S9 | inline + worker acotado | hecho | 6a8c6a6 |

Ruta: inline en todas; T1–T4 tocan `CaptureHistoryPanel.swift`, así que no hay superficies disjuntas para escritores en paralelo. T5 puede tocar `CaptureHistoryStore` (StareCore) además del panel.
Riesgo: T2 toca un borrado irreversible (ítem 1 de alto riesgo: borra capturas guardadas) → verificación independiente al cerrar T2. El resto, `Risk: none` salvo lo que encuentre el implementador.

## Log

L1. "hay espacio de mejora para el disenno del historial?" — pedido original (2026-12-01). Respuesta: hover inexistente, metadata repetida, confirmación de borrado que tapa la imagen, atajos sin mostrar, decodificación a resolución completa.

L2. "crea otro canva como el hicimos con la card para dejar todo documentado y que otro agente lo implemente mientras nosotros solo disennamos y planificamos" (2026-12-01). Se publicó el mockup https://claude.ai/artifact/DkdyYgDUxgEhDrXeJHhgP4. Hallazgos nuevos al mapear el código: Clear borra todo con un solo click (`clearHistory()` L633) mientras Delete pide dos; el menú dice "Float" y la card ya dice "Pin to screen"; el pick copia o pega en el board y cierra el panel sin feedback.

L3. D1 cerrada (2026-12-01): "me gustan las 2 opciones asi que por defecto el de agrupar por dia pero con la opcion de pasar a hora relativa. Y en settings decidir cual es el default o cual es el actual para que persista y se sincronice con el del historial en amgbos sentidos" → S3 reescrito, S10 agregado, T4 desbloqueado. El mockup v2 muestra el switch en el header y la fila de Settings sincronizados.

L4. "esta aprobado registra el en el backlog esto y donde esta cada info para cuando se resuelva el agente sepa donde esta la informacion" (2026-12-01). Diseño aprobado; entrada agregada arriba de `odd/backlog.md` con los punteros al doc, al mockup v2, al mirror de Engram y al código. Siguiente paso del implementador: crear la rama/worktree y arrancar por T1.

L5. "tu vas a implementar el history pane mientras el otro agente hace lo que le pediste" (2026-12-01). El panel lo implementa el padre, en paralelo con el worker del editor. Rama `design/history-panel`, worktree `../stare-worktrees/history-panel`, desde `main` en `25d501c`. T1–T3 en un commit, T4 en el siguiente, T5 delegado a un worker acotado sobre el mismo worktree.

Decisiones e interpretaciones registradas al implementar (todas dentro de S1–S10, ninguna agrega comportamiento pedido):

- El × de la celda (S2) **no** cierra el sheet, a diferencia de la acción armada del menú (round four S1): el × es el control de la grilla, y cerrar el panel encima de un borrado que el usuario puede querer repetir le esconde el resultado. Comparte el mismo `armedForDelete`, así que el armado de las dos puertas es uno solo.
- El × vive en la capa de arrastre (AppKit), no en SwiftUI: esa capa es la que recibe el press — un control de SwiftUI debajo nunca vería el click. Es el mismo recurso que ya usa la capture card para sus controles de esquina.
- La fecha corta de S3 ("Sat 28 Nov" en el mockup) se formatea en el orden del locale del usuario, no con un orden fijo día-mes: el ejemplo del canvas es cómo se ve en un locale, no un formato que la app deba imponer a todos.
- El estilo relativo dice "Just now" por debajo del minuto (S3 no nombra ese caso y "0 min ago" se lee como un defecto). Singular: "1 day ago".
- El Clear armado dice "Clear 1 capture" en singular (S5 nombra el plural; el plural de uno no es un plural).
- La celda armada muestra la confirmación en lugar de la fecha **y** del tamaño (S4 dice que reemplaza la línea de metadata).
- `isDateInYesterday` no se usa para nada derivado de un `now` inyectado: lee el "hoy" real. `CaptureHistoryDateLabels.isYesterday` lo calcula desde la referencia, que es lo que hace deterministas los tests de los tres encabezados.
- El pie (S1/S7) pregunta la ruta al overlay en vez de adivinarla: `OverlayController.historyPickTarget` corre la misma decisión `HistoryPickDestination` que la entrega, así que el texto no puede describir un comportamiento que el pick no tiene.

L6. Verificación independiente de T2 (ítem de alto riesgo 1: el Clear borra archivos). Veredicto: ningún click único alcanza `CaptureHistoryStore.clear()`; las cláusulas de S5 y S7 cubiertas, con dos hallazgos que se corrigieron en `547e409`:

- El primer click del Delete del menú dejaba armado el Clear del header: dos confirmaciones destructivas esperando a la vez. S5 dice que un click en una celda desarma Clear, y ahora las dos puertas a la celda pasan por el mismo lugar.
- El label armado contaba la lista del modelo, que no ve una captura tomada con el sheet abierto (un atajo global no espera al panel): decía "Clear 2 captures" y borraba tres. Ahora lee el store, que es exactamente lo que vacía el click confirmador, y armar reconcilia la lista con el store.

Queda registrado como riesgo residual, **fuera** de T2 y preexistente en `25d501c`: el botón Clear del panel de Settings (`SettingsHistoryPane.swift:137 → 166`) vacía todo el historial con un click, sin confirmación ni undo. Es el mismo peligro del ítem 1 en otra superficie, y no lo cambié porque S9 cierra el alcance en el sheet.

L7. "1. si pasa a 2 pasos" (2026-12-01), sobre el riesgo residual que dejó anotado el verificador de T2: el botón Clear del panel de Settings vaciaba todo el historial con un click, sin confirmación ni undo. Ahora usa la MISMA regla que el sheet — `HistoryClearConfirmation`, un solo tipo de valor para las dos superficies, así el texto y los dos pasos no pueden divergir: el primer tap arma (botón rojo, "Clear N captures", singular "1 capture"), el segundo vacía, y alejarse (cerrar la sección, releer el historial) desarma. El label armado sigue leyendo el store, que es lo que el click confirmador borra.

El backlog no tenía anotado este caso: la línea que dice "deletes the whole history with one click on Clear" se refiere al panel ⌥⇧I, que ya se arregló en T2. El de Settings era otra superficie con el mismo peligro del ítem 1 y quedó afuera del doc hasta ahora.

# Stare — el orden de apilado del board (modelo Excalidraw explícito)

Objetivo: marcas e imágenes de una página del board comparten **un** orden de apilado, y ese
orden se cambia con cuatro acciones explícitas. Seleccionar **no** sube nada.

Origen: `odd/backlog.md` → "The board's stacking order — focus has never decided it".
Dueño, 2026-12-02: "esta decidido el modelo excalidraw explicito". El worktree
`../stare-worktrees/board-images` ya no existe y el stack de imágenes está mergeado
(`d70d79f`), así que esta rama puede salir directo de `main`.

Rama: `design/board-z-order` en el worktree `../stare-worktrees/board-z-order` desde `main`.
Runner: `swift build` + `swift test` (por `Scripts/tests/serial-test.sh`). Al cerrar:
`swift build -c release`.

## Specs

Superficie a confirmar al arrancar T1: `Sources/StareCore/WhiteboardPages.swift`
(`BoardPage.images` L452, en orden de pegado; `BoardPage` documenta L443–452 que las capas
van encima del color de página y debajo de las marcas), `Sources/StareCore/DrawingSession.swift`
(L103, las marcas), `Sources/Stare/WhiteboardView.swift` (`keyDown` L1116, el bloque de
Command L1154, el dibujo del layer y el hit-test), `Sources/Stare/OverlayController.swift`
(el `keyMonitor` L644 y el ruteo de teclas del board).

S1 (las cuatro acciones). Existen cuatro acciones de orden y se llaman así:
**Bring Forward `⌘]`**, **Send Backward `⌘[`**, **Bring to Front `⌥⌘]`**, **Send to Back `⌥⌘[`**.
Son las cuatro de Excalidraw — verificado contra `packages/excalidraw/actions/actionZindex.tsx`
y su PR #784 — con esas cuatro combinaciones, no otras.

S2 (un solo orden). El orden es **uno** para marcas e imágenes juntas, como en Excalidraw:
no hay dos listas apiladas por tipo. Una imagen puede quedar encima de una marca y una marca
encima de una imagen, y el dibujo las pinta de abajo hacia arriba en ese orden.

S3 (la selección no sube nada). Seleccionar una capa o una marca **no** la trae adelante. El
orden es estable hasta que se usa una de las cuatro acciones. Es la decisión del dueño y la
alternativa (subir al seleccionar) quedó descartada: rompe el orden cada vez que alguien
clickea algo que quería dejar abajo.

S4 (sin selección no hay acción). Las cuatro acciones actúan sobre lo seleccionado. Sin
selección no hacen nada y no son un error visible; la primera y la última capa del orden
tampoco se mueven más allá de su extremo.

S5 (undo). Cada una de las cuatro acciones es **un** paso del stream de undo que ya existe
(`onBoardImageEdited`, el mismo que usan pegar, borrar, mover y redimensionar), y deshacer
restaura el orden exacto. No se agrega un segundo sistema de undo.

S6 (lo que no cambia). El orden de apilado sigue siendo un valor de sesión, no se persiste
(`persisted`, igual que hoy). Pegar una imagen nueva la deja **sobre las otras imágenes y
debajo de las marcas**, que es exactamente donde el board la dibuja hoy — levantarla por
encima de las marcas es ahora Bring to Front, no el pegado. El hit-test sigue encontrando la
de arriba que contenga el punto. Esc limpia la página. Cambiar de página no mezcla órdenes.

S7 (cierre). `swift test` completo verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Modelo: un orden para marcas e imágenes (`BoardPage.layerOrder`/`zOrder`), APIs de reordenar | S2, S4, S6 | inline | hecho | `46aef71` (código), `f7d5378` (doc) |
| T2 | Vista: dibujo y hit-test en ese orden | S2, S3, S6 | inline | hecho | `ffefb80` |
| T2b | Captura, Copy y el blur "beneath" respetan el orden igual que la vista | S2, S6 | inline | pendiente | — |
| T3 | Las cuatro acciones en un menú de contexto, más sus cuatro teclas | S1, S4 | inline | hecho | ver T4 |
| T4 | Undo: cada acción un paso del stream existente | S5 | inline | hecho | mismo commit que T3 |
| T5 | Tests: orden, estabilidad ante selección, extremos, undo, y que nada más cambió | S1–S7 | inline | en curso | 34 tests propios hasta T4 |

Nota de T7 (L13): los tres los reporta el dueño sobre la app construida del worktree, así que son
regresiones de aceptación, no del modelo. (1) seleccionar una marca y después una imagen deja las dos
seleccionadas; (2) una marca encima de una imagen no se puede agarrar del marco para moverla o rotarla
porque el press la resuelve la imagen; (3) con sólo imágenes y sin selección previa, el menú de contexto
abre con los cuatro ítems deshabilitados, porque el click derecho no resuelve qué capa está debajo.
(3) contradice S4 leído al pie de la letra —"sin selección no hacen nada"— y el dueño pide lo contrario:
el menú actúa sobre lo que está debajo del cursor. S4 se lee entonces como "sin nada debajo del cursor
no hacen nada", y el click derecho selecciona lo que va a mover.

Riesgo: T1 cambia `BoardPage`/`DrawingSession` en StareCore, que consumen la vista, el undo,
el archivo de arranque y los tests — ítem 3 de alto riesgo (contrato que otros consumen) →
verificador independiente al cerrar T1. T2 puede tocar el hit-test compartido (ítem 3).

## Log

L1. `odd/backlog.md`, "The board's stacking order — focus has never decided it" (2026-12-02).
El dueño: "esta decidido el modelo excalidraw explicito". Síntoma: con dos imágenes apiladas,
la de abajo queda abajo y no hay forma de levantarla.

L2. Reconciliación (2026-12-02): `odd/tasks/board-multi-image.md` figuraba T1–T4 "pendiente"
pero estaba mergeado en `d70d79f`. Este doc toma el hilo desde ahí.

L3. ~~Pendiente de confirmación del dueño antes de T3~~ **Cerrada el 2026-12-02**: el
board no tiene menú de contexto hoy (no hay `NSMenu` ni `rightMouseDown` en
`WhiteboardView.swift`), así que se crea con las cuatro acciones y nada más. Las teclas
viven en el board, no en la barra de menús. Decisión del dueño sobre las tres opciones.

L4. T1, decisiones de implementación (2026-12-02). El dueño eligió este frente sobre el
pulido del editor y Settings IA v2. Worktree `../stare-worktrees/board-z-order`, rama
`design/board-z-order` desde `main` (`18a6b1a`).
- El orden se guarda como `BoardPage.layerOrder` y `zOrder` lo **reconcilia al leerlo**: las
  capas que ya no existen se caen y las nuevas se insertan donde su tipo va. Nada tiene que
  mantenerlo en `paste`, `removePageImage`, `restorePageImages` ni en el clear, así que una
  entrada nunca queda colgada.
- `Stroke` y `BoardImage` ya tienen `id: UUID`, así que la referencia es `.mark(id)` /
  `.image(id)` y no un índice: deshacer, borrar y rehacer no pueden correr el orden.
- Un pegado nuevo queda sobre las otras imágenes y **debajo de las marcas**, que es donde el
  board ya lo dibujaba; subirlo por encima de las marcas es ahora Bring to Front. Así el
  cambio no altera nada que nadie haya pedido.
- `PersistedBoardPage` no cambia: el orden sigue siendo valor de sesión (S6).

RED observado: `swift build --build-tests` falla con "value of type `WhiteboardPages` has no
member `reorder`" / "`zOrder`" (job-1). Tests en `Tests/StareTests/BoardZOrderTests.swift`,
11 casos: orden por defecto, las cuatro acciones, los dos extremos, una sola capa, capa
ajena, que mover/redimensionar no reordena, borrar, el seam del undo, el clear y el cambio
de página.

L5. T1 cerrado (2026-12-02). Suite completa en el worktree: **1055 tests, 0 failures**; los 14
de `BoardZOrderTests` verdes después de un RED real (build fallando con "no member
`reorder`/`zOrder`"). Commits `f7d5378` (docs) y `46aef71` (modelo + tests), en ese orden.

L6. El verificador independiente de T1 **no fue admitido** en este lanzamiento (la
declaración de riesgo no quedó en el formato que el admisor reconoce) y la regla es no
reintentar: la verificación de T1 quedó hecha en línea —suite completa, más un repaso de
escrituras (`layerOrder` sólo se escribe en `setLayerOrder`, que sólo llama `reorder`) y de
las comparaciones de `BoardPage` en el repo (ninguna depende del orden). **T1 sigue debiendo
su verificador independiente**; queda anotado para el cierre de la feature.

L7. T2 (2026-12-02). El plan: `OverlayView.draw` gana un gancho `drawLayers(in:dirty:)` cuyo
cuerpo por defecto es el `drawMarks` de hoy —el overlay no cambia de comportamiento— y
`WhiteboardView` lo sobrescribe para caminar `zOrder` pintando imágenes y marcas en ese
orden; las marcas transitorias (laser) siguen yendo primero, debajo. El hit-test deja de
recorrer `images.reversed()` y recorre `zOrder` al revés. `drawPageImage` se parte en un
pintado por capa para poder intercalarlo.

L8. T2b nace de T2 (2026-12-02): hoy la captura compone las imágenes **debajo de todas** las
marcas (`boardContentBeneath` → `BoardImage.composited` → `MarkCompositor.composite`), así
que en cuanto el orden pueda intercalar, lo guardado y lo copiado discreparían de lo que el
board muestra. S2 lo pide: la captura tiene que seguir el mismo orden que la vista, y el
blur de una marca tiene que difundir sólo lo que está debajo de ella en ese orden.

L9. Decisión del dueño (2026-12-02): las cuatro acciones se ven en un **menú de contexto** en
el board (click derecho), con sus cuatro teclas. No se agrega nada a la barra de menús. T3 se
implementa junto con T4 como una sola unidad: una acción de orden que no se puede deshacer es
un defecto, no una tarea aparte. Los ítems quedan deshabilitados cuando no hay selección o
cuando el movimiento no existe (S4), así que el menú siempre aparece y nunca miente.

L10. T3+T4 cerrados juntos (2026-12-02), como decidió L9. El board gana su primer menú de
contexto: exactamente las cuatro acciones, con sus cuatro teclas, deshabilitadas cuando no
hay selección o el movimiento no existe. Las teclas viven en el bloque Command de
`WhiteboardView.keyDown` (el `⌥` separa ⌘]↔⌥⌘]; ⌘0, ⌘B, ⌘±, ⌘⌫ y las flechas siguen
igual). Se arregla **una** capa por acción: la seleccionada, o la de arriba de la selección
múltiple — el spec no pide arreglar un grupo junto y no se inventó.

El undo: una acción de orden no toca el stack de imágenes ni las marcas, así que no cabía en
la entrada `.boardImage` (su guardia de stack igual la rechazaba). Viaja como entrada
hermana `.boardOrder` con `[BoardLayer]` antes/después, por `onBoardOrderChanged`, y se
restaura con `WhiteboardPages.restoreLayerOrder(_:at:)` — misma forma que
`restorePageImages`: índice ajeno y restauración sin cambio se rechazan. La entrada participa
de lo que el stream ya hace: remapeo al borrar/mover página, supervivencia al hard clear y
fork del redo.

16 tests nuevos en `BoardZOrderArrangeTests` (menú y matriz de deshabilitados, las cuatro
teclas por marca y por imagen, la de arriba de una selección múltiple, ida y vuelta con ⌘Z/⇧⌘Z
para una marca y una imagen, y que ⌘0/⌘B con selección sigan contestando igual). Suite
completa: 1055 verdes.

L11. T2b implementado en línea (2026-12-02): el lanzamiento del worker fue rechazado por el
admisor —`Spec: … T2b` no encaja en el patrón numérico `T<n>`, y la regla es no reintentar—
así que lo escribí yo. StareCore gana `BoardPage.composed(over:scale:diffusesContent:)`, que
camina `zOrder` UNA vez componiendo las marcas en tandas (cada blur difunde sólo lo que ya
está debajo, y una imagen entre dos tandas cae entre ellas) y `BoardPage.layersBeneath(_:)`,
que dice qué hay estrictamente debajo. `captureBoardMarks` pide la base sin imágenes
(`boardPageComposition(includingImages: false)`) y compone el orden entero; el blur vivo
(`boardContentBeneath`) dejó de meter todas las imágenes debajo de todas las marcas y camina
el orden hasta la marca. `BeneathKey` gana `layerOrder`, si no un arrange dejaría píxeles
viejos en caché: eso era un bug real de la caché, no una precaución.

Cuatro tests en `BoardZOrderCaptureTests`: la captura subida queda encima de la marca, la
equivalencia con el camino viejo para una página nunca reordenada (cuatro puntos, tolerancia
0.002), el blur que difunde lo de abajo y no lo de arriba, y qué cuenta como "debajo". Los
umbrales de color son relaciones —el rojo de la captura domina, el pixel cambia al subirla—
no constantes de la paleta: las dos primeras versiones fallaban por adivinar los valores del
ink y del retinte de color, no por el orden.

L12. Verificador independiente de T1 (2026-12-02), pagado después de la decisión del dueño.
Verdicto: (a) reconciled on read **cumple** —600 operaciones aleatorias sin duplicados ni
capas perdidas—; (b) las cuatro acciones y todos los rechazos **cumplen** (tras seis
rechazos, `layerOrder` y `zOrder` quedan idénticos); (c) **cumple**: los únicos escritores son
`init`, `setLayerOrder` y `reorder`; (d) **cumple salvo un camino de pegado** (abajo).

Hallazgos y qué se hizo:
1. **Bloqueaba S6.** Un pegado nuevo caía arriba de una marca si antes se había levantado una
   imagen por encima de las marcas (`lastImage` se anclaba a la última imagen del orden, no a
   la última debajo de las marcas). Arreglado: la inserción se ancla a la última imagen que
   está debajo de la primera marca, y si no hay lugar el pegado va al fondo. Con una captura
   levantada, el pegado siguiente queda debajo de todo — que es lo que S6 pide, y ahora tiene
   test (`testPasteLandsBeneathTheMarksAfterAnImageWasRaised`).
2. **Duplicado posible** por la costura pública: `restorePageImages([l, l])` producía dos
   entradas. Arreglado: la membresía es por id, un id entra una vez (`missingImages`/
   `missingMarks` se construyen recorriendo los arrays y marcando lo ya visto).
3. **Advisory, sin arreglar:** si una marca está deshecha y se reordena mientras no está, al
   rehacerla vuelve arriba y no a su ranura. Queda pinneado por
   `testAReorderWhileAMarkIsUndoneLosesItsSlot` como comportamiento de hoy.
4. **Advisory, sin arreglar:** leer `zOrder` es O(marcas×imágenes) por los dos `Set` y la
   búsqueda. Medido: 0.015 ms con 10 marcas, 0.2 ms con 100, 1.6 ms con 500. Hoy se lee una vez
   por pintado; queda anotado para cuando haya tableros grandes.
5. Nota de contrato: `BoardPage` es `Equatable`, así que `layerOrder` ahora participa. Hoy
   nada compara páginas completas, y el archivo de arranque no cambia.

Los 11 probes del verificador quedaron en `BoardZOrderModelProbeTests` como cobertura.
`swift build -c release` compila. Suite completa: ver L13.

L13. Prueba del dueño sobre `build/Stare.app` del worktree (2026-12-02). Reporte, verbatim:

```
issues:
- abri el board y me pidio este permiso:
"“Stare” is requesting to bypass the system private window picker and directly access your screen and audio."
si este es un permiso que se necesita entonces debe estar en permisos de settings y debe de pedirse en la guia de inicio.
- selecciono una marca y despues hago click en una imagen y se quedan marcados los 2 o sea no se desmarca la marca
- una marca encima de una imagen no me deja hacer click sobre el marco para modificar/rotar porque selecciona la imagen
- la imagen debe tener el mismo marco que tiene una marca asi es homogeneo el disenno y tambien permite que se rote la imagen
- cuando hago una captura en la pizarra esta se genera bien pero automaticamente se pega en el board y eso no deberia
  pasar, se pega solo si el usuario asi lo quiere y lo pega manual mente.

1. funcionan los comandos pero al abrir el menu no puedo hacer click sobre ningun elemento si solo hay imagenes y no he
   hecho ninguna marca y no he usado el menu en la marca. Hasta ese momento no se activa nada el menu.
2. funciona
3. funciona
4. funciona
5. funciona
6. funciona
```

De dónde sale cada cosa (verificado en el código, no supuesto):
- El auto-pegado de la captura en el board es **anterior a esta rama**: `OverlayController.swift:2313`
  («B3/T3: an open board takes the capture as insertable content»). Revertirlo es una decisión de producto
  nueva, no un defecto de esta feature.
- El permiso es ScreenCaptureKit pidiendo el picker privado (`ScreenRecordingPermission`), también anterior.
- El marco/rotación homogéneo de la imagen es una funcionalidad nueva: `BoardImage` no tiene rotación.
Los tres quedan como ítems aparte (ver `odd/backlog.md`). Los otros tres son defectos de T2/T3 y se arreglan en T7.

| T7 | Defectos de la prueba del dueño: deselección entre tipos, el marco de la marca encima de una imagen, y el menú con sólo imágenes | S1, S2, S4 | inline | pendiente | — |

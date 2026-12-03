# Stare — la captura lleva el mismo marco que una marca, y se puede rotar

Objetivo: una captura seleccionada muestra el mismo marco que una marca —mismos handles, misma
perilla de rotación, mismo lenguaje visual— y se rota con esa perilla. Hoy la captura muestra un
rectángulo punteado con grips y no se puede rotar.

Origen: `odd/backlog.md` → "An image wears a different frame than a mark, and cannot be rotated".
Dueño, 2026-12-02: *"la imagen debe tener el mismo marco que tiene una marca asi es homogeneo el
disenno y tambien permite que se rote la imagen"*.

Lo que hay hoy: `BoardImage` tiene `rect` y **no** tiene rotación (la rotación vive sólo en
`Stroke`), y el marco de la captura se dibuja en `WhiteboardView.paintPageImage` con un dashed
`stroke` propio, mientras el de una marca sale de `MarkSelection`/`drawSelectedMarkChrome`. Son dos
geometrías y dos lenguajes.

Rama: el worktree `../stare-worktrees/board-z-order`, en commits propios separados del orden de
apilado y del permiso. Al publicar son slices distintos.

## Specs

S1 (un solo marco). Una captura seleccionada dibuja el mismo marco que una marca seleccionada:
los mismos handles, la misma perilla de rotación, el mismo grosor y color, saliendo del mismo
código (`MarkSelection`), no de un segundo rectángulo punteado propio.

S2 (se rota). La perilla rota la captura en vivo mientras se arrastra, y la rotación queda como
parte de su colocación: mover, redimensionar y volver a agarrarla la conservan.

S3 (los gestos entienden la rotación). Agarrar el marco, un handle o la perilla funciona sobre la
forma rotada; una presión dentro de la captura rotada la selecciona y fuera no; redimensionar
ocurre en el eje de la captura, no en el de la pantalla.

S4 (lo que se captura coincide). La captura del board, Copy y Save componen la capa rotada tal
como la vista la muestra — misma rotación, mismo resultado.

S5 (undo). Rotar es un paso del stream que ya existe, como mover y redimensionar: deshacer
devuelve el ángulo anterior exacto.

S6 (nada más cambia). Las cuatro acciones de orden y sus teclas, el hit-test que decide qué capa
gana, el pegado, el borrado, Esc, el zoom y el pan siguen igual. La rotación es valor de sesión:
la captura no se persiste (las imágenes no van al archivo de arranque), así que no hay cambio de
archivo. Las marcas conservan su marco y su rotación como están hoy.

S7 (cierre). Suite completa verde y `swift build -c release` compila.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Modelo: `BoardImage.rotation`, sus derivados (rect rotado, transform, centro) y su contrato | S2, S3, S6 | inline | hecho | ver commit |
| T2 | Vista: un solo marco desde `MarkSelection` y la perilla rotando la captura | S1, S2 | inline | pendiente | — |
| T3 | Gestos: agarrar, mover, redimensionar sobre la forma rotada | S3 | inline | pendiente | — |
| T4 | Composición: la captura del board, Copy y el blur con la capa rotada | S4 | inline | pendiente | — |
| T5 | Undo: rotar como un paso más | S5 | inline | pendiente | — |
| T6 | Tests de cierre y que nada más cambió | S1–S7 | inline | pendiente | — |

Riesgo: T4 cambia cómo se compone la imagen que se guarda y se copia — **ítem 6**: una regresión de
calidad en el archivo guardado no la ve nadie si el test no compara píxeles. Verificador
independiente al cerrar T4. T1 toca `BoardImage`, que consumen vista, composición y tests (ítem 3
por contrato que otros consumen) → verificador al cerrar T1.

## Log

L1. `odd/backlog.md`, "An image wears a different frame than a mark, and cannot be rotated"
(2026-12-02), con las palabras del dueño citadas arriba.

L2. T1 escrito por un worker (2026-12-02) y revisado: `BoardImage.rotation` (radianes, cero por
defecto), y una sola fuente de verdad para la geometría — `centre` (el pivote, que la rotación no
mueve), `drawTransform`, `corners` en el orden de `MarkSelection.corner(of:)`, `displayBounds`,
`point(fromPage:)`/`point(toPage:)` y `contains(_:)`. Reusa `Stroke.rotationTransform`, que es la
misma que usan las marcas, en vez de inventar una segunda convención. Con rotación cero devuelve
exactamente lo de hoy, y eso lo pinnea un test. 6 tests en `BoardImageRotationTests`.

Nota para T2/T3: `point(fromPage:)` mapea al espacio de la capa, que comparte coordenadas con
`rect` (no píxeles de la imagen). Si T2 o T4 prefieren píxeles, hay que decidirlo antes de que se
enchufen consumidores.

L14. Slices de entrega, para cuando se publique: esta rama acumula cuatro unidades revisables por
separado — (1) el orden de apilado (`f7d5378`, `46aef71`, `2156574`, `ffefb80`, `a746767`, `42af718`,
`4620bc8`), (2) la captura que no se pega sola (`6bcd8c7`), (3) el permiso sin sonda (`d99823c`,
`6ff5a63`, `ba155b0`), y (4) el marco y la rotación de la imagen, que tiene su propio doc
(`odd/tasks/image-frame-rotation.md`). Van como PRs encadenados, no como uno solo.

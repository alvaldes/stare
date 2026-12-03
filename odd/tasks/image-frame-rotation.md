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
| T2 | Vista: un solo marco desde `MarkSelection` y la perilla rotando la captura | S1, S2 | inline | hecho | ver Log L3 |
| T3 | Gestos: agarrar, mover, redimensionar sobre la forma rotada | S3 | inline | hecho | ver Log L3 |
| T4 | Composición: la captura del board, Copy y el blur con la capa rotada | S4 | inline | hecho | ver Log L3 |
| T5 | Undo: rotar como un paso más | S5 | inline | hecho | ver Log L3 |
| T6 | Tests de cierre y que nada más cambió | S1–S7 | inline | hecho | ver Log L4 |
| T7 | El selector de área también selecciona las capturas que toca | S3, S6 | inline | hecho | ver Log L4 |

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

L3. T2–T5 hechos en línea por el dueño ("hazlo tu no lo delegues") después de que dos workers se
cortaran a mitad. Lo que se hizo y lo que se encontró:

- **El marco es uno solo.** Saqué de `drawSelectedMarkChrome` el dibujo del marco a
  `drawSelectionChrome(_:in:)`, y ahora lo usan las marcas y las capturas (`BoardImage.markSelection`
  construye la `MarkSelection` de la capa). El rectángulo punteado propio de la captura ya no existe.
- **La perilla rota la capa.** El press se resuelve igual que el de una marca —la perilla está
  afuera de la forma, así que se contesta antes del walk que decide qué capa cubre el punto— y el
  drag aplica el ángulo recorrido desde `(startRotation, startAngle)`. `WhiteboardPages.rotatePageImage(onLayer:to:)`
  es la única escritura del ángulo.
- **Bug propio, encontrado y arreglado de paso.** `paintPageImage` dibujaba en espacio de VISTA
  dentro de un contexto que ya tenía la transformación de página: con pan o zoom distinto de 1 la
  captura se pintaba corrida el doble. Los tests no lo veían porque probaban en identidad. Ahora
  pinta en espacio de página, y eso es lo que hace natural rotar alrededor de `centre`.
- **Gestos en el espacio de la capa.** El hit-test y los handles mapean el punto con
  `point(fromPage:)` antes de preguntar, así que una captura rotada se agarra donde se ve y se
  redimensiona en su propio eje. Limitación conocida y anotada: el clamp del redimensionado sigue
  trabajando sobre la caja sin rotar, no sobre la forma rotada en pantalla.
- **La composición respeta el giro.** `BoardImage.composited` recorta contra los bounds rotados (si
  no, se comían las esquinas) y rota alrededor del centro con el signo negado, porque el bitmap va
  en bottom-left y el ángulo se guarda en el espacio de página top-left.
- **El undo no necesitó nada nuevo.** El giro vive en la capa, así que el snapshot de stack que el
  stream ya tomaba lo restaura exacto; hay test que lo prueba.

Tests: `BoardImageFrameTests` (5), más los de rotación del modelo (6) y los existentes de capa y
composición.

L4. Cierre con el último detalle del dueño (2026-12-02): *"el selector que al seleccionar un area se
seleccionan todas las marcas que toca no selecciona las imagenes"*.

El marquee vivía entero en `OverlayView.finishMarqueeSelection` y sólo preguntaba por marcas. Ahora
hay un gancho (`marqueeSelectedLayers(in:additive:)`, no-op por defecto) que el board sobrescribe con
las capas cuya `displayBounds` —el bounds ya rotado— toca el rectángulo. Detalles:

- La selección de capas pasa a ser un conjunto (`selectedImageIndices`) con un **primario**: el de
  arriba en el orden de la página, que es el que agarran los gestos y las cuatro acciones. Las tres
  rutas de selección simple (pegar, agarrar, click derecho) escriben por el mismo `selectImages(_:)`,
  así que el conjunto y el primario no se pueden desincronizar.
- El marco se dibuja en todas las capas seleccionadas, con los handles sólo en el primario
  (`drawSelectionChrome(_:in:withHandles:)`), igual que las marcas.
- ⌫ borra **todas** las capas seleccionadas en un solo paso del journal, de mayor índice a menor para
  que las remociones no se corran entre sí. Se fue la guarda que exigía que no hubiera marcas
  seleccionadas: ahora un barrido puede tener las dos cosas y ⌫ se lleva lo que el usuario eligió.
- Limpieza: una pasada sin nada debajo suelta la selección de capas, como ya soltaba las marcas.

3 tests en `BoardMarqueeLayersTests` (barrido que toma las dos capturas y deja la de arriba como
primaria, barrido vacío que limpia, ⌫ que se lleva las dos). RED verificado: con el override devolviendo
`false`, los tres fallan con 6 aserciones.

L5. Cierre de la deuda que quedaba anotada (2026-12-02), por pedido del dueño ("resuelve los 2
puntos el redimensionar y los permisos"). Los dos eran deuda de esta rama, no features nuevas:

1. **El clamp del redimensionado ahora sigue la forma girada.** `CanvasComposition.clampedPlacement`
   gana una variante con `rotation:` que mueve la colocación para que los **cuatro vértices girados**
   entren en el área visible; el rectángulo no cambia de tamaño ni de ángulo, sólo de posición. Una
   forma girada más grande que el área se pega al borde de arranque, que es lo único honesto. Lo usan
   mover y redimensionar (`editPageImage`), así que arrastrar una captura girada tampoco puede
   sacarla del área. RED verificado: con el clamp viejo, el test falla porque la forma girada queda
   20 pt afuera.
2. **La prueba del permiso ya no queda pegada.** `openSettings()` marca la prueba como vieja: desde
   ese momento el estado no puede decir `.granted` hasta que algo lo vuelva a probar. Lo vuelven a
   probar la sonda explícita (Refresh / Check again) o una captura real, así que se cura solo en el
   siguiente uso. Una revocación en TCC sigue leyéndose `.denied` por `preflight`, como siempre.
   3 tests en `PermissionProofFreshnessTests`.

Con esto no queda deuda abierta de esta feature.

# Stare — segunda ronda del fondo del editor (lo que el build 6 dejó a la vista)

Objetivo: cerrar los seis defectos que el dueño encontró probando el build 6 (la entrega de `editor-polish`), y que la primera ronda del fondo (T5 de v0.8, T16–T21) no cubrió.
Estado: **abierto.** B1–B3 son defectos medibles y no esperan decisión; B4–B6 tienen la decisión del dueño tomada (L2) y se implementan en ese orden.
Rama: `feat/backdrop-fixes` en el worktree `../stare-worktrees/backdrop-fixes`, desde `design/editor-polish` (`76a94df`) — estos seis tocan el mismo panel y el mismo popover que T3 y T5 acaban de mover, así que el PR de esta rama se apila sobre el de `editor-polish`.
Runner: `swift build` + `swift test` por `Scripts/tests/serial-test.sh`. Al cerrar: `swift build -c release` y build instalado con el número cambiado (L29 de `backlog-v0.8.md`).

## Specs

R1. "el shadow no funciona bien y ademas falta la direccion del shadow" — la sombra hoy es una constante (offset `(0, −6)`, blur 12, alfa 0.4) que no se puede dirigir, y lo que el dueño ve no le sirve. Decisión del dueño (L2): **tres diales nuevos — ángulo, distancia y difusión — además de la fuerza que ya existe**. La sombra se dibuja desde esos valores; el halo sigue sin recortarse (la reserva derivada de T16 sigue siendo la regla).

R2. "las cards de wallpaper no se renderizan bien" — las miniaturas de la fila de wallpapers se dibujan mal (proporción, recorte o escala del thumbnail). Se corrige el render de la celda.

R3. "el '+' de wallpapaer al primer click no abre al momento" — el azulejo `+` de la fila de wallpapers necesita más de un clic para abrir el panel de archivos: el primer clic se pierde. Un clic, un panel.

R4. "los blurred no tienen sentido el blanco y el gris mejor poner diferentes versiones del blurred de la imagen. y ya si ponemos una opcion pra que el fondo en si este blured y no solo la imagen como bg." — hoy las tres muestras de `blurred` son fijas (una blanca y una gris, sin relación con la imagen). Decisión del dueño (L2): **tres variantes derivadas del blur de la imagen misma (suave, media, fuerte)** en lugar de las tres fijas, **más un interruptor para blurear el fondo entero** y no sólo la imagen como fondo.

R5. "el color de fondo de la seccion del tool bar es blanco mietnras que el color de fondo de la seccion de la images es como un gris claro. deberia ser la misma y para el tema oscuro tambien." — las dos secciones del panel de fondo no comparten el color de fondo. Uno solo, y coherente en tema claro y oscuro.

R6. "el editor es una app mas porque no puedo tomar captura del editor ni desde el modo dibujo tomar captura y que se vea esta pantalla." — toda captura excluye las ventanas propias, así que Stare no se puede fotografiar a sí mismo (ni el editor, ni el board). Decisión del dueño (L2): **las ventanas propias SÍ se incluyen siempre**. Ojo: esto contradice una regla escrita en varias partes (la lupa del board no podía fotografiar la página porque la captura excluye las ventanas propias — `backlog-v0.8.md` L6), así que el alcance incluye auditar lo que dependía de la exclusión.

R6b (ajuste del dueño, L7 y L8): el editor y el board se incluyen, pero **la UI de Stare que estorba al gesto no aparece**: el **historial se cierra** al disparar la captura; la **card**, la **barra flotante del modo dibujo** y las **imágenes pinneadas** se ocultan mientras la captura dura y vuelven a mostrarse cuando se toma. "Incluir siempre" era la regla; esto la corrige para esas cuatro superficies y sólo para ésas. Lo que queda adentro: el editor, el board, y cualquier otra ventana de Stare.

R7 (S6 de esta ronda). Nada más cambia: ni el aspecto del resto de los controles, ni lo que Copy/Save producen, ni el comportamiento de la barra flotante del overlay. Suite verde, release compila, build instalado con número nuevo.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| B1 | Las cards de wallpaper se renderizan bien (proporción y recorte del thumbnail) | R2 | worker | pendiente | — |
| B2 | El `+` de wallpaper abre al primer clic | R3 | worker | pendiente | — |
| B3 | Un solo color de fondo en las dos secciones del panel, claro y oscuro | R5 | worker | pendiente | — |
| B4 | Sombra con ángulo, distancia y difusión, además de la fuerza | R1 | worker | pendiente | — |
| B5 | `blurred`: tres variantes del blur de la imagen, y el fondo entero blureable | R4 | worker | pendiente | — |
| B6 | Las ventanas propias entran en toda captura (y se audita lo que dependía de excluirlas) | R6 | worker | pendiente | — |

Riesgo: B4 y B5 cambian **cómo se compone el fondo que se guarda y se copia** (ítem 6: una regresión de calidad no la ve nadie sin test de píxeles) → los dos con test de píxeles a resolución completa y verificador independiente. B6 toca el camino de captura y sus permisos (ítem 5 y 6) → verificador independiente y prueba manual del dueño con una captura de verdad.

## Log

L1. Reporte del dueño probando el build 6, textual y completo: "Probado todo pero el background aun quedan elementos: / - el shadow no funciona bien y ademas falta la direccion del shadow / - las cards de wallpaper no se renderizan bien / - el '+' de wallpapaer al primer click no abre al momento / - los blurred no tienen sentido el blanco y el gris mejor poner diferentes versiones del blurred de la imagen. y ya si ponemos una opcion pra que el fondo en si este blured y no solo la imagen como bg. / - el color de fondo de la seccion del tool bar es blanco mietnras que el color de fondo de la seccion de la images es como un gris claro. deberia ser la misma y para el tema oscuro tambien. / - el editor es una app mas porque no puedo tomar captura del editor ni desde el modo dibujo tomar captura y que se vea esta pantalla."

L2. Decisiones del dueño a las tres preguntas del arranque, con la opción que eligió en cada una:

- Sombra: **"Ángulo + distancia + difusión"** — tres diales nuevos además de la fuerza, en vez de sólo un ángulo o de presets.
- Blur: **"Variantes del blur + blur del fondo"** — tres variantes del blur de la propia imagen (suave, media, fuerte) más un interruptor para blurear el fondo entero, no sólo la imagen como fondo.
- Ventanas propias: **"Sí, incluirlas siempre"** — Stare se puede capturar a sí mismo (editor y board) con los mismos atajos, sin gesto especial.

L3. Arranque: worktree `../stare-worktrees/backdrop-fixes`, rama `feat/backdrop-fixes` desde `design/editor-polish` (`76a94df`). Los tres primeros (B1–B3) no esperan ninguna decisión: son defectos medibles del panel. B4–B6 van después, cada uno como unidad propia, porque los tres tocan lo que se guarda o el camino de captura.

L4. El dueño mandó dos capturas del panel del build 6 (`/Users/alvaldes/Downloads/IMG_3124.heic` y `IMG_3125.heic`, 2268×4032, miradas acá). Lo que se ve, y es lo que B1–B3 arregla:

- **Wallpapers (B1)**: la única miniatura carga como un **rectángulo aplastado** (≈1,5:1, más ancho que alto) mientras los swatches de degradado son cuadrados, y el azulejo `+` de al lado es un cuadrado punteado **más chico** que esos swatches. La fila de wallpapers no comparte la métrica del resto del panel, y por eso la imagen se ve chica y comprimida.
- **El `+` (B2)**: sigue necesitando más de un clic (a revisar el foco de la ventana y la ruta del panel de archivos).
- **Los dos fondos (B3)**: el panel pinta un gris para Presets/None/Gradients/Wallpapers/Blurred y **otro más claro** para la tarjeta que envuelve Padding/Inset/Shadow/Corners y la nota al pie, con una línea arriba. Se ve en las dos capturas.
- **Fuera de B1–B3 y anotado para B4/B5**: la fila de `Blurred` muestra tres muestras —una oscura derivada del wallpaper y **dos blancas**—, que es R4/B5; y en la fila de diales `Shadow` y `Corners` comparten renglón con las etiquetas desalineadas y los tracks pisados: parte de "la sombra no funciona bien" es ese layout, así que entra en R1/B4. El control `Presets…` también se dibuja comprimido, con un doble chevron.

Nota de proceso: el primer worker de B1–B3 murió por timeout después de **86 turnos sin tocar una línea de producción**, intentando probar a ciegas lo que sólo se ve mirando. Esta diagnosis sale de las capturas del dueño, no de sus asserts.

L5. **R5 aclarado — y las dos lecturas anteriores estaban equivocadas.** El dueño mandó la captura del editor con dos marcas: (1) la franja blanca donde vive la barra, (2) el gris alrededor de la imagen. O sea que "la sección del tool bar" era **la franja del editor** y "la sección de las images" **el canvas** — no el panel de fondo, que es donde lo fui a buscar primero (y donde pinté el cuerpo de blanco, empeorándolo: medido, `windowBackgroundColor` da 1.000).

Números medidos con un render del panel y de la ventana, no deducidos:
- El canvas pinta `underPageBackgroundColor`: **0,969** en los cuatro costados.
- La franja bajo el chrome no tenía nada debajo y caía al color de la ventana: **1,000** antes, **0,975** con `backgroundColor` (el sistema lo aclara al componer) — todavía un segundo tono.
- Arreglo: `CaptureEditorContent.draw` rellena el contenedor con **el mismo** `underPageBackgroundColor` que el canvas, y la ventana lleva ese color también. Medición final: franja 0,969 = costados 0,969. Un solo pintor, un solo color.
- Test de regresión: `EditorWindowBackgroundTests` (compara la franja contra los dos costados del canvas sobre el render).
- Lección para el que venga: "el fondo" de este pedido era el del **editor**, y lo que se arregla mirando capturas no se arregla deduciendo. Dos intentos se fueron en suponer.

L6. R3 cerrado del todo: el `+` abría, pero sólo si el clic caía sobre el glifo — el trazo punteado de la celda no participa del hit-test en AppKit. La celda entera es el botón ahora (`.contentShape`), como el resto de los swatches.

L7. Ajuste del dueño después de probar el build 10 (B6), textual: "4. se que te dije que \"incluirlas siempre\" pero hoy no quiero que se muestre en la captura ni la card ni el hisotrial. para el historial solo cerrarlo cuando se presione para crear una captura. y para la card ocultarla mientras se hace la captura y volver a mostrarla cuando se tome la captura". Escrito como R6b: el historial se CIERRA al disparar el gesto, la card se OCULTA mientras dura y vuelve al terminar. El editor, el board y las imágenes pinneadas siguen entrando al cuadro como hasta el build 10 (el dueño confirmó 1, 2 y 3 del build 10: editor, overlay afuera y board).

L8. Decisiones del dueño a las dos preguntas que su corrección no cubría (opciones elegidas):

- **Barra flotante del modo dibujo: "Ocultarla durante la captura"** — entra en el mismo mecanismo que la card: se oculta al disparar y vuelve al terminar. El verificador había medido que hoy la barra cae dentro de las capturas de área y de ventana completa, que es un cambio a lo que Copy/Save producen desde B6.
- **Imágenes pinneadas: "Ocultarlas también"** — mismo tratamiento.

Con esto, el "ocultar y restaurar" cubre card + barra flotante + pins, y el "cerrar al disparar" cubre el historial. Amplía la tarea B6b, que estaba en vuelo con card e historial: el resto entra como unidad siguiente, junto con el arreglo del gesto de OCR — la única costura de captura que hoy no sincroniza el registro y por eso su lupa fotografía su propio velo (hallazgo del verificador sobre el build 10).

L9. Diagnóstico del build 11 con el log prendido (`STARE_DIAG=1`, una sola instancia, el dueño apretando `⌘⇧3` con el historial abierto). Lo que el log midió, textual:

    hotkeys armed=… captureArea=⇧⌘3 refused=
    hotkey pressed id=9 action=captureArea
    capture surfaces: the window server did not acknowledge the hide in 0.25s
    shot surfaces: history closed for the capture
    area selection started …

Conclusiones, y corrigen dos supuestos míos:
- **`⌘⇧3` SÍ llega a Stare** (el rebind está registrado y la acción dispara): no es el atajo de macOS comiéndosela, como supuse.
- **El historial sí se cierra** en esa ruta.
- **El defecto real es el aviso del techo**: el window server no confirma que la superficie se fue dentro de los 0,25 s que el worker de R6b puso como cota, y el contrato de ese techo dice que entonces los píxeles se entregan como estaban — o sea que la captura puede llevarse el historial adentro aunque Stare lo haya cerrado. Es el riesgo que R6b dejó escrito ("losing it delivers the pixels as they truthfully then were"), ahora medido en la máquina del dueño.
- Queda por medir con el mismo log: el caso de la barra flotante (una corrida con la barra arriba y `⌘⇧1`), y por qué el server no confirma el hide del panel.

L10. Dos unidades cerradas y confirmadas por el dueño probando los builds 12 y 13.

- **El techo del window server (build 12, confirmado "funciono todo").** La causa medida: el poll de `awaitWindowServerDrop` bloqueaba el hilo principal con `usleep`, y AppKit entrega el `orderOut` de un `NSPanel` al window server en el siguiente turno del run loop — así que el server nunca recibía el cierre antes de que el techo de 0,25 s venciera, y por contrato los píxeles se entregaban con el panel adentro. Con un turno de run loop por poll, el drop se confirma en ~11 ms (medido; con el bloqueo, ni 1 s de polls lo veía). El reporte de vencimiento ahora nombra las ventanas esperadas y las que seguían listadas, en vez de "no confirmó" a secas.
- **El gesto de OCR (build 13, confirmado: "la lupa funciona y al salir esc el cursor vuelve normal").** Dos defectos distintos, y el segundo no era del registro: (a) la costura de `⌘⇧0` nunca sincronizaba el registro de superficies, así que su frame congelado se tomaba con el velo del 25 % ya en pantalla y la lupa magnificaba su propio velo; ahora sincroniza antes del frame y antes del reconocimiento, y retira su número al cerrar. (b) La restauración del cursor dependía de que AppKit entregara `resignKey` al cerrar, y en el estado que el gesto crea (Stare activo + panel nonactivating) ese aviso **nunca llega**: el cursor quedaba clavado en cruz para un usuario real. Ahora cada salida hace su propio pop, con guarda para no desbalancear la pila. El worker que lo encontró tardó tres horas y murió por timeout con el arreglo incompleto: lo que sobrevivió fue su diagnóstico, y el arreglo se hizo en una unidad corta después de cortarlo.
- Y `⌘⇧0` cierra el historial antes de armarse (R6b/L7), que era el otro ítem del reporte del dueño sobre esa tecla.

L11. El dueño probó el build 14 (B4) y reportó cuatro defectos de la misma zona, textuales:

    - el unico de los sliders que tiene numero es el padding
    - el diffusion y distance hacen cosas raras con el bg
    - el shadow no se muestra con suficioente fuerza como se espera hay que darle mas rango para que vaya mas oscuro
    - el shadoe solo muesrtra un vorde por lo que con una distancia larga quedan espacios en blanco (sin shadow) entre el shadow y la captura

Lectura, para la unidad de corrección:
- **Los números en los diales**: sólo `Padding` declara `showsValue: true` en `EditorBackgroundPanelSpec`; el resto (Inset, Shadow, Angle, Distance, Diffusion, Corners) no. Es una decisión de la spec, no un bug, y el dueño la quiere al revés: el valor visible en los diales que lo tienen.
- **Distance y Diffusion "hacen cosas raras con el bg"**: hay que medirlo con el fondo compuesto (wallpaper/degradado) antes de tocarlo — probablemente el halo escalado en el contexto curvado de la preview o la reserva derivada interactúan con el relleno del fondo.
- **Fuerza**: `shadowStrength` llega a 1 y el alfa de fábrica es 0,4, así que el techo real es "gris". El dueño pide más rango para poder ir más oscuro.
- **El borde único (el grave)**: con distancia larga aparecen espacios en blanco entre la captura y la sombra. Eso es geometría: el halo tiene que ser la silueta completa desplazada, no una banda de borde. Se arregla en la composición, no con un dial.

L12. El dueño probó el build 15 (B5) y reportó dos detalles, textuales:

    - los elementos dentro de blurred no caben en el ancho y hay que ponerlos como el wallpaper
    - el btn de blur background deberia funcionar no para la seccion de blurred esa ya tiene blur sino para el resto: gradiente y wallpaper y colores

Lectura:
- **El ancho**: es el mismo defecto que tuvieron las cards de wallpaper (R2/B1) — los swatches del tipo `blurredCapture` son una `Image` con `scaledToFill()` y sólo se les fija el alto, así que desbordan su celda. Se arregla con la misma métrica cuadrada (ancho y alto de la celda) que B1 aplicó a los wallpapers.
- **El interruptor**: hoy reemplaza el fondo entero por la captura difuminada, sea cual sea la muestra elegida. El dueño quiere que **no** aplique a `Blurred` (que ya es un blur) y sí al resto — degradado, wallpaper y colores. Falta decidir si "funcionar para el resto" significa difuminar la muestra elegida (mi lectura) o sólo habilitarse cuando la muestra no es un blur. Decision registrada abajo cuando la conteste.

L13. Decisión del dueño sobre el interruptor (opción elegida: **"Difumina la muestra que elegí"**): con un degradado, un wallpaper o un color elegido, prender "Blur background" **difumina esa misma muestra** detrás de la captura. Con `Blurred` elegido el interruptor **no se muestra**, porque esa sección ya es blur. Cambia el comportamiento que entregó B5, que reemplazaba el fondo por la captura difuminada sin importar la muestra.

Y el otro detalle de L12 entra en la misma unidad: los swatches de `Blurred` son imágenes y desbordan su celda — se les aplica la métrica cuadrada que B1 ya usó para los wallpapers.

L14. De los cuatro defectos de L11, dos cerrados y dos pendientes, con el diagnóstico escrito para no volver a empezar de cero.

**Cerrados:**
- **Los números en los diales**: `showsValue` estaba sólo en Padding; ahora lo llevan todos los que tienen valor.
- **El rango de fuerza**: el techo pasa de 1 a 2, así que la sombra puede ir de verdad oscura. **No** se hizo subiendo el alfa base (`shadowAlpha` = 0,4) porque esa misma constante es el color sobre el que se aplana la composición cuando el formato no lleva alfa: subirla habría oscurecido todos los JPEG exportados. Con el techo en 2, el valor 1 sigue componiendo exactamente los bytes de antes, y los pines de B4/B5 lo confirman.

**Pendientes, con la causa ya medida:**
- **El hueco entre la captura y su sombra con distancia larga** (el grave, L11). No es recorte: `shadowCanvasMargin` ya crece con la distancia (blur + max(|dx|,|dy|)). Es geometría: el halo es la silueta desplazada, así que el espacio entre ambas queda vacío por construcción. El arreglo es un **spread** — inflar la silueta por la distancia (`insetBy(dx: -distance, dy: -distance)`, con el radio de esquina creciendo igual) y ampliar la reserva a `blur + reach + distance` para que el halo agrandado no se recorte. Ojo: eso cambia el look por defecto en ~6 pt y **rompe los pines de bytes**, que habrá que re-registrar con la justificación del dueño. Dos workers murieron por timeout en esta unidad; el que venga debe hacerla con test de píxeles y sin correr la suite entera.
- **Distance y Diffusion "cosas raras con el bg"**: falta medirlo con wallpaper y degradado compuestos, en números, antes de tocar nada.

L15. Decisión del dueño sobre el hueco de la sombra (opción elegida: **"Spread que arranca donde aparece el hueco"**): la silueta crece sólo cuando la sombra ya se despegaría, así el look de fábrica (`180°`, 6, 12) queda **byte por byte igual** y el hueco se cierra a medida que sube la distancia.

Criterio de aceptación, para el que lo implemente:
- los pines de bytes de B4/B5 no se mueven;
- con la distancia al máximo y la difusión baja, **no hay banda vacía** entre el borde de la captura y su sombra (test de píxeles a resolución completa);
- la reserva del canvas sigue derivada y el halo agrandado no se recorta en ningún ángulo.

L16. **Ronda cerrada y publicada.** Las seis cosas del reporte del build 6, más los ajustes que el dueño hizo probando cada entrega, quedaron en `main` con la suite completa verde: **2140 tests, 0 fallos** (StareTests 1047 + StareCoreTests 1093), `swift build -c release` compila, y el último build instalado y probado es el 17.

Cierre de las dos cosas que quedaban abiertas:
- **El test de captura real** (`CaptureIncludesOwnWindowsTests`) fallaba durante las corridas. No era el código ni el permiso: `CGPreflightScreenCaptureAccess()` responde `true` y el test pasa en cuanto la app instalada no está corriendo y capturando en paralelo. Esa fue la causa — la dejé escrita porque es la clase de rojo que hace perder una tarde.
- **Limpieza**: `feat/backdrop-fixes` mergeada en `main`, el worktree y la rama del gesto de OCR (`fix/ocr-gesture-seam`) borrados después de integrarse, y el worktree temporal de la verificación eliminado. Queda `main` como única rama de esta ronda (más la del otro agente, que no es mía).

Lo que sigue sin ser código: publicar el release (el número de build ya cambió con cada entrega, como pidió L29 de `backlog-v0.8.md`) y, si el dueño quiere el halo "pegado" también en la geometría de fábrica, mover el pin de bytes correspondiente — hoy el spread arranca donde la sombra se despegaría, que es lo que eligió.


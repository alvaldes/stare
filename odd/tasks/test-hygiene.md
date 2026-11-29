# Stare — higiene de los tests: sin ventanas colgadas y sin esperas que se cuelgan

Objetivo: la suite deja de dejar ventanas abiertas y bloqueadas en los monitores del owner, y deja de quedarse colgada o de fallar por interferencia cuando se corre más de una vez o más de un proceso a la vez. Esto no es cosmético: cuatro sesiones corren la suite en paralelo en worktrees distintos de la misma máquina, y el owner ve el resultado en su pantalla.
Rama: `fix/v07-test-hygiene` (worktree `.worktrees/test-hygiene`, base `efb0aad`). Runner: `swift test`.

## Specs

S1. Ningún test deja una ventana visible al terminar, ni en el caso verde ni en el que falla: la ventana se cierra en el teardown aunque el cuerpo del test aborte. Un test que necesita una ventana la coloca en la pantalla primaria con el helper que ya existe (`Tests/StareTests/TestWindowPlacement.swift`), nunca en un monitor secundario.

S2. Ningún test puede colgarse: toda espera tiene un límite explícito y un camino de salida, y agotar ese límite termina en un fallo con el nombre del test y del observable que esperaba, no en un proceso parado. Un test que depende de una captura real de pantalla se saltea con motivo cuando el permiso de grabación de pantalla no está concedido, en vez de esperar para siempre.

S3. La suite es repetible y no se pelea consigo misma: dos corridas seguidas completas terminan sin fallos atribuibles a la corrida anterior (estado de ventanas, portapapeles, pantalla capturada), y hay una forma documentada de correrla en serie cuando varias sesiones trabajan en la misma máquina, para que dos procesos no se abran ventanas encima ni se vacíen las capturas entre ellos.

S4. No se debilita ninguna prueba para lograrlo: no se borra un test, no se le baja una aserción, y un salto nuevo (`XCTSkip`) sólo se justifica por falta de display o de permiso, con el motivo escrito. La cobertura que existe hoy sigue existiendo.

## Evidencia medida antes de empezar (no re-investigar)

- Alrededor de veinte archivos de `Tests/StareTests` crean ventanas y paneles reales (`orderFront`, `makeKeyAndOrderFront`, `NSWindow(`, `NSPanel(`).
- Hay 33 sitios de espera o bucle (`RunLoop.current.run(until:)`, `DispatchSemaphore`, `wait(for:)`) en `Tests/`.
- `Tests/StareTests/CaptureIncludesOwnWindowsTests.swift:128` falla de forma intermitente con `("0") is not greater than ("4000")` — la captura real vuelve vacía — y aborta el bundle entero sin resumen, en corridas paralelas con otras sesiones. En una copia aislada pasa.
- Un verificador independiente vio `swift test` con exit 1 dos veces por ese mismo test, con `StareCoreTests` verde.
- Ya existe `Tests/StareTests/TestWindowPlacement.swift` con `PrimaryScreenTestWindow`: la regla está escrita, pero no la siguen todos los archivos.

## Tasks

| ID | Tarea | Specs | Ruta | Commit |
| --- | --- | --- | --- | --- |
| T1 | Auditar y arreglar los tests que dejan ventanas o se cuelgan | S1, S2, S4 | worker | — |
| T2 | Corrida en serie documentada para varias sesiones | S3 | worker | — |

## Log

L1. "hay varios problemas con los test porque se quedan colgados algunos de los test y a veces varias vistas abiertas y bloquesdas. esto no se si lo haces tu o otro agente abierto pero tal vez es un problema de los test y no de los agentes el problema es que hay que solucionarlo." — reporte del owner, textual.

L2. Causas medidas, no sospechadas: (a) ventanas que quedan cuando el test aborta entre mostrar y su `defer` de cierre; (b) eventos sintéticos que heredan los modificadores del teclado de la sesión, así que un ⌘ apretado convierte los sondeos de scroll simple en ⌘-scroll (`8.0` contra `1.0` en `CaptureEditorZoomTests`); (c) dos suites a la vez sobre la misma máquina, que se abren ventanas encima y se vacían las capturas reales (`0 is not greater than 4000`, `CaptureIncludesOwnWindowsTests:128`, que además abortaba el bundle sin resumen).

L3. Lo que quedó: `TestWindowBackstop` (registro débil de ventanas de test + observador de XCTest que las saca de pantalla en `testCaseDidFinish`, pase o falle; `orderOut` y nunca `close()`, porque en este bundle una ventana con `isReleasedWhenClosed` y `close()` provocaba sobre-liberación y costó los últimos 120 tests en su momento), colocación en la pantalla primaria con `PrimaryScreenTestWindow` en vez de `NSScreen.main` (que es el monitor del puntero), capturas reales con polling y deadline de 5 s que falla nombrando el test y la composición capturada, y `Scripts/tests/serial-test.sh` más la regla en `docs/DEVELOPMENT.md`.

L4. El script de serie nació con dos defectos que la revisión del parent encontró y arregló, y quedan como evidencia de por qué S3 pide una espera con límite: (1) el lock era un `mkdir`, así que un archivo corriente dejado por un intento anterior en `/tmp/stare-swift-test.lock` lo dejaba girando para siempre — la corrida completa se colgó 15 minutos y la mató el watchdog antes de arrancar un solo test; ahora un camino que no es directorio se toma como lock huérfano y se retira una vez. (2) El script terminaba con `exec swift test`, que reemplaza el shell y por lo tanto nunca dispara el `trap ... EXIT`: cada corrida exitosa dejaba su lock y la sesión siguiente esperaba el límite entero contra un lock que nadie tenía; ahora corre `swift test` sin `exec`, propaga el estado y libera. Probados los tres caminos: archivo viejo tomado y corrida limpia (18 tests, 0 fallos), lock con dueño vivo que se rinde con exit 75 y mensaje, y lock liberado al terminar.

L5. Cierre en `a6fd913`. Evidencia, tres corridas completas: la primera con `swift test` directo, exit 0, 979 tests, 0 fallos en 50 s; la segunda a través de `Scripts/tests/serial-test.sh`, exit 0, los dos bundles pasados (`StareTests` y `StareCoreTests`) en 1 m 44 s y con el lock liberado al terminar. Antes del arreglo, la misma suite abortaba el bundle por `CaptureIncludesOwnWindowsTests:128` en corridas concurrentes. Corte de entrega: 425 líneas autoradas en un commit, que es la unidad de trabajo completa (los tests que prueban el arreglo son los del mismo commit).

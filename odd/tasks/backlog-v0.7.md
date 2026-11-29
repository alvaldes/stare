# Stare v0.7 — backlog del owner (2026-11-28)

Objetivo: registrar los doce pedidos que el owner dejó como backlog al cerrar la tanda v0.6, cada uno con sus palabras textuales, y el análisis medido del último (la demora de las capturas). Nada de esto está implementado: este documento es el registro y la lista de trabajo, no el resultado.
Estado: backlog abierto. Orden propuesto al final; el owner decide por dónde se empieza.
Runner para cualquier ítem: `swift test` + `swift build -c release` + `Scripts/bundle.sh release install` y prueba real con la app cuando el cambio se ve.

## Specs

B1. "Float pin image needs a different btn from the pin capture card. And also needs to be able to access from the history context menu." — el pin flotante necesita su propio botón, distinto del pin de la capture card, y también hay que poder abrirlo desde el menú contextual del historial. Dos entradas al mismo flotante, un solo botón propio.

B2. "The elements inside the history should have the same aspect-ratio not matter the shape of the capture image." — las tarjetas del historial tienen todas la misma relación de aspecto, sea la captura vertical, horizontal o cuadrada; la imagen se ajusta (letterbox/cover decidido en la implementación) sin romper la grilla.

B3. "with whiteboard open in one monitor user should be able to capture something from other windows and insert it inside the whiteboard." — con la pizarra abierta en un monitor, una captura tomada de una ventana de otro monitor entra a la pizarra como contenido insertable, no queda fuera ni reemplaza la pizarra.

B4. "Background tool in editor need more work to fill like a complete feature, needs to be like this https://cleanshot.com/video/home/backgroundtool.mp4" — la herramienta de fondo del editor se completa como en la referencia de CleanShot (fondo, padding, sombra/rounding y presets de la referencia).

B5. "Card Capture should look like this [imagen]. With the options: copy, edit, pin, close, download, float (close de card and open a float pin image)" — la capture card muestra seis acciones: copiar, editar, pin, cerrar, descargar y flotar; flotar cierra la card y abre el pin flotante.

B6. "float pin image needs a better fade step, now just have 2 steps and it is not smooth." — el fade del pin flotante es continuo, no de dos pasos.

B7. "float pin image just need 1 btn and it is the close one." — el pin flotante tiene un solo botón: cerrar.

B8. "float pin image should be able to resize it by the user, so can have diferent sizes as need it." — el pin flotante se redimensiona por el usuario y conserva ese tamaño.

B9. "in settings options to copy to clipboard after capture and download after capture. by default off." — dos preferencias nuevas, copiar al portapapeles tras capturar y guardar tras capturar, ambas apagadas por defecto.

B10. "recognize text cmd+shift+0 no muestra la guia y la lupa como hacen los otros modos de captura" — `⌘⇧0` muestra la misma guía y la misma lupa que los otros modos de captura.

B11. "Caputures cmd+...+1/2/4/0 se estan demorando mucho y esto debe ser un comando que se ejecute al instante. hay un lag malisimo mide y analiza porque." — las capturas por atajo se sienten instantáneas; el análisis medido está en el Log (L2), con la causa y el arreglo propuesto.

## Tasks

| ID | Tarea | Specs | Ruta |
| --- | --- | --- | --- |
| T1 | El pin flotante tiene su propio botón y una entrada en el menú contextual del historial | B1 | — |
| T2 | Las tarjetas del historial comparten relación de aspecto con cualquier forma de captura | B2 | — |
| T3 | Capturar desde otra ventana e insertar en la pizarra abierta en otro monitor | B3 | — |
| T4 | Herramienta de fondo del editor como la referencia de CleanShot | B4 | — |
| T5 | Capture card con seis acciones (copiar, editar, pin, cerrar, descargar, flotar) | B5 | — |
| T6 | Fade continuo del pin flotante | B6 | — |
| T7 | El pin flotante queda con un solo botón: cerrar | B7 | — |
| T8 | El pin flotante se redimensiona y conserva el tamaño | B8 | — |
| T9 | Preferencias "copiar tras capturar" y "guardar tras capturar", apagadas por defecto | B9 | — |
| T10 | `⌘⇧0` con guía y lupa igual que los otros modos | B10 | — |
| T11 | Capturas instantáneas: una sola enumeración y una sola captura por atajo | B11 | — |
| T12 | Capturas instantáneas: capturar antes de cerrar el selector y no bloquear la entrega | B11 | — |

## Log

L1. Backlog completo del owner, textual, en el orden en que lo dejó (B1 a B11 de este documento, doce ítems contando las dos capturas de referencia: la card de CleanShot y el video de la herramienta de fondo).

L2. Medición de `⌘⇧1` sobre el build 0.4.0 instalado, con `STARE_DIAG=1` y eventos sintéticos, dos displays (1920×1080 @2x y 1352×878 @2x):
- atajo → selector en pantalla: **14 ms**
- click en el borde del display → imagen entregada: **≈ 930 ms** (2 128 ms y 2 227 ms sobre el origen del atajo, con el click a los 1 200 ms)
- el hilo principal queda **bloqueado en un semáforo** mientras la captura corre en un `Task.detached` (`semaphore_wait_trap` en el sample del proceso), así que durante esos ~900 ms la app no responde.
Causa, del código: cada llamada a `CaptureService.captureDisplay(_:)` vuelve a enumerar `SCShareableContent.excludingDesktopWindows(...)` —la enumeración de todas las ventanas, la parte cara— y una sola captura por atajo pasa por varias: el stock de canvases de cada display y la captura del resultado. Con dos displays eso es del orden de tres enumeraciones más tres capturas para una sola tecla. Arreglo propuesto: una sola foto de `SCShareableContent` por operación, reutilizarla para todos los displays y devolver la imagen ya capturada al canvas en vez de capturarla otra vez; y no bloquear el hilo principal mientras corre.

L3. T11 cerrado: `ScreenCapturing.beginCaptureOperation()` con `OneSnapshotCapture` (una enumeración por operación, una foto por display con reuso de los píxeles) y los stocks de canvas armados sobre una sola operación en `OverlayController`. Suite completa verde (979 + el bundle de `StareTests`), `swift build -c release` OK.

L4. Segunda medición, ya con T11, con marcas `Diag` en el propio camino (`capture timing canvases/pixels/picker-close/delivered`). **Corregida en L5**: las cifras de esta entrada estaban sesgadas por el arnés, que dormía 600 ms moviendo el mouse antes de cada click sintético.

L5. Tercera medición, arnés corregido (el timestamp se toma inmediatamente antes de presionar el botón), tres ciclos de `⌘⇧1` + click, build con T11 y T12:
- click → entrada al camino de captura: **48-69 ms**
- armado de canvases: **2-10 ms**
- captura SCK (una enumeración, una foto): **95-110 ms**
- cierre del selector (ahora dentro del seam, después de los píxeles): **3-15 ms**
- escritura del PNG de 2704×1756 + card: **185-215 ms**
- **total click → card: ≈ 330-375 ms** (antes, con el mismo arnés corregido, ≈ 700 ms).
Conclusión: T11 bajó la captura de ≈300 ms a ≈105 ms y T12 sacó el cierre del selector del camino previo a los píxeles; lo que queda es la captura y la escritura del archivo, del mismo orden que una captura nativa de macOS. El cierre del selector nunca costó 670 ms: costaba pocos milisegundos, pero estaba antes de pedir un solo píxel.


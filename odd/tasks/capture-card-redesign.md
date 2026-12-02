# Stare — rediseño de la capture card: imagen limpia, botones por destino y timer en el borde

Objetivo: implementar el diseño cerrado con el owner en el mockup https://claude.ai/artifact/KH3R3pUGuw2uN65J6YMUqQ (propuesta A + timer en el borde + auditoría de botones).
Rama: `design/capture-card` (worktree `../stare-worktrees/capture-card`, base `119dd71`). Estrategia de entrega: `ask-on-risk`. Runner: `swift build` + `swift test` en el worktree.

## Specs

S1. Imagen limpia en reposo. "A combinado con la linea que muestra cuanto falta para que la card se vaya y que se congela con el hover." — sin controles visibles en reposo; con el hover aparece una capa oscura con los controles y el texto "Click to edit · drag to share" abajo al centro. Click en la imagen sigue abriendo el editor y arrastrar sigue sacando el PNG como file promise.

S2. Botones (auditoría aprobada, "me parece bien"): se elimina Edit (duplica el click en la imagen). Arriba a la izquierda Close (gris, cierra la card, la captura sigue en clipboard/disco/historial). Arriba a la derecha Pin to screen con ícono de pin: lo que hoy hace Float (ventana flotante y cierra la card, salvo que la card esté con candado). Abajo a la izquierda Keep open con ícono de candado: lo que hoy hace el pin de la card ("pierdo la feature de pinear la card para que no se cierre hasta que el usuario lo decide" → "Candado para mantener"). Abajo a la derecha la acción secundaria. Al centro un botón con texto, la acción principal.

S3. Acción principal según lo que la captura ya hizo ("me parece bien" a que cambie según destino): si la captura no quedó guardada en un archivo, principal **Save** y secundaria **Copy again**; si quedó guardada y no copiada, principal **Copy** y secundaria **Show in Finder** (revela el archivo guardado). Supuesto (caso no discutido): guardada y copiada → principal **Show in Finder**, secundaria **Copy again**.

S4. Timer en el borde: el borde de la card dibuja el tiempo que queda; se vacía en sentido horario desde arriba a la izquierda en 5 s. "esa linea tamien lleva su analisis de diseño porque con el estilo A a lo mejor es utilizar el borde para eso." Con el hover se congela y se atenúa. "prefiero que siga desde donde se congelo." — al salir el mouse sigue desde donde quedó, "si pon ese minimo": nunca con menos de 1.5 s (si quedaba menos, vuelve a 1.5 s). Con el candado el borde queda lleno y quieto, y la card no se cierra sola ni cuenta para el tope de 4.

S5. Nada más cambia: el stack, el tope de 4 cards sin candado, el drag-out, el editor, el pin flotante y las escrituras de clipboard/archivo siguen por los mismos caminos. Suite verde y `swift build -c release` compila.

S6. "hay tooltips al hacer hover sobre los botones pero salen por debajo de la card y no se ve" — el nombre de cada control tiene que verse: se muestra dentro de la card, en la línea del hint, mientras el puntero está sobre el control (el tooltip del sistema queda debajo de la card por su nivel de ventana).

S7. "las card deben tener un tamaño uniforme y esto se ve mucho en capturas que son muy anchas o largas y se rompe la imagen porque hace strech" — todas las cards miden lo mismo (190×126) y la captura se dibuja entera, con su proporción, centrada; el espacio que sobra lo llena la misma captura desenfocada y oscurecida. Una captura más chica que la card no se agranda.

## Tasks

| ID | Tarea | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | Capa de hover, nuevos botones/íconos/etiquetas, sin Edit, hint | S1, S2, S5 | inline | hecho (StareTests + StareCoreTests verdes) | `c74ed57` |
| T2 | Acción principal y secundaria según la entrega, Show in Finder | S3, S5 | inline | hecho (732 + 1035 verdes; RED: compilación sin `savedFile`/`onShowInFinder`) | ver git log |
| T3 | Timer en el borde con la nueva regla (sigue, mínimo 1.5 s) | S4, S5 | inline | hecho (738 + 1035 verdes, release compila; RED: compilación sin `CaptureCardCountdown`) | ver git log |

| T4 | Nombre del control dentro de la card; tamaño uniforme sin stretch | S6, S7 | inline | hecho (741 + 1035 verdes; RED: compilación sin `imageRect`) | ver git log |

Ruta: inline en las tres; las tres tocan `Sources/Stare/CaptureCard.swift`, así que no hay unidades con superficies disjuntas para escritores en paralelo.

## Log

L1. "en un worktree vamos a trabajar en mejorar el diseño de estas cards ... una vez que este de acuerdo con el nuevo diseño pensaremos en implementarlo para despues merge con main y eliminar este worktree" — pedido original (2026-12-01).

L2. "A combinado con la linea que muestra cuanto falta para que la card se vaya y que se congela con el hover. esa linea tamien lleva su analisis de diseño porque con el estilo A a lo mejor es utilizar el borde para eso."

L3. "prefiero que siga desde donde se congelo." / "si pon ese minimo" (1.5 s).

L4. "me parece bien pero mejor eliminar el btn de play/pause y cambiarlo por el de pin" → luego "no podemos arrancar porque esto no lo habia visto cuando decidi quitar el play/pause ... pierdo la feature de pinear la card para que no se cierre hazta que el usuario lo decide" → elegido "Candado para mantener".

L5. "si diseño cerrado y listo para arrancar con implementacion" (2026-12-01). Hallazgo: `deliver()` ya copia al clipboard o escribe el archivo, y `applyCapturePreferences` puede hacer ambas cosas; la card no recibía qué pasó ni la URL del archivo.

L6. Implementación (2026-12-01). T1 `c74ed57`, T2 `37aee52`, T3 en el commit que cierra la rama. Decisiones tomadas al implementar, a confirmar con el owner al probarla: soltar el candado devuelve los 5 s completos (antes el pin reiniciaba el timer); los controles de esquina miden 20 pt (antes 22, el mockup 18); el hint usa 9 pt y se oculta en cards angostas; con guardado y copiado a la vez el principal es Show in Finder (supuesto de S3). Fuera de alcance: la demo de la card en `landing/` sigue mostrando el diseño viejo.

L7. Prueba del owner (2026-12-01): "todo probando y funcionado pero con algunos detalles: - hay tooltips al hacer hover sobre los botones pero salen por debajo de la card y no se ve - las card deben tener un tamaño uniforme y esto se ve mucho en capturas que son muy anchas o largas y se rompe la imagen porque hace strech". Causa del stretch: `draw(_:)` pintaba la imagen en `bounds`, y `preferredSize` ensanchaba la card al mínimo de 132×82 sin conservar la proporción.

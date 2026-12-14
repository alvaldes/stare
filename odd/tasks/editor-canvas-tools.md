# Editor tools over the whole backdrop canvas

Objective: once the backdrop enlarges the canvas (padding, inset, ratio), every
editor tool — marks and the crop — acts over the whole canvas, not only the
capture. Branch `feat/editor-canvas-tools`, merged into local main with
`--no-ff`. Runner: `Scripts/tests/serial-test.sh`.

## Specs

- **S1** (verbatim, the owner): "a la vez que se le agrega padding, insert, algo
  que agrande como tal el canvas de la imagen ya el tanto el recorte como las
  marcas no se limitan solamente a la captura sino a todo el canvas en general
  esto para permitir entre otras cosas que si se quiere hacer alguna anotación
  fuera de la captura se le puede agregar un fondo blanco negro o lo que sea y se
  puedan anotar fuera de esto"
- **S2** Marks drawn on the padding show in the editor and land in what copy,
  Save and history deliver, at the same place. With the backdrop off, the output
  keeps today's bytes.
- **S3** (rewritten by L8) The crop stays as it is: it cuts the capture only,
  and the backdrop wraps the cropped picture.
- **S4** (owner's choice, option 1): every mark follows the capture. A mark on
  the padding moves with the capture when padding, inset, ratio or alignment
  change; if the canvas shrinks under it, it is clipped at the canvas edge.
- **S5** (verbatim, the owner): "los cambios en background no se puden deshacer
  con undo/redo que eso no debe ser". A background change is one step of the
  editor's one journal; a slider drag or a preset is a single step; undoing back
  to the opened look leaves no unsaved change; cancelling a crop keeps a
  background change made while it was armed.
- Reverses the rule in `odd/tasks/editor-bar-parity.md:164` ("Layers and marks
  clip to the picture's own rect…") for marks only.

## Tasks

- [x] T1 — S2, S4: marks over the composed canvas (export order + live clip). Route: inline. RED: 3 tests in EditorCropDisplayTests failed (ink absent); GREEN after the change; full suite 1390 + 1319 green.
- [x] T3 — S5: background changes in undo/redo. Route: inline. RED: 6 tests in EditorBackdropUndoTests failed; GREEN; full suite 1396 + 1319 green.
- [x] T2 — S3: dropped by the owner (L8); the crop keeps today's behaviour, no change.

## Log

- **L1** (2026-12-13, the owner, verbatim): "Otro tema del background en el
  editor es que a la vez que se le agrega padding, insert, algo que agrande como
  tal el canvas de la imagen ya el tanto el recorte como las marcas no se limitan
  solamente a la captura sino a todo el canvas en general esto para permitir entre
  otras cosas que si se quiere hacer alguna anotación fuera de la captura se le
  puede agregar un fondo blanco negro o lo que sea y se puedan anotar fuera de
  esto por eso es que una vez que se le agrega todo este tema de padding y demás
  ya se le agranda el resto de elementos se amplía lo que viene siendo el canvas y
  todos los tools actúan sobre esta parte"
- **L2** Today: `composedImage()` composites marks over the capture-sized base,
  then wraps the backdrop around it; the live draw clips marks to
  `shownPictureBounds`; every crop clamp is `fullBounds`. A stroke started on the
  padding is stored but invisible and dropped on export.
- **L3** (2026-12-13, the owner, verbatim): "a ver probemos 1. y trabajemos sobre
  esto a ver que tal queda" — option 1: every mark follows the capture.
- **L4** Canvas layers (pasted images) still flatten onto the capture first; out
  of scope until the owner asks.
- **L5** T1 done. `composedImage()` now composes the backdrop first and
  composites the marks over the composed canvas (target coverage = base frame
  grown by the layout margins); the live draw clips marks to
  `surfaceCoverage(shownPictureBounds)`. Side effect, intended: a backdrop that
  blurs the capture now blurs the unmarked capture, which is what the live
  canvas already showed.
- **L6** T1 committed as `4873ac2`. Native review: assessed high risk, the
  owner granted it (lineage review-7583ca4bc9492508, lenses readability +
  reliability); both lens captures failed before starting — the reviewer model
  needs usage credits. Review pending, nothing captured.
- **L7** Open product decision before T2: today the padding wraps the cropped
  picture (crop, then pad). A crop over the composed canvas cuts the padding
  instead, so cropping inside the capture would leave no padding around it.
- **L8** (2026-12-13, the owner, verbatim): "deja el recorte como esta que
  recorte solo la captura a ver que tal asi"
- **L9** (2026-12-13, the owner, verbatim): "perfecto todo funciona pero antes de
  terminar y poder mergear un detalles es que los cambios en background no se
  puden deshacer con undo/redo que eso no debe ser."
- **L10** T3: `EditorCropRecord.Step.backdrop(previous:)` holds an
  `EditorBackdropSnapshot` of every dial (the shadow switch and its dial kept
  apart). The canvas journals in the observers' one-hop deferral, skips while
  `isTuningBackdrop` and journals the whole drag on release. The crop's Cancel
  re-journals a background change made while armed instead of rolling it back.

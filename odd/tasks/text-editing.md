# Text tool editing pass

Objective: existing text marks are editable in place, a new text starts where the user clicked, and
the editor grows with what is typed, multi-line with Shift+Enter. Branch
`fix/text-editing-and-keycap` · strategy `ask-on-risk` · runner `Scripts/tests/serial-test.sh
--headless` (on-screen classes by `--filter`).

## Specs

- **S1** Select tool double-click, the owner's words (L1): *"con el tool 'v' y un doble click sobre
  el texto me debe poner para editar el texto que esta ahi."* The existing mark opens in the editor
  with its text, size and ink, at its place; the original is hidden while it is edited.
- **S2** Text tool click on a text (L1): *"con 't' y click en un texto no debe crear otro texto sino
  editar el que esta ahi"*. Same editing as S1.
- **S3** Click anchor (L1): *"con 't' el usuario hace click para insertar texto pero el texto aparece
  un poco defasado por debajo del cursor. si hace click se espera que se empiece a insertar texto
  donde se hizo click"*. *Assumption*: the text tool's cursor is the I-beam, whose hotspot is its
  vertical centre, so the first line's left edge sits at the click's x and its line box is centred
  on the click's y. The field's text and the committed mark land on the same spot.
- **S4** Growing editor and new lines (L1): *"la insertar un texto muy largo parece que el recuadro de
  donde se escribe texto es muy corto y se empieza a correr el texto, el recuadro debe ser dinamico y
  aumentarse y reducirce con cada key press. Ademas si se hace shift+enter no debe de confirmar sino
  crear una linea nueva que se empiece a escribir ahi"*. Return still confirms. A multi-line mark
  renders line by line on screen and in every flattened/exported image, sized from its widest line.
- **S5** Editing an existing text is one history step: one ⌘Z restores the previous text, ⇧⌘Z
  reapplies the edit. An edit that leaves the text unchanged records nothing; emptying it deletes the
  mark like ⌫; Escape cancels and leaves the mark as it was.

## Tasks

| ID | Specs | Route | Status | Commit |
|----|-------|-------|--------|--------|
| T1 | S3 | inline | done | bdcb18a |
| T2 | S4 | inline | done | bdcb18a |
| T3 | S1, S2, S5 | inline | done | bdcb18a |

## Log

- **L1** (2026-12-11) Original request, verbatim:
  > otros issues del texto:
  > - con el tool 'v' y un doble click sobre el texto me debe poner para editar el texto que esta ahi.
  > - con 't' y click en un texto no debe crear otro texto sino editar el que esta ahi
  > - con 't' el usuario hace click para insertar texto pero el texto aparece un poco defasado por debajo del cursor. si hace click se espera que se empiece a insertar texto donde se hizo click
  > - la insertar un texto muy largo parece que el recuadro de donde se escribe texto es muy corto y se empieza a correr el texto, el recuadro debe ser dinamico y aumentarse y reducirce con cada key press. Ademas si se hace shift+enter no debe de confirmar sino crear una linea nueva que se empiece a escribir ahi
- **L2** Map (explorer): the overlay is flipped; a text mark's `points.first` is its line box's
  top-left (`OverlayView.drawText`, `NSString.draw(at:)`); `MarkCompositor.drawText` draws one
  `CTLine` at baseline `origin.y + fontSize`, so it needs per-line drawing for S4; edits go through
  `session.replace` + `onTransform` (one global history entry); no code reads `clickCount` yet.
  Route: inline, no writer reason (one area, dependent tasks).
- **L3** (2026-12-11) RED observed in `OverlayTextEditingTests` (new text 11.5 pt below and 2 pt
  right of the click, box fixed at 320 pt, Shift+Return confirmed, a click on a text made a second
  one) and `MarkCompositorTests.testMultiLineTextDrawsLineByLine`; GREEN after `bdcb18a`. Full suite
  `Scripts/tests/serial-test.sh`: StareTests 1362, StareCoreTests 1261, 0 failures. Single-line marks
  keep their exact compositor geometry (same baseline, widest line = the line). RDD assess on
  `d560025..bdcb18a`: medium, `review_due` false (`under_budget`). Not checked in the running app:
  the editor's live resize in a key window.

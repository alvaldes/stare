# Board: one board, on one display

Feature branch: `feat/board-single-display`. Owner decision 2026-12-04.

The board stops being one board per display. It opens a single canvas on the
display it was called from, and its pages, marks and image layers are one shared
state for the whole app: opening it again, from any display, shows the same board
that was already open.

## Specs

**S1 — One canvas, on the calling display.** Opening the board puts exactly one
canvas on screen, on the display under the pointer at the moment it opens. No
other display gets a board canvas, and no other display is dimmed or covered by
one. Owner: *"1. una sola pizarra y dibujo, nada de tener varias"* and *"estoy
pensando en solamente abrir el la pizarra en la página en donde se llamó y de esta
forma nos ahorramos trabajo y es mucho más sencillo para el usuario que esté
trabajando que solamente tenga una pizarra en un solo monitor."*

**S2 — One shared board state.** Pages, current page, marks and image layers are
one state, not one per display. Owner: *"si se abre en una pantalla y se hacen
modificaciones al abrirse en otra pantalla tiene que verse esas modificaciones
porque debe abrir el mismo que ya se habia abierto."* Concretely: draw on the
board, close it, call it from another display, open it — the marks and the images
are there, on the same page.

**S3 — The session archive stores the board once.** The boot archive keeps one
board entry under a stable key, not one per `CGDirectDisplayID`. A board archived
by an older build (per-display keys) is still adopted on first open after the
upgrade, so nobody loses the board they had. The adopted legacy entries are
dropped on the next save; the archive does not accumulate dead boards.

**S4 — The board scope preference is retired.** There is no "scope" for the
board: it is always one display. The `Whiteboard > Scope` control leaves Settings,
`EditorState.boardScope` stops governing the board, and `WhiteboardDefaults.scope`
stays decodable in old preference documents but is no longer read to place the
board. Existing stored values must not make the app fail to load.

**S5 — Captures and history picks target the one board.** Any path that writes to
the board while it is open (⌘V paste, a history pick, an area or free capture that
lands on the board) resolves the board's one canvas, not `boardCanvases[displayID]`
for the captured display. Capturing display B while the board sits on display A
must not drop the write on the floor, and must not distort the composed geometry.

**S6 — Undo keeps working across a display change.** Mark history and the
mark→page bookkeeping are keyed by display id. When the board's display changes
(it was unplugged, or the layout changed), the entries recorded under the old id
are remapped to the new one, so ⌘Z still undoes the strokes the owner can see.

**S7 — The board follows a vanished display.** If the display the board sits on
disconnects, the board moves to the main display with the same state and the same
current page. It does not close itself and does not lose the page.

**S8 — The build and the suite stay green.** `Scripts/tests/serial-test.sh
--headless` passes. Self-test code that asserted per-scope rebuild behaviour
(`SelfTest.swift`) and the tests that assumed several board canvases
(`BoardCaptureRoutingTests.swift`) are updated to the single-board rule, keeping
every other assertion they make.

## Tasks

- T1 — S1, S4: one canvas, on the calling display (`openBoard`, `buildBoardCanvases`,
  `rebuildBoardCanvases`, `boardCanvasUnderPointer`, `syncBoardIndicator`); retire the
  board scope control and its wiring. Commit: `feat(board): the board opens once, on the display it was called from`.
- T2 — S2: one shared `WhiteboardPages` for the app instead of `boards[displayID]`
  (`board(for:)`, `activeBoard`, the board wiring in `DisplayCanvas`). Commit: `feat(board): one board, one set of pages`.
- T3 — S3, S7: archive under one stable key, adopt legacy per-display entries,
  follow a vanished display to the main screen. Commit: `feat(board): the board's pages survive a display change`.
- T4 — S5: capture and history-pick routing to the one board. Commit: `fix(board): a capture and a pick find the one board`.
- T5 — S6: remap mark history when the board's display changes. Commit: `fix(board): undo follows the board across a display change`.
- T6 — S8: update `SelfTest` and `BoardCaptureRoutingTests`; run the headless suite.
  Commit rides with T6's tests.

## Log

- **L1 (owner, 2026-12-02, verbatim):** "actualmente puedes abrir la pizarra en todos los monitores y eso rompe un poco con el tema de las páginas y el funcionamiento y estoy pensando en solamente abrir el la pizarra en la página en donde se llamó y de esta forma nos ahorramos trabajo y es mucho más sencillo para el usuario que esté trabajando que solamente tenga una pizarra en un solo monitor."
- **L2 (owner, 2026-12-04, verbatim):** "settings v2 va a esperar al final porque con los otros cambios puede que algo cambie. desiciones: 1. una sola pizarra y dibujo, nada de tener varias y si se abre en una pantalla y se hacen modificaciones al abrirse en otra pantalla tiene que verse esas modificaciones porque debe abrir el mismo que ya se habia abierto."
- **L3 (decision, 2026-12-04):** "where it was called from" is resolved as the display under the pointer when the board opens — the source `boardCanvasUnderPointer` and the old `.active` scope already used. Reopening while it is open keeps the display it is on. Settings IA v2 is parked until this and the other open features land (L2).
- **L4 (evidence, 2026-12-04):** per-display surfaces today — `OverlayController.swift:244-245` (`boardCanvases`, `boards`), `:3131-3140` (`buildBoardCanvases`, the `scope == "active"` branch), `:3099` (`board(for:)`), `:3230-3236` (`boardCanvasUnderPointer`), `:1536-1541` + `:3116-3127` (archive per display id), `WhiteboardPages.swift:574-580` (pages are per instance), `:991-1011` (`PersistedBoard`, no image layers).
- **L5 (verification, 2026-12-04):** the independent verifier found three defects, all fixed and pinned: (a) the board opened on `NSScreen.main` because `openBoard` set `isBoardActive` before building, so a rebuild's "keep its own display" branch was dead; (b) a save before the board was ever opened collapsed the legacy per-display boards into one picked by hash order; (c) legacy adoption picked `values.first`, also hash order. Fix commit `13185d8`, tests `testTheBoardOpensOnTheDisplayUnderThePointer`, `testASaveBeforeTheBoardOpensKeepsEveryLegacyPerDisplayBoard`, `testARebuildKeepsTheBoardOnItsOwnDisplay`.
- **L6 (review, 2026-12-04):** the native review of `a2c59df..HEAD` stopped itself with `native_stop_required` (escalation cause `unknown_causality`, finding `R4-002`, the refuter had no probe). No verdict, no closure; the lineage `review-081daff3968406fb` is terminal and was not retried. Its data-loss finding `R1-001` was real and is fixed in `e45be6c`: an unadopted legacy board entry is now kept in the archive instead of being destroyed by the next save.
- **L7 (known gap, 2026-12-04):** the S7 "display vanished" branch (`boardScreen(keeping:)` finding no attached display, handing the board to the main screen with the same pages) has no test: a display cannot be detached from inside the test process. It is covered by reading and by the rebuild test's move-not-close half only.
- **L8 (delivery shape, 2026-12-04):** the change is ~876 authored lines over seven commits — over the ~400-line review slice. Slice boundary for a PR: `docs` + `feat` + `scope` + `tests` are one reviewable unit (the board), and the on-screen-list chore is separate; the two `fix` commits belong with the unit they repair, not in a follow-up.

# A mixed selection of marks and captures moves as one drag

The board's group move covers one kind at a time: marks move together, captures
move together, and a selection holding both cannot move at all. This closes it.

## Specs

- **S1** — The owner's rule, verbatim: *"al tener seleccionado varios elementos
  en la pizarra, en el modo dibujo y en el editor estos debe de moverse todos
  juntos no solo 1 solo de estos."*
- **S2** — The reported gap, verbatim: *"se mueven las imagenes juntas pero la
  linea que hice con pen no se mueve junto con las imagenes"*.
- **S3** — A drag that starts on a member of a selection holding BOTH marks and
  image layers moves every selected mark AND every selected capture by the same
  travel. The press does not collapse the selection, and the selection is
  unchanged when the drag ends.
- **S4** — The whole mixed drag is ONE undo step: a single ⌘Z puts every mark and
  every capture back, and a single ⇧⌘Z moves them again. Two entries for one
  drag is a defect, not a detail.
- **S5** — A press on a GRIP still edits one thing: a capture's corner handle
  resizes that capture only, and a mark's own handle scales or turns that mark
  only. Grips are not part of the group travel.
- **S6** — The mixed group stops as ONE at the page edge. The captures' clamp is
  the page's own placement clamp, and the marks take that same clamped travel —
  a pen line must never drift away from the captures it was selected with.
- **S7** — A press that is NOT on a member of the selection keeps today's
  behaviour exactly: a press on an unselected capture collapses the selection to
  it and moves it alone, a press on an unselected mark collapses the mark
  selection to it, and a press on empty canvas starts the marquee.

## Tasks

| ID | Specs | Route | Commit |
| --- | --- | --- | --- |
| T1 | S6 | inline | fix/board-mixed-selection |
| T2 | S3, S5 | inline | fix/board-mixed-selection |
| T3 | S4 | inline | fix/board-mixed-selection |
| T4 | S2, S3, S7 | inline | fix/board-mixed-selection |
| T5 | S3, S4, S6, S7 | inline | fix/board-mixed-selection |

### T1 — The group's allowed travel is one question, in the model

`Sources/StareCore/WhiteboardPages.swift`:

- Add `public func allowedGroupTravel(at indices: [Int], from starts: [CGRect], by travel: CGSize, clampedTo visible: CGRect) -> CGSize`, holding the clamp computation that `movePageImages` does today: for each member, clamp `start.offsetBy(travel)` through `CanvasComposition.clampedPlacement(_:rotation:in:)`, derive the travel it actually took per axis, and keep the smallest in the direction the drag goes. An index the stack does not hold, or a `starts`/`indices` count mismatch, answers `travel` unchanged.
- `movePageImages(at:from:by:clampedTo:)` must call it instead of repeating the loop, and keep its current contract and return value.

### T2 — The overlay can move its selected marks without journalling them

`Sources/Stare/OverlayView.swift`: the board's mixed gesture owns the history
entry, so the marks' own callback (`onBatchTransform` / `noteBatchCommitted`)
must stay out of this path. Add internal (not private) members, all reusing the
existing drag state so the preview drawing needs no new code:

- `@discardableResult func beginMovingSelectedMarks(at pagePoint: CGPoint) -> Bool` — takes the untouched snapshot of EVERY selected mark into `groupOriginals` (a single selected mark included, which the ordinary 2+ path leaves empty), arms `selectionDrag = .move(start: pagePoint)` through the existing `startSelectionDrag(_:on:at:)`, and answers `false` when nothing is selected.
- `func updateMovingSelectedMarks(to pagePoint: CGPoint)` — calls the existing `updateSelectionPreview(at:keepingShape:)` with `keepingShape: false`.
- `@discardableResult func finishMovingSelectedMarksWithoutHistory() -> [Stroke]` — the same tail `commitSelectionDrag` runs for a group (`session.replaceBatch`, `committedBounds`, `noteBlurInterestChanged`, `noteSessionChanged`) but WITHOUT `noteBatchCommitted` and without `onTransform`, returning the applied previews (empty when nothing moved), and clearing the drag state.
- `func pressGrabsSelectedMarkBody(at pagePoint: CGPoint) -> Bool` — true when the page-space point lands inside the body of a selected mark rather than on one of its handles, using the same `MarkSelection` / `selectionHandleSize` / `selectionRotationHandleOffset` rule `beginSelection` applies. Keep the handle rules in this one place.

### T3 — One history entry that restores both kinds

`Sources/Stare/OverlayController.swift`:

- New `HistoryEntry` case, a sibling of `batchMove` and `boardImage`:
  `case boardMove(displayID: CGDirectDisplayID, page: Int?, beforeImages: [BoardImage], afterImages: [BoardImage])`. It carries no strokes because the marks side rides the page session's own batch journal exactly like `batchMove`.
- Teach every exhaustive switch: `debugKind` (`"boardMove"`), `owningDisplayID`, `remappingPage` (same page remap as `boardImage`), `isWipedByHardClear` (`false`, the `boardOrder` precedent: the images side survives honestly and the refused marks side is refused by the session's own guard), `historyNamedPages`, and the two dispatch switches.
- Undo: `undoBatchMove(onPage: page)` AND `restorePageImages(beforeImages, onPage: page)`, answering whether either applied. Redo: the mirrored pair with `afterImages`.
- Wire it next to the other board closures: `boardView.onBoardMixedMove = { before, after, page in … append .boardMove(…); redoOrder.removeAll() }`.

### T4 — The board's mixed gesture

`Sources/Stare/WhiteboardView.swift`:

- `var onBoardMixedMove: (([BoardImage], [BoardImage], Int) -> Void)?` and a `private struct MixedMove { let grab: CGPoint; let imageIndices: [Int]; let startImages: [BoardImage]; let markIDs: [UUID] }` with its optional state.
- `mouseDown`, select tool, no Command: try `beginMixedMove(at:)` BEFORE `grabBoardImage(at:)`. It answers `true` only when both selections are non-empty, `boardPressResolution(at:)` lands on a member of the selection, and the press is not on a grip (`pressGrabsSelectedMarkBody` for a mark, `EditorCropRule.handle(at:on:) == nil` for a capture). It records the page-space grab point, the sorted image indices and the whole starting image stack, and calls `beginMovingSelectedMarks(at:)`.
- `mouseDragged`: with a mixed move running, ask `board.allowedGroupTravel(...)` for the travel, apply it to the images through `movePageImages` and to the marks through `updateMovingSelectedMarks(to: grab + allowed)`, then return.
- `mouseUp`: finish with `finishMovingSelectedMarksWithoutHistory()`, read the page's images as the `after` side, and emit ONE `onBoardMixedMove` when the marks moved or the stack changed. Do not call `noteBoardImageEdit`.

### T5 — Tests

- `Tests/StareTests/BoardMarqueeLayersTests.swift`: a sweep that takes a mark and two captures, then dragging one capture moves the mark too and every capture, in one gesture, with the selection intact.
- `Tests/StareTests/BoardImageUndoTests.swift` (controller path, its own helpers): one mixed drag puts ONE entry on the history, one ⌘Z restores the marks' positions AND the captures' placements, and one ⇧⌘Z re-applies both.
- Regressions to pin: a drag on an unselected capture still collapses the selection to it (S7), and a single-kind drag still emits exactly one entry of its own kind (S7).

## Log

- **L1** — *"al tener seleccionado varios elementos en la pizarra, en el modo dibujo y en el editor estos debe de moverse todos juntos no solo 1 solo de estos."* (owner, 2026-12-02)
- **L2** — *"4. se mueven las imagenes juntas pero la linea que hice con pen no se mueve junto con las imagenes"* (owner, 2026-12-03, after testing the image-only fix)
- **L3** — Decision (2026-12-03): the owner chose ONE commit at the end for both halves of the rule, so the image-only fix and this mixed move ship together.
- **L4** — Found while mapping the undo stream: `.batchMove` carries no strokes (the payload lives in the page session's `DrawingSession` journal) and `.boardImage` carries the page's whole stack, so neither can restore a step that changed both kinds. Hence a sibling case rather than a widened payload.
- **L5** — Verification (2026-12-03), independent verifier: S3–S7 met; every exhaustive switch taught, no `default:` masking it; no second journal step (no `noteBatchCommitted`, no `onTransform`, no `noteBoardImageEdit` from the mixed path); a popped entry cannot mutate a page it does not name. Advisories taken: `MixedMove.markIDs` was stored and never read, so it is gone; `pressGrabsSelectedMarkBody` resolves handles against the primary mark only, which is consistent while only the primary draws handles. Known, accepted partial-failure mode: after a hard clear removes the page's batch journal, the marks half refuses while the captures half still restores — the T3 `isWipedByHardClear: false` design.
- **L6** — Parent review (2026-12-03) caught one defect the worker had preserved as pre-existing: `grabBoardImage` only resized on a grip when a SINGLE capture was selected, so with several selected a corner press moved the group instead of resizing one — against S5. Fixed.
- **L7** — Delivered as ONE commit on `fix/board-mixed-selection`: `fix(board): move every selected thing as one drag`. The slice runs past the ~400-line guideline (871 insertions) because the tests dominate it — 373 of those lines are the mixed-move and undo-stream tests, and the owner chose a single commit for both halves of the rule (L3).

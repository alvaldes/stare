# The capture editor moves a group, not one mark

Feature branch: `feat/editor-multi-selection`. Owner decision 2026-12-04 (item 3):
*"si hay que implementarlo bien como feature"*. The rule he asked for — *"al tener
seleccionado varios elementos en la pizarra, en el modo dibujo y en el editor estos
debe de moverse todos juntos no solo 1 solo de estos."* — holds on the board and the
drawing overlay and not in the capture editor, whose selection is a single
`selectedMarkID` (`CaptureEditor.swift:2375`) with no marquee at all.

## Specs

**S1 — A marquee selects what it touches.** With the select tool, a drag that starts
on empty canvas draws the marquee; every mark the rect intersects becomes selected —
the same rule the board and the overlay already use (`MarkMultiSelection.ids`,
`MarkSelection.swift:87-96`, intersection of `displayBounds`, not containment). A
drag shorter than the 4 px click threshold is still a click: it clears the selection.

**S2 — Shift adds and removes.** Shift-click toggles one mark in or out of the
selection; shift-drag adds the marquee's catches to what was already selected. A
click (no shift) on a mark that is NOT in the selection collapses the selection to
that mark, exactly as the board does.

**S3 — A drag on a member moves the whole group.** A drag that starts on any member
moves every selected mark by one delta, computed from untouched snapshots — never
from the previous frame's position (the editor's own layer drag does the opposite and
is left alone, S7). The gesture is the same one that moves a single mark today.

**S4 — One gesture is one undo step.** ⌘Z after a group move puts every mark back
where it was, in one step; ⇧⌘Z redoes it in one step. The editor's journal and the
drawing session stay one-for-one (`replaceBatch` appends one `.movedBatch` op;
`noteMark` appends the matching editor step).

**S5 — The chrome says which is which.** Every selected mark wears its selection box;
the resize handles and the rotation knob belong to the primary (first) selection only,
and dragging a handle still edits that one mark.

**S6 — Delete and Escape act on the set.** ⌫ removes every selected mark as one step.
Escape gives the selection up before it closes the editor, as it does today.

**S7 — Layers are out of this unit, and the code says so.** The editor's canvas layers
keep their single ⌥-selection: a marquee never takes one. Covering layers needs a
cross-kind selection state the editor does not have (it draws all layers under all
marks and has no interleaved order, unlike the board) and a mixed history entry —
that is a second unit, deliberately not started here. The editor's layer drag also
keeps its current shape: its delta is measured per event from the grab point rather
than from a snapshot, which the board's own comment warns about
(`WhiteboardView.swift:725-731`); it is a separate repair, not part of this feature.

**S8 — Tests and suite.** New tests pin: a marquee selecting the touched marks and
not the untouched ones; a 4 px drag staying a click; shift toggling; a click outside a
two-mark selection collapsing it; a group drag moving every member by the same delta;
ONE undo restoring the whole group and redo re-applying it; ⌫ removing the set in one
step. `Scripts/tests/serial-test.sh --headless` passes; the class stays in the
measured on-screen list only if it opens a window.

## Shape

Everything this needs already exists outside the editor: `MarkMultiSelection`,
`MarkMultiSelection.ids(intersectingMarquee:in:)`, `MarkTransform.translated`,
`DrawingSession.replaceBatch`, `PathBuilder.normalizedRect`, `MarkSelection` chrome.
The work is replacing scalars with a set inside `CaptureEditorCanvas` and wiring the
marquee gesture, with `selectedMarkID` kept as the primary accessor so untouched call
sites keep working.

## Tasks

- T1 — S1, S2: the set + the marquee gesture (press on empty canvas, drag, finish,
  4 px threshold, shift rules). Commit: `feat(editor): the marquee selects what it touches`.
- T2 — S3, S4: group drag from snapshots, one session batch, one journal step.
  Commit: `feat(editor): a drag on a member moves the whole group`.
- T3 — S5, S6: chrome per member with handles on the primary; ⌫ and Escape set-wise.
  Commit rides with T2.
- T4 — S7: the limits stated in the code where they are decided.
  Commit rides with T1.
- T5 — S8: the tests, then the suite.

## Log

- **L1 (owner, 2026-12-04, verbatim):** "3. si hay que implemtarlo bien como feature", answering the backlog's question of whether the editor grows a multi-selection of its own.
- **L2 (owner's rule, as the backlog records it):** *"al tener seleccionado varios elementos en la pizarra, en el modo dibujo y en el editor estos debe de moverse todos juntos no solo 1 solo de estos."* Board and overlay share it since 2026-12-03 (spec `odd/tasks/board-mixed-selection.md`); the editor is the surface left.
- **L3 (evidence, 2026-12-04):** selection today — `selectedMarkID` `CaptureEditor.swift:2375`, `selectedLayerID` `:4014`; press handling `beginMarkSelection` `:3477-3529` (handle first, then topmost hit which arms an immediate move, then give up); drag state `:3425-3441`; commit `commitSelectionDrag` `:3578-3594` via `session.replace`; chrome `:3128-3172`; ⌫ `:3178`, Escape `:4298`. Nothing enforces one kind at a time (the board does, `WhiteboardView.swift:834`).
- **L4 (evidence, 2026-12-04):** the shared pieces — `MarkMultiSelection` `MarkSelection.swift:23-96`, `MarkTransform.translated` `MarkTransform.swift:16-22`, `DrawingSession.replaceBatch` `DrawingSession.swift:483-505` (one `.movedBatch` op, `:149`), the editor journal `EditorCropRecord` `CaptureEditor.swift:1735` with `noteMark` `:1820` and `undo()` routing `.marks` to `session.undo()` `:4500-4503`.
- **L5 (decision, 2026-12-04):** marks only. Layers would make this two units and the editor has no interleaved order to sort a mixed marquee against; S7 states the limit where the code decides it instead of leaving it implicit.

## Log (cont.)

- **L6 (verification, 2026-12-04):** the independent verifier held S1, S2, S3, S5 and
  S7, including the cross-space delta it was asked to doubt (its probe: a mark in the
  fit space and one in a zoom-2 space move the same distance in pixels; the ratio
  composes to `current.ppP/member.ppP`). It found the delete's journal fault: N
  selected marks produced N redo entries and NO journal step, so after ⌫ the next ⌘Z
  undid an unrelated step — with three marks, two selected, ⌫, ⌘Z left zero marks
  standing. Pre-existing for a single mark, and worse with a set. Fixed as a
  `removedBatch` op: one session entry, one journal step, one ⌘Z restores the whole
  set (`8e8205d`).
- **L7 (advisories kept as designed, 2026-12-04):** a thin sweep (120×3 px) counts as
  a click and clears the selection; a press in a 12–16 px gap between two marks grabs
  the nearest mark instead of starting a marquee; a press on a non-primary member's
  corner arming a group move (no handle is drawn there); ⇧-click on empty canvas
  clearing the set. All four are exactly what the board and the overlay already do,
  so the editor stays one language with them; none is changed here.
- **L8 (known gap, 2026-12-04):** the cross-space group delta and the multi-frame
  drag are verified by the verifier's probes but not pinned in the committed suite —
  the fixture needs two marks in different `EditorCropSpace`s, which the class does
  not build yet.

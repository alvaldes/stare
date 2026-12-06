# Crop redesign (CleanShot parity, backlog "Crop" 1-4)

Objective: the editor's crop mode as CleanShot's `crop.mp4` shows it. Branch `feat/crop-redesign` (off
`fix/card-drop-and-crop`, build 40). Delivery: `ask-on-risk`. Runner: `Scripts/tests/serial-test.sh`.

## Specs

The owner chose "completo, del 1 al 4" for the backlog's measured crop items (odd/backlog.md,
"CleanShot parity, measured", Crop 1-4), quoted here verbatim:

- **S1** "Start with the whole image selected, the frame on the image bounds. Today nothing is drawn
  until a marquee is dragged".
- **S2** "White frame with a thin continuous border, capsule edge handles and an always-visible
  rule-of-thirds grid, instead of the accent-blue frame with no grid".
- **S3** "Visible Cancel / Crop buttons and a live "Image size: W×H px" readout; today ↵ and esc only,
  with the "Hit ↵ to crop" pill".
- **S4** "A crop-mode toolbar: aspect presets ("Freeform ▾"), W × H fields with a swap, rotate and flip,
  "Snap to edges" (hold ⌘), "Revert to Original". This contradicts S3 of `odd/tasks/editor-chrome.md`
  ("the crop keeps its one mode"), so that spec changes first."
- **S5** Spec change (from S4): `editor-chrome.md` S3's crop clause is superseded by this document; the
  crop still has one tool button, and while armed the editor's bar becomes the crop toolbar.

Assumptions (the reference does not show them; marked, revisit if the owner disagrees):
- A1: aspect presets are Freeform, Original, Square (1:1), 4:3, 3:2, 16:9; the swap turns W×H into H×W.
- A2: rotate turns the picture 90° counter-clockwise per click, flip mirrors it horizontally; both carry
  the marks and layers with the picture, are one journal step each, and Revert to Original undoes
  crop, rotation and flip together.
- A3: the reference's round "◯ ▾" control and the "Image size" menu's options are not shown working; the
  readout is shown, the unknown control is left out.
- A4: Snap to edges snaps the frame's edges to the picture's edges and to the thirds of the picture while
  the checkbox is on or ⌘ is held.

## Tasks

| ID | Specs | What | Route | Status | Commit |
|----|-------|------|-------|--------|--------|
| T1 | S5 | Supersede editor-chrome S3's crop clause | inline | done | (this commit) |
| T2 | S1 | Arming the crop stages the whole picture | inline | done | bb40c4d |
| T3 | S2 | White frame, thin border, capsule handles, thirds grid | inline | done | 9c06555 |
| T4 | S3, S4 | Crop toolbar replaces the bar while armed: presets, W×H + swap, Image size, Cancel / Crop; bottom: Snap to edges, Revert to Original | inline | done (rotate/flip left to T5; Revert covers the crop only) | 45203f9 |
| T5 | S4 | Rotate 90° and flip, carrying marks and layers, journaled | inline | done | 38575fe, (this commit) |
| T6 | S4 | Snap to edges (checkbox or ⌘) | inline | done | c326e64 |

Route evidence: one dependent chain in one file family (CaptureEditor/EditorState), no parallel units;
inline.

## Log

- **L1** (2026-12-06) Owner, on build 40: "4. no veo los cambios en el editor, ya esta implementado?";
  offered the redesign 1-4 or 1-3. Owner: "completo, del 1 al 4".
- **L2** (2026-12-06) Reference re-read from `crop.mp4` frames: in crop mode the top bar is replaced by
  [crop] [Freeform ▾] [W] ⇄ [H] [◯ ▾] | [rotate] [flip] | Image size: W × H px ▾ … Cancel [Crop]; the
  bottom bar shows the zoom, "Snap to edges  Hold Command ⌘ to enable snapping." and, once changed,
  "Revert to Original"; the canvas is dimmed grey with the whole picture framed.
- **L3** (2026-12-06) T2 done (bb40c4d). RED: 5 new `CaptureStagedCropTests` failed (nothing staged on
  arming). GREEN: arming stages `record.region ?? fullBounds`; confirming the whole picture is no crop (no
  journal step); a drag inside the untouched whole-picture frame, or a diagonal drag from one of its edges,
  draws a new frame, a straight drag across an edge moves it (keeps the existing marquee-from-the-edge
  tests in other classes green). The fall-through test now arms and disarms first.
- **L4** (2026-12-06) T3 done (9c06555). RED: `CaptureCropFrameTests` failed to compile (no
  `CropFrame.edgeHandles` / `thirds`). GREEN: white 1-pt border, white corner brackets, white capsule edge
  handles, 60% white thirds grid over a soft dark halo; the 0.35 dim kept; pixel test re-pinned to the look.
- **L5** (2026-12-06) T4 done (45203f9). RED: `EditorCropToolbarTests` failed to compile (no `CropAspect`,
  `cropFooter`, canvas commands). GREEN: while armed `EditorChrome` renders `EditorCropToolbar` ([crop
  toggle] [Freeform ▾] [W] ⇄ [H] | Image size: W × H px … Cancel [Crop]); `EditorCropFooter` docks under
  the canvas ("Snap to edges", "Hold Command ⌘ to enable snapping.", "Revert to Original"); the canvas
  publishes `cropDraft` / `cropCanRevert` through `EditorState`; presets fit the largest rect of the ratio
  inside the staged one, centred, and hold later drags and field edits to it; W/H edits resize about the
  centre, clamped to the picture; the swap inverts a preset's ratio. Revert is one `Crop` journal step and
  keeps crop mode with the whole picture staged. The "Hit ↵ to crop" pill is removed (`showsCropHint`
  stays as the "a rectangle waits" seam other classes use). Rotate / flip left out for T5.
- **L6** (2026-12-06) T6 done (c326e64). RED: `EditorCropSnapTests` failed to compile (no
  `EditorCropSnap`), the canvas snap test failed (68 px, no snap). GREEN: `EditorCropSnap` (StareCore)
  snaps moved edges to the picture's edges and thirds within 8 view points, a move snaps its nearer edge
  keeping its size, a snap never leaves a side under 8 px; applied on drags while the checkbox is on or ⌘
  is held, and stood aside while Shift or a preset holds the shape. Checks: `serial-test.sh --headless`
  green (602 + 1224), the crop/editor on-screen classes green (79), the other crop-driving classes green
  (114); the full audited run had only the known `AreaCaptureGuidesViewTests` failure. Next: T5.
- **L7** (2026-12-06) T5 done (38575fe StareCore, then the editor commit). RED: `EditorOrientationTests`
  failed to compile (no `EditorOrientation`), then (no `CanvasLayer.reoriented` / `reorient`);
  `EditorCropOrientationTests` and the extended `EditorCropToolbarTests` failed to compile (no `rotateLeft`,
  `flipHorizontal`, `onCropRotate`, `onCropFlip`); the group-move test failed (white) with its fix disabled.
  GREEN: `EditorOrientation` (StareCore: quarter turns left + horizontal mirror, exact pixel maps, lossless
  `applied(to:)`, identity returns the image itself). The canvas keeps `originalImage` and derives `image`
  from the journal's orientation, so the fit, crop rules, ground and save work in oriented pixels. A turn or
  flip is one `.frame` journal step ("Rotate Left" / "Flip Horizontal") holding orientation, region and
  layers together; layers re-derive their image from their own source; marks are never rewritten — their
  recorded `EditorCropSpace` learns the turn (`turn`/`turnSource`), so draw, hit-test, edits and save follow
  through the existing one route, and undo hands every space back exactly. "Revert to Original" with a turn
  or flip is one "Revert to Original" step back to identity, no crop; unturned it is the old "Crop" step.
  Text rule: a mark's points follow the picture; a turn keeps every mark's own rotation (rotations commute),
  a flip negates it; a text box moves by its centre and keeps its size, so glyphs stay upright and are never
  mirrored. Checks: `serial-test.sh --headless` green (618 + 1235); the 14 crop/editor on-screen classes green
  (195); the audited full run had only the known `AreaCaptureGuidesViewTests` failure and left
  `on-screen-tests.txt` unchanged (the new class stays offscreen). Open: the Background panel's preview is
  built once from the unturned capture.
- **L8** (2026-12-06) Independent verify (baseline 23d3811): no blockers, S1-S5 pass. Unturned compositions
  are byte-identical to the baseline (7 SHA-256 probes); rotate ×4, flip ×2 and undo/redo chains give back
  identical bytes. Advisories: Redo after a fork (undo a mark, then crop or rotate) brings the mark back —
  pre-existing at baseline with a crop; Cancel keeps a rotation (each turn is its own step; owner to
  confirm); the Background panel preview stays unturned. Released as build 41.
- **L9** (2026-12-06) Owner, on build 41: "el scroll en el editor para hacer mapping sobre algo con zoom esta
  invertido, o asi lo siento en el mouse. No es igual al del whiteboard porque?"; "arregla: cancel no deshace
  un giro"; "arregla el bug del trazo el recorte y el deshacer". Cause of the scroll: the editor's own gate
  (`ScrollPan`) negated the delta under natural scrolling (the macOS default) on the belief that its pan
  moves the viewport, but `EditorViewport.panned` moves the content exactly as the board's pan does; it also
  refused a plain flick's momentum. Fix: the editor takes `BoardScrollPan` (`ScrollPan` and its 4 tests
  removed). Cancel/Escape now roll the journal back to its depth at arming (lowered by any undo while
  armed) and drop that redo. A crop, turn, revert or layer step now forks the drawing session's redo
  (`DrawingSession.forkRedoHistory`). RED: 7 failing in `EditorCropOrientationTests`, 1 in
  `CaptureEditorZoomTests`; GREEN with the related classes (116) and `--headless` (StareCore 1231).
  The inversion flag cannot be synthesized, so the direction change has no RED of its own.

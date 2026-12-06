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
| T4 | S3, S4 | Crop toolbar replaces the bar while armed: presets, W×H + swap, Image size, Cancel / Crop; bottom: Snap to edges, Revert to Original | inline | todo | |
| T5 | S4 | Rotate 90° and flip, carrying marks and layers, journaled | inline | todo | |
| T6 | S4 | Snap to edges (checkbox or ⌘) | inline | todo | |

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

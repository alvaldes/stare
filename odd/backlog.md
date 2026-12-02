# Backlog

Known work that is not being done right now. One entry per item: what the user
sees, why it happens, and where it lives. Add at the top; newest first.

Everything from the owner's 2026-11-25 list is shipped except the one item nobody
could specify, plus the follow-ups that need something only he can hand over.

## Settings IA v2 (11 panes to 8) — approved, not started

- **What the user sees**: Settings has 11 panes grouped the way the code is split, not
  the way people work. Drawing is spread over Overlay, Tools and Bar. The window opens on
  General, the second item of the last group. The Pointer and Whiteboard headers print
  ⌥⇧M and ⌥⇧W as fixed text, so they are wrong after a rebind. ⇧⌘0 is listed nowhere.
  Capture's Destination picker overlaps the copy-after and save-after toggles, and the
  Backdrop card's flat 44-item picker is buried inside Capture.
- **What was decided**: the owner approved the canvas on 2026-12-01. The sidebar becomes
  General · Capture, Backdrop · Drawing, Toolbar, Pointer Highlight, Whiteboard ·
  Shortcuts, and General is where it opens. The keycap is the recorder, and each
  feature pane shows its live shortcut. The owner also chose to migrate the capture
  model: Destination becomes Copy + Save + one remembered folder. CapturePreference
  goes from v2 to v3, and today's delivery behaviour is preserved for all 8
  combinations of the old settings.
- **Where each piece of information lives**:
  - The spec: `odd/tasks/settings-ia-v2.md`, with specs S1–S12, tasks T1–T7, the
    blast radius and the slicing plan.
  - The approved visual design: https://claude.ai/artifact/MihgJvDveGR2cd6NuSHkRW, a
    map plus 6 interactive panes.
  - The recovery copy: Engram, project `stare`, topic `odd/settings-ia-v2/tasks`.
- **How to start**: create branch `feat/settings-ia-v2` from `main` and begin with T1,
  the model migration. T1 is Risk 1, so it goes in its own commit and gets an
  independent verifier. The change is about 2000 lines, so ask for the chain strategy
  before the first commit past ~400 lines.

## Capture editor polish (E9–E11) — approved, implement after E1–E8

- **What the user sees**: VoiceOver reads the editor's buttons as SF Symbol names
  ("arrow.up.right") or just "button", and it can't reach the marks on the picture.
  Nothing honours Reduce Motion. Dragging a background slider probably lags on large
  captures, since every step recomposes at full resolution on the main thread
  (inferred, not measured). The Background popover points at the middle of the bar,
  and the window can be dragged narrower than its bar.
- **What was decided**: the owner approved the design on 2026-12-01. D3: the marks
  become accessible too (Select and Delete actions), not just the controls. D4: if a
  slider step measures over 16 ms on a 5K capture, the background is composed at
  screen size while dragging and at full resolution on release. Copy and Save always
  use full resolution.
- **Where each piece of information lives**:
  - The spec: `odd/tasks/editor-polish.md`. Specs S1–S6 and tasks T1–T5, with the
    route, the risk and the code anchors.
  - The approved visual design: https://claude.ai/artifact/H34NpBj6MBuCSi1odgwSXQ
    (v3), with the VoiceOver, slider and window demos.
  - The recovery copy: Engram, project `stare`, topic `odd/editor-polish/tasks`.
- **How to start**: after `odd/tasks/editor-redesign.md` is merged, because S1 labels
  the controls that doc adds. Create branch `design/editor-polish` in the worktree
  `../stare-worktrees/editor-polish` from `main`, then begin with T1. T4 changes how
  the saved image is composed, so it gets a pixel test and an independent verifier.
- **Reported**: 2026-12-01.

## Capture editor redesign (E1–E8) — approved, ready to implement

- **What the user sees**: in the "Edit Capture" window, Esc, ⌘W or the close button
  throw away unsaved marks without asking. Clear all can't be undone, and its tooltip
  names Esc, which closes the window. ⇧⌘Z undoes instead of redoing. Copy and Save As
  say nothing, and Save As hides write errors. Keys changed in Settings don't work in
  the editor. Filled shapes and filled arrow heads can't be drawn here. Zoom is
  invisible. The names differ from the rest of the app ("Save Editor"), and there is
  no Pin to screen.
- **What was decided**: the owner approved the design on 2026-12-01. D1: closing
  with unsaved edits shows the standard Save / Don't Save / Cancel sheet. D2: no new
  space in the bar. Rectangle, Ellipse and Arrow each get a chevron in the corner of
  their own button that opens a style menu. Rectangle and Ellipse share one Filled
  setting, as they do on the overlay.
- **Where each piece of information lives**:
  - The spec, the single source of truth: `odd/tasks/editor-redesign.md`. Specs
    S1–S9 quote the owner verbatim. Tasks T1–T8 give the route, the risk and the code
    anchors. Read it up to `## Log` before writing code.
  - The approved visual design: https://claude.ai/artifact/F1d5VyRqFeWYGmdzg2zbG4
    (v3). It has the audit table, a working editor with every proposal, and still
    frames of each state.
  - The recovery copy: Engram, project `stare`, topic `odd/editor-redesign/tasks`.
  - The code: `Sources/Stare/CaptureEditor.swift`, `EditorState.swift`,
    `ToolbarView.swift`, `AppDelegate.swift` (the app menu), `OverlayView.swift` (the
    `9`/`0` keys). The tests are in `Tests/StareTests/CaptureEditor*Tests.swift`.
- **How to start**: create branch `design/editor` in the worktree
  `../stare-worktrees/editor` from `main`, then begin with T1. T1–T3 are the items
  that lose work today. T3 decides when edits are discarded or the original file is
  overwritten, so it gets an independent verifier.
- **Not included**: E9 (accessibility labels, Reduce Motion), E10 (the background
  re-composed at full resolution on every slider step) and E11 (where the
  Background popover is anchored, no minimum window size). They are planned in
  `odd/tasks/editor-polish.md` (the entry above).
- **Base**: branch from `main` at or after `64ef79e`.
- **Reported**: 2026-12-01.

## Capture history panel redesign — approved, ready to implement

- **What the user sees**: the ⌥⇧I history panel has no hover state, repeats the full
  date on every cell, covers the thumbnail with the delete confirmation, deletes the
  whole history with one click on Clear, calls the floating pin "Float" while the card
  says "Pin to screen", never shows its keys, and decodes every capture at full
  resolution on each render.
- **What was decided**: the owner approved the design on 2026-12-01. It covers
  H1–H8 from the audit, plus two date styles: grouped by day (the default) and
  relative time. A switch in the panel header and a row in Settings share one
  persisted value and stay in sync both ways.
- **Where each piece of information lives**:
  - The spec, the single source of truth: `odd/tasks/history-panel-redesign.md`.
    Specs S1–S10 quote the owner verbatim. Tasks T1–T5 give the route, the risk and
    the code anchors. The Log records why each decision was made. Read it up to
    `## Log` before writing code.
  - The approved visual design: https://claude.ai/artifact/DkdyYgDUxgEhDrXeJHhgP4
    (v2). It has the audit table, the live panel with the header switch and the
    synced Settings row, and the still frames of each cell state (rest, hover,
    selected, armed delete, no image).
  - The recovery copy: Engram, project `stare`, topic `odd/history-panel-redesign/tasks`.
  - The code: `Sources/Stare/CaptureHistoryPanel.swift` (content ~L849, cell
    ~L1123, model menu/arming ~L595–750), `Sources/StareCore/AppPreferences.swift`
    (`HistoryPreference` ~L384), `Sources/Stare/SettingsHistoryPane.swift`
    (`HistoryPreviewsCard` ~L173), `Sources/Stare/OverlayController.swift`
    (`deliverHistoryPick` L909). The tests are in
    `Tests/StareTests/CaptureHistoryPanelTests.swift`.
- **How to start**: create branch `design/history-panel` in the worktree
  `../stare-worktrees/history-panel` from `main`, then begin with T1. T2 makes
  Clear take two clicks. It touches an irreversible delete, so it gets an
  independent verifier.
- **Base**: branch from `main` at or after `abc666e` (the change that switched the
  drag payload from a file promise to a pasteboard item in
  `CaptureHistoryDragView`). The code anchors above were checked against that
  commit.
- **Reported**: 2026-12-01.

## The references, as local files — so the work can be measured instead of guessed

- **What the owner sees**: four items were built from his words plus the app's own
  idioms, because the CleanShot references cannot be reached from this harness: the
  image endpoints serve AVIF that does not decode, `f_png` returns 404, and video
  frames only work for YouTube and local files. That is recorded in each feature
  doc's log (L2 in `editor-chrome.md`, `quick-access-cards.md` and
  `editor-bar-parity.md`).
- **What is unmeasured**: the crop frame's proportions and its handle behaviour
  (`https://cleanshot.com/video/screenshots/crop.mp4`), the spotlight's shape set
  against its reference image, the background tool's shape in the editor
  (`https://cleanshot.com/video/screenshots/bgtool.mp4`), the card's gestures
  (`https://cleanshot.com/video/home/quickaccess.mp4`), and how far the redaction's
  lattice is from `redact.png`.
- **How to close it**: save any of those to a local file and name the path. Each is
  then a comparison against real evidence rather than a design decision taken blind.
- **Reported**: 2026-11-25.

## The landing demo mirrors the card and the bar

- **What the user sees**: the marketing demo under `landing/` draws its own copy of
  the capture card and the bar. The card grew a 26 pt action strip and the bar's
  inks now fold, so the demo's mirror of both is out of date.
- **Why it is not in this list as a task**: `landing/` is owned by another session
  in this same working tree, and edits there from here would collide.
- **Where**: `landing/src/demo/card.ts` and the bar/demo sources beside it.
- **Reported**: 2026-11-25, by the worker that changed the card.

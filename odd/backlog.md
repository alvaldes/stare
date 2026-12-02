# Backlog

Known work that is not being done right now. One entry per item: what the user
sees, why it happens, and where it lives. Add at the top; newest first.

Everything from the owner's 2026-11-25 list is shipped except the one item nobody
could specify, plus the follow-ups that need something only he can hand over.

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

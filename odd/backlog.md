# Backlog

Known work that is not being done right now. One entry per item: what the user
sees, why it happens, and where it lives. Add at the top; newest first.

Everything from the owner's 2026-11-25 list is shipped except the one item nobody
could specify, plus the follow-ups that need something only he can hand over.

## Board images vanish when Stare quits, marks do not

- **What the user sees**: draw on the board, insert a capture, then quit Stare
  completely and open it again: the marks come back, the images are gone.
- **Why**: this is how it was built, not a regression. The drawing session is
  written to the boot archive (`BoardPage.session`) and restored on activation,
  while the image layers are explicitly kept out of it — `BoardPage` documents the
  stack as "a session value like the pages themselves — never written to the boot
  archive", and `persisted` leaves it out (the multi-image spec kept that rule).
  So marks persist by contract and images do not.
- **The decision this needs**: what a persisted layer actually stores. Three
  shapes, cheapest first:
  1. the capture's identity (history entry id / file name) plus its rect, restored
     from the history store on load — no pixels in the archive, the archive stays
     small, and a capture deleted from the history simply comes back missing;
  2. the layer's rect plus the encoded PNG inside the archive — self-contained,
     but the archive grows by the captures' bytes and a board with ten captures
     is tens of megabytes read and written on every board open and close;
  3. keep it session-only and say so in the UI (nothing to build, but the user
     loses the work).
  Option 1 is the one that matches how the rest of the app already treats a
  capture: the history owns the pixels, the board owns the placement.
- **Where**: `Sources/StareCore/WhiteboardPages.swift` (`persisted`, `adopt`), the
  boot archive path in `Sources/Stare/OverlayController.swift` (`saveSession` /
  `restoreDrawingSessions`), `Sources/Stare/WhiteboardView.swift` (what a restore
  hands the page), and the history store for option 1.
- **Reported**: 2026-12-02.
## The board's stacking order — focus has never decided it

- **What the user sees**: with two images stacked on a board page, the one that ended up
  underneath stays underneath. Selecting it does not bring it forward, so there is no way
  to lift it.
- **What Excalidraw actually does** (checked 2026-12-02 against
  `packages/excalidraw/actions/actionZindex.tsx` and PR #784): it does **not** raise an
  element on selection. The stacking order is stable and the user changes it with four
  explicit actions in the context menu, with these macOS keys: **Bring Forward `⌘]`**,
  **Send Backward `⌘[`**, **Bring to Front `⌥⌘]`**, **Send to Back `⌥⌘[`**. Marks and
  images live in that one order.
- **Decided (2026-12-02)**: the owner confirmed "esta decidido el modelo excalidraw
  explicito" — the four actions, those four keys, no auto-raise on select. The
  alternative (raise on selection) is dropped: it breaks the stable order every time
  someone clicks to edit something they wanted to keep at the bottom.
- **Where**: `Sources/StareCore/WhiteboardPages.swift` (the `images` stack and the
  `DrawingSession` marks need one order together), `Sources/Stare/WhiteboardView.swift`
  (layer and mark selection), the board's context menu, and
  `Sources/Stare/OverlayController.swift` for the key routing.
- **Reported**: 2026-12-02.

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
- **How to start**: `odd/tasks/editor-redesign.md` is merged (2026-12-02), so S1's
  labels are on `main` and the polish can start as written. Create branch `design/editor-polish` in the worktree
  `../stare-worktrees/editor-polish` from `main`, then begin with T1. T4 changes how
  the saved image is composed, so it gets a pixel test and an independent verifier.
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

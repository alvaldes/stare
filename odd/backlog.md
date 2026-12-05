# Backlog

Known work that is not being done right now. One entry per item: what the user
sees, why it happens, and where it lives. Add at the top; newest first.

Everything from the owner's 2026-11-25 list is shipped except the one item nobody
could specify, plus the follow-ups that need something only he can hand over.

Shipped 2026-12-04, on five chained branches off `main`: one board on one display
(`feat/board-single-display`), board images surviving the quit
(`feat/board-image-persistence`), the capture card's corner, display and follow
(`feat/capture-card-placement`), the editor's marquee and group move
(`feat/editor-multi-selection`), and Settings IA v2 (`feat/settings-ia-v2`).

## Scrolling pans the board — saved, not started

- **What the owner sees**: scrolling on the board with a mouse wheel or the trackpad does
  nothing; only ⌘ + scroll does something (it zooms). His words: *"En la pizarra cuando se hace
  scroll con el mouse o con el trackpad debe hacer un movimiento vertical de moverse hacia arriba
  o hacia abajo en la pizarra y cuando se hace ese scroll pero con el shift apretado debe hacer un
  movimiento horizontal algo que actualmente no hace"*.
- **What that means concretely**: a plain scroll pans the board up and down; ⇧ + scroll pans it
  left and right; ⌘ + scroll keeps zooming as today. The pan moves the board's own transform (the
  dot grid and content move together, as they do with zoom).
- **Why it does not happen today**: `WhiteboardView.scrollWheel` (`Sources/Stare/WhiteboardView.swift:1444`)
  handles only ⌘ + scroll and passes every other scroll down the responder chain untouched
  (`super.scrollWheel`, `:1449`), so nothing pans.
- **Open details**: a trackpad sends horizontal deltas on its own (two-finger sideways swipe);
  whether those also pan sideways without ⇧ is not settled. The pan should follow the system's
  natural-scrolling direction, as the zoom already keeps deltas raw. A mouse wheel with ⇧ often
  arrives already turned into a horizontal delta by macOS, so the ⇧ handling must not swap the
  axis twice.
- **Reported**: 2026-12-04.

## Sliders step in ticks — saved, not started

- **What the owner sees**: every slider glides freely, so a drag lands on any value in between
  and nothing tells the hand where the stops are. His words: *"Los sliders deben de tener estos
  puntitos y hacer saltos puntuales, ya sea cada una unidad, cada 2 unidades o en dependencia de
  lo que sea necesario. Esto permite que el usuario tenga una interacción más fluida y que no se
  quede el slider abierto, sino que vaya haciendo estos pequeños saltos y el usuario pueda sentir
  que se está modificando exactamente a un valor a 2 valores."* His reference: a dark slider with
  a row of small tick dots under the track and the value ("6 px") at the right.
- **What that means concretely**: each slider gets a step that fits its range (1 px, 2 px, or
  whatever the setting needs), snaps to it while dragging, and draws a dot per stop under the
  track. The step per slider is a decision to make per setting, not one global number.
- **Why it is not done**: today every `Slider(value:in:)` is continuous, with no `step:`
  (`SettingsView.swift:2196-2292` pointer, `:3459-3472` `pxSlider`/`strengthSlider` in Backdrop,
  `SettingsHistoryPane.swift:210`, `EditorBackgroundPanel.swift:519`). SwiftUI's stepped slider
  on macOS draws its own tick marks, which may not match the reference's dots, so this likely
  needs one shared slider view.
- **Reported**: 2026-12-04.

## The board's dot grid becomes a choice — saved, not started

- **What the owner sees**: the board always draws its dot grid. His words: *"En la configuración
  de la pizarra, además de la opción de si se desea mostrar el bote o no, también debe haber una
  opción para si se quiere o no mostrar estos puntitos en la pizarra o una pizarra con un color
  totalmente blanco. Por defecto es con puntitos."* (Read as "borde": the Board card's only
  toggle today is "Show border".)
- **What that means concretely**: a second toggle in the Board card, next to "Show border", for
  the dot grid; on by default; off leaves the page a plain solid colour.
- **Where**: `Sources/Stare/SettingsView.swift` (`WhiteboardPane.boardCard`, `:3751`), the
  whiteboard preference beside `showsBorder`, and `Sources/Stare/WhiteboardView.swift:266`
  (`drawDotGrid`).
- **Reported**: 2026-12-04.

## The Backdrop card needs its own refinement pass — saved, not started

- **What the owner sees**: the Backdrop pane (T4 of the settings work) is a first shape, not
  the finished one. His words: *"el backdrop necesita refinarse sobre todo la card background
  y cada uno de los elementos ahi dentro. tambien el preview ocupa mucho espacio y tiene
  espacio desaprovechado a la derecha. no hay forma de configurar presets desde ahi."* And the
  geometry rule: *"la preview debe tener un aspect ratio con un height y un width que al
  cambiar el padding el inset debe bajar el tamano de la captura no agregar tamano del bg
  para mantener una homogeneidad y que no se vean saltos raros."*
- **What that means concretely**: (1) the Background card and every control inside it get a
  design pass of their own — spacing, grouping, the swatch grid's proportions; (2) the
  preview stops reserving a wide empty column at its right; (3) presets become manageable
  FROM the pane (today a preset can be applied and removed but not authored); (4) the preview
  holds a fixed aspect with a fixed height and width, so raising padding or inset SHRINKS the
  capture inside it instead of growing the composed background — no size jumps between edits.
- **Why it is not a quick fix**: (4) changes the layout model, not a control. Today the canvas
  is the capture plus a uniform margin and the capture is always centred
  (`CaptureBackdrop.swift:180-200`, whose header says "no ratios"), so a fixed preview aspect
  means deciding what the saved file's own geometry becomes when the aspect does not match the
  capture — the same question CleanShot's ratio list answers, and the same one the parity
  backlog entry already carries as "Ratio and alignment".
- **Where**: `Sources/Stare/SettingsView.swift` (`BackdropPane`), `Sources/StareCore/CaptureBackdrop.swift`,
  `Sources/StareCore/CaptureBackdropBackground.swift`, `EditorBackgroundPanel.swift` (the swatch idiom).
- **Reported**: 2026-12-04, owner's first hands-on pass on build 19.

## CleanShot parity, measured — the gaps the owner chose to close

- **How this was measured** (2026-12-02): the references *can* be fetched — the direct
  paths `https://cleanshot.com/img/home/annotate/{crop,redact,spotlight}.png` serve real
  760×760 PNGs (the `_ipx/f_avif` ones do not decode), and the videos
  `https://cleanshot.com/video/screenshots/{crop,bgtool,redact}.mp4` and
  `https://cleanshot.com/video/home/quickaccess.mp4` download with `curl`; `ffmpeg -vf fps=2`
  turns them into frames. Each feature was compared frame by frame against Stare's code
  (not the running app); dim strengths on CleanShot's side are estimates.
- **Decided (2026-12-02)**: the owner picked these items to implement, not now. Every other
  difference found was deliberately left as Stare has it. Each group is its own feature.
- **Pixelate** (`Sources/StareCore/PixelateEffect.swift`, `MarkRenderer.swift`, `Stroke.swift`):
  1. Block size: today `blockSize(for:)` is half the box's shorter side, floored at 8 px
     (`PixelateEffect.swift:41-44`), so any box has at most 2 rows and a big box becomes a 2×2
     mosaic. CleanShot's block does not depend on the box: about one text cap height, ~3 rows
     per text line (a 528×72 px box in `redact.png` is a 22×3 lattice of ~24 px blocks).
  2. Block colour: today the mean of a half-block window at a seeded random spot
     (`PixelateEffect.swift:117-135`); CleanShot reads as the whole-cell mean, with softer
     in-between tones.
  3. Modes: CleanShot's menu offers Pixelate, Blur (secure), Blur (smooth) and Black Out;
     Stare has `.blur` and `.randomizedPixelate` (`Stroke.swift:28-34`). Add Black Out and
     the secure/smooth blur split.
- **Spotlight** (`Sources/StareCore/MarkRenderer.swift:33`): the dim is black at 0.55;
  CleanShot's `spotlight.png` is a light wash, about 0.2 (estimated).
- **Crop** (`Sources/Stare/CaptureEditor.swift`, `EditorState.swift`):
  1. Start with the whole image selected, the frame on the image bounds. Today nothing is
     drawn until a marquee is dragged (`drawCropOverlay` returns early, `:2696`).
  2. White frame with a thin continuous border, capsule edge handles and an always-visible
     rule-of-thirds grid, instead of the accent-blue frame with no grid (`:1340-1376`,
     `:2695-2718`).
  3. Visible Cancel / Crop buttons and a live "Image size: W×H px" readout; today ↵ and esc
     only, with the "Hit ↵ to crop" pill (`:2726-2760`).
  4. A crop-mode toolbar: aspect presets ("Freeform ▾"), W × H fields with a swap, rotate and
     flip, "Snap to edges" (hold ⌘), "Revert to Original". This contradicts S3 of
     `odd/tasks/editor-chrome.md` ("the crop keeps its one mode"), so that spec changes first.
- **Capture card** (`Sources/Stare/CaptureCard.swift`): after a successful drag-out drop the
  card closes, as CleanShot's does. Today there is no `draggingSession(_:endedAt:operation:)`,
  so the card stays (`:715-720`).
- **Background tool** (`Sources/StareCore/CaptureBackdropBackground.swift`,
  `Sources/Stare/EditorBackgroundPanel.swift`):
  1. Gradients: rich multi-colour ones instead of the 20 two-stop linear gradients
     (`CaptureBackdropBackground.swift:170-190`).
  2. Blurred: three real blurred backgrounds instead of the blurred capture plus plain white
     and grey (`:219-223`); overlaps B5 in `odd/tasks/backdrop-round-two.md`.
  3. Plain colour: a custom colour picker and a transparent swatch.
  4. Ratio and alignment: a "Ratio" dropdown ("Auto" plus fixed aspect ratios such as 16:9
     or 1:1) that sets the canvas's shape, and a 3×3 alignment grid that places the capture
     inside a canvas larger than it needs. Today the canvas is always the capture plus a
     uniform margin and the capture is always centred (`Sources/StareCore/CaptureBackdrop.swift:180-200`;
     its header says "no ratios"), so this changes the layout model, not just the panel.
     The ratio list beyond "Auto" and what an alignment click does were not visible in the
     reference.
- **Reported**: 2026-11-25 (unmeasured); measured and narrowed 2026-12-02.

## The landing demo mirrors the card and the bar

- **What the user sees**: the marketing demo under `landing/` draws its own copy of
  the capture card and the bar. The card grew a 26 pt action strip and the bar's
  inks now fold, so the demo's mirror of both is out of date.
- **Why it is not in this list as a task**: `landing/` is owned by another session
  in this same working tree, and edits there from here would collide.
- **Where**: `landing/src/demo/card.ts` and the bar/demo sources beside it.
- **Reported**: 2026-11-25, by the worker that changed the card.

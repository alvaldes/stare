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

Shipped in the working tree after that round, the owner's first pass on the
board's own controls: plain scrolling pans the board — a wheel notch or a
two-finger swipe moves the page up and down, a sideways swipe moves it side to
side without a modifier, ⇧ + a wheel notch pans horizontally, and ⌘ + scroll
keeps zooming, with a plain scroll's flick coasting and a zoom flick's tail
never panning (`BoardScrollPan` in StareCore, which uses AppKit's raw
content-directed deltas exactly as the zoom does). The dot grid became a
choice in the Board card, on by default; off leaves the page one plain colour.

Shipped after that, the owner's slider request: every slider steps in ticks.
`SliderSteps` in StareCore holds each setting's step beside its range and
decides where the dots go — a dot per stop when 20 or fewer fit, otherwise a
dot every few stops with both ends marked (the owner chose fine steps with
sparse dots over coarse steps with a dot per stop). `SteppedSlider` is the one
view all sixteen sliders draw; it snaps in its binding, so a stored value
between two stops stays until the hand moves it.

## The first release is 1.0.0, on a clean slate of tags — before 15 December 2026

- **What the user sees**: the first public release (Tuesday 15 December 2026, 9:00 PST,
  `site.releaseAt`) should read as Stare 1.0.0, with no earlier versions on GitHub's
  releases page or in the tag list.
- **Why**: the owner's call (2026-12-07): the earlier tags (`v0.3.0`, `v0.4.0` and whatever
  else is on `origin`; local-only `archive/` and `backup/` refs too) were milestones of
  development, not releases anyone should install. The landing's launched preview already
  stands in a 1.0.0 download (`PREVIEW_DOWNLOAD` in `landing/src/launch.ts`).
- **Where**: the version in the app (Info.plist / build settings and `CHANGELOG.md`'s top
  heading), `Scripts/release.sh` (cuts the tag, the DMG and the cask), the Homebrew cask in
  `alvaldes/homebrew-tap` (`Casks/stare.rb`: its version must not point at a release that is
  deleted), and the GitHub releases and tags on `origin`. Deleting remote tags and releases
  cannot be undone: list them, confirm with the owner, then delete before cutting 1.0.0.

## SEO review before the release — shipped

- **Shipped 2026-12-07** (`feat/landing-seo`): canonical link on the home page only (the 404
  keeps `noindex` and names none); `og:site_name`, `twitter:title` and
  `twitter:description`; JSON-LD `SoftwareApplication` (macOS 26, `DesignApplication`, price
  0, download = latest release); `robots.txt` and a one-URL `sitemap.xml`, prerendered from
  `src/seo.ts`; `apple-touch-icon.png` rendered at build from the favicon, squared off so iOS
  rounds it. Headings run h1 → h2 → h3 in order; the two images with `alt=""` sit next to
  their own text. Core Web Vitals, built page on localhost: desktop LCP 0.75 s, CLS 0.003;
  throttled mobile LCP 1.2 s, CLS 0. Nothing to fix there.
- **Domain**: the release keeps `stare.alvaldes.workers.dev` (owner's call, 2026-12-07).
  Every absolute URL (canonical, og, JSON-LD, sitemap) comes from `site.url`, so a later
  move is one line.
- **What the user sees**: someone searching for a macOS screen-annotation app should find the
  landing, and a shared link should preview well everywhere.
- **Why**: owner's request (2026-12-07). The landing has a title, a description and an
  og:image (with the release date since `c3df739`), but nobody has reviewed the rest.
- **Where**: `landing/src/renderer.tsx` (head tags), `landing/src/site.ts` (`url`, the
  `workers.dev` address: decide whether a custom domain comes first, since canonical URLs
  and backlinks follow it), `landing/public/` (robots.txt, sitemap.xml, favicons and
  apple-touch-icon), structured data (JSON-LD `SoftwareApplication`: name, OS, price 0,
  download URL), heading order and alt text, Core Web Vitals (fonts, the hero scene,
  layout shift when the countdown hides), and the 404 page staying `noindex`.

## The editor's background panel no longer fits where it opens — shipped (background-tool S6, two columns)

- **What the user sees** (owner, build 31): the background panel's content no longer fits in the
  popover that opens from the editor's bar; options are needed.
- **Why**: build 31 (`feat/background-tool`) added the Blur row (two segmented pickers) under the
  categories, on top of the presets row, None, the categories' scroll (capped at 320 pt), the
  Layout row, seven dials and the note — one tall fixed column in a popover.
- **Where**: `Sources/Stare/EditorBackgroundPanel.swift` (`EditorBackgroundControl.body`, the
  `.frame(maxHeight: 320)` scroll), `BackgroundPanelPopover` in `Sources/Stare/CaptureEditor.swift`.
- **Reported**: 2026-12-06.

## The shadow looks poor — study CleanShot's — shipped (fresh soft drop shadow, wider dials)

- **What the user sees** (owner, 2026-12-06): "mejorar shadow porque es una porqueria lo que hay
  ahora, revisa cleanshot a ver si ellos te pueden ayudar".
- **Today**: one black halo at alpha 0.4 × Strength, thrown by Angle and Distance and blurred by
  Diffusion (`CaptureBackdrop.drawShadow`, `shadowAlpha`, `Sources/StareCore/CaptureBackdrop.swift`).
- **To do first**: measure CleanShot's backdrop shadow from its reference media (the `bgtool.mp4`
  frames, see "How this was measured" below) before proposing a model.
- **Measured** (2026-12-06): CleanShot has one Shadow slider. At 46, below an 820 px card, the edge
  darkens ~53 % and fades over ~200 px; beside it only ~20 %, so it is thrown down. A CoreGraphics fit:
  blur ≈ 170, offset ≈ 80 down, alpha ≈ 0.6.
- **Owner's choice**: "A" — keep the four dials; a fresh style starts on distance 40 / diffusion 100
  (`defaultShadowDistance/Diffusion`), and the dials reach 120 / 200. A blob without the dials still
  decodes to 6 / 12, and a saved look keeps its own numbers.
- **Build 37 feedback** (owner): "los elementos como la distancia la difucion y el angulo no solo cambian
  el shadow sino que reducen el tamanno de la captura en el editor y eso no debe pasar"; "parece que hay 2
  tipos uno que es como un cuadrado del tamanno de la captura y otro que es solo el borde"; and a
  checkerboard instead of white for transparency. Owner's choice: "que necesite padding también en None,
  con los cuadritos".
- **Shipped**: the shadow reserves no canvas margin (the frame is the padding's; the shadow clips at its
  edge; a shadow alone composes nothing). One halo: the L15 spread/attached-halo path is gone; the clear
  no longer runs under the shadow (it erased a ring next to the capture); the silhouette is swept along
  the offset so a long throw stays attached without growing sideways. The editor draws a checkerboard
  under the picture. Saved looks with a shadow now export without the old reserve (smaller frame).
- **Reported**: 2026-12-06.

## The editor's presets can't be renamed or deleted — shipped (background-tool S7.7)

- **What the user sees** (owner, 2026-12-06): "elimnar y renombrar presets". The editor's panel
  has only `Presets…` (apply) and `+` (save); Settings → Backdrop already has Rename… and Remove.
- **Where**: `presetsRow` in `Sources/Stare/EditorBackgroundPanel.swift`; the Settings pane's
  rename/remove in `Sources/Stare/SettingsView.swift` (`BackdropPane`) to reuse.
- **Reported**: 2026-12-06.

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
- **Pixelate — shipped (redaction-spotlight-parity, build 43)** (`Sources/StareCore/PixelateEffect.swift`, `MarkRenderer.swift`, `Stroke.swift`):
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
- **Spotlight — shipped (redaction-spotlight-parity, build 43; dim 0.22)** (`Sources/StareCore/MarkRenderer.swift:33`): the dim is black at 0.55;
  CleanShot's `spotlight.png` is a light wash, about 0.2 (estimated).
- **Crop — shipped (crop-redesign, builds 41-42)** (`Sources/Stare/CaptureEditor.swift`, `EditorState.swift`):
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
- **Capture card — shipped** (owner, 2026-12-06: "solo si no esta lock"; a locked card stays): after a successful drag-out drop the
  card closes, as CleanShot's does. Today there is no `draggingSession(_:endedAt:operation:)`,
  so the card stays (`:715-720`).
- **Background tool** (`Sources/StareCore/CaptureBackdropBackground.swift`,
  `Sources/Stare/EditorBackgroundPanel.swift`):
  1. **Shipped (background-tool S5)** — Gradients: rich multi-colour ones instead of the 20 two-stop linear gradients
     (`CaptureBackdropBackground.swift:170-190`).
  2. **Shipped (background-tool S1-S3, as a Style/Amount blur over the capture or a wallpaper)** — Blurred: three real blurred backgrounds instead of the blurred capture plus plain white
     and grey (`:219-223`); overlaps B5 in `odd/tasks/backdrop-round-two.md`.
  3. **Shipped (background-tool S4; transparency is None plus the editor's checkerboard)** — Plain colour: a custom colour picker and a transparent swatch.
  4. **Shipped (backdrop-ratio)** — Ratio and alignment: a "Ratio" dropdown ("Auto" plus fixed aspect ratios such as 16:9
     or 1:1) that sets the canvas's shape, and a 3×3 alignment grid that places the capture
     inside a canvas larger than it needs. Today the canvas is always the capture plus a
     uniform margin and the capture is always centred (`Sources/StareCore/CaptureBackdrop.swift:180-200`;
     its header says "no ratios"), so this changes the layout model, not just the panel.
     The ratio list beyond "Auto" and what an alignment click does were not visible in the
     reference.
- **Reported**: 2026-11-25 (unmeasured); measured and narrowed 2026-12-02.

## The landing demo mirrors the card and the bar — shipped (landing-card-mirror)

- **Shipped 2026-12-07**: by then the card had moved on from the 26 pt strip to the hover
  card (fixed 190×126, close / Pin to screen / lock / secondary in the corners, the
  Save-Copy-Show in Finder pill, the hint line, the draining countdown border); the demo
  draws that now (`landing/src/client/captureCard.tsx`, `landing/src/demo/card.ts`). The
  bar needed nothing: the inks fold only on a vertical bar (`InkGrid`, 2×4), and the demo's
  horizontal ink row already matches the app's.

- **What the user sees**: the marketing demo under `landing/` draws its own copy of
  the capture card and the bar. The card grew a 26 pt action strip and the bar's
  inks now fold, so the demo's mirror of both is out of date.
- **Why it is not in this list as a task**: `landing/` is owned by another session
  in this same working tree, and edits there from here would collide.
- **Where**: `landing/src/demo/card.ts` and the bar/demo sources beside it.
- **Reported**: 2026-11-25, by the worker that changed the card.

## The crop cuts a different region than the one marked — fixed

- **What the user sees** (owner, 2026-12-06): "revisa que hace bien el crop porque en los ultimos
  build no recorta bien recorta otra cosa y no lo que esta marcado".
- **Cause**: the saved bytes were right; the canvas was wrong. `draw` flipped the whole context
  about the display's centre, which places a bitmap right only when it is centred on the display:
  after a crop the full bitmap is offset, so the canvas showed the vertically mirrored band. With a
  background on, the live ground also wrapped the whole capture with the whole capture's margins,
  so picture pixels showed where the padding goes. The live blur sampled the ground without its
  margins.
- **Fix**: each bitmap is drawn upright about its own rect; the ground wraps the applied crop (as the
  save does); the live blur reads the ground at its real origin. `EditorCropDisplayTests`.
- **Reported**: 2026-12-06.

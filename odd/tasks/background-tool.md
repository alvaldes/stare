# Background tool: blur as style + amount, the capture as a wallpaper, custom colour, richer gradients

Objective: the backdrop's background separates WHERE it comes from (gradient, wallpaper — the capture
itself first —, plain colour) from HOW MUCH it is blurred (style + amount), and closes the backlog's
Background tool items 1-3. Branch `feat/background-tool` · strategy `ask-on-risk` · runner
`Scripts/tests/serial-test.sh --headless` (on-screen classes by `--filter`).

## Specs

- **S1** The owner's words (L1): *"tener por defecto la misma imagen como wallpaper por defecto mas none
  para quitar el wallpaper. asi la seccion de blur lo que hace es definir el tipo de blur que se aplique
  mas el non blur y con esto se puede ir el switch de blur."* The Wallpapers category's first sample is
  the capture itself; the person's own files follow. The Blurred category and the "Blur background"
  switch are gone. *Assumption*: the "none para quitar el wallpaper" is the panel's existing `None`
  (no background at all) — one None, not a second one inside the category.
- **S2** Blur is two choices (L3, L4): *"si estilo e intensidad"* — Style `Box` (today's reduce-and-fill
  blur) · `Smooth` (gaussian); Amount `None` · `Light` · `Medium` · `Strong`. It applies to an image
  source (the capture, a wallpaper). *Assumption* (proposed in L2, not objected): with a gradient, a
  plain colour or None the blur controls stay visible but disabled — a blur of those changes nothing.
- **S3** What was saved keeps its look, byte for byte: a stored `blurred:N` reads as the capture + Box
  at N's amount (Light/Medium/Strong = factors 12/24/48); the old switch on over a wallpaper reads as
  Box Strong (its factor 48); the switch on over anything else reads as no blur (it changed nothing).
  Presets, the stored default and the editor all follow.
- **S4** Plain colour gets a custom colour picker (backlog item 3). *Note*: the backlog's "transparent
  swatch" already exists — `None` with padding leaves a transparent margin in PNG.
- **S5** Gradients: rich multi-colour ones instead of the 20 two-stop linear ones (backlog item 1).
  Open: replace the 20 or add beside them — to ask the owner when this task starts.

## Tasks

| ID | Specs | What | Route | Status | Commit |
|----|-------|------|-------|--------|--------|
| T1 | S1-S3 | StareCore: `CaptureBackdropBlur` (style + amount), `.capture` source, legacy migration, smooth paint | inline | done | 41d973b |
| T2 | S1-S2 | Editor panel + EditorState + Settings pane: capture tile first, blur Style/Amount, switch and Blurred row gone | inline | done | 41d973b |
| T3 | S4 | Custom plain colour: token, paint, picker in both panels | inline | done | (this commit) |
| T4 | S5 | Rich gradients | inline | blocked on the owner's choice | |

Route evidence: one dependent chain on one model, no writer reason; inline.

## Log

- **L1** (2026-12-06) Owner: "background tool y en cuanto al blur un detalle es el wallpaper se puede hacer
  blur entonces estaria bien por ejemplo tener por defecto la misma imagen como wallpaper por defecto mas
  none para quitar el wallpaper. asi la seccion de blur lo que hace es definir el tipo de blur que se
  aplique mas el non blur y con esto se puede ir el switch de blur. creo que asi quedaria mas completo,
  que crees?"
- **L2** (2026-12-06) Analysis: today `.blurred` is a SOURCE (the capture at factors 12/24/48) and
  `backgroundBlur` an EFFECT (wallpaper only, factor 48; a no-op on gradient/colour) — two axes in one.
  Proposed: source × blur, blur disabled for gradient/colour. Asked whether "tipos" meant amounts or
  styles.
- **L3** (2026-12-06) Owner: "ambas, se puede?" — answered: CleanShot's secure/smooth belongs to its
  redact tool (backlog Pixelate item); for a backdrop the style is a look (Box vs Smooth).
- **L4** (2026-12-06) Owner: "si estilo e intensidad"
- **L5** (2026-12-06) T1+T2: RED was the compile failure of `CaptureBackdropBlurTests` (no `blur`,
  `.capture`, `takesBlur`, `backdropBlur`), then GREEN. The retired `.blurred` kind stays decodable;
  `clamped` and both decoders migrate it, so an in-memory Blurred style composes the same bytes as its
  migrated form (pinned). Smooth = reduce by factor/4 then CIGaussianBlur radius 3 (`BlurEffect.crop`).
  Old blur-switch tests rewritten to the new model. Headless: StareTests 587/0, StareCoreTests 1203/0;
  on-screen backdrop/panel/settings classes 84/0. Risk: item 1 (persisted preference/preset format).
- **L6** (2026-12-06) RDD on 41d973b: assess high (item 1 escalated), owner chose "Saltar esta vez" —
  declined for that candidate; an independent verifier runs for item 1. T3: custom colour stored as
  `colour:#RRGGBB` in the plain colour's `path` (library tokens unchanged; a malformed hex reads None;
  an older build reads it as library colour 1). A rainbow tile after the twenty opens the system colour
  panel (`BackdropColourPanel`). Fixed with it: the editor's colour grid compared kind+index only, so a
  custom colour would have ringed library colour 1. RED: compile failure of
  `CaptureBackdropCustomColourTests`; GREEN. Headless 590/0 + 1209/0; panel classes 52/0.

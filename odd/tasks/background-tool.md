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
- **S5** Gradients: rich multi-colour ones (backlog item 1). The owner (L9): *"van al lado"* — the
  fifteen proposed (Sunset, Aurora, Ocean, Peach, Lavender, Forest, Candy, Midnight, Citrus, Mint,
  Ember, Glacier, Dusk, Lagoon, Graphite) go after the twenty two-stop ones, so a stored `gradient:N`
  keeps its look.
- **S6** The editor's background panel fits its popover (owner, L8: "el contenido de bg en el editro ya
  no vabe el lo que se abre ver opciones"; L10: "1" — two columns): presets, None, categories and Blur
  on the left; Layout, the dials and the note on the right, like Settings' Background and Frame cards.
- **S7** The panel's redesign, the owner's words on build 33 (L11), each one a rule:
  1. *"hay un foco inicial en presets que no debe estar (cuadro azul)"* — opening the panel focuses nothing.
  2. *"la columna de la derecha necesita redeisenno y optimizacion de espacios"* — the dials pair up two
     per row under short section headers (Frame, Shadow, Blur) instead of half-empty rows.
  3. *"el blur puede moverse a la col de la derecha y asi que mas espacio en la col izquierda para el
     resto de bg"*.
  4. *"se puede incrementar un poco mas la altura asi hay que hacer menos scool"* — the left column's
     scroll grows (320 → 440 pt).
  5. *"una opcion es poner los 2 tipos de gradientes en 2 secciones separadas para facilitar su
     seleccion"* — *Assumption*: the fifteen are "Gradients", the twenty "Classic gradients".
  6. *"mostrar abierto los gradientes nuevos en su nueva seccion como los primeros elementos y el resto de
     bg colapsados para que todos se muestren cuando se abra el poopup"* — the new section first and
     open; Classic gradients, Wallpapers and Plain color start folded to their first row.
  7. *"tener en cuenta en el nuevo disenno que los preset se van a eliminar y remobrar"* — the Presets
     menu gains Rename… and Delete, saved through the same seam as `+` (closes that backlog entry).
- **S8** Presets, the owner's words on build 34 (L13): *"los preset en el desplegable es para seleccionar y
  debe mostrar cual es el que esta selecionado. ademas del icono afuerea de '+' debe de mostarse ahi mismo el
  de delete y el de rename para no tener que entrar al desplegable. asi se quita esos botones del desplegable
  y solo queda el seleccionar. Ademas al crear uno nuevo debe de salir algo que permita ponerle nombre o que
  use el defecto preset+# y un btn crear o cancelar. Con esto revisa que estos cambios tambien se hayan
  aplicado a settigns/bg"*. The selected preset is the one the current look matches (every dial, the
  retired auto-balance ignored); rename and delete act on it and are disabled when none matches.
- **S9** Build 35 fixes, the owner's words (L15): *"el cursor sobre el popup del bg debe ser el normal no el
  del tool"*; *"cuando hago cualquier movimiento sobre los slider se modifica el selector del blur y hace
  que no se vea strong, eso no se deberia mover corrige"*; *"en la col 2 seccion frame quedaria mejor esta
  organizacion: fila 1: padding todo el ancho, fila 2: inset y corners, fila 3: ratio y align"*.

## Tasks

| ID | Specs | What | Route | Status | Commit |
|----|-------|------|-------|--------|--------|
| T1 | S1-S3 | StareCore: `CaptureBackdropBlur` (style + amount), `.capture` source, legacy migration, smooth paint | inline | done | 41d973b |
| T2 | S1-S2 | Editor panel + EditorState + Settings pane: capture tile first, blur Style/Amount, switch and Blurred row gone | inline | done | 41d973b |
| T3 | S4 | Custom plain colour: token, paint, picker in both panels | inline | done | 244e7c1 |
| T4 | S5 | Rich gradients: 15 after the 20 | inline | done | 3ee3b55 |
| T5 | S6 | Editor background panel in two columns | inline | done | cfba706 |
| T6 | S7 | Panel redesign: no initial focus, paired dials + Blur on the right, taller scroll, two gradient sections, folds, preset rename/delete | inline | done | 2c4cb8f |
| T7 | S8 | Shared `BackdropPresetsBar` in the editor and Settings → Backdrop: select-only dropdown with the selection, `+`/rename/delete icons, name prompt | inline | done | 4c93e39 |
| T8 | S9 | Arrow over the open background panel; blur amounts fit their column (small, else mini); Frame rows Padding / Inset+Corners / Ratio+Align | inline | done | (this commit) |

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
- **L7** (2026-12-06) Independent verifier on 41d973b: S1, S2, S3 pass; no blockers. Baseline-encoded
  blobs (preference, style, presets; blurred:0-2, blurred:7, switch over wallpaper/gradient/colour/none)
  composed 60/60 identical RGBA and PNG under HEAD. Advisories accepted: a degenerate style (None + switch,
  no margin) now composes nothing instead of an identical canvas, so a JPEG save skips the flatten; an
  unreadable new blur beside the old switch reads as Box Strong; a failed downscale paints no wallpaper.
  Build 31 (ee44368) carries T1-T3.
- **L8** (2026-12-06) Owner on build 31 asked "cuales son los nuevos?"; a rendered proposal of 15
  diagonal-plus-blobs gradients was shown. Also added to odd/backlog.md: editor presets rename/delete,
  the shadow (study CleanShot's), and the editor's background panel no longer fitting its popover
  (caused by this branch's Blur row).
- **L9** (2026-12-06) Owner: "van al lado". T4: `Fill.Kind.mesh(start:end:blobs:)`,
  `classicGradients` (the 20, untouched) + `meshGradients` (15) = `gradients`; the swatch draws the same
  paint in SwiftUI. RED: compile failure of `CaptureBackdropMeshGradientTests`; one assertion was wrong
  about the sample's own colours (yellow carries more blue than the magenta) and was corrected. Headless
  590/0 + 1213/0 (with the fix); panel classes 63/0.
- **L10** (2026-12-06) Options offered: two columns (recommended), Background/Frame tabs, one scroll.
  Owner: "1". T5: RED — the one-column panel measured 236 × 872 pt; GREEN — two 208 pt columns,
  464 pt wide, height ≤ 560 pt (pinned in `BackgroundPanelTests`). Headless 591/0 + 1213/0; on-screen
  EditorReduceMotionTests, CaptureEditorBackdropTests, EditorWindowBackgroundTests 47/0.
- **L11** (2026-12-06) Owner on build 33, with a screenshot: "de esta imagen podemos sacar varias cosas:
  - hay un foco inicial en presets que no debe estar (cuadro azul) - la columna de la derecha necesita
  redeisenno y optimizacion de espacios - el blur puede moverse a la col de la derecha y asi que mas
  espacio en la col izquierda para el resto de bg - se puede incrementar un poco mas la altura asi hay
  que hacer menos scool - una opcion es poner los 2 tipos de gradientes en 2 secciones separadas para
  facilitar su seleccion - mostrar abierto los gradientes nuevos en su nueva seccion como los primeros
  elementos y el resto de bg colapsados para que todos se muestren cuando se abra el poopup - tener en
  cuenta en el nuevo disenno que los preset se van a eliminar y remobrar"
- **L12** (2026-12-06) T6: sections are spec values (`EditorBackgroundPanelSpec.sections`, `initiallyFolded`,
  `shownIndices`, `rightColumnSections`); found and fixed with it: a folded category drew nothing at all,
  though its comment promised its first row. Right column: Frame (Padding|Inset, Corners|Ratio, Align),
  Shadow (Shadow|Diffusion, Angle|Distance), Blur. Presets menu: apply, then Rename ▸ and Delete ▸, both
  through `backdropPersist`. Focus: the popover releases its first responder after `show` (RED observed by
  removing the release: the Reduce Motion pop test failed on the focus line). Headless 595/0 + 1213/0;
  on-screen editor classes 53/0.
- **L13** (2026-12-06) Owner: "todo funciona pero una mejora: 7. los preset en el desplegable es para
  seleccionar y debe mostrar cual es el que esta selecionado. ademas del icono afuerea de '+' debe de
  mostarse ahi mismo el de delete y el de rename para no tener que entrar al desplegable. asi se quita esos
  botones del desplegable y solo queda el seleccionar. Ademas al crear uno nuevo debe de salir algo que
  permita ponerle nombre o que use el defecto preset+# y un btn crear o cancelar. Con esto revisa que estos
  cambios tambien se hayan aplicado a settigns/bg"
- **L14** (2026-12-06) T7: StareCore `CaptureBackdropPreset.defaultName/resolvedName/matches` and
  `[CaptureBackdropPreset].selectedIndex(for:)`; one SwiftUI `BackdropPresetsBar` drawn by both surfaces
  (Settings' chips and their context menu are gone). RED: compile failure of the new selection/naming
  tests; GREEN. Headless 597/0 + 1217/0; on-screen editor + Settings backdrop classes 66/0.
- **L15** (2026-12-06) Owner on build 35, with a screenshot: "issues: - el cursor sobre el popup del bg debe
  ser el normal no el del tool - cuando hago cualquier movimiento sobre los slider se modifica el selector
  del blur y hace que no se vea strong, eso no se deberia mover corrige - en la col 2 seccion frame quedaria
  mejor esta organizacion: fila 1: padding todo el ancho fila 2: inset y corners fila 3: ratio y align".
  T8: the canvas answers the arrow where the open panel covers the point (`isCovered`), and its
  cursorUpdate/mouseEntered/mouseMoved go through that answer. The blur's four amounts overflowed the
  208 pt column, so the segmented control resized as the column relaid out; it now takes the small size
  when it fits, else mini, pinned to the column's leading edge. RED: the new pointer test returned the
  tool cursor over the panel; GREEN. Headless 597/0 + 1217/0; on-screen editor, cursor and Settings
  backdrop classes 78/0.

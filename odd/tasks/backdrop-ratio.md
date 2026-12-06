# Backdrop ratio and the Backdrop pane's refinement pass

Objective: the backdrop canvas keeps a chosen ratio (Auto = the capture's own shape), so padding and
inset never change the frame's shape; the Settings pane gets a fixed preview, presets it can author,
and a refined Background card. Branch `feat/backdrop-ratio` · strategy `ask-on-risk` · runner
`Scripts/tests/serial-test.sh --headless` (on-screen classes by `--filter`).

## Specs

- **S1** Geometry rule, the owner's words (L2): *"la preview debe tener un aspect ratio con un height
  y un width que al cambiar el padding el inset debe bajar el tamano de la captura no agregar tamano
  del bg para mantener una homogeneidad y que no se vean saltos raros."* Decided (L4): *"si, al modelo
  del archivo con ratio"* — the rule lives in the saved file's model, not only in the preview.
  Concretely: the composed canvas keeps the style's ratio whatever the padding, inset or shadow; the
  capture keeps its pixels 1:1 in the file (it shrinks in what the preview shows, never in the file).
- **S2** Ratio choice on the style: `Auto` (the capture's own width:height) plus fixed ratios.
  *Assumption*: the fixed list is 1:1, 4:3, 3:2, 16:10, 16:9, 3:4, 9:16 (the reference did not show
  its list). Default `Auto`. Auto follows the capture's shape only between 1:3 and 3:1 (L6): past it
  the frame holds the limit and the alignment places the slack.
- **S3** Alignment, the adopted parity item (odd/backlog.md, Background tool item 4): *"a 3×3
  alignment grid that places the capture inside a canvas larger than it needs"*. It decides where the
  canvas's slack goes; the uniform margin (padding + shadow room + inset) is always kept on every
  side. Default centre.
- **S4** Ratio and alignment travel with the style everywhere it goes: the saved file, the editor's
  live canvas, the editor's copy/save, the Settings preview, presets, and the stored default. Blobs
  written before them decode as `Auto` + centre. *Assumption*: background `None` composes nothing,
  so no ratio applies to it.
- **S5** The preview, the owner's words (L2): *"el preview ocupa mucho espacio y tiene espacio
  desaprovechado a la derecha."* The Settings preview is a fixed box in the style's ratio (no size
  jumps between edits), and the stage's right side carries useful controls instead of an empty column.
- **S6** Presets, the owner's words (L2): *"no hay forma de configurar presets desde ahi."* The
  Settings pane can save the current look as a preset, rename one and delete one. *Assumption*:
  rename and delete are part of "configurar".
- **S7** Background card, the owner's words (L2): *"el backdrop necesita refinarse sobre todo la card
  background y cada uno de los elementos ahi dentro."* A design pass: the kind control readable (not
  `.mini`), swatch cells of a fixed size instead of flexible, the `None` state compact instead of an
  empty stretched card.
- **S8** The editor's background panel offers Ratio and the alignment grid too (same model, S4).

## Tasks

| ID | Specs | What | Route | Status | Commit |
|----|-------|------|-------|--------|--------|
| T1 | S1-S4 | StareCore: ratio + alignment on `CaptureBackdropStyle` and `CapturePreference` (lenient Codable), `layout(for:style:)` with per-side margins, `composed` follows; shared SwiftUI Ratio picker + alignment grid | delegated (context backstop) | done | (this commit) |
| T2 | S4, S8 | Editor: `EditorState` fields + sync, `CaptureEditor` uses left/right margins, panel gets Ratio + alignment | delegated (parallel, disjoint surfaces) | done | 8d18192 |
| T3 | S5-S7 | Settings Backdrop pane: fixed preview in ratio, right column (Ratio, alignment, presets save/rename/delete), Background card pass | delegated (parallel, disjoint surfaces) | done | ba89ec9 |

Route evidence: one feature, units depend on T1's model, so inline in order; no writer reason yet
(context backstop may delegate T2/T3 later, recorded here if so). T1 was delegated to one bounded
writer for the context backstop.

## Log

- **L1** (2026-12-05) Owner: "vamos con el pulido del backdrop, termina de hacer el analisis que yo
  empece y despues te confirmo para que implementes"
- **L2** (2026-12-04, from odd/backlog.md) Owner's words on build 19: "el backdrop necesita
  refinarse sobre todo la card background y cada uno de los elementos ahi dentro. tambien el preview
  ocupa mucho espacio y tiene espacio desaprovechado a la derecha. no hay forma de configurar presets
  desde ahi." / "la preview debe tener un aspect ratio con un height y un width que al cambiar el
  padding el inset debe bajar el tamano de la captura no agregar tamano del bg para mantener una
  homogeneidad y que no se vean saltos raros."
- **L3** (2026-12-05) Analysis: layout is `CaptureBackdrop.layout(for:style:)`
  (`CaptureBackdrop.swift:312-344`, canvas = capture + 2·(padding + shadow margin + inset), always
  centred; the backlog's `:180-200` was stale). Four callers compose through it (saved file
  `CaptureFile.swift:56`, editor canvas `CaptureEditor.swift:2204/2210`, editor copy/save `:4977`,
  Settings preview `SettingsView.swift:3595`). The empty right column is `presetChips`'
  `.frame(maxWidth: .infinity)` beside a 380 pt-capped image (S6 of settings-ia-v2 as written).
  Presets are authored only by the editor (`EditorState.saveBackdropPreset`). The pane has no
  controls for shadow angle/distance/diffusion or background blur, which presets do write — out of
  scope unless asked.
- **L4** (2026-12-05) Owner: "si, al modelo del archivo con ratio"
- **L5** (2026-12-05) T1 evidence: CaptureBackdropRatioTests RED (5 behavioural failures under the
  old geometry), then GREEN. Existing tests that pinned the old uniform frame on non-square captures
  were moved to square samples (Auto keeps a square square) or recomputed; two recorded byte pins in
  CaptureBackdropBackgroundTests were re-recorded from the new code (old digests kept in comments) —
  for non-square captures they no longer prove older-build bytes. Found: under Auto a 4000×20 strip
  with 128 px padding asked for a 55,200 px-wide canvas.
- **L6** (2026-12-05) Owner: "si, límite de 1:3 a 3:1" — Auto's shape is held inside 1:3...3:1
  (`CaptureBackdropRatio.autoAspectLimit`); four limit tests RED then GREEN. Headless: StareTests 573/0,
  StareCoreTests 1186/0; on-screen CaptureEditorBackdropTests, EditorWindowBackgroundTests,
  BackgroundPanelTests pass.
- **L7** (2026-12-06) T2 (8d18192): editor state, presets and panel Layout row; the parent added
  `backdropRatio`/`backdropAlignment` to the canvas's observer grid — without them an alignment pick
  was not a document change (RED in CaptureEditorBackdropTests, then GREEN). T3 (ba89ec9): fixed
  340×220 preview slot, 220 pt right column, Save current / Rename… / Remove, 28 pt swatch cells.
  Deviation on S7: the kind control uses `ViewThatFits` (regular → small → mini), so at the narrow
  two-column width on a 1x screen it is still mini. Full suite: StareTests 1257 with 1 failure,
  StareCoreTests 1186/0 — the failure (AreaCaptureGuidesViewTests, highlighter cursor) also fails on
  `main`, pre-existing, not this branch. RDD assess over main..HEAD: medium, under_budget.
- **L8** (2026-12-06) Owner on build 28: the Backdrop cards were locked — with "Save to file" off the
  pane disabled them (`isClipboard`), with no word why, though the stored look is also the editor's
  starting background. Owner: "siempre editable, con la nota ajustada". Both `.disabled(isClipboard)`
  removed; note now "Applies to saved files and to the background the editor starts with. A copy to
  the clipboard stays the plain capture." Same pass: the editor bar's close button closed an edited
  document without asking (it called `window.close()`); it now runs `requestClose()` (604495b).

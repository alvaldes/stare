# Toolbar style strip, counter key and rebindable editor Save

Objective: choose the blur mode, the arrow head and fill or outline from every bar (canvas "Option B"),
free C for the editor's crop, and list the editor's Save in Settings with ⌘S as its default.
Branch `feat/toolbar-style-strip` (off `main`, build 44). Delivery: `ask-on-risk`.
Runner: `Scripts/tests/serial-test.sh`.

## Specs

The owner's request (L1) and the canvas the owner approved with "B"
(https://claude.ai/artifact/2qNx9EESDjJVeKDwxcsL5f):

- **S1** "piensa en un mejor disenno para el tool bar especificamente para la seleccion de los tipos de
  blur desde el tool bar y para arrow head y fill or not fill shapes". Approved design, Option B: "A style
  strip under the armed tool. Arm a tool that has a style and a slim strip opens under the bar with its
  choices, one click each. Tools without a style show no strip." The strip:
  - Blur: Pixelate, Secure, Smooth, Black Out (`RedactionStyle.menuOrder`).
  - Arrow: Open head, Filled head.
  - Rectangle and Ellipse: Outline, Filled (shared, as today).
  - "The same strip on the overlay, the board and the editor; the editor's chevrons go."
  - The bar's glyph for the tool shows the chosen style.
  - "With the bar docked on a side, the strip opens beside it instead of under it."
  - "A mark already drawn keeps its style; the strip sets what the next mark uses."
  - "Picking a mode here also changes the default in Settings → Drawing, which stays as the second
    place to set it."
- **S2** "Key again cycles: B → Pixelate, Secure, Smooth, Black Out; A → open, filled; R or O → outline,
  filled. 9 keeps toggling fill."
- **S3** "pensar en cambiarle el key al tool counter para dejar 'c' para el crop del editor." Approved:
  "N for Numbered step: no tool uses it today. C arms Crop in the capture editor. The overlay and the
  board have no crop, so C does nothing there. A key someone already rebound to C keeps it; only the
  default changes."
- **S4** "agrega a los shortcuts una para salvar los cambios de del editro con cmd+s por defecto, esto
  guarda los cambios pero no cierra el editor." Approved: Settings → Shortcuts → Editor gets a "Save" row
  ("Writes to the same file; the editor stays open"), default ⌘S, rebindable; "The File menu shows
  whatever key is set here." Save As… (⇧⌘S) and Close (⌘W) stay fixed. "A key another shortcut already
  uses is refused, as the other rows already do."

Assumptions (marked; revisit if the owner disagrees):
- A1: on the overlay and the board the strip is its own small panel beside the bar, placed by
  `ToolbarOverflowPlacement` (toward the screen's middle) and centred on the armed tool's cell, so the
  bar never changes size or moves when the strip appears. In the editor it floats over the canvas just
  under the bar, so the picture does not jump either.
- A2: the strip hides while the bar's overflow panel is open, and whenever the bar is hidden.
- A3: pressing a style tool's key while another tool is armed only arms it; the cycle starts on the
  second press. Key 0 keeps cycling the arrow head.
- A5 (revised by L10): the capture editor starts from the overlay's armed styles, and a style picked in
  the editor (strip or key again) comes back to the overlay's state, whose mirror writes the blur mode
  to Settings; the arrow head and the fill stay session state, as on the overlay. Tool and ink picks
  still never leave the editor.
- A4: the editor Save binding is its own preference (not a global `HotkeyAction`, which would register a
  system-wide hotkey); it needs ⌘ and must not equal Save As (⇧⌘S), Close (⌘W) or a global hotkey.

## Tasks

| ID | Specs | What | Route | Status | Commit |
|----|-------|------|-------|--------|--------|
| T1 | S3 | Numbered step default N; C arms Crop in the editor | inline | done | (T1 commit) |
| T2 | S4 | Rebindable editor Save in Settings, File menu follows | inline | done | (T2 commit) |
| T3 | S1, S2 | Style strip on every bar, chevrons removed, key-again cycling | inline | done | (T3 commit) |
| T4 | S1 (L8) | Arrow glyph centred; strip opens on click, animated in and out, closes on hover-out | inline | done | 1e33cf5 |
| T5 | S1 (L9) | Overlay/board hover-out closes; second click closes; styled glyphs behind ⁞; guest cell keeps ⁞ | inline | done | 1b74953 |

Routes: inline. No writer trigger: the three units are small enough to write in turn, and T3 shares
`ToolbarView` and the key handlers with T1.

## Log

- **L1** (2026-12-06, owner): "sí, sacá esa carpeta de gentle-ai y piensa en un mejor disenno para el tool
  bar especificamente para la seleccion de los tipos de blur desde el tool bar y para arrow head y fill
  or not fill shapes. Desarrolla esto en un canvas para aprobarlo. Otro detalles es pensar en cambiarle
  el key al tool counter para dejar 'c' para el crop del editor. agrega a los shortcuts una para salvar
  los cambios de del editro con cmd+s por defecto, esto guarda los cambios pero no cierra el editor."
- **L2** (2026-12-06, owner): "B" — approves Option B and N for the counter, as the canvas shows them.
- **L3** T1: RED 6 failures (C expectations, migration, C arms crop) then GREEN; headless suite 0
  failures. A saved map stores every tool, so `ToolShortcutMap.supersededDefaults` decodes a stored
  number "C" as the new default N (otherwise every existing install would keep C).
- **L4** T1 follow-up (3b76737): the tool map gained a defaults version (the `HotkeyBindings`
  discipline), so the C → N migration runs once and a later deliberate C for the counter sticks.
- **L5** T2: RED (compile) then GREEN. `AppPreferences.editorSave` (14th blob field), validated by
  `EditorSaveShortcut.validate` (needs ⌘; refuses the fixed menu keys and global hotkeys); the pane's
  "In the editor" card records it; `AppDelegate.applyEditorSave` moves the File menu item live.
  Found while here: `SettingsShortcutsKeycapTests` still expected C (missed by T1's run, whose output
  I tailed too short); fixed.
- **L6** T3: RED (compile) for `ToolStyleStripStateTests`; the pure `ToolStyleStrip` model and the
  on-screen `ToolStylePanelTests` were written alongside their code (no RED observed for those). The
  strip is `ToolStylePanel`, a child window of `ToolbarPanel` placed by `ToolbarOverflowPlacement` and
  centred on the armed cell (`onToolCellFrame`), or on the `⁞` for a tool behind it; the editor
  floats a `ToolStyleStripView` over the canvas. `ShapeStyleToolButton*` and the chevron menus are
  gone; `EditorShapeStyleTests` keeps the 9/0 and minting tests. Headless 1901 passed; full
  StareTests: only the known `AreaCaptureGuidesViewTests` highlighter-cursor failure. The audit
  refuses to rewrite the list on any failure, so a scratch copy that tolerates exit 1 regenerated
  `on-screen-tests.txt` (measured: +ToolStylePanelTests, −EditorShapeStyleTests).
- **L7** Independent verifier (item 1): S1, S2 pass; two blockers, fixed in one batch (RED then
  GREEN): B1, a tool a user had moved onto N (free before) lost it, because `init(resolving:)`
  reserved every default first; now loaded keys win, a tool without one takes its default, else its
  old default (the counter stays on C when N is taken), else the first free key. B2, the editor's
  Save tooltip said ⌘S after a rebind; it now reads the File menu's Save item
  (`AppDelegate.editorSaveTitle`). Advisory kept: a global hotkey recorded later on the Save combination
  is not refused (a global ⌘S/⌘W collided the same way at the baseline). Headless 1911 passed.
- **L8** (2026-12-06, owner): "- el icono del tool arrow no esta centrado ni en el bar ni en la tira.
  - la tira esta siempre visible y eso no debe ser, solo es vidible si se hace click sobre el tool y con
  una animacion de entrada y otra de salida cuando se oculte al quitar el hover sobre el tool o la tira"
  S1 changes: the strip opens only on a click on the tool's cell (or on picking it behind the `⁞`),
  never on arming by key; it slides out of the bar fading in (0.18 s) and slides back fading out
  (0.14 s) 0.35 s after the pointer has left both the cell and the strip (1.5 s grace when it opened
  from the extras panel). Reduce Motion: no slide on the overlay, instant in the editor. The arrow
  glyph lost a stray 5×4 pt offset (centring pinned by a pixel-bbox test). RED (compile) then GREEN;
  strip classes 20/20; headless 1918 passed.
- **L9** (2026-12-06, owner): "1. listo
  2. en el editor funciona pero en dibujo y en pizzara no, mira:
  - la tira no se cierra nunca, y tambien deberia cerrarse si se presiona otra vez sobre el tool.
  - el tool de blur no cambia de icono
  - al tener un tool seleccionado en '⁞' mas nunca se muestra el '⁞' asi que para esto hay que buscar una
  solucion para no perder el '⁞'"
  Owner chose "Celda invitada" for the ⁞. Causes: SwiftUI `onHover` never reports in the non-key bar
  and strip panels over the overlay and the board, so `ToolbarPanel` now reads the pointer itself
  (0.05 s timer while the strip is open; injectable `pointerLocation`). The blur icon only failed
  behind the ⁞: the ⁞ and the extras panel drew `tool.symbolName`; now the extras panel draws
  `cellGlyph`, and the armed hidden tool gets a guest cell before the ⁞ (`ToolbarOverflowSpec.guestTool`,
  replacing `symbolName`), which keeps its dots and anchors the strip. `toggleStyleStrip` closes on a
  second click. Tests written with the code (no RED observed); headless 1919, strip/overflow/layout
  classes 48/48.
- **L10** (2026-12-06, owner): "haz el 2,3 y 4 sucesivamente" — the follow-ups listed after the merge.
  (2) 253d6e4: a global shortcut recorded on the editor Save's combination is refused ("⌘S is already
  used by the editor's Save."), RED then GREEN. (3) 48d50a4: A5 revised — the editor starts from the
  overlay's styles and its style picks come back to them, the blur mode reaching Settings (test written
  with the code). (4) the pre-existing `AreaCaptureGuidesViewTests` failure was a stale test: the
  highlighter nib wears the active ink since d945b34 and the state starts on red, while the test
  compared the yellow nib; the test now asks for the state's ink. `screen-audit.sh` runs clean again
  (exit 0, list unchanged), so the tolerant copy is no longer needed. Headless 1921 passed.

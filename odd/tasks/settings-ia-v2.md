# Settings IA v2: 11 panes to 8

Objective: regroup Settings by task so the user is not overwhelmed and moves through it in a natural flow,
following the approved canvas https://claude.ai/artifact/MihgJvDveGR2cd6NuSHkRW. Branch `feat/settings-ia-v2`
off `main`. Runner: `swift test` + `Scripts/bundle.sh` + `.build/debug/Stare --selftest` (renders
`/tmp/stare-settings-<area>-<light|dark>.png`). Delivery: `ask-on-risk`. Status: planned, not started.

## Specs

- **S1** Goal (L1): "que quede optimizado para que el usuario no se abrume y se sienta en un flujo natural."
  The approved canvas is the visual source of truth for every pane below (L2, L4: "por lo demas esta listo
  para escribir el plan").
- **S2** Sidebar, in this order: `General`; group `CAPTURE`: `Capture`, `Backdrop`; group `DRAW`: `Drawing`,
  `Toolbar`, `Pointer Highlight`, `Whiteboard`; group `KEYBOARD`: `Shortcuts`. Settings opens on General.
  The sidebar header shows the app mark, "Stare", the version on its own line and, on a new line beneath it,
  a "What's new" link (L4: "el what's new mejor poner debajo de la version en una nueva linea") that opens
  the release notes the update checker already links to. The About and Permissions panes are removed.
- **S3** General: Startup (open at login), Updates (frequency, status, Check Now), Permissions (Screen
  Recording status + Refresh, Setup Guide). When Screen Recording is missing, an orange banner tops the pane
  with "Open System Settings…" and the General sidebar row shows an orange dot.
- **S4** Capture model migration (L3: "mi decision sobre el destination es hacer la migracion del modelo"):
  `CapturePreference` replaces `destination` (`.clipboard` | `.folder(path)`) + `copyAfterCapture` +
  `saveAfterCapture` with `copyToClipboard: Bool`, `saveToFile: Bool` and one remembered `folder` path.
  At least one of copy/save is always on. A stored v2 blob migrates to v3 with today's behaviour preserved:
  `copyToClipboard = (destination == .clipboard) || copyAfterCapture`,
  `saveToFile = (destination == .folder) || saveAfterCapture`,
  `folder = destination's path`, else `CapturePreference.defaultDestinationFolder`. Every delivery path
  (`OverlayController.deliver`, the five-case post-delivery rule, history pick, editor delivery, card save)
  produces the same pasteboard writes and files as before for each of the 8 v2 combinations — with ONE
  owner-approved exception (L5): the card's Save and the editor's save-in-place write into the remembered
  folder when `saveToFile` is on, where v2 with a clipboard destination fell back to a copy or a Save
  panel. The copy is always the full delivered image, never the backdrop or downscaled rendition
  (today's rule).
- **S5** Capture pane, two columns with rows of equal height (L4: "falta que los card en 2 col esten bien
  dibujados porque no estan simetricos"): row 1 "After a capture" (Copy to clipboard, Save a file + folder
  row with Choose…; turning the last one off is refused with "Keep at least one on, or a capture has nowhere
  to go.") | "While framing an area" (Loupe, Edge guides); row 2 "File" (Format, Name template with the
  saved-name preview, Size; folds to "Format, name and size apply when Save a file is on." when Save is off)
  | "History" (Thumbnail size, count of remembered captures, Open History, Clear…). The capture list leaves
  Settings; the history panel (⌥⇧I) keeps it. Header chips: Display, App, Area, History shortcuts.
- **S6** Backdrop pane (from Capture's Backdrop card): pinned live preview of the production backdrop renderer
  with the saved looks (presets) as chips beside it; a note "Applies to saved files. A copy to the clipboard
  stays the plain capture."; Background = a segmented control of the five kinds (None, Gradient, Blurred,
  Colour, Wallpaper) plus a swatch grid of that kind's samples from `CaptureBackdropLibrary` (20 gradients,
  3 blurred, 20 colours, the user's wallpapers with Add…), replacing the flat 44-item picker; Frame =
  Padding, Corner radius, Inset (px) and one Shadow slider where 0 means off. The two columns stretch to the
  same height (S5's rule).
- **S7** Drawing pane (from Overlay + Tools): row 1 "Where you draw" (Draw on, Show drawing frame) | "Starting
  ink" (swatches); row 2 "Between sessions" (Keep marks and pages, its detail naming whiteboard pages) | "Tool
  behaviour" (Redaction Blur/Pixelate, Laser fades after). Header chips: Draw ⌥⇧A, Pin ⌥⇧P.
- **S8** Toolbar pane (from Bar + Overlay's "Open the palette"): the live bar organiser with each tool's key
  under its icon, the "one click away" pool with "+ Separator", a one-line help with a link to Shortcuts;
  Placement = Orientation, Docks at, Palette opens, Position Reset. Organiser behaviour is unchanged.
- **S9** Shortcuts pane: "In any app" grouped DRAW (Draw Over Screen, Pointer Highlight, Pin, Whiteboard),
  CAPTURE (Capture Display, App, Area, History), FIXED (Recognise Text ⇧⌘0, read-only); "While drawing" with
  the 13 tool keys in two columns (defaults V P H A L R O T C E B D F); Restore Defaults. The keycap itself
  is the recorder (click, type, Esc cancels); the 21 Record buttons go. Conflict and macOS-owned refusals
  keep their current messages.
- **S10** A feature pane's shortcut chip and its Shortcuts row edit the same stored binding. Pointer
  Highlight and Whiteboard headers show the live binding instead of the hardcoded "(⌥⇧M)" / "(⌥⇧W)".
- **S11** Copy pass: every row keeps at most one short detail line; multi-line captions shrink to one line.
- **S12** Nothing existing breaks: every control that exists today is still reachable (moved, not dropped),
  all values apply live, current tests and `--selftest` lines stay PASS, and the 8 panes render in light and
  dark through `--selftest`.

## Tasks

| ID | Specs | Task | Route | Status | Commit |
| --- | --- | --- | --- | --- | --- |
| T1 | S4 | `CapturePreference` v3 + v2 migration + delivery funnel on the new fields; RED tests for the 8 v2 combinations (decode → v3, and pasteboard/file outcome) before the change | inline, own commit (Risk 1) | done | 93ef008 |
| T2 | S2, S3 | Sidebar IA (`SettingsArea` 11 → 8 cases incl. pointer/whiteboard, groups, General default), header with version + What's new line, General pane absorbing Permissions + banner + sidebar dot | inline | done | 9305b0a |
| T3 | S5 | Capture pane on the v3 model: two equal-height rows, at-least-one guard, File fold, History card, header chips | inline | done | 58427e3 |
| T4 | S6 | Backdrop pane: pinned preview + presets, kind segmented + swatch grid, px sliders, single shadow slider | inline | done | 9c74aef |
| T5 | S7, S8 | Drawing and Toolbar panes: move controls, keys under the bar preview, one-line help | inline | done | 8bd455a |
| T6 | S9, S10 | Keycap recorder component; Shortcuts pane; live chips in Capture, Drawing, Pointer, Whiteboard headers | inline | done | b7ab9ed |
| T7 | S11, S12 | Copy pass, `--selftest` renders for the 8 panes, update `SettingsAreaTests` and pane tests, CHANGELOG, help text | inline | done | pendiente de hash |

Route evidence: no writer trigger holds. The panes share `SettingsView.swift` and `SettingsComponents.swift`,
so T2–T7 are not disjoint edit surfaces; T1 is a dependency of T3. T1's Risk line names item 1 (persisted
format change), so T1 gets an independent verifier after its own checks and its own commit.

Blast radius for T1 (counts of `.destination` / `copyAfterCapture` / `saveAfterCapture` uses):
`OverlayController.swift` 16, `CapturePreference.swift` 14, `SettingsView.swift` 12, `CaptureFile.swift` 2,
`CaptureEditor.swift` 2, `AreaCaptureLoupe.swift` 2; tests: `CapturePreferenceTests` 27,
`CaptureEditorDeliveryTests` 12, plus about 12 files with 1–5 uses each.

Delivery forecast: about 2000 authored changed lines, past the ~400 slice. Before the first commit past it,
ask once for the chain strategy (`stacked-to-main` or `feature-branch-chain`), then slice: T1 alone; T2;
T3 + T4; T5; T6 + T7.

## Log

- **L1** (user, 2026-12-01, verbatim): "trabajemos en el disenno de settings porque desde que se actualizo
  muchas cosas han cambiado y es momento de volver a analizar y ver mejoras y que quede optimizado para que
  el usuario no se abrume y se sienta en un flujo natural. Recuerda tu solo disennas y planificas"
- Analysis: rendered the 11 current panes (`--selftest`) and inventoried their controls. Found: drawing split
  across Overlay/Tools/Bar; palette placement in Overlay but bar placement in Bar; Settings opens on General
  (2nd item of the last group); hardcoded ⌥⇧M/⌥⇧W go stale after a rebind; ⇧⌘0 listed nowhere; Destination
  picker overlaps the copy-after/save-after toggles; Backdrop (9 controls) buried in Capture; History mixes
  settings with browsing; long captions; About/Permissions/General near-empty; "Max width" not disabled
  under Clipboard (moot once the File card folds, S5).
- **L2** (user, verbatim): "con un canva me quedaria mas tranquilo porque puedo ver el resultado antes de
  decidir s esta listo para implementar" → canvas https://claude.ai/artifact/MihgJvDveGR2cd6NuSHkRW (map +
  6 interactive panes).
- **L3** (user, verbatim): "revisa los detalles que todavia no verificas en el codigo. y mi decision sobre el
  destination es hacer la migracion del modelo"
- Verified in code: backdrop kinds none/gradient/blurred/plainColour/wallpaper with 20/3/20 samples
  (`CaptureBackdropBackground.swift`); tool defaults spotlight D, laser F (`Tool.swift:26-38`); backdrop
  sizes are px; the backdrop only reaches saved files, the copy is the plain capture
  (`OverlayController.swift:3176-3195`); `CapturePreference.currentVersion = 2`.
- **L4** (user, verbatim): "- falta que los card en 2 col esten bien dibujados porque no estan simetricos
  - el what's new mejor poner debajo de la version en una nueva linea. por lo demas efsta listo para escribir
  el plan" → canvas updated (equal-height rows, What's new on its own line); plan written.
- Next: T1 on `feat/settings-ia-v2`, once the user authorizes implementation.
- **L5** (owner, 2026-12-04): chose to ACCEPT the new behaviour in the two derived paths the verifier
  flagged. With a clipboard destination plus save-after in v2, the card's Save and the editor's ⌘S used to
  copy or open the Save panel; in v3 the migrated preference has `saveToFile = true` with the remembered
  folder, so both write the file there. Pinned by
  `testAMigratedClipboardSaveAfterPreferenceSavesIntoTheRememberedFolder`, so the change is deliberate and
  not a drift a later reader has to guess about.
- **L6** (T2, 2026-12-04): the sidebar is the eight panes and General absorbs the removed
  Permissions and About panes. Two things T2 leaves open on purpose and T3/T4 must close: the History
  card (thumbnail size, count, Clear…) has no Settings home until T3 gives it one inside Capture —
  the history panel itself stays reachable at ⌥⇧I meanwhile — and `Backdrop` is the card promoted
  verbatim, with its redesign still T4's. The About pane's static description line is dropped; T7's
  copy pass decides whether any of it returns.
- **L7** (T2, 2026-12-04): "What's new" reuses the release page the update checker already links to
  when a newer release is known, and falls back to `https://github.com/alvaldes/stare/releases/latest`
  (the web twin of the feed the checker polls) when none is. The fallback URL needs the owner's glance.
- **L8** (T7, 2026-12-04): the feature closes. `--selftest` renders the eight panes in light and dark with
  48 PASS lines and no FAIL, `settings panes result=PASS areas=8`, and the headless suite is green
  (StareTests 532, StareCoreTests 1116, 0 failures). The one row whose detail still wraps several lines is
  the filename template's token list: those are the tokens themselves, and re-cutting that card needs the
  owner's call, so it stays as T1 signed it off.

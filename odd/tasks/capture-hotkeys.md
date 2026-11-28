# Capture hotkeys — global screen, app and area capture

Three global shortcuts that capture without entering drawing mode: full display
(with a picker only when there is more than one), one chosen app, and an area.
They are rebindable in Settings like every other global shortcut.

## Specs

- **S1** The user's request, verbatim: «quiero que stare haga capturas de pantalla
  con keybinds sin tener que estar en un modo especifico.» Three new global
  shortcuts exist, registered like the current ones (`RegisterEventHotKey`), with
  defaults `⌘⇧1`, `⌘⇧2`, `⌘⇧4` (L14 supersedes L4). They are rebindable in
  Settings → Shortcuts, they
  follow the same validation as the existing five (at least one modifier, no
  intra-app duplicate) and the same refusal UI when macOS refuses a combo.
  They must not collide with the app's own `⌥⇧A`, `⌥⇧M`, `⌥⇧P`, `⌥⇧W`, `⌥⇧I`
  nor with the fixed `⌥⇧O`.

- **S2** Full display, verbatim: «cmd+shift+1 captura una pantalla completa (el
  usuario eligue si hay varios monitores sino y solo hay 1 se captra ese)».
  With exactly one display the capture happens immediately with no UI at all.
  With more than one, the user chooses: one thumbnail per display, one click
  captures that display. `Esc` cancels without capturing anything.

- **S3** Chosen app, verbatim: «cmd+shift+2 captura la app que el usuario elija
  de las que se estan mostrando». The pointer highlights the window under it and
  a click captures that window's app; only windows that are on screen can be
  chosen. `Esc` cancels without capturing anything.

- **S4** Area, verbatim: «cmd+shift+3 captrua un area como en modo dibujo con
  shift+s». The gesture is the one drawing mode already has on `⇧S` — a drag on a
  frozen frame with the magnifier, `Esc` cancels, `Return` confirms a stocked
  area — reached from the global shortcut instead of from inside the overlay.

- **S5** Delivery is the one the overlay already has: crop to the captured
  region, register the identity, add to the session history, write to the folder
  or the clipboard per the user's preference, record the history entry and show
  the card. The shortcut never leaves the user inside a drawing session: after
  delivery the app is back where it was and the screen belongs to the app that
  had focus. One press is one history entry and one capture — never two.

- **S6** The same own-window policy the current captures follow stays in force:
  Stare's own windows are excluded from what is captured, exactly as
  `ScreenContent.excludesOwnWindow` decides today, so the pickers never offer
  Stare itself and no shortcut can capture Stare's own overlay.

## Tasks

- T1 — S1, S5. The capture seam outside `activate()`: one entry point that
  arms what a single capture needs, captures one display id, delivers through the
  existing tail and tears down restoring focus — callable with the overlay not
  already showing. Route: `OverlayController`. Commit: 6a42d45.
- T2 — S1, S4. Hotkey model: three new `HotkeyAction` cases with `⌃⇧1/2/3`
  defaults, their `CodingKeys`, titles, Settings details, the handler map and the
  tests; `⌃⇧1` goes through T1 for the display it decides, `⌃⇧3` arms the `⇧S`
  area gesture. Route: `StareCore/Hotkey.swift`, `AppDelegate`, `SettingsView`,
  `OverlayController` + tests. Commit: 6a42d45.
- T3 — S2. Display picker: capture the only display immediately; with several,
  one thumbnail per display and a click to capture that one, `Esc` to cancel.
  Route: `StareCore` decision + app picker window. Commit: 6a42d45.
- T4 — S3. App picker: highlight the window under the pointer and capture it on
  click, from the existing on-screen window enumeration, `Esc` to cancel. Route:
  `StareCore` resolution + app picker window. Commit: 6a42d45.
- T5 — S1. Settings, README and CHANGELOG: the three rows, the shortcut tables
  and one bullet under `## Unreleased`. Route: docs. Commit: 6a42d45.
- T6 — S1–S6. Verification: unit tests per task, the in-app self-test section,
  and a real end-to-end press of each of the three shortcuts on the installed
  build. Route: tests + `SelfTest`. Commit: 6a42d45 (build, install, self-test); the
  real press is the owner's and is still pending.

## Log

- L1 (user, verbatim): «quiero que stare haga capturas de pantalla con keybinds
  sin tener que estar en un modo especifico. por ejemplo si prsiono cmd+shift+1
  captura una pantalla completa (el usuario eligue si hay varios monitores sino y
  solo hay 1 se captra ese).
  cmd+shift+2 captura la app que el usuario elija de las que se estan mostrando
  cmd+shift+3 captrua un area como en modo dibujo con shift+s»
- L2 (decision): full display with several monitors = one thumbnail per display,
  a click captures it; a single display captures immediately with no UI (S2).
- L3 (decision): the app chooser is click-the-window with a hover highlight, not
  an app icon grid (S3).
- L4 (decision, raised before building): the requested `⌘⇧1/2/3` collide with
  macOS's own screenshot shortcuts (`⇧⌘3` full screen, `⇧⌘4` area). The defaults
  ship as `⌃⇧1/2/3` instead — same digits, no system collision — and stay
  rebindable, so the owner can still assign `⌘⇧*` after freeing them in System
  Settings (S1).
- L5 (decision): after capturing, deliver and show the card exactly like today's
  overlay captures; the shortcut never drops the user into drawing mode (S5).
- L6 (evidence, from the map before building): the three capture paths all live
  behind `OverlayController.canvases` and only exist between `buildCanvases` and
  `tearDownCanvases`; `captureFrontWindow` has no picker and takes the frontmost
  eligible window; `FrontWindowLocator.windowCandidates()` already enumerates
  every on-screen window; there is no app-level enumeration; a system-combo
  collision is only discovered at registration, when `RegisterEventHotKey`
  fails, and surfaces through `HotkeyRejection`.
- L7 (decision, T3): the display picker's thumbnails are a preview only — the
  delivered image is a **fresh full-resolution capture taken at click time**,
  because an unbounded time passes between the picker opening and the click, and
  the chooser is a map, not a buffer of what will be delivered.
- L8 (decision, T4): a chosen window is captured as the window's own rect on its
  **dominant display** (contains-or-largest-overlap, the rule the `⌥S` front-window
  path already uses) and cropped at that display's edge, so a window spanning two
  displays delivers the part its own bounds hold there — never a region padded with
  another display's pixels and never the whole display.
- L9 (evidence): the pickers close **before** `captureFullDisplay`/`captureChosenWindow`
  runs, so nothing of Stare's own surface can be in the pixels even independently of
  `ScreenContent.excludesOwnWindow`, which stays untouched.
- L10 (evidence): `SelfTest`'s hotkey section iterates `HotkeyAction.allCases`, so the
  three new defaults are registered through the real Carbon path without a new section;
  only its stale "the four defaults" comment was corrected.
- L11 (evidence, T6): one work-unit commit `6a42d45` on `feat/capture-hotkeys`
  (parent `ff8636b` on `feat/v-tool-deform`), 19 files. Verified: full suite **963
  tests, 0 failures, exit 0**; `--selftest` registers all **8/8** defaults through
  the real Carbon path (`captureFullDisplay=⌃⇧1 captureApp=⌃⇧2 captureArea=⌃⇧3`)
  with no `FAIL` and no `ok=false`; installed to `/Applications/Stare.app` from
  this tree with the Apple Development identity and relaunched.
- L12 (review, RDD): lineage `review-3ff0ece8607a6998`, tier medium, lenses risk +
  reliability, approved and its receipt burned. Six advisory findings, all
  informational and none blocking: (R3-001/R3-002) an overlay opened *while* a
  picker is up makes the next card/ring click a silent refusal; (R3-003) `⌃⇧3`
  pressed inside a live drawing session repurposes that session's canvases
  instead of refusing like the other two routes; (R3-004) a ring click whose
  target build fails does nothing and says nothing; (R3-005) the pointer poll
  re-enumerates the window list at 60 Hz while the picker is up; (R3-006)
  `ordered(_:)` sorts by `frame.origin.y` ascending, which with NSScreen's
  bottom-left origin lists displays bottom-to-top, not top-to-bottom as its doc
  comment says (presentational only; ids travel with their display).
- L13 (pending, not started): the R3-001..R3-006 cleanups above are separate
  later work by the protocol's own instruction, not a reason to re-review this
  candidate.
- L14 (user, verbatim): «en lo que resuelves los que dejo el review cambia a
  cmd+shift+1/2/4 a ver quetal con esas combinaciones». S1's defaults become
  `⌘⇧1`, `⌘⇧2`, `⌘⇧4`; L4's `⌃⇧` choice is superseded and stays above as
  history. `⌘⇧3` is still avoided because macOS owns it for full-screen capture,
  and `⌘⇧4` is macOS's own area shortcut, so it is the one most likely to be
  refused at registration — the self-test's real Carbon registration is what
  answers that, and a refusal keeps the last working binding and says so.

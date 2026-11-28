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

- **S7** The area shortcut shows no drawing-mode chrome, verbatim: «⌘⇧4 funciona
  pero no quiero entrar a modo dibjo solo quiero que eso capture una parte pero
  sin mistrar el tool bar y demas cosas del modo dibujo.» Pressing `⌘⇧4` shows
  only what the area gesture itself needs — the crosshair, the frozen frame and
  the magnifier — and none of drawing mode's surfaces: no tool bar, no capture
  card, no drawing hint, no tool is armed. `Esc` cancels with nothing captured
  and the screen goes back to the app that had focus; a completed drag captures
  exactly the framed area through S5's delivery and leaves nothing of the
  gesture behind.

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

- **S8** The app highlight follows the window's own shape, verbatim: «para la
  captura de app se crea un borde azul pero debe de tener el mismo borde
  redondeado que las app.» The blue border drawn around the window under the
  pointer uses that window's corner radius instead of a square rectangle, so it
  reads as the window's outline and not as a box around it.

- **S9** The display capture chooses with borders, not thumbnails, verbatim:
  «para la captura de la pantalla no quiero que sea seleccionado esos preview
  que salen sino que quiero que se muestre un borde azul en las pantallas y que
  al pasar el mouse sobre este se agregue un hove con un texto como click to
  capture o algo asi.» With more than one display there are no preview
  thumbnails: every display shows a blue border, hovering one adds a hover with
  a text like "Click to capture", and a click on that display captures it.
  `Esc` cancels with nothing captured. S2's thumbnail picker is superseded; its
  one-display behaviour (capture immediately, no UI at all) is unchanged.

- **S10** The app capture carries the same hover, verbatim: «este mismo hover haz
  que lo tengan las app para su captura.» The window highlight of S3 shows the
  same hover treatment with the same text, on the window under the pointer.

- **S11** The hover text is centred, verbatim: «el texto "click to capture" no
  esta centrado». The pill's text sits centred in its pill, and the pill centred
  on what it describes (the hovered window, the hovered display).

- **S12** The display border follows the display's own shape, verbatim: «el borde
  azul de la pantalla esta bien para mi monitor externo pero para mi pantalla de
  la mac no porque la pantalla no es cuadrada tienes que ver eso.» An external
  display's border stays as it is; the built-in display's border follows that
  panel's rounded corners instead of drawing a square rectangle over them. Tested
  where the shape decision lives, not by eyeballing one machine.

- **S13** Drawing mode and the whiteboard's edge frame follow the same rule,
  verbatim: «tambien el borde del modo dibujo y el modo pizarra porque en el
  externo esta bien asi pero en el de la mac no tiene el mismo radio el borde
  superior». The armed edge frame around the built-in display carries the same
  corner radius as the display; the external display's frame is unchanged.

- **S14** The window highlight's wash stays inside the window's outline, verbatim:
  «el borde de la captura de la app esta bien pero el blackdrop se pasa de los
  bordes y parace un mal recorte.» The dimmed wash of the highlight is clipped to
  the same rounded path the border traces — no square corner of wash outside the
  ring.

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

- T7 — S4, S5, S7. The area shortcut arms the selection gesture and nothing
  else: no tool bar, no card, no drawing hint, no armed tool — the frozen frame,
  crosshair and magnifier the `⇧S` drag already has, then the one delivery and
  teardown. Route: `OverlayController` + the canvas view + a route test.
  Commit: (pending).

- T8 — S8, S10. The app picker's highlight: the blue border follows the window's
  own rounded corners, and the hover with the capture text rides the same
  highlight on the window under the pointer. Route: the app picker window + its
  resolution. Commit: (pending).
- T9 — S9. The display picker: no preview thumbnails; one blue border per display,
  a hover with the capture text on the one under the pointer, a click capturing
  that display, `Esc` cancelling. The one-display path keeps capturing with no UI
  at all. Route: the display picker window, `DisplayPickerLayout` and the tests
  that pinned the thumbnails. Commit: (pending).

- T10 — S11, S12, S13. One display-shape decision: an external display keeps a
  square border, the built-in panel's border and the drawing/whiteboard edge frame
  follow that panel's corner radius, from a single documented constant with the
  built-in detection in one place. The hover pill's text is centred in its pill.
  Route: the picker/drawing border views + a shape test. Commit: (pending).
- T11 — S14. The window highlight's wash is clipped to the rounded border path it
  belongs to, so no square corner of wash shows outside the ring. Route: the app
  picker window. Commit: (pending).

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
- L15 (user, verbatim): «tengo la app instalada pero no hace nada ninguno de los
 3». Report on the delivered build: none of `⌘⇧1` / `⌘⇧2` / `⌘⇧4` fires on the
  installed app. Root cause found in the owner's own persisted
  `preferences.v1`: the document still carried `captureFullDisplay` key `1`,
  `captureApp` key `2` and `captureArea` key `3` with `modifiers: 12`
  (control + shift) — the defaults L4 shipped — because `HotkeyBindings` decode
  preserved every stored entry that differed from the new default and only
  filled in *missing* actions. So the app registered `⌃⇧1/2/3` and nothing
  answered `⌘⇧`. Fix: the document carries a shipped-defaults version and a
  stored binding equal to a default this build replaced follows the current
  default, once — a deliberate rebind made after the migration is kept. S1's
  defaults are unchanged; the migration is what reaches an existing install.
  Evidence: `hotkeys armed=… captureFullDisplay=⇧⌘1 captureApp=⇧⌘2
  captureArea=⇧⌘4 refused=none` from the installed bundle, and 974 tests green.
- L16 (diagnosis, after L15 shipped and the shortcuts still did nothing):
  «ninguno de los 3 hizo nada, ninguno capturo». Measured, not guessed: the
  Carbon handler now logs every kEventHotKeyPressed it receives, and posting
  real HID events from a trusted process showed `⌥⇧A` arriving
  (`hotkey pressed id=2 action=drawOverlay`) while `⌘⇧1`, `⌘⇧2` and a custom
  `⌘⌥⇧9` never arrived at all — registration returned `noErr`, so the system
  accepted them and then never delivered them. A bare AppKit process receiving
  the same `⌘⌥⇧` combination, and a direct `RegisterEventHotKey` call inside
  Stare's own process, both DID arrive — so the wrapper was the difference.
  Root cause: `HotkeyModifiers.carbonFlags` sent `4096` for Command and `16384`
  for Control, which are Carbon's `controlKey` and `rightOptionKey`. Carbon's
  constants are `cmdKey` 256, `shiftKey` 512, `optionKey` 2048, `controlKey`
  4096. So every Command shortcut was registered as its Control twin (`⌘⇧1`
  became `⌃⇧1`), the pane advertised a combination the system had not been
  given, and the only shortcuts that ever worked were the `⌥⇧` ones, whose two
  flags happened to be right. The test that should have caught it pinned the
  wrong literals with a comment calling them the Carbon constants; it now
  compares against `cmdKey` / `shiftKey` / `optionKey` / `controlKey` imported
  from Carbon. L15's migration was a real second bug (a saved default never
  followed a change) and stays; this one is what made the keys silent.
  Evidence after the fix: `⌘⇧1` posts → `hotkey pressed action=captureFullDisplay`
  → `capture display=… pixels=…`.
- L17 (user, verbatim): «⌘⇧1, ⌘⇧2, funciona bien para 1 monitor despues tengo que
  probar para varios, anota eso». Single-display delivery of S2 and S3 is
  confirmed by the owner with the real shortcuts. S2's multi-display branch (one
  thumbnail per display, click to choose) is VERIFIED BY TESTS ONLY and still
  needs a real multi-monitor press — pending, not a defect.
- L18 (user, verbatim): «⌘⇧4 funciona pero no quiero entrar a modo dibjo solo
  quiero que eso capture una parte pero sin mistrar el tool bar y demas cosas del
  modo dibujo.» The route works (a real press armed the area gesture and captured)
  but it reaches it through `activate()`, so drawing mode's chrome comes up with
  it. S7 is the requirement; T7 is the work. This is a defect against S4's intent
  — the shortcut is meant to capture without entering drawing mode at all (S1, L1)
  — so it is fixed now, not deferred.
- L19 (verification of T7, independent): PASS with one reproduced defect, now
  fixed. **A1** — a display-parameter change while the gesture was armed rebuilt
  the canvases without the lean flag, so drawing chrome came back and `Esc` had
  nothing live to cancel: the session stranded. `screenParametersChanged` now
  ends a lean session (`area capture closed: screen parameters changed`) instead
  of rebuilding it into a drawing one, and
  `Tests/StareTests/AreaSessionStoreGuardTests.swift::testScreenParameterChangeMidGesture…`
  pins it (RED before the fix, green after). **A2** — the `storesSessionOnExit`
  guard had no committed coverage; that same new file now pins drawing
  store/restore, the lean session leaving the archive byte-identical, and a board
  after a lean session still storing. Still open, recorded not fixed: the
  `screenParametersChanged` staleness for drawing mode itself is pre-existing and
  out of this spec; `A4` the "no display to aim at" refusal is gone from the lean
  arm (theoretical); `A5` some comments cite "S11/T7" where this spec only has
  S1–S7.
- L20 (user, verbatim, three requests after a real area-capture test): «para la
  captura de app se crea un borde azul pero debe de tener el mismo borde redondeado
  que las app.» / «para la captura de la pantalla no quiero que sea seleccionado
  esos preview que salen sino que quiero que se muestre un borde azul en las
  pantallas y que al pasar el mouse sobre este se agregue un hove con un texto
  como click to capture o algo asi.» / «este mismo hover haz que lo tengan las app
  para su captura.» Plus: «probe la captura de area y asi funciona perfecto» —
  T7's lean area gesture is confirmed by the owner with a real mouse, which closes
  L18's open verification. Specs S8, S9, S10; tasks T8, T9. S9 supersedes S2's
  thumbnail picker; S2's single-display behaviour stays.
- L21 (delivery shape, recorded because the branch is past one review slice):
  work units on `feat/capture-hotkeys` are `8c0f97f` (the Carbon modifier mask
  and the shipped-default migration, with their tests) and `c28b5d9` (the lean
  area arm, its route tests and the session-store guard tests). Together with
  the earlier commits the branch carries ~4.9k authored lines, so publishing it
  as one PR would break the review budget: the delivery shape is a chain, one PR
  per unit, when it is published.
- L22 (native review of the hotkey + area work): the reviewer refused three
  submissions for incomplete JSON (risk twice, then reliability) before both
  lenses were admitted; it then **approved** with three advisory findings
  (R3-007 the lean arm skips `activate()`'s invariants, R3-008 `Esc` with
  `isSelectingArea == false`, R3-009 the migration's duplicate-entry
  interaction), all informational and none blocking. The closing acknowledgement
  never ran: by then the working tree had drifted (the picker work in flight), so
  the lineage `review-705443b83d36da55` ends up bound to a superseded candidate
  with its authority unconsumed. Reclaim of it reported `native-operation-failed`
  with an unknown mutation outcome and STATUS re-offered the same collect, so it
  is recorded here rather than retried again. The picker work will be reviewed as
  its own committed range, which is a smaller candidate.
- L23 (T8/T9 delivered): the display picker no longer shows previews — one
  transparent panel per attached display drawing a 2 pt accent border, a shared
  hover reading "Click to capture" under the pointer, a click capturing that
  display through the unchanged seam, `Esc` cancelling. Opening it now costs no
  capture at all (the parent closed the leftover per-display thumbnail captures
  and the two dead constructor parameters the worker left behind). The window
  picker's ring follows the window's own rounded outline through
  `AppPickerWindowShape.borderPath`, whose radius is the documented constant
  `standardWindowCornerRadius = 10` pt (macOS publishes no window corner radius;
  it lives in one place so a better measurement is a one-edit correction), and
  both pickers share `PickerHoverView`'s single text. README and CHANGELOG no
  longer say "thumbnail per display".
- L24 (open, owner-side): S9's picker changed shape twice since L17, so the
  real multi-monitor press still wants a fresh hands-on check: borders on each
  display, the hover following the pointer, a click capturing the one under it.
  Tests assert the behaviour; only the pixels need eyes.
- L25 (user, verbatim, four visual defects on the installed build): «el texto
  "click to capture" no esta centrado» / «el borde azul de la pantalla esta bien
  para mi monitor externo pero para mi pantalla de la mac no porque la pantalla no
  es cuadrada tienes que ver eso.» / «tambien el borde del modo dibujo y el modo
  pizarra porque en el externo esta bien asi pero en el de la mac no tiene el
  mismo radio el borde superior» / «el borde de la captura de la app esta bien
  pero el blackdrop se pasa de los bordes y parace un mal recorte. corrige eso
  porque parece una chapuza». Specs S11–S14; tasks T10, T11. These are visual
  defects: each fix is verified by looking at a real capture, not only by tests.
- L26 (S11, after the owner still saw the text high): an `NSTextField` draws its
  line against the TOP of its frame, so a label as tall as the pill put the text
  above the black capsule. The label now takes the font's own line box, centred in
  the pill on both axes (`PickerHoverView.placeLabel`), and it is re-placed on
  every `layout()`, so both pickers inherit the fix from the one shared view.
- L27 (S9/S12, the owner's "el borde superior se ve poco comparado con el
  inferior"): measured on the built-in panel, the accent stroke was already 4
  physical px at the top and at the bottom, at the same distance from the edge —
  the geometry was even, the CONTRAST was not: the top of that panel crosses the
  menu bar's light backdrop, where a 2 pt accent line reads thinner than the same
  line over dark content. The border now strokes a dark bed under the accent and
  insets the ring by the stroke's half-width, so the line has one weight against
  any backdrop and never half-falls on the display's glass. Verified by sampling
  the pixel columns: the accent sits at the same offset (6-9 px) from both edges.
- L28 (machine hygiene, owner's instruction, applies to every future step here):
  «esta es mi maquina personal asi que es importante que este limpia y que todas
  las cosas que hagas se limpien». Verification runs must leave nothing behind:
  scratch scripts and screenshots in a temp path that is deleted in the same step,
  `xctest` / test-runner processes checked and killed after a run, no app copies
  and no backups left in the temp directory, and any capture the automated presses
  put in the app's own history removed. One cleanup pass of 169 stale entries plus
  4 history captures was done when this was raised.
  L28a (the mistake that pass made, and the rule it produced): the capture files
  were deleted while the app was still running, so the app kept listing the
  deleted entries in its in-memory session history and pointed at files that no
  longer existed. The app's history is session-scoped in memory: clear it with the
  APP QUIT, then relaunch, and never delete behind a running app. Better still,
  never complete a capture during verification — press the shortcut, look, press
  `Esc` — so nothing enters that history in the first place.

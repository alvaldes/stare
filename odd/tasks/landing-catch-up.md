# Landing catch-up with the app (since 2aa19a6, 2026-11-28)

Objective: bring the landing in line with app build 48 (CHANGELOG 0.5.0). Branch: `docs/landing-catch-up` (worktree `../stare-worktrees/landing-catch-up`, from local `main` 32daed1). Delivery: ask-on-risk. Runner: `pnpm test` + `pnpm typecheck` in `landing/`.

## Specs

- S1 — Numbered step key: the demo and the keyboard picture use `N` for the numbered step (app commit 5df348c: "the numbered step moved from `C` to `N`, and `C` opens the crop in the capture editor"). `C` does nothing in the demo.
- S2 — Redaction copy and spotlight: the landing names the four redaction modes the app has (Pixelate, Blur (smooth), Blur (secure), Black Out) instead of only "pixelation"; the demo's spotlight dim matches the app's lighter wash (0.22, `MarkRenderer.spotlightDimAlpha`).
- S3 — Backdrop section: a new landing section that shows the capture backdrop (gradients, shadow, ratio, alignment, presets), animated, with a reduced-motion fallback.
- S4 — (later) Editor crop: crop toolbar, presets, rotate/flip, Snap to edges, Revert to Original.
- S5 — (later) Style strip and key-repeat style cycling.
- S6 — (later) Whiteboard: one board on one display, survives a restart, scroll pans, paste/drop captures, dot grid optional.
- S7 — (later) Drawing overlay covers one display you pick.
- S8 — (later) FAQ details: Recognise Text rebindable, ⌘S Save, card shows the picture until hover.
- S9 — (later) Demo pixelate follows the app's new algorithm (cells of about 12 pt, each the mean of its cell).

## Tasks

- [x] T1 — S1 — inline — RED session.test/textTool.test → GREEN
- [x] T2 — S2 — inline — RED areas.test/prerender.test → GREEN
- [x] T3 — S3 — inline — RED backdrop.test/prerender.test → GREEN; checked in a browser at 1360 and 390 px
- [x] T4 — S4 — inline — RED prerender.test → GREEN; scene checked in a browser at the start and the rest of its cycle
- [x] T5 — S5 — inline — RED styleStrip.test → GREEN; strip and four modes checked in a browser (live boxes and renderCapture)
- [x] T9 — S9 — inline — RED pixelate.test → GREEN; capture and live box checked in a browser
- [x] T6 — S6 — inline — RED prerender.test → GREEN; scene checked at turn, pan and rest (reduced motion)
- [x] T7 — S7 — inline — RED prerender.test → GREEN
- [x] T8 — S8 — inline — RED prerender.test → GREEN
- [x] T11 — Settings Between sessions copy — inline — RED CopyPassCaptionTests → GREEN
- [x] T10 — README: whiteboard and Drawing pane lines out of date — inline — structural readback

## Log

- L1 (2026-12-06): "en un worktree nuevo trabaja en revisar que tiene la landing y lo que hay actualizar desde que la actualizamos"
- L2 (2026-12-06): audit delivered; recommended starting with the `N` key + redaction copy, then a Backdrop section. User: "si y cuando termines seguimos con el resto"
- L3 (2026-12-06): T1+T2 in ace23db; T3 adds the interactive backdrop section after Captures (8 rich gradients, own blur, 8 ratios, 3×3 position, padding, shadow). Next: S4–S9.
- L4 (2026-12-06): user: "si, seguí con el crop del editor". T4 rewrites the editor card scene (crop toolbar, whole picture framed, 16:9 tightens, thirds grid, capsule handles, dim) and its copy.
- L5 (2026-12-06): user: "si, seguí con la barra de estilos". T5: demo/styleStrip.ts ports ToolStyleStrip; the demo strip sits under the bar; a second key press cycles; blur marks keep Pixelate, Blur (secure), Blur (smooth) or Black Out. Note: the ego browser has a keyboard extension that swallows keydown, so keys were verified by unit tests and the capture by calling renderCapture in the page.
- L6 (2026-12-06): user: "si, seguí con el pixelado". T9: demo/pixelate.ts follows PixelateEffect (12 pt blocks, 8 px floor, lattice from the box corner, whole-cell mean); seeded windows and markSeed removed.
- L7 (2026-12-06): user: "si, seguí con el whiteboard". T6: board card copy (one board on the opening display, paste/drag, turn and stack, scroll pans, survives quit and restart, verified in 98f069f) and scene (second capture turns by its knob, page pans). Found: README still says the board lasts until a restart / is never written to disk; out of scope here, reported to the user.
- L8 (2026-12-06): user: "si, seguí con los dos y el README". T7: Steps copy, the sheet covers the display under the pointer or the one picked in Settings (OverlayDisplay.standard = .pointer). T8: FAQ card hover/click, Recognise Text rebindable, editor Save ⌘S rebindable. T10 added for the root README.
- L9 (2026-12-06): T10 README: whiteboard row (layers, sources, frame/knob, arrange keys, what persists), Drawing pane (one display), storage paragraph (board durable, gated by sessionPersistenceEnabled). Found: SettingsView keepMarksRowDetail still says the board survives "until the Mac restarts" (app copy, out of scope, reported).
- L10 (2026-12-06): user: "si, arreglá el texto de Settings también". T11: DrawingPane.keepMarksRowDetail says marks stop at a restart and the board pages survive one; turning it off drops sessionStore and boardStore (OverlayController), so "discards what was stored" holds. RED CopyPassCaptionTests → GREEN; headless suite 1259 tests, 0 failures.

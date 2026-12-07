# Landing demo mirrors the capture card
Objective: the browser demo's capture card looks and behaves like the app's card in HEAD (backlog: "The landing demo mirrors the card and the bar").
Branch: feat/landing-demo-mirror (worktree landing-demo-mirror). Delivery: ask-on-risk. Runner: landing vitest + tsc, visual check in ego-browser.

## Specs
- S1 Backlog entry, verbatim: "the marketing demo under `landing/` draws its own copy of the capture card and the bar. The card grew a 26 pt action strip and the bar's inks now fold, so the demo's mirror of both is out of date."
- S2 Mapped against HEAD (explorer, 2026-12-07): the strip was replaced; the app card (`Sources/Stare/CaptureCard.swift`) is a fixed 190×126 picture (fitted, blurred dimmed backdrop), hover layer (scrim, 0.16 s fade) with close (top-left), Pin to screen (top-right), lock Keep open (bottom-left), secondary action (bottom-right), a centred Save/Copy/Show in Finder pill, the hint "Click to edit · drag to share" that names the control under the pointer, and a countdown ring as its only border (5 s, frozen on hover, resumes with ≥1.5 s, full while locked; `CaptureCardCountdown.swift`). A drop into another app closes an unlocked card.
- S3 The bar: the demo's horizontal ink row already matches; the fold is the vertical bar's 2×4 grid, which the demo has no vertical bar to show. Nothing to change; the backlog entry closes with that note.
- Assumption (browser stand-ins): Save downloads the PNG; Copy/Copy again writes it to the clipboard; Show in Finder opens the image (tooltip says so); Pin to screen floats the image over the pretend screen (drag to move, ✕ to close); the click opens the image, so the hint reads "Click to open · drag to share".

## Tasks
- [x] T1 S2 — card model in demo/card.ts (size, fit, countdown, actions) with tests — inline — RED 9 failing, GREEN 12/12
- [x] T2 S2 — CaptureCard component, symbols, floating pin — inline — checked in browser: rest/hover/hint/lock/pin/drag
- [x] T3 S1 S3 — backlog entry closed — inline

## Log
- L1 2026-12-07 user: "vamos con 3 y despues con 2" (3 = this backlog entry, 2 = SEO review)
- L2 Explorer map (see S2/S3). Route: inline, one unit.
- L3 Browser check found two bugs, fixed: the card read Copy instead of Copy again (the clipboard resolved before the card existed); the floating capture would not drag (hono renders draggable={false} as no attribute, so the image started a native drag).

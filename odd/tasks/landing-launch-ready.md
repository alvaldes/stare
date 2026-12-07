# Landing launch-ready
Objective: the landing behaves right on and after the 15 December release, plus three improvements and a mise way to preview both states.
Branch: docs/landing-catch-up (worktree landing-catch-up). Delivery: ask-on-risk. Runner: landing vitest + tsc, visual check in ego-browser.

## Specs
- S1 The download button's tooltip stops saying "Stare has not been released yet. Follow it on GitHub." once a release exists (proposal item 1).
- S2 The hero pill stops saying "In development" once the release is out (proposal item 2).
- S3 Before the release the main button leads somewhere useful instead of a disabled-looking "Coming soon" (proposal item 3: "Star on GitHub" or "Watch for the release").
- S4 Phones (below the desktop layout) see a picture in the hero: a small version of the scene (proposal item 4).
- S5 The og:image says when Stare comes out, "Out December 15" (proposal item 5).
- S6 "quiero una opcion con mise para correr normal como ahora y otra para ver como se veria ya lanzada".
- Assumption: tests pin the clock, so they keep passing after 15 December.

## Tasks
- [x] T1 S1 S2 S3 — release state of button, pill, countdown; SSR and client — inline — RED 4 failing, GREEN 173/173
- [x] T2 S4 — compact hero scene below lg, drop the tablet arrow — inline — RED/GREEN 174/174, checked at 340/375/768/1024
- [x] T3 S5 — og release line — inline — RED/GREEN, sample rendered and checked
- [x] T4 S6 — mise tasks + dev-only launched preview — inline — both tasks run; launched checked in browser (no countdown, Out now, Download for Mac, tooltip names 0.5.0)

## Log
- L1 2026-12-07 user: "haz los 5 y cuando termines quiero una opcion con mise para correr normal como ahora y otra para ver como se veria ya lanzada"
- L2 Route: all inline (one person, shared files, each unit under ~150 lines; no Writer trigger).

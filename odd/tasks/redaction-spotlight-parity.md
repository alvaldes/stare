# Redaction and spotlight parity (CleanShot, backlog "Pixelate" 1-3 and "Spotlight")

Objective: the pixelate, the redaction modes and the spotlight's dim as CleanShot's reference media
show them. Branch `feat/redaction-spotlight-parity` (off `main`, build 42). Delivery: `ask-on-risk`.
Runner: `Scripts/tests/serial-test.sh`.

## Specs

The owner chose "siguen con las 2" for the backlog's remaining measured items (odd/backlog.md,
"CleanShot parity, measured"), quoted verbatim:

- **S1** "Block size: today `blockSize(for:)` is half the box's shorter side, floored at 8 px
  (`PixelateEffect.swift:41-44`), so any box has at most 2 rows and a big box becomes a 2×2 mosaic.
  CleanShot's block does not depend on the box: about one text cap height, ~3 rows per text line (a
  528×72 px box in `redact.png` is a 22×3 lattice of ~24 px blocks)."
- **S2** "Block colour: today the mean of a half-block window at a seeded random spot
  (`PixelateEffect.swift:117-135`); CleanShot reads as the whole-cell mean, with softer in-between tones."
- **S3** "Modes: CleanShot's menu offers Pixelate, Blur (secure), Blur (smooth) and Black Out; Stare has
  `.blur` and `.randomizedPixelate` (`Stroke.swift:28-34`). Add Black Out and the secure/smooth blur split."
- **S4** "Spotlight (`Sources/StareCore/MarkRenderer.swift:33`): the dim is black at 0.55; CleanShot's
  `spotlight.png` is a light wash, about 0.2 (estimated)."

Assumptions (marked; revisit if the owner disagrees):
- A1: re-measured 2026-12-06 from `redact.png`: the lattice starts at the box's edge, blocks 24 px in a
  760 px image; taken as 12 pt × the picture's scale (24 px at 2×), floored at 8 px.
- A2: "Blur (smooth)" is today's gaussian, unchanged (existing marks keep their pixels); "Blur (secure)"
  is the pixelate blurred over, so no original detail survives under the soft look. Black Out paints the
  mark's area solid black.
- A3: re-measured `spotlight.png`: an overlay of rgb(27, 32, 32) at alpha 56/255 (0.22) with a hard
  edge. Only the weight changes (0.55 → 0.22); the feather stays, not asked for.
- A4: the four modes live where the choice lives today (Settings → Redaction), in CleanShot's order.

## Tasks

| ID | Specs | What | Route | Status | Commit |
|----|-------|------|-------|--------|--------|
| T1 | S1, S2 | Pixelate: fixed 12 pt block, whole-cell mean | inline | done | (this commit) |
| T2 | S3 | Black Out and Blur (secure) modes, Settings picker | inline | done | (this commit) |
| T3 | S4 | Spotlight dim 0.22 | inline | done | (this commit) |

Route evidence: one file family (StareCore redaction + the Settings row), no parallel units; inline.

## Log

- **L1** (2026-12-06) Owner: "siguen con las 2 y cuando esten listas me avisas y pruebo en el build las 2
  juntas".
- **L2** (2026-12-06) T1-T3 done. RED: `PixelateEffectTests` failed to compile (no `blockSize(scale:)`);
  `RedactionDispatchTests` failed to compile (no `secureBlur`, `blackOut`, `menuOrder`); the spotlight
  classes failed at 0.45 against 0.78 (12 assertions). GREEN: `PixelateEffect` tiles from the box's
  corner with `blockPoints` 12 × scale (floor 8 px) and the whole cell's mean; the per-mark seed and
  `Stroke.redactionSeed` are gone (nothing random is left to seed). `MarkRenderer.redactionPatch` adds
  Blur (secure) (pixelate, then the gaussian) and Black Out; the Settings row lists
  `RedactionStyle.menuOrder`. The editor's block follows the picture (`pictureBlockScale`, the backing
  scale), never its zoom or window size, on the canvas and in the save (`MarkCompositor.composite`
  `blockScale:`), so `RedactionParityTests` still saves the same pixels zoomed and fitted. Spotlight
  weight 0.22. Checks: `--headless` green (627 + 1232); 13 redaction/spotlight/Settings on-screen classes
  green; full run 1320 with only the known `AreaCaptureGuidesViewTests` failure.
  Tradeoff for the owner: the whole-cell mean on a box-aligned grid is the plain pixelate the earlier
  review hardened against (`R1-pixelate-predictable-offsets`); at 12 pt blocks no glyph fits in a block,
  but for numbers or short secrets Blur (secure) or Black Out are the safe choices.
- **L3** (2026-12-06) Owner skipped the native review for 3000244 ("Skip this time"). Independent verify
  (baseline 44a73f0): S1-S4 pass; `.blur` byte-identical to the baseline everywhere; each Pixelate and
  Blur (secure) block proven to be exactly its cell's mean (in-cell shuffle leaves the bytes unchanged);
  Black Out opaque. One gap fixed: the editor took the window's screen scale, so a Retina capture edited on
  a 1× display got half the block. RED: `PixelateEffectTests` failed to compile (no `pictureScale`).
  GREEN: `PixelateEffect.pictureScale(displayScales:)`, the densest connected display (2× when none), so
  the block never shrinks below the spec and the save no longer depends on the window's screen. The
  verifier's asserting probes are committed as `RedactionStrengthTests` (6). `--headless` green (627 + 1239).
  Advisories kept: Blur (secure)'s blur radius follows the editor's fit scale, as Blur (smooth)'s always
  did; a 1× capture on a mixed setup gets the coarser 24 px block.
- **L4** (2026-12-06) Owner: "instalado y probado" (build 43).

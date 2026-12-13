# Pressure pen: a freehand tool that follows a tablet stylus

Feature branch: `feat/pressure-pen`. Delivery: ask-on-risk. Runner:
`Scripts/tests/serial-test.sh --headless` (on-screen classes by `--filter`).

## Specs

**S1 — The pen gets a pressure style.** Owner: *"estoy usando ahora una tableta
grafica y quiero darle soporte a stare a este tipo de objetos. No se bien que hay
que tener en cuenta pero si agregar otro tipo de pen sensible a la presion de pen
de la tablet."* With the pressure style armed, the pen's line gets thicker as
the stylus presses harder and thinner as it lifts, point by point. The plain
pen is unchanged. (Revised by L4: a style of the pen, not a tool of its own.)

**S2 — A mouse or trackpad still draws.** Without a tablet, the event pressure
is a constant 1, so the stroke draws at the tool's full width, evenly.
(Assumption: no settings for the width curve in this first cut.)

**S3 — The pressure is part of the mark.** The per-point pressures persist with
the mark (the drawing archive, the board, the capture editor's marks), and a
document saved before the field existed still decodes. Move, scale, rotate,
undo/redo and the eraser keep working on the new mark.

**S4 — `P` toggles it, like the blur's modes.** Owner (L4): *"no quiero que sea
con 'I' sino que al presionar 'p' se pase de uno al otro como en el blur"*. The
first `P` arms the pen; each next `P` toggles plain/pressure. A click on the
pen opens its style strip (Plain, Pressure); the pen's cell shows the
pressure glyph while it is armed. No tool and no key of its own.

## Tasks

| ID | Specs | Route | Status | Evidence |
| --- | --- | --- | --- | --- |
| T1 | S1, S2, S3 | inline | done | PressurePenTests RED (no API) → GREEN |
| T2 | S1, S2, S4 | inline | done | full suite green (1371 UI + 1289 core) |
| T3 | S1, S4 | inline | done | headless green; toggle + overlay drag tests |

T1: StareCore — model, pressure capture in `DrawingSession`, variable-width
geometry, renderer, persistence. T2: the surfaces — event pressure from the
overlay, board and editor; registration in toolbar, shortcuts, cursor.

## Log

**L1 (2026-12-13, owner, verbatim):** "estoy usando ahora una tableta grafica y
quiero darle soporte a stare a este tipo de objetos. No se bien que hay que tener
en cuenta pero si agregar otro tipo de pen sensible a la presion de pen de la
tablet."

**L2 (2026-12-13):** mapped: no code reads `NSEvent.pressure`; strokes are
`[CGPoint]` drawn at one fixed per-tool width. The variable width is drawn as a
union of convex capsules (two circles and their outer tangents) between
consecutive samples of the smoothed curve, filled with nonzero winding.

**L3 (2026-12-13):** done in one work unit. Pressure is read only from tablet
events (`NSEvent.subtype == .tabletPoint`); mouse and trackpad give 1, so a
Force Touch click never thins the line. A release reports no pressure, so the
last point keeps the drag's. Regression found by the existing toolbar tests:
`upgradingUncustomised` required an empty pool, and normalisation now puts the
new tool there, so an untouched v0.5 bar would have stopped upgrading; the
check now ignores tools v0.5 never knew. The tool ships behind the `⁞` on a
fresh install (the lean bar stays as it was) and on any saved bar; key `I`
arms it anywhere.

**L4 (2026-12-13, owner, verbatim):** "funciona pero un detalle es que no quiero
que sea con 'I' sino que al presionar 'p' se pase de uno al otro como en el
blur"

**L5 (2026-12-13):** T3 reworks S1/S4: `Tool.pressurePen` is gone; the
pressure is `ToolStyles.pressure` (the pen's strip and its key pressed again,
through `EditorState.pressToolKey`, the blur's path). A pen mark with
`pressures` is pressure ink (`Stroke.isPressureInk`). The toolbar layout, the
shortcut map and the cursor set are back to their pre-feature state, so the
upgrade-check change of L3 is reverted too. A mark stored under the brief
`"pressurePen"` tool restores as pressure ink. The style is armed state like
the fill and the head: not persisted across launches.

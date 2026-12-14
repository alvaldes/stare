# Tool size: `[` and `]` change the size of every tool

Feature branch: `feat/tool-size-keys`. Delivery: ask-on-risk. Runner:
`Scripts/tests/serial-test.sh --headless` (on-screen classes by `--filter`).

## Specs

**S1 — `[` and `]` step the armed tool's size.** Owner: *"tenemos que pensar en
la mejor forma de agregar '[' ']' para cambiar el grosor/size del todos los
tools."* `]` one step larger, `[` one step smaller, clamped at both ends. Six
steps: ×0.5, ×0.75, ×1, ×1.5, ×2, ×3; ×1 is today's look. Sized: pen (plain and
pressure ink), highlighter, line, arrow (shaft and head), rectangle, ellipse,
laser, numbered step (badge), text (font size). Blur, spotlight, eraser and
select have no size; the keys only say so.

**S2 — Each tool remembers its own size.** Owner (L2): *"por herramienta"*.
The pen's size and the highlighter's are separate values. Armed state for the
running app, like the other styles (assumption: not persisted across launches).
Text keeps its existing rule (S15: the next text starts at the last one's
size); `[`/`]` with text armed step that remembered size.

**S3 — The size is part of the mark.** A mark keeps the size it was drawn with
through undo/redo, move/scale/rotate, the archive and the board; a document
saved before the field existed draws exactly as before.

**S4 — With marks selected, `[`/`]` resize them.** One undoable step for the
whole selection; marks without a size are left alone.

**S5 — Feedback.** A brief hint names the tool and the step ("Pen size 4/6").

**S6 — Both surfaces.** The drawing overlay and the board, and the capture
editor (its tools; text is not offered there).

## Tasks

| ID | Specs | Route | Status | Evidence |
| --- | --- | --- | --- | --- |
| T1 | S1, S3 | inline | done | MarkSizeTests RED (no API) → GREEN |
| T2 | S1, S2, S4, S5, S6 | inline | done | ToolSizeStateTests; overlay + editor key and undo tests |

## Log

**L1 (2026-12-13, owner, verbatim):** "tenemos que pensar en la mejor forma de
agregar '[' ']' para cambiar el grosor/size del todos los tools."

**L2 (2026-12-13, owner, verbatim):** "por herramienta" (answering: one size
shared by every tool, or a size per tool).

**L3 (2026-12-13):** done. The weight rides `Stroke.weight` for the line tools;
a badge and a text carry their size in `badgeSize`/`textSize`, so resizing them
scales about the centre (`MarkTransform.scaled`). `⌥` is allowed with the
brackets: Spanish layouts type them with it, and `characters` already resolves
the layout. Gap against S5: the capture editor has no hint surface, so there
the keys work silently (the toolbar shows no size either). Not persisted
across launches (S2 assumption).

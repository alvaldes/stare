# Board images survive the quit

Feature branch: `feat/board-image-persistence`. Owner decision 2026-12-04 (`5. usa lo
recomendado`): the shape the backlog recommended — the layer stores its identity and
its placement, the history stays the owner of the pixels.

Today marks come back and images do not: `PersistedBoardPage` carries `strokes`,
`background`, `offset` and `zoom`, and the image stack is deliberately left out
(`WhiteboardPages.swift:985-990`: "it lives as long as the session, like the pages,
and is never written to disk").

## Specs

**S1 — Where an image was, it comes back.** Draw on the board, put captures on a page,
quit Stare completely, open it again: the marks come back as they always have, and now
the images come back too — on the page they were on, in their rect, their rotation and
their stacking order. Backlog entry as the owner approved it: *"draw on the board,
insert a capture, then quit Stare completely and open it again: the marks come back,
the images are gone."*

**S2 — The archive carries placement, never pixels.** A persisted layer is
`{layer id, rect, rotation, order, source}`. No PNG bytes enter the archive: the
archive is one JSON blob in the defaults domain (`PreferenceStore.swift:105`,
`:169-170`), and a page with ten captures would put tens of megabytes into it on every
board open and close.

**S3 — The history owns the pixels.** A capture's source is the persisted history's
file name (`Sources/Stare/CaptureHistory.swift`, `index.json` + `captures/`, 50 entries
in Application Support), resolved through `CaptureHistoryStore.image(for:)`. A file
dropped from Finder keeps its path as its source. Nothing else is a source.

**S4 — A missing pixel source costs that layer only.** If the history entry was
evicted, the history was cleared, or the file is gone, the layer is skipped on restore,
the other layers still restore, the page stays usable, and the skip is logged. No empty
placeholder, no half-built layer, no crash.

**S5 — The capture's identity reaches the board.** Today it cannot: the pick path
reduces a history entry to a `CGImage` (`CaptureHistoryPanel.swift:715`,
`OverlayController.swift:1065`), and the card's drag payload is PNG data plus a temp
file (`CaptureFile.swift:150-180`). The identity travels with the capture into the
board: from a history pick, and from a capture dragged off the card. A layer created
without an identity is a layer that cannot survive, and that is what S6 says out loud.

**S6 — A foreign clipboard image does not survive, and the code says why.** ⌘V of an
image that came from nowhere (no history entry, no file) puts it on the page for the
session only. `WhiteboardView.pasteFrom` and the model say so in the code that decides
it, instead of leaving the next reader to guess.

**S7 — Nothing else moves.** Marks, undo/redo, the single-board rule and the archive's
own boot lifetime are untouched: a machine restart still starts the whiteboard fresh,
because the archive is boot-scoped (`PreferenceStore.swift:143-158`) and the image
records ride in the same archive. Images are no worse than marks, never better.

**S8 — Tests and suite.** New tests pin S1, S3, S4 and S5 (a layer restores with its
rect and order; a layer whose PNG is gone is skipped while its neighbours restore; a
capture's identity survives the trip from the history pick and from the card's drag).
`Scripts/tests/serial-test.sh --headless` passes; a class that shows a window goes in
the list only through `Scripts/tests/screen-audit.sh`.

## Tasks

- T1 — S2: `PersistedBoardImage` in `WhiteboardPages.swift` and the richer
  `PersistedBoardPage.images` + `layerOrder`, with `persisted` / `init(persisted:)`
  carrying them. Commit: `feat(board): a page stores where its images are`.
- T2 — S3, S4: resolve a layer's bytes from the persisted history store (or a Finder
  path) on restore, skip a missing one and log it. Commit: `feat(board): the images come back, the missing ones are skipped`.
- T3 — S5: thread the capture's durable identity from the history pick and from the
  card's drag payload into `BoardImage` (a second init that keeps an id and takes a
  source). Commit: `feat(board): a capture carries its identity onto the page`.
- T4 — S6: the clipboard path states its limit in code. Commit rides with T3.
- T5 — S8: the tests. Commit: `test(board): pin the image layer's persistence`.
- T6 — S7: verify nothing else moved (marks, undo, single board) and run the suite.

## Log

- **L1 (owner, 2026-12-04, verbatim):** "5. usa lo recomendado" — answered to the
  backlog's three shapes, of which the recommended one is: "the capture's identity
  (history entry id / file name) plus its rect, restored from the history store on
  load — no pixels in the archive, the archive stays small, and a capture deleted from
  the history simply comes back missing".
- **L2 (evidence, 2026-12-04):** the in-memory `Sources/StareCore/CaptureHistory.swift:21`
  ("in memory only — nothing is written to disk, nothing survives an app quit") cannot
  be the source. The on-disk one can: `Sources/Stare/CaptureHistory.swift:19-21`,
  `:31` (cap 50), `:134-143` (`image(for:)` decodes from disk, nil when the file is
  gone), `:75-83` (Application Support root).
- **L3 (evidence, 2026-12-04):** no layer carries an identity today —
  `BoardImage.swift:40-45` always makes a fresh `UUID` and holds only `image`, `rect`
  and `rotation`; the pick path drops the entry (`CaptureHistoryPanel.swift:709-717`),
  and the card's drag payload is PNG data plus a swept temp file
  (`CaptureFile.swift:150-180`).
- **L4 (decision, 2026-12-04):** the restore seam is `OverlayController.board(for:)`
  right after `WhiteboardPages(restoring:fallbackBackground:)` and before
  `buildBoardCanvases`, so the first frame already has the layers — `WhiteboardView`
  never reads `images` at init and paints layers by id at draw time
  (`WhiteboardView.swift:280-291`), so a later attach would also work but would show a
  blank first frame.
- **L5 (limit, 2026-12-04):** the archive is boot-scoped by design
  (`PreferenceStore.swift:143-158`), so a machine restart starts the board fresh, marks
  and images alike. That is the existing contract, not a regression this feature
  introduces; S7 keeps it that way.

## Log (cont.)

- **L6 (verification, 2026-12-04):** the independent verifier held every spec and
  reproduced the archive's compat from both sides (an older build reads the new
  archive, a legacy page round-trips value-equal, `encode(decode(encode))` is
  byte-identical), plus the gap case, the junk-token case and the store's reach.
  Two defects fixed in `fc1984d`: a malformed image record used to throw and take
  the whole archive with it (marks and pages of every display read as fresh), and
  the identity tests clobbered the owner's clipboard through
  `NSPasteboard.general`.
- **L7 (product consequence, for the owner):** the persisted history keeps the
  newest 50 entries, so a layer stops surviving after **50 further captures** —
  at the next board open S4 skips it and the re-save drops its record. Measured,
  not estimated. Pinning the entries a board names (or raising the cap for them)
  is a separate decision, not taken here.
- **L8 (not verified):** a live UI round trip (paste → quit → reopen) and a real
  Finder drag onto a live board were not executed; the model seam is pinned by
  tests and the drag path by its payload tests.
- **L9 (native review, 2026-12-04):** assess said `reviewDue` (high risk), a fresh
  lineage `review-cf9d833be814b273` started, and its reviewer group was refused at
  admission **twice** for the same reason: the `review-risk` lens returns an
  incomplete JSON payload (first "3 objects opened, 2 closed" at byte 2395, then
  "2 opened, 2 closed" at byte 1872), while `review-resilience` and
  `review-reliability` produced complete payloads both times
  (5273 / 4259 bytes). The provider preserved the refused payloads under
  `.git/gentle-ai/rejected-results/review-cf9d833be814b273/`. Both refusals name
  the same cause on the same lens and model (`nan/glm5.3-flash`), so this is a
  provider defect, not a candidate defect and not something a third submission
  would fix: not retried. The lineage never reached a verdict.

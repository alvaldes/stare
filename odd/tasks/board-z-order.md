# Board stacking order — the model the owner decided, and the branch it shipped on

This is the document `odd/tasks/board-multi-image.md` points at for the stacking-order
model. The frame-and-rotation work that rode the same branch has its own document,
`odd/tasks/image-frame-rotation.md`; that material also sat here as a stale copy whose
tasks still read `pendiente` after they had shipped, and it is gone.

## Specs

**S1** — What Excalidraw actually does (checked 2026-12-02 against
`packages/excalidraw/actions/actionZindex.tsx` and PR #784): it does **not** raise an
element on selection. The stacking order is stable and the user changes it with four
explicit actions in the context menu, with these macOS keys: **Bring Forward `⌘]`**,
**Send Backward `⌘[`**, **Bring to Front `⌥⌘]`**, **Send to Back `⌥⌘[`**. Marks and
images live in that one order.

**S2** — The owner's decision (2026-12-02), verbatim: *"esta decidido el modelo
excalidraw explicito"* — the four actions, those four keys, **no auto-raise on select**.
The alternative (raise on selection) is dropped: it breaks the stable order every time
someone clicks to edit something they wanted to keep at the bottom.

**S3** — The stacking order is one list for both kinds. `WhiteboardPages.zOrder` is the
single order marks and image layers share, and the four actions are its only writers;
`WhiteboardView` draws that order, hit-tests in it and names what a selection is from it
(`Sources/StareCore/WhiteboardPages.swift`, `Sources/Stare/WhiteboardView.swift`, with
the key routing in `Sources/Stare/OverlayController.swift`).

## Log

L14. Slices de entrega, para cuando se publique: esta rama acumula cuatro unidades revisables por
separado — (1) el orden de apilado (`f7d5378`, `46aef71`, `2156574`, `ffefb80`, `a746767`, `42af718`,
`4620bc8`), (2) la captura que no se pega sola (`6bcd8c7`), (3) el permiso sin sonda (`d99823c`,
`6ff5a63`, `ba155b0`), y (4) el marco y la rotación de la imagen, que tiene su propio doc
(`odd/tasks/image-frame-rotation.md`). Van como PRs encadenados, no como uno solo.

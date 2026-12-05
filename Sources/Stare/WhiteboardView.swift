import AppKit
import UniformTypeIdentifiers
import StareCore

/// The opaque whiteboard layer (T6/S3): pages with their own marks, background
/// colour and pan offset over an endless canvas. It reuses the overlay's whole
/// input path through the page-space hooks (`panOffset`, `pagePoint`), painting
/// only what differs: a solid background per page and the panned marks.
///
/// Stroke points are stored in page space (top-left origin, `CoordinateMapping`
/// conventions), so panning and display changes never move existing marks.
/// Every session change flows into `board` through the sink the base class
/// calls, so the board stays authoritative without write-back sync.
/// Not `final` so the self test can record the dirty rects the board's own
/// click path invalidates.
class WhiteboardView: OverlayView {
    /// The pages of this display; owned by the controller so they survive
    /// closing the board.
    let board: WhiteboardPages
    /// Page changes reach the toolbar's indicator through this.
    var onPageChanged: (() -> Void)?
    /// Structural page changes (⌘⌫ delete, ⌥← ⌥→ reorder) reach the
    /// controller through this as a mapping from each page's old index to its
    /// index after the change — nil when the page no longer exists — so the
    /// page-carrying history entries follow the pages they name instead of
    /// sliding onto a neighbour's slot (T4/S5, T6b/S8).
    var onPageStructureChanged: (((Int) -> Int?) -> Void)?
    /// Space is held: drags pan the canvas instead of drawing.
    private var isSpacePanning = false
    /// Middle-button drag pans the canvas too.
    private var isMiddlePanning = false
    private var lastPanPoint: CGPoint?
    /// ⌘ + scroll is zooming (S1/S3): a zoom cursor shows while the gesture
    /// runs and is cleared when it ends.
    private var isZoomScrolling = false
    /// The direction the last applied ⌘ + scroll step zoomed: its sign picks
    /// which magnifier cursor shows.
    private var lastZoomScrollDelta: CGFloat = 0
    /// The ⌘ + scroll gesture's own state machine (v0.5/S2): the direction
    /// lock and the momentum rejection live in `ScrollZoom.Gesture`
    /// (StareCore), and the view only consults it.
    private var scrollZoomGesture = ScrollZoom.Gesture()
    /// The gesture in flight started as a ⌘ zoom, so the momentum tail that
    /// follows its `.ended` belongs to the zoom and must not coast the pan
    /// (`BoardScrollPan.Event.coastedFromZoom`). Set by a zoom event, cleared
    /// by the first plain scroll after it.
    private var scrollGestureWasZoom = false

    init(frame: NSRect, state: EditorState, board: WhiteboardPages, onEscape: @escaping () -> Void) {
        self.board = board
        super.init(frame: frame, state: state, onEscape: onEscape)
        boardSink = { [weak self] session in self?.board.adopt(session) }
        // A canvas can join a board that already has pages — a rebuild (S7)
        // or a display change rebinds the canvas while the board keeps its
        // one shared page set, and reopening the board finds the session's
        // pages. Present what the board holds, never an empty page; later
        // changes flow back through the sink, so the page stays authoritative.
        session = board.currentPage.session
        // Drags land on the board now: the history's own payload (PNG bytes and
        // the file), and a file dragged in from Finder.
        registerForDraggedTypes([.png, .tiff, .fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("WhiteboardView is created in code only")
    }

    /// The plain overlay has no pages — `historyPage` stays nil there. The
    /// whiteboard names whichever page is presented when an entry is created,
    /// which is where its clear or batch move happened.
    override var historyPage: Int? { board.currentIndex }

    /// The Escape clear (T4/S5) at the view layer: the clear is an edit of
    /// the page it happened on, so the redo history of the view's page records
    /// forks here too — the same rule the controller applies to its global
    /// redo order — and the clear is recorded on this page for the plain
    /// (bare-view) pop path. The controller's entry-driven routing carries
    /// the page itself and does not consult these records.
    override func clearForUndo() -> Bool {
        let page = board.currentIndex
        let removedAny = super.clearForUndo()
        guard removedAny else { return false }
        clearRedoPages.removeAll()
        batchRedoPages.removeAll()
        clearUndoPages.append(page)
        return true
    }

    /// A committed group move (T6b/S8) at the view layer: recorded on the
    /// page it happened on for the plain pop path, with the same redo fork
    /// the clear keeps.
    override func noteBatchCommitted(_ strokes: [Stroke]) {
        batchRedoPages.removeAll()
        clearRedoPages.removeAll()
        batchUndoPages.append(board.currentIndex)
        super.noteBatchCommitted(strokes)
    }

    override var panOffset: CGSize { board.currentPage.offset }

    /// T5/S5: the board shows the current page's zoom.
    override var zoom: CGFloat { board.currentPage.zoom }

    // MARK: - Blur of the board's own content (S1)

    /// A blur mark on the board diffs the board's own content: the page colour
    /// and the marks painted before it. It never shows the desktop behind the
    /// board, never reads live frames and never needs Screen Recording — the
    /// drawing overlay keeps reading the screen through the same tool, decided
    /// by which surface the mark lives on. The beneath image is composed
    /// exactly the way the board capture composes the page
    /// (`MarkCompositor.composite` with `diffusesContent` over the page's
    /// solid background, marks moved into view space by the pan), so the live
    /// view and the capture agree by construction, and the blur's crop is
    /// taken at the mark's place in draw order: marks painted after it are not
    /// in the image and stay sharp on top.
    override func blurSource(for stroke: Stroke) -> (image: CGImage, pixelsPerPoint: CGFloat)? {
        guard let image = boardContentBeneath(stroke) else { return nil }
        return (image, boardBlurScale)
    }

    /// View points to image pixels for the beneath image: the board window's
    /// backing scale, the same scale the page capture composes at.
    private var boardBlurScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
    }

    /// The board never needs frames for its blur, so it never reports blur
    /// interest to the frame source (S1: no frames, no Screen Recording).
    override var hasLiveBlurMarks: Bool { false }

    private struct BeneathKey: Equatable {
        let strokes: [Stroke]
        let background: BoardBackground
        let isDark: Bool
        let transform: BoardTransform
        let scale: CGFloat
        let size: CGSize
        // Identity and rect, never the pixels: the cache is compared per
        // paint, and CGImage equality is not per-frame work. One entry per
        // layer, in paste order — a paste, a move or a delete changes the key.
        let imageIDs: [UUID]
        let imageRects: [CGRect]
        /// The order the layers under the mark were composed in (T2b/S2): the
        /// same marks and images interleave differently after an arrange, so
        /// the cached pixels cannot survive one.
        let layerOrder: [BoardLayer]
    }

    /// Cache of the beneath image: dragging a blur mark repaints per frame,
    /// and the content beneath it only changes when the page's marks,
    /// background, pan, scale or size change — all of which are in the key.
    private var beneathCache: (key: BeneathKey, image: CGImage)?

    /// The page as it is rendered beneath `stroke`: page colour, the page's
    /// image layer (T2b/S2) and every committed mark before it in draw order
    /// (the mark being dragged sits above everything already committed). The
    /// layer is composited into the base before the marks, exactly the way the
    /// board capture does it, so the live view and the capture agree by
    /// construction and a blur mark diffuses the image the way it diffuses
    /// marks. The pan is applied here the same way the capture applies it, so
    /// the image covers view space and the view's crop lands where the board
    /// shows the patch.
    private func boardContentBeneath(_ stroke: Stroke) -> CGImage? {
        guard bounds.width >= 1, bounds.height >= 1 else { return nil }
        let scale = boardBlurScale
        let isDark = isDarkAppearance
        let page = board.currentPage
        // What a blur diffuses is what sits UNDER it in the page's one order
        // (T2b/S2) — an image the user brought above the mark is not there. The
        // mark being dragged is not committed yet, so it holds no place in the
        // order and every layer is beneath it.
        let under: [BoardLayer]
        if let active = session.active, active.id == stroke.id {
            under = page.zOrder
        } else {
            under = page.layersBeneath(.mark(stroke.id))
        }
        let strokesByID = Dictionary(session.strokes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let imagesByID = Dictionary(page.images.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let beneathKey = BeneathKey(
            strokes: under.compactMap { layer in
                if case let .mark(id) = layer { return strokesByID[id] }
                return nil
            },
            background: page.background,
            isDark: isDark,
            transform: page.transform,
            scale: scale,
            size: bounds.size,
            imageIDs: page.images.map(\.id),
            imageRects: page.images.map(\.rect),
            layerOrder: under
        )
        if let cached = beneathCache, cached.key == beneathKey { return cached.image }
        guard let base = page.background.captureBase(
            width: Int(bounds.width * scale),
            height: Int(bounds.height * scale),
            isDark: isDark
        ) else { return nil }
        // Walked once, in the page's order: marks compose in runs so each blur
        // diffuses only what is already beneath it, and an image between two
        // runs lands between them — the live view and the capture reach the
        // same pixels by construction, not by two rules that have to agree.
        var current = base
        var pending: [Stroke] = []
        func flushMarks() -> Bool {
            guard !pending.isEmpty else { return true }
            guard let composited = MarkCompositor.composite(
                marks: pending,
                over: current,
                scale: scale,
                diffusesContent: true,
                offset: page.offset,
                zoom: page.zoom
            ) else { return false }
            current = composited
            pending.removeAll()
            return true
        }
        for layer in under {
            switch layer {
            case let .mark(id):
                guard let mark = strokesByID[id], mark.id != stroke.id else { continue }
                pending.append(mark)
            case let .image(id):
                guard let image = imagesByID[id] else { continue }
                guard flushMarks() else { return nil }
                guard let next = image.composited(over: current, transform: page.transform, scale: scale)
                else { return nil }
                current = next
            }
        }
        guard flushMarks() else { return nil }
        beneathCache = (beneathKey, current)
        return current
    }


    // MARK: - Appearance (S4)

    /// Whether the effective appearance is dark: what a `.system` page colour
    /// resolves against. Exposed for the controller's capture path.
    var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// A page that follows the system changes colour with the theme: the
    /// repaint happens on the next frame, and the beneath-blur cache — keyed
    /// by the resolved colours of its time — cannot survive the flip.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        beneathCache = nil
        needsDisplay = true
    }

    // MARK: - Painting

    /// The page's solid base colour, then the Freeform-style dot grid (T6/S6):
    /// dots live in page space — they pan and zoom with the content — sit
    /// under every mark (this runs before `drawLayers`), and their colour
    /// reads on a white and a black page and on a system-following one. Only
    /// the dirty rect's dots are enumerated, so a per-frame paint stays cheap.
    /// The image layers are NOT here any more (T2/S2): each one paints from
    /// `drawLayers` at its own position in the page's stacking order, where
    /// marks can sit above or beneath it.
    override func drawBackground(in context: CGContext, dirty dirtyRect: NSRect) {
        context.setFillColor(board.currentPage.background.cgColor(isDark: isDarkAppearance))
        context.fill(bounds)
        drawDotGrid(in: context, dirty: dirtyRect)
    }

    /// The board's one stacked paint (T2/S2): `board.zOrder` decides, bottom
    /// first, where every layer paints — an image brought forward sits above
    /// the marks beneath it, a fresh mark lands on top, and the paint is
    /// exactly what the board's order reads. The transient marks keep
    /// painting first, beneath the committed ones, exactly as they always
    /// have; the transform set up, the priority per stroke and the pending
    /// marks on top are the base class's shared helpers, not a copied loop.
    override func drawLayers(in context: CGContext, dirty dirtyRect: NSRect) {
        let transform = viewTransform
        let pageDirty = transform.rect(toPage: dirtyRect)
        context.saveGState()
        context.concatenate(transform.cgAffineTransform)
        drawTransientMarks(in: context)
        for layer in board.zOrder {
            switch layer {
            case let .mark(id):
                guard let stroke = session.strokes.first(where: { $0.id == id }),
                      !stroke.tool.isTransient
                else { continue }
                drawCommittedMark(stroke, in: context, pageDirty: pageDirty)
            case let .image(id):
                paintPageImage(with: id, in: context)
            }
        }
        drawPendingMarks(in: context)
        context.restoreGState()
        // The selected capture wears the SAME frame a mark wears, painted above
        // every layer — the chrome brings its own view transform, so it is drawn
        // outside the page one (image-frame-rotation S1).
        if isBoardImageSelected {
            let images = board.currentPage.images
            for index in selectedImageIndices.sorted() where images.indices.contains(index) {
                drawSelectionChrome(
                    images[index].markSelection,
                    in: context,
                    withHandles: index == selectedImageIndex
                )
            }
        }
    }

    /// One image layer at its own position of the page's stacking order, in
    /// view space through the page transform like the marks. Its rect is
    /// drawn in the view's flipped space — and that is
    /// exactly why the pixels have to be unflipped first: the image comes
    /// top-down, so a plain `draw` lands it mirrored inside a correctly placed
    /// frame. The capture card and the editor's canvas undo the same flip.
    /// The dashed outline is the SELECTED layer's selection chrome: view-only,
    /// never captured (the capture composites the layers through
    /// `BoardImage.composited`, not through this paint) — and it stays with
    /// the selected layer, at the position the order gives it.
    private func paintPageImage(with id: UUID, in context: CGContext) {
        guard let layer = board.currentPage.images.first(where: { $0.id == id }) else { return }
        // Page space, not view space: the caller has already concatenated the
        // page transform, so the layer's own rect is its frame. Reading a view
        // rect here drew the capture a second time through the pan and the
        // zoom — invisible at identity, wrong the moment the board moved.
        let rect = layer.rect
        guard rect.intersects(viewTransform.rect(toPage: bounds)) else { return }
        context.saveGState()
        if layer.rotation != 0 {
            context.concatenate(Stroke.rotationTransform(around: layer.centre, by: layer.rotation))
        }
        // The view's flipped space: the pixels come top-down, so they have to be
        // unflipped before they land in a correctly placed frame.
        context.translateBy(x: 0, y: rect.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -rect.midY)
        context.draw(layer.image, in: rect)
        context.restoreGState()
    }

    private func drawDotGrid(in context: CGContext, dirty dirtyRect: NSRect) {
        // The dot grid is the board's own choice, on by default: off and the
        // page is one plain colour with nothing under the marks.
        guard state.boardShowsDotGrid else { return }
        let transform = viewTransform
        let spacing = DotGrid.pageSpacing(atZoom: transform.zoom)
        let pageDirty = transform.rect(toPage: dirtyRect)
        let dots = DotGrid.dots(in: pageDirty, spacing: spacing)
        guard !dots.isEmpty else { return }
        // A dot is a screen-sized circle: same size at every zoom.
        let radius = transform.pageLength(DotGrid.dotRadius)
        let path = CGMutablePath()
        for dot in dots {
            path.addEllipse(in: CGRect(
                x: dot.x - radius,
                y: dot.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
        }
        context.saveGState()
        context.concatenate(transform.cgAffineTransform)
        context.setFillColor(CGColor(gray: 0.5, alpha: 0.3))
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    // MARK: - Border (S2)

    /// The border is the board's own preference (S2): it is decided here,
    /// independently of the drawing frame — it can be on while the drawing
    /// frame is off and the other way round.
    override var showsEdgeFrame: Bool { state.boardShowBorder }

    override func showIntroHint() {
        showHint(
            "Whiteboard · ⌘← ⌘→ pages · ⌘⌫ delete · ⌥← ⌥→ move · ⌘0 reset · ⌘+ ⌘− zoom · ⌘B background · space-drag pan · esc clear page",
            seconds: 3.2
        )
    }

    // MARK: - Pages

    /// › — one page on, creating past the last one with an inherited background.
    func selectNextPage() {
        board.adopt(session)
        let created = board.selectNext()
        loadCurrentPage()
        Diag.log("board next page=\(board.currentIndex + 1)/\(board.count) created=\(created)")
    }

    /// ‹ — one page back; at the first page the board stays put.
    func selectPreviousPage() {
        board.adopt(session)
        board.selectPrevious()
        loadCurrentPage()
        Diag.log("board previous page=\(board.currentIndex + 1)/\(board.count)")
    }

    /// ⌘⌫ — deletes the current page. The board never goes empty: with a single
    /// page the model refuses and the board stays as it was. Deleting reports
    /// its old→new index mapping to the controller, so page-carrying history
    /// entries follow their pages and the deleted page's entries leave the
    /// history instead of falling onto a neighbour's slot.
    @discardableResult
    func deleteCurrentPage() -> Bool {
        board.adopt(session)
        let deletedIndex = board.currentIndex
        let deleted = board.deleteCurrentPage()
        if deleted {
            loadCurrentPage()
            let mapping: (Int) -> Int? = { index in
                guard index != deletedIndex else { return nil }
                return index > deletedIndex ? index - 1 : index
            }
            onPageStructureChanged?(mapping)
            remapRecords(&clearUndoPages, mapping: mapping)
            remapRecords(&clearRedoPages, mapping: mapping)
            remapRecords(&batchUndoPages, mapping: mapping)
            remapRecords(&batchRedoPages, mapping: mapping)
        }
        Diag.log("board delete page deleted=\(deleted) pages=\(board.count) current=\(board.currentIndex + 1)")
        return deleted
    }

    /// ⌥← / ⌥→ — reorders: the current page swaps with its neighbour and stays
    /// current. Refused at the ends, exactly like ‹ at the first page. A move
    /// reports its old→new index mapping to the controller, so page-carrying
    /// history entries follow their pages through the swap.
    @discardableResult
    func moveCurrentPageLeft() -> Bool {
        board.adopt(session)
        let movedIndex = board.currentIndex
        let moved = board.moveCurrentPageLeft()
        if moved {
            loadCurrentPage()
            let mapping: (Int) -> Int? = { index in
                if index == movedIndex { return movedIndex - 1 }
                if index == movedIndex - 1 { return movedIndex }
                return index
            }
            onPageStructureChanged?(mapping)
            remapRecords(&clearUndoPages, mapping: mapping)
            remapRecords(&clearRedoPages, mapping: mapping)
            remapRecords(&batchUndoPages, mapping: mapping)
            remapRecords(&batchRedoPages, mapping: mapping)
        }
        Diag.log("board move left moved=\(moved) current=\(board.currentIndex + 1)/\(board.count)")
        return moved
    }

    @discardableResult
    func moveCurrentPageRight() -> Bool {
        board.adopt(session)
        let movedIndex = board.currentIndex
        let moved = board.moveCurrentPageRight()
        if moved {
            loadCurrentPage()
            let mapping: (Int) -> Int? = { index in
                if index == movedIndex { return movedIndex + 1 }
                if index == movedIndex + 1 { return movedIndex }
                return index
            }
            onPageStructureChanged?(mapping)
            remapRecords(&clearUndoPages, mapping: mapping)
            remapRecords(&clearRedoPages, mapping: mapping)
            remapRecords(&batchUndoPages, mapping: mapping)
            remapRecords(&batchRedoPages, mapping: mapping)
        }
        Diag.log("board move right moved=\(moved) current=\(board.currentIndex + 1)/\(board.count)")
        return moved
    }

    /// ⌘0 — resets the current page's pan and zoom together (T5/S5). The
    /// marks never move (their stored points are page space), so nothing else
    /// changes.
    func resetPageView() {
        board.resetView()
        needsDisplay = true
        Diag.log("board pan+zoom reset page=\(board.currentIndex + 1)")
    }

    // MARK: - The page image layer (T2b/S2)

    /// A capture picked in the history while the board is open (or dropped
    /// off a card): it becomes a NEW layer of the current page's stack,
    /// appended on top, centred in the visible area and clamped by the model
    /// (`WhiteboardPages.paste`). `source` is the capture's durable identity
    /// (S3): where the layer names its pixels — a history file name, a file
    /// path — or nil, a session-only layer (S6). The new layer takes the
    /// selection so ⌫ can act on it right away — the editor's paste
    /// convention.
    @discardableResult
    func pasteImage(_ image: CGImage, source: BoardImageSource? = nil) -> Bool {
        let before = board.currentPage.images
        guard let layer = board.paste(image, inView: bounds, source: source) else {
            Diag.log("board image paste refused \(image.width)x\(image.height)")
            return false
        }
        selectImages([board.currentPage.images.count - 1])
        imageGesture = nil
        needsDisplay = true
        Diag.log(
            "board image pasted \(image.width)x\(image.height) rect=\(layer.rect) "
                + "source=\(source.map(String.init(describing:)) ?? "nil (session only)") "
                + "layers=\(board.currentPage.images.count) page=\(board.currentIndex + 1)"
        )
        noteBoardImageEdit(before: before)
        return true
    }

    /// A capture arriving from OUTSIDE — ⌘V, or a drop from the history
    /// panel, a card or Finder — becomes the current page's image layer,
    /// through the one `pasteImage` route a history pick already takes, so
    /// the placement, the clamps and the undo step are not written twice.
    /// The durable source is read off the same pasteboard
    /// (`captureSource(from:)`): a capture dragged off a card carries the
    /// history file name (S5), a file dropped from Finder keeps its path
    /// (S3), and an image that came from NOWHERE — ⌘V of clipboard pixels
    /// that are not one of those — pastes with source nil. That is the
    /// clipboard's stated limit (S6): a foreign clipboard image is a layer
    /// with no durable identity, the archive records nothing for it, and it
    /// is pasted for the session only.
    @discardableResult
    func pasteFrom(_ pasteboard: NSPasteboard) -> Bool {
        guard let image = Self.image(from: pasteboard) else { return false }
        return pasteImage(image, source: Self.captureSource(from: pasteboard))
    }

    /// The durable source the pasteboard names (S5/S6), or nil: the history
    /// identity type decides FIRST — a card's drag carries it next to a
    /// temporary file URL that dies within the hour, so that URL must never
    /// masquerade as the layer's source — then a file URL dropped from
    /// Finder (S3), and pixels alone are no identity at all (S6). Read
    /// alongside `image(from:)` on the same pasteboard.
    static func captureSource(from pasteboard: NSPasteboard) -> BoardImageSource? {
        if let name = pasteboard.string(forType: CaptureFileDragSource.captureHistorySourceType),
            !name.isEmpty
        {
            return .captureHistory(fileName: name)
        }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
            let url = urls.first
        {
            return .file(path: url.path)
        }
        return nil
    }

    /// The image a pasteboard carries. The explicit PNG or TIFF data comes
    /// first — that is what Stare's own copies and its history drag write — and
    /// a file URL is the fallback, because a drag out of Finder carries only
    /// the file. `NSImage(pasteboard:)` is not used on its own: it also
    /// resolves a file URL, which is right for a drop and wrong to assume for
    /// every clipboard.
    static func image(from pasteboard: NSPasteboard) -> CGImage? {
        // A FILE DECIDES, and it decides FIRST. Finder's clipboard carries the
        // file's ICON as image data next to the file URL, so reading pixels
        // first pasted a generic document icon instead of the capture (the
        // owner's report). A file that is an image is read from disk; a file
        // that is not an image carries nothing to paste — never its icon.
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
           let url = urls.first {
            guard let type = UTType(filenameExtension: url.pathExtension),
                  type.conforms(to: .image)
            else { return nil }
            return NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        // No file: the pasteboard's own pixels are the payload, which is what a
        // copied screenshot or another app's drag carries.
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type),
               let representation = NSBitmapImageRep(data: data),
               let image = representation.cgImage {
                return image
            }
        }
        return nil
    }

    // MARK: A drop onto the board (the history's drag, Finder's, a card's)

    /// The board takes the same payloads its own surfaces write: the history
    /// card's PNG bytes and its file URL. A drop lands where the history pick
    /// lands — on the current page — because that is what "put this capture on
    /// the board" means everywhere else in the app.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.acceptsDrag(sender.draggingPasteboard) ? .copy : []
    }

    /// Whether a drag's payload could land, decided WITHOUT decoding it (the
    /// provider's R1-2 and R3-003: decoding on the main thread while the
    /// pointer still moves buys a hitch for an answer a type lookup gives).
    /// Pixels on the pasteboard are an image by definition; a file URL is only
    /// a promise, so it counts only when the file IS an image — otherwise the
    /// board would advertise a drop it then refuses (R1-001,
    /// R3-fileurl-copy-feedback). The extension answers that without reading
    /// the file.
    static func acceptsDrag(_ pasteboard: NSPasteboard) -> Bool {
        if pasteboard.availableType(from: [.png, .tiff]) != nil { return true }
        guard let urlString = pasteboard.string(forType: .fileURL),
              let url = URL(string: urlString),
              let type = UTType(filenameExtension: url.pathExtension)
        else { return false }
        return type.conforms(to: .image)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        pasteFrom(sender.draggingPasteboard)
    }

    /// The page's image stack takes the keys and gestures. Readable by the
    /// tests (`private(set)`) so the focus rule can be pinned: the border
    /// belongs to what the next gesture acts on.
    private(set) var isBoardImageSelected = false

    /// Which layer the selection marks, when `isBoardImageSelected`: an index
    /// into the presented page's stack — cleared with the selection. Internal
    /// (`private(set)`) so the tests can pin WHICH layer a hit, a ⌫ or a drag
    /// acts on, not just that some layer is selected.
    private(set) var selectedImageIndex: Int?

    /// EVERY layer the selection holds — the owner's marquee selects the
    /// captures it touches, like it already did with the marks, so the
    /// selection can be more than one layer. `selectedImageIndex` stays the
    /// PRIMARY: the topmost of these in the page's order, the one a gesture and
    /// the arrange actions act on. Kept in step by `selectImages(_:)`.
    private(set) var selectedImageIndices: Set<Int> = []

    /// Takes `indices` as the whole image selection, with the TOPMOST of them
    /// as the primary — the one a gesture and the arrange actions act on. An
    /// empty set is no selection at all.
    private func selectImages(_ indices: Set<Int>) {
        let valid = indices.filter { board.currentPage.images.indices.contains($0) }
        guard !valid.isEmpty else {
            dropImageSelection()
            return
        }
        isBoardImageSelected = true
        selectedImageIndices = valid
        selectedImageIndex = topmostOf(valid)
        needsDisplay = true
    }

    /// Which of `indices` is highest in the page's order — the primary the
    /// single-layer paths (gestures, arrange) act on.
    private func topmostOf(_ indices: Set<Int>) -> Int? {
        let images = board.currentPage.images
        var best: (index: Int, rank: Int)?
        for (rank, layer) in board.zOrder.enumerated() {
            guard case let .image(id) = layer,
                  let index = images.firstIndex(where: { $0.id == id }),
                  indices.contains(index)
            else { continue }
            if best == nil || rank > best!.rank { best = (index, rank) }
        }
        return best?.index
    }

    /// Drops the image selection — its index with it — refreshing the border
    /// it may still paint.
    private func dropImageSelection() {
        guard isBoardImageSelected else { return }
        isBoardImageSelected = false
        selectedImageIndex = nil
        selectedImageIndices = []
        needsDisplay = true
    }

    /// Told after the current page's image stack changed (L8), with the FULL
    /// stack of the page before and after: []→[layer] a paste on an empty
    /// page, stack→a longer one a paste or a restore, stack→stack a move, a
    /// resize or a per-layer delete, stack→[] an Escape. The controller turns
    /// that into one step on the same undo stream the marks use, and the
    /// restore puts back the exact stack — the page's every layer at once (S6).
    var onBoardImageEdited: (([BoardImage], [BoardImage], Int) -> Void)?

    /// The board's MIXED group move (T4/S3): a drag that started on a member
    /// of a selection holding BOTH marks and captures. ONE entry per gesture
    /// on the same stream — the marks never hit `noteBoardImageEdit` and the
    /// captures' stack rides both sides like the image lane's own entry.
    var onBoardMixedMove: (([BoardImage], [BoardImage], Int) -> Void)?

    /// The running mixed move: the page-space grab point, the sorted capture
    /// indices the selection holds, and the whole starting image stack (the
    /// `before` side of the ONE entry). The marks' half lives in the overlay's
    /// own drag state, where the previews are drawn from it.
    private struct MixedMove {
        let grab: CGPoint
        let imageIndices: [Int]
        let startImages: [BoardImage]
    }
    private var mixedMove: MixedMove?

    /// The stack of the page as it was when the running gesture began, so a
    /// drag reports one edit (its start) instead of one per event.
    private var imageGestureStartImages: [BoardImage]?

    /// Emits one image edit to the listener. Called at the END of an edit — a
    /// paste, a finished drag, a delete, an Escape — never per mouse event.
    private func noteBoardImageEdit(before: [BoardImage]) {
        onBoardImageEdited?(before, board.currentPage.images, board.currentIndex)
    }

    /// Puts a page's image stack back for the undo stream (the whole stack,
    /// never one layer), refreshing the paint and dropping the selection it
    /// may no longer own.
    @discardableResult
    func restorePageImages(_ images: [BoardImage], onPage page: Int) -> Bool {
        guard board.restorePageImages(images, at: page) else { return false }
        dropImageSelection()
        needsDisplay = true
        Diag.log("board images restored page=\(page + 1) count=\(images.count)")
        return true
    }

    /// The running image gesture: the interior move-s, a corner grip resize-s
    /// — the capture editor's own ⌥ conventions, driven by the same grip and
    /// resize rules (`EditorCropRule`) the editor drives its layers with.
    private enum ImageGesture {
        /// `indices` names the layers the gesture moves: the pressed layer
        /// alone, or every capture the selection holds when the press landed on
        /// one of them (T6b/S8, the image stack's share of the group move).
        /// The placements the drag began from come from
        /// `imageGestureStartImages`, the snapshot the gesture already keeps: a
        /// move is applied as a travel from those, never as a delta on top of
        /// the already-moved rect — doing the latter re-adds the whole travel on
        /// every event and the layer runs away from the pointer.
        case move(indices: [Int], grab: CGPoint)
        case resize(index: Int, handle: CropHandle, startViewRect: CGRect)
        /// `startAngle` is the pointer's angle about the layer's centre when the
        /// knob was grabbed and `startRotation` the layer's angle then: the drag
        /// applies the pointer's travel as an absolute turn from that pair, the
        /// same way a move applies absolute destinations (image-frame-rotation
        /// S2).
        case rotate(index: Int, startRotation: CGFloat, startAngle: CGFloat)
    }

    private var imageGesture: ImageGesture?

    /// The page-space rect the gesture clamps against: the visible area where
    /// the drag began, held fixed so the layer can never land off it.
    private var imageGestureCanvas: CGRect = .zero

    /// What a select-tool press at a view point claims (S2, the ONE press
    /// walk for both askers): the left press turns it into a mark grab that
    /// falls through to the tool's own editing (`grabBoardImage`) and the
    /// right-click selects the layer under the cursor for the arrange menu
    /// (`menu(for:)`).
    private enum BoardPressResolution {
        /// The press lands on a mark: the tool's own selection takes it.
        case mark(Stroke)
        /// The press lands on the image layer at this stack index.
        case image(index: Int)
    }

    /// The topmost layer `board.zOrder` carries over the point (S2): the
    /// stack draws bottom first, so walking it backwards, the first layer
    /// covering the point wins. A mark covers it when the overlay's own
    /// selection would grab that mark — its ink at the mapped cursor reach,
    /// or, while the mark is the selected primary, any piece of its chrome
    /// (frame, handles, rotation knob), which draws OVER what is beneath
    /// without granting the press to it (T7 owner report). An image covers
    /// it through its rect with the same grip reach a left press uses. A
    /// press that claims neither is nil.
    private func boardPressResolution(at viewPoint: CGPoint) -> BoardPressResolution? {
        let reach = EditorCropRule.defaultHandleReach
        let pagePoint = viewTransform.point(toPage: viewPoint)
        let markReach = viewTransform.pageLength(OverlayView.selectionHitRadius)
        for layer in board.zOrder.reversed() {
            switch layer {
            case let .mark(id):
                guard let stroke = session.strokes.first(where: { $0.id == id }) else { continue }
                // The chrome drawn over the layers wins first: a press on the
                // selected mark's frame or a handle edits the mark, never the
                // image under it (T7).
                if selectedMarkID == stroke.id,
                   selectedMarkChromeGrabs(stroke.id, at: pagePoint) {
                    return .mark(stroke)
                }
                // The same check the overlay's own selection runs for a
                // mark: whether the edit cursor at the point grabs it.
                if stroke.isSelectedByCursor(at: pagePoint, radius: markReach) {
                    return .mark(stroke)
                }
            case let .image(id):
                guard let index = board.currentPage.images.firstIndex(where: { $0.id == id })
                else { continue }
                // The layer's own space, not the screen's: a turned capture is
                // grabbed where it is drawn, so the reach is measured in the
                // frame the rect lives in (image-frame-rotation S3).
                let layer = board.currentPage.images[index]
                let own = layer.point(fromPage: viewTransform.point(toPage: viewPoint))
                guard layer.rect.insetBy(dx: -reach, dy: -reach).contains(own) else { continue }
                return .image(index: index)
            }
        }
        return nil
    }

    /// A press with the select tool (V) claiming the TOPMOST layer at the
    /// point takes the page's image layer: the shared walk answers what a
    /// press resolves to, and only an image at the point claims the gesture
    /// — a mark at it falls through to the tool's own behaviour (the
    /// overlay's selection), the way the layer chrome does too.
    private func grabBoardImage(at viewPoint: CGPoint) -> Bool {
        // The rotation knob sits OUTSIDE the layer's shape, on the frame it
        // wears, so it has to be answered before the walk asks which layer
        // covers the point — the user grabbed the frame, not the picture
        // (image-frame-rotation S1/S2). Only the selected layer shows a knob, so
        // only its knob is live.
        if isBoardImageSelected, let selected = selectedImageIndex,
           board.currentPage.images.indices.contains(selected),
           isOnRotationKnob(ofLayerAt: selected, at: viewPoint) {
            let layer = board.currentPage.images[selected]
            let centre = viewTransform.point(fromPage: layer.centre)
            let angle = atan2(viewPoint.y - centre.y, viewPoint.x - centre.x)
            imageGestureStartImages = board.currentPage.images
            imageGestureCanvas = viewTransform.rect(toPage: bounds)
            imageGesture = .rotate(index: selected, startRotation: layer.rotation, startAngle: angle)
            needsDisplay = true
            return true
        }
        guard case let .image(index) = boardPressResolution(at: viewPoint) else { return false }
        let images = board.currentPage.images
        let layer = images[index]
        // A press that lands ON one of several selected captures keeps them all:
        // the interior drag then takes the whole selection with it, the way a
        // drag on a selected mark already moved every mark (T6b/S8).
        let keepsSelection = selectedImageIndices.count > 1 && selectedImageIndices.contains(index)
        // The image takes the WHOLE selection: the mark selection the tool's
        // own press would have collapsed is dropped with it, so exactly one
        // kind of thing is selected at a time (T7 owner report).
        clearSelection()
        if !keepsSelection { selectImages([index]) }
        imageGestureStartImages = images
        imageGestureCanvas = viewTransform.rect(toPage: bounds)
        // A turned layer's handles sit on its own frame, so the press is mapped
        // into that frame before the grip rules run; at rotation zero this is
        // the view rect it always was (image-frame-rotation S3).
        let ownBox = layer.rect
        let ownPress = layer.point(fromPage: viewTransform.point(toPage: viewPoint))
        // A grip is a ONE-layer edit, even inside a group: a turned capture's
        // resize and rotation are per layer, the same rule the marks' handles
        // follow. Only the interior travels, and an interior press on a member
        // of the selection moves the whole group.
        if let handle = EditorCropRule.handle(at: ownPress, on: ownBox) {
            imageGesture = .resize(index: index, handle: handle, startViewRect: ownBox)
        } else {
            imageGesture = .move(
                indices: keepsSelection ? selectedImageIndices.sorted() : [index],
                grab: viewTransform.point(toPage: viewPoint)
            )
        }
        needsDisplay = true
        return true
    }

    /// Whether a select-tool press at a view point starts the MIXED group
    /// move (T4/S3): only when both selections are non-empty, the press
    /// resolves to a MEMBER of that selection, and the press is not on a grip
    /// — a mark's own handle or a capture's corner/knob still edits one thing
    /// alone (S5). Records the page-space grab point, the sorted image
    /// indices and the starting image stack, and arms the marks' half of the
    /// drag through `beginMovingSelectedMarks`. Every other press keeps
    /// today's behaviour exactly: the callers run what ran before (S7).
    private func beginMixedMove(at viewPoint: CGPoint) -> Bool {
        guard !selectedMarkIDs.isEmpty, isBoardImageSelected, !selectedImageIndices.isEmpty
        else { return false }
        let pageGrab = viewTransform.point(toPage: viewPoint)
        switch boardPressResolution(at: viewPoint) {
        case let .mark(stroke):
            guard selectedMarkIDs.contains(stroke.id),
                pressGrabsSelectedMarkBody(at: pageGrab)
            else { return false }
        case let .image(index):
            guard selectedImageIndices.contains(index) else { return false }
            let layer = board.currentPage.images[index]
            // The grip rules run in the layer's own frame — a turned capture's
            // grips sit on its own shape (image-frame-rotation S3). The
            // rotation knob is a grip too: both edit one thing alone.
            let ownPress = layer.point(fromPage: viewTransform.point(toPage: viewPoint))
            guard EditorCropRule.handle(at: ownPress, on: layer.rect) == nil,
                !isOnRotationKnob(ofLayerAt: index, at: viewPoint)
            else { return false }
        case nil:
            return false
        }
        // The marks' half must arm last, after every refusal, so a refused
        // press never touches the drag state it would run on.
        guard beginMovingSelectedMarks(at: pageGrab) else { return false }
        mixedMove = MixedMove(
            grab: pageGrab,
            imageIndices: selectedImageIndices.sorted(),
            startImages: board.currentPage.images
        )
        needsDisplay = true
        Diag.log(
            "board mixed move images=\(selectedImageIndices.count) marks=\(selectedMarkIDs.count)"
        )
        return true
    }

    /// The marquee's share of the selection (owner's report): the captures it
    /// touches are selected exactly like the marks are, so a sweep over the
    /// board takes what it covered. Reach is the layer's own turned bounds, so a
    /// rotated capture is taken where it is drawn. Additive keeps what was
    /// already selected; a plain marquee replaces it.
    override func marqueeSelectedLayers(in pageRect: CGRect, additive: Bool) -> Bool {
        let images = board.currentPage.images
        let hits = Set(images.indices.filter { images[$0].displayBounds.intersects(pageRect) })
        guard !hits.isEmpty else {
            if !additive { dropImageSelection() }
            return false
        }
        selectImages(additive ? selectedImageIndices.union(hits) : hits)
        Diag.log("board marquee layers=\(hits.count) additive=\(additive)")
        return true
    }

    /// Whether a press lands on the rotation knob of the layer at `index`
    /// (image-frame-rotation S1/S2): the knob's place comes from the very
    /// `MarkSelection` the frame is drawn from, mapped into view space, with the
    /// same reach the editor's grips use so the knob is as easy to grab as they
    /// are.
    private func isOnRotationKnob(ofLayerAt index: Int, at viewPoint: CGPoint) -> Bool {
        let images = board.currentPage.images
        guard images.indices.contains(index) else { return false }
        let selection = images[index].markSelection
        guard let knob = selection.handlePoints(
            rotationHandleOffset: selectionRotationHandleOffset
        )[.rotation] else { return false }
        let reach = EditorCropRule.defaultHandleReach
        let viewKnob = viewTransform.point(fromPage: knob)
        return hypot(viewPoint.x - viewKnob.x, viewPoint.y - viewKnob.y) <= reach
    }

    /// ⌫ / Delete with a layer selected (and no mark selection to take it
    /// first): THAT layer goes away and none other — the earlier pastes stay
    /// (S3). The mark selection keeps its documented ⌫ behaviour whenever it
    /// exists.
    private func deleteBoardImageIfSelected() -> Bool {
        guard isBoardImageSelected else { return false }
        let targets = selectedImageIndices.isEmpty
            ? Set(selectedImageIndex.map { [$0] } ?? [])
            : selectedImageIndices
        let live = targets.filter { board.currentPage.images.indices.contains($0) }
        guard !live.isEmpty else {
            // A selection that names layers the page no longer holds can only
            // be stale: drop it, delete nothing.
            dropImageSelection()
            return false
        }
        let before = board.currentPage.images
        // Highest index first, so the removals never shift each other. One
        // journal step carries the whole stack either way.
        for index in live.sorted(by: >) {
            _ = board.removePageImage(onLayer: index)
        }
        dropImageSelection()
        Diag.log("board images deleted count=\(live.count) page=\(board.currentIndex + 1)")
        noteBoardImageEdit(before: before)
        return true
    }

    /// Escape (keyCode 53) after the overlay's own clear: EVERY image layer of
    /// the page leaves with the marks, so the hint's "esc clear page" is what
    /// the key actually does. Not journalled — the image lane's edits (⌫,
    /// drag) are session values, not steps of the stroke journal.
    private func removePageImageOnEscape() {
        guard !board.currentPage.images.isEmpty else { return }
        let before = board.currentPage.images
        guard board.removeAllPageImages() else { return }
        dropImageSelection()
        Diag.log("board images cleared by esc page=\(board.currentIndex + 1)")
        noteBoardImageEdit(before: before)
    }

    // MARK: - Arrange: one stacking order, moved by four actions (T3/S1, S4)

    /// The board's context menu (L9): EXACTLY the four order actions, in the
    /// order the spec names them, with their keys — the board had no context
    /// menu before this and gains no other item, and nothing enters the menu
    /// bar. Each item answers enabled from the selection and the order of the
    /// moment, so the menu always appears and never lies (S4): no selection,
    /// or a move the layer's end of the order cannot make, disable it.
    func arrangeMenu() -> NSMenu {
        func item(title: String, key: String, modifiers: NSEvent.ModifierFlags,
                  order: BoardLayerOrder, action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = self
            item.isEnabled = canArrange(order)
            return item
        }
        let menu = NSMenu(title: "Arrange")
        menu.autoenablesItems = false
        menu.addItem(item(
            title: "Bring Forward", key: "]", modifiers: .command,
            order: .bringForward, action: #selector(bringSelectedLayerForward(_:))
        ))
        menu.addItem(item(
            title: "Send Backward", key: "[", modifiers: .command,
            order: .sendBackward, action: #selector(sendSelectedLayerBackward(_:))
        ))
        menu.addItem(item(
            title: "Bring to Front", key: "]", modifiers: [.command, .option],
            order: .bringToFront, action: #selector(bringSelectedLayerToFront(_:))
        ))
        menu.addItem(item(
            title: "Send to Back", key: "[", modifiers: [.command, .option],
            order: .sendToBack, action: #selector(sendSelectedLayerToBack(_:))
        ))
        return menu
    }

    /// The right-click menu (L9): the arrange menu, built fresh at every
    /// click so the enabled answers match the selection of THAT moment (L9).
    /// It acts on the layer under the cursor (T7/S4, the owner's read): the
    /// right-click resolves the TOPMOST layer at the point through the SAME
    /// walk a left press runs and selects it — one kind of selection at a
    /// time (T7) — so a page of images with nothing selected opens the menu
    /// about that image; a right-click on empty canvas keeps whatever
    /// selection exists and disables what cannot move (S4). The menu carries
    /// the four actions and nothing else; the overlay itself never gains a
    /// context menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        if let target = boardPressResolution(at: convert(event.locationInWindow, from: nil)) {
            switch target {
            case let .mark(stroke):
                selectMarkForArrangeMenu(stroke)
            case let .image(index):
                selectImageForArrangeMenu(index)
            }
        }
        return arrangeMenu()
    }

    /// Selects the mark for the menu exactly the way a left press selects
    /// it: a mark outside the selection collapses the selection to it
    /// (T11/S6), a mark already in it leaves the selection as it is, and the
    /// image selection — the other kind — drops with it.
    private func selectMarkForArrangeMenu(_ stroke: Stroke) {
        dropImageSelection()
        guard !selectedMarkIDs.contains(stroke.id) else { return }
        restoreSelection([stroke.id])
        onSelectionChanged?(stroke.id)
        needsDisplay = true
    }

    /// Selects the image for the menu the way a left press selects it — the
    /// layer takes the selection state, the mark selection drops — but no
    /// move or resize gesture is armed: a right-click selects what to
    /// arrange, it never starts dragging.
    private func selectImageForArrangeMenu(_ index: Int) {
        clearSelection()
        guard !(isBoardImageSelected && selectedImageIndex == index) else { return }
        selectImages([index])
        needsDisplay = true
    }

    @objc private func bringSelectedLayerForward(_ sender: Any) { arrange(.bringForward) }
    @objc private func sendSelectedLayerBackward(_ sender: Any) { arrange(.sendBackward) }
    @objc private func bringSelectedLayerToFront(_ sender: Any) { arrange(.bringToFront) }
    @objc private func sendSelectedLayerToBack(_ sender: Any) { arrange(.sendToBack) }

    /// Whether `action` could move the selected layer right now (S4): the same
    /// refusals `reorder` runs — the order's own ends, and a pile of one.
    func canArrange(_ action: BoardLayerOrder) -> Bool {
        guard let layer = selectedArrangeLayer else { return false }
        let order = board.zOrder
        guard let index = order.firstIndex(of: layer) else { return false }
        switch action {
        case .bringForward, .bringToFront: return index < order.count - 1
        case .sendBackward, .sendToBack: return index > 0
        }
    }

    /// The layer the four actions act on (S4): whatever the board already
    /// selects — the selected image layer, or the TOPMOST mark of the mark
    /// selection. ONE layer is arranged at a time; a stale image selection
    /// (an index the page's stack no longer holds) is no selection, the way
    /// ⌫ treats it. nil with nothing selected.
    var selectedArrangeLayer: BoardLayer? {
        if isBoardImageSelected, let index = selectedImageIndex,
           let layer = board.layer(forImageAt: index) {
            return layer
        }
        let selected = Set(selectedMarkIDs)
        guard !selected.isEmpty else { return nil }
        for layer in board.zOrder.reversed() {
            if case let .mark(id) = layer, selected.contains(id) { return .mark(id) }
        }
        return nil
    }

    /// ONE order action (S1): moves the selected layer the way the user
    /// asked, and journals ONE step of the global undo stream (S5). A move
    /// that changes nothing — no selection, an end of the order — is no step.
    func arrange(_ action: BoardLayerOrder) {
        guard let selected = selectedArrangeLayer else { return }
        let before = board.zOrder
        guard board.reorder(selected, action) else { return }
        needsDisplay = true
        noteBoardOrderEdit(before: before)
        let name: String = switch action {
        case .bringForward: "bring forward"
        case .sendBackward: "send backward"
        case .bringToFront: "bring to front"
        case .sendToBack: "send to back"
        }
        Diag.log("board arrange \(name) page=\(board.currentIndex + 1) order=\(board.zOrder.count)")
    }

    /// The arrange surface's undo seam (T4/S5): the page's stacking order
    /// before and after ONE action, with the page it happened on. Fired at
    /// the end of the action — never per key repeat, exactly like the image
    /// edits' lane. A reorder touches only `layerOrder`, so the before/after
    /// IMAGE pair journals none of it (its guard refuses equal stacks); the
    /// order travels in its own entry on the same stream the controller keeps.
    var onBoardOrderChanged: (([BoardLayer], [BoardLayer], Int) -> Void)?

    private func noteBoardOrderEdit(before: [BoardLayer]) {
        onBoardOrderChanged?(before, board.zOrder, board.currentIndex)
    }

    /// Puts a page's stacking order back for the undo stream (the whole
    /// order, never one move) — the pair of `restorePageImages`. Refreshes
    /// the paint; the selection survives exactly as it was: a reorder left
    /// both the stack the image selection indexes into and the mark ids that
    /// are in it unchanged.
    @discardableResult
    func restoreLayerOrder(_ order: [BoardLayer], onPage page: Int) -> Bool {
        guard board.restoreLayerOrder(order, at: page) else { return false }
        needsDisplay = true
        Diag.log("board order restored page=\(page + 1) entries=\(order.count)")
        return true
    }

    // MARK: - Zooming (T5/S5)

    /// One zoom step from the keyboard: the same anchored zoom the pinch
    /// produces, with the multiplicative step and the pointer as the anchor.
    func zoomPageIn() {
        applyZoom(BoardTransform.zoomStep, anchoredAt: pointerAnchor())
    }

    func zoomPageOut() {
        applyZoom(1 / BoardTransform.zoomStep, anchoredAt: pointerAnchor())
    }

    /// The anchor a keyboard zoom uses: the pointer's view point — keys zoom
    /// where the user is looking — falling back to the view's centre when the
    /// pointer does not sit on this display's window.
    private func pointerAnchor() -> CGPoint {
        guard let window else { return CGPoint(x: bounds.midX, y: bounds.midY) }
        let location = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let anchor = convert(location, from: nil)
        return bounds.contains(anchor) ? anchor : CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// Zooms the current page by the multiplicative factor, anchored at the
    /// view point: the page point under the anchor never moves, so drawing and
    /// the dot grid follow the pointer at every zoom.
    func applyZoom(_ factor: CGFloat, anchoredAt anchor: CGPoint) {
        let changed = board.zoom(to: board.currentPage.zoom * factor, anchoredAt: anchor)
        guard changed else { return }
        needsDisplay = true
        Diag.log(
            "board zoom zoom=\(String(format: "%.2f", board.currentPage.zoom)) "
                + "offset=\(board.currentPage.offset) page=\(board.currentIndex + 1)"
        )
    }

    /// Trackpad pinch: magnification events carry a multiplicative factor
    /// around the pointer, exactly the app's anchoring rule.
    override func magnify(with event: NSEvent) {
        guard event.magnification != 0 else { return }
        applyZoom(1 + event.magnification, anchoredAt: convert(event.locationInWindow, from: nil))
    }

    /// ⌘B — the current page's background flips between white and black. A
    /// page that follows the system resolves against the appearance first, so
    /// the flip starts from the colour the user actually sees.
    func togglePageBackground() {
        board.toggleBackground(isDark: isDarkAppearance)
        needsDisplay = true
        Diag.log("board background=\(board.currentPage.background.rawValue)")
    }

    /// Stashes the live session into the board, used when the panel is torn
    /// down so the page keeps its marks for the session.
    func storeBoardState() {
        board.adopt(session)
    }

    private func loadCurrentPage() {
        // The presented page changed: nothing of the old page's selection may
        // survive, or handles would grab at marks that are not on the canvas —
        // and the image layer's selection and gesture die with it too, since
        // the layer itself stays on its own page.
        clearSelection()
        dropImageSelection()
        imageGesture = nil
        imageGestureStartImages = nil
        mixedMove = nil
        session = board.currentPage.session
        committedBounds.removeAll()
        needsDisplay = true
        onPageChanged?()
    }

    // MARK: - Page-routed history ops (T4/S5, T6b/S8)

    /// The staleness cases a page-carrying history step can hit when it is
    /// routed:
    /// — the step names a page index the board no longer has: the page was
    ///   deleted (the controller's remap and this view's own remap already
    ///   took such records out — see `onPageStructureChanged`), or the board
    ///   was rebuilt with different pages (a canvas rebuild keeps the same
    ///   board object, so this only happens on a restored or foreign board).
    ///   Routing refuses and the caller's pop loop skips the step — no trap,
    ///   no wrong page.
    /// — the step's page was deleted and remapped away: such steps never
    ///   reach here, they left the history at the structural change.
    /// — the page's journal no longer holds the clear/batch the step names as
    ///   its newest live op: the session's own guard refuses (`canUndoClear`,
    ///   `canUndoBatchMove`, the redo variants), the pop loop skips it.
    /// — a hard clear wiped the page's session: the controller purged the
    ///   entries at clear time (`isWipedByHardClear`), so none remains.
    ///
    /// The undo and redo of a clear (T4/S5) and a group move (T6b/S8) land on
    /// the page the step names, whatever page the display presents now. The
    /// presented page is the fast path — the view's live session is that
    /// page's session. Any other page is borrowed through
    /// `borrowSession(onPage:)`, which restores the presented page and every
    /// piece of the view's presentational state afterwards.

    /// The pages, newest last, where this view's Escape clears and group
    /// moves happened and still wait at the view layer. The plain
    /// `undoClearedMarks()` / `undoBatchMove()` path — a pop with no entry to
    /// name the page, the way a bare view is driven — pops these to reach the
    /// page the newest step happened on, never the presented one. The
    /// controller's entry-driven routing (`onPage:` variants) bypasses them:
    /// its global order decides there, and the session's own journal guards
    /// refuse any record these stacks drift past, so a plain-path stack that
    /// an entry-driven pop already consumed can at worst return a no-op, and
    /// a draw-between records can only defer to the journal, never misroute.
    /// The stacks still mirror the live history rather than accumulating:
    /// the entry-driven routing pops the record whose page it acted on
    /// (`popRecord(onPage:)`), a structural change remaps them with the
    /// deleted pages' records gone, and a hard clear drops the wiped page's
    /// records (see `clear()`), so a bare pop never walks a record that is
    /// not backed by a live journal op — and never grows past the history.
    /// Internal (readable) for the tests, which assert the boundedness.
    private(set) var clearUndoPages: [Int] = []
    private(set) var clearRedoPages: [Int] = []
    private(set) var batchUndoPages: [Int] = []
    private(set) var batchRedoPages: [Int] = []

    /// The base ops of the global history at the view layer, against whatever
    /// session the view holds: what the plain OverlayView methods do. Both
    /// callers — the entry-driven `onPage:` variants and the record-driven
    /// overrides — go through these wrappers, so the record bookkeeping
    /// happens exactly once, at the call surface, and `super` is never
    /// reached from inside the borrowing closure.
    private func undoClearedMarksOnSession() -> Bool { super.undoClearedMarks() }
    private func redoClearedMarksOnSession() -> Bool { super.redoClearedMarks() }
    private func undoBatchMoveOnSession() -> Bool { super.undoBatchMove() }
    private func redoBatchMoveOnSession() -> Bool { super.redoBatchMove() }

    /// Runs a history op against the page the step names, never the page the
    /// display happens to present. The board's presented page moves to the
    /// routed page, the view's session loads it, the op runs and adopts its
    /// result back through the board sink (which writes `session` into
    /// `pages[currentIndex]` — the routed index while the borrow lasts), and
    /// the presented page, selection and bounds cache come back exactly as
    /// they were: the user never sees the other page and the presented page's
    /// state never changes. An index outside the board's pages is stale — the
    /// guard refuses and the caller's pop loop skips the step.
    private func borrowSession(onPage pageIndex: Int, _ operation: () -> Bool) -> Bool {
        guard pageIndex >= 0, pageIndex < board.count else { return false }
        guard pageIndex != board.currentIndex else { return operation() }
        let presentedIndex = board.currentIndex
        let presentedSelection = selectedMarkIDs
        let presentedBounds = committedBounds
        board.select(index: pageIndex)
        session = board.currentPage.session
        let routed = operation()
        board.select(index: presentedIndex)
        session = board.currentPage.session
        restoreSelection(presentedSelection)
        committedBounds = presentedBounds
        return routed
    }

    /// Undo of the clear the popped entry names, on the page it happened on
    /// (T4/S5): the entry-driven path. On success the record naming this page
    /// leaves the bare-path stack — the global pop consumed the newest live
    /// clear op of that page, exactly what the stack's last matching record
    /// names — so the stacks mirror the live history instead of accumulating
    /// every clear the board session ever performed. The journal guard still
    /// defends any residual drift: a record kept by mistake can at worst make
    /// a bare pop return a no-op.
    @discardableResult
    func undoClearedMarks(onPage pageIndex: Int) -> Bool {
        let routed = borrowSession(onPage: pageIndex, self.undoClearedMarksOnSession)
        if routed { popRecord(&clearUndoPages, onPage: pageIndex) }
        return routed
    }

    /// Redo of the clear the popped entry names, on the page it happened on
    /// (T4/S5): the entry-driven path, with the same record bookkeeping as
    /// the undo side above.
    @discardableResult
    func redoClearedMarks(onPage pageIndex: Int) -> Bool {
        let routed = borrowSession(onPage: pageIndex, self.redoClearedMarksOnSession)
        if routed { popRecord(&clearRedoPages, onPage: pageIndex) }
        return routed
    }

    /// Undo of the group move the popped entry names, on the page it happened
    /// on (T6b/S8): the entry-driven path, with the same record bookkeeping
    /// as the clear side above.
    @discardableResult
    func undoBatchMove(onPage pageIndex: Int) -> Bool {
        let routed = borrowSession(onPage: pageIndex, self.undoBatchMoveOnSession)
        if routed { popRecord(&batchUndoPages, onPage: pageIndex) }
        return routed
    }

    /// Redo of the group move the popped entry names, on the page it happened
    /// on (T6b/S8): the entry-driven path, with the same record bookkeeping
    /// as the clear side above.
    @discardableResult
    func redoBatchMove(onPage pageIndex: Int) -> Bool {
        let routed = borrowSession(onPage: pageIndex, self.redoBatchMoveOnSession)
        if routed { popRecord(&batchRedoPages, onPage: pageIndex) }
        return routed
    }

    /// Removes the last record naming `pageIndex` — the stack is ordered
    /// oldest first, so the last one is this page's newest pending clear (or
    /// batch move), which is the journal op the entry-driven routing just
    /// consumed. A page can hold several pending steps (clear, draw, clear),
    /// and each global pop retires exactly one of them.
    private func popRecord(_ pages: inout [Int], onPage pageIndex: Int) {
        if let index = pages.lastIndex(of: pageIndex) { pages.remove(at: index) }
    }

    /// Global undo of the Escape clear (T4/S5) through the view alone: the
    /// newest clear this view performed, on the page it happened on. Records
    /// whose page refuses — its journal no longer holds the clear as its
    /// newest live op — are skipped exactly like the controller's pop loop
    /// skips a stale entry, so a stale record can never mutate another page.
    @discardableResult
    override func undoClearedMarks() -> Bool {
        while let page = clearUndoPages.popLast() {
            guard borrowSession(onPage: page, self.undoClearedMarksOnSession) else { continue }
            clearRedoPages.append(page)
            return true
        }
        return false
    }

    /// Global redo of the Escape clear (T4/S5) through the view alone: the
    /// newest undone clear, back onto the page it happened on.
    @discardableResult
    override func redoClearedMarks() -> Bool {
        while let page = clearRedoPages.popLast() {
            guard borrowSession(onPage: page, self.redoClearedMarksOnSession) else { continue }
            clearUndoPages.append(page)
            return true
        }
        return false
    }

    /// Global undo of the group move (T6b/S8) through the view alone: the
    /// newest move this view performed, on the page it happened on, with the
    /// same skip-stale rule as the clear side.
    @discardableResult
    override func undoBatchMove() -> Bool {
        while let page = batchUndoPages.popLast() {
            guard borrowSession(onPage: page, self.undoBatchMoveOnSession) else { continue }
            batchRedoPages.append(page)
            return true
        }
        return false
    }

    /// Global redo of the group move (T6b/S8) through the view alone: the
    /// newest undone move, back onto the page it happened on.
    @discardableResult
    override func redoBatchMove() -> Bool {
        while let page = batchRedoPages.popLast() {
            guard borrowSession(onPage: page, self.redoBatchMoveOnSession) else { continue }
            batchUndoPages.append(page)
            return true
        }
        return false
    }

    /// Remaps the view's own page records through a structural page change,
    /// the same mapping the controller applies to its entries; records whose
    /// page no longer exists leave the stack safely.
    private func remapRecords(_ pages: inout [Int], mapping: (Int) -> Int?) {
        pages = pages.compactMap(mapping)
    }

    // MARK: - Gesture cursors (S3)

    /// The running gesture's cursor, shown instead of the tool cursor through
    /// the base class's cursor re-assertions (cursorUpdate, mouseMoved, …):
    /// closed hand while a pan drag runs, open hand while space is held, a
    /// zoom cursor while ⌘ + scroll runs. Derived from the gesture state, so
    /// every exit path (drag end, space release, scroll end, view
    /// disappearing) reverts it simply by clearing that state.
    override var gestureCursor: NSCursor? {
        if isPanning { return .closedHand }
        if isSpacePanning { return .openHand }
        if isZoomScrolling { return zoomScrollCursor }
        return nil
    }

    /// The zoom cursor while ⌘ + scroll runs. AppKit ships `NSCursor.zoomIn` /
    /// `.zoomOut` — the magnifier cursors — and they are used here rather
    /// than inventing art. The documented gap (S2's "dentro de lo posible"):
    /// AppKit has no dynamic in/out zoom cursor, so the sign of the event's
    /// delta picks which magnifier shows; a zero delta keeps the last one.
    private var zoomScrollCursor: NSCursor { lastZoomScrollDelta >= 0 ? .zoomIn : .zoomOut }

    // MARK: - Zooming with ⌘ + scroll (S1)

    /// ⌘ + scroll zooms the board through the one zoom model
    /// (`BoardTransform.zoomed(forScrollDelta:isZooming:anchoredAt:)` in
    /// StareCore), anchored at the pointer, and the gesture's own state
    /// machine (`ScrollZoom.Gesture`, v0.5/S2) decides what each event does:
    /// an event against the gesture's locked direction holds, momentum holds,
    /// and the delta stays raw — content-directed as AppKit reports it, never
    /// normalised across the natural-scrolling setting (see the
    /// "direction preserved" note in `ScrollZoom.Gesture`). Plain scroll
    /// without ⌘ never changes the zoom — the pure rule refuses it. What a
    /// plain scroll does instead is pan the page, and that is the board's own
    /// gate (`BoardScrollPan` in StareCore): this handler is only the adapter
    /// that maps the `NSEvent` onto either gate and applies its decision.
    override func scrollWheel(with event: NSEvent) {
        let decision = BoardScrollPan.decide(for: BoardScrollPan.Event(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            momentumPhase: ScrollZoom.MomentumPhase(rawValue: Int(event.momentumPhase.rawValue)) ?? .none,
            commandHeld: event.modifierFlags.contains(.command),
            zoomGestureLive: isZoomScrolling,
            coastedFromZoom: scrollGestureWasZoom
        ))
        switch decision {
        case let .pan(delta):
            // A plain scroll pans the page: the event's own content-directed
            // delta already carries the system's natural-scrolling setting, so
            // the page moves the way every other scroll in macOS moves.
            scrollGestureWasZoom = false
            pan(byPointerDelta: delta)
        case .zoom:
            scrollGestureWasZoom = true
            zoom(with: event)
        case .ignore:
            // ⌘ let go mid-gesture: the gesture is over and nothing pans.
            if isZoomScrolling { endZoomScroll() }
        }
    }

    /// The ⌘ + scroll half of the handler: the gesture's own state machine
    /// decides, and an event it refuses (momentum, or a delta against the
    /// locked direction) changes nothing.
    private func zoom(with event: NSEvent) {
        defer {
            // The trackpad's closing events end the gesture — `.ended` when
            // the fingers lift, `.cancelled` when the system interrupts the
            // gesture — so the momentum events that follow and the next
            // gesture start from a released lock. AppKit's raw phase values
            // match `ScrollZoom.Phase` (probed: began 1, changed 4, ended 8,
            // cancelled 16), so the map below is a straight renumbering.
            if event.phase == .ended || event.phase == .cancelled { endZoomScroll() }
        }
        let decision = scrollZoomGesture.decide(for: ScrollZoom.Event(
            deltaY: event.scrollingDeltaY,
            phase: ScrollZoom.Phase(rawValue: Int(event.phase.rawValue)) ?? .none,
            momentumPhase: ScrollZoom.MomentumPhase(rawValue: Int(event.momentumPhase.rawValue)) ?? .none
        ))
        guard case let .zoom(factor) = decision else {
            // The gesture's own rule rejects the event — momentum, or a delta
            // against the locked direction: nothing zooms, nothing changes.
            return
        }
        applyZoom(factor, anchoredAt: convert(event.locationInWindow, from: nil))
        isZoomScrolling = true
        lastZoomScrollDelta = factor > 1 ? 1 : -1
        reassertCursor()
    }

    private func endZoomScroll() {
        isZoomScrolling = false
        scrollZoomGesture = ScrollZoom.Gesture()
        reassertCursor()
    }

    override func mouseMoved(with event: NSEvent) {
        // A phaseless mouse-wheel scroll has no end event: the pointer moving
        // again is what says the zoom gesture is over.
        if isZoomScrolling { endZoomScroll() }
        super.mouseMoved(with: event)
    }

    /// The view going away ends any gesture: nothing stale survives the board
    /// closing, so the next window shows its own cursor.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        isSpacePanning = false
        isMiddlePanning = false
        lastPanPoint = nil
        isZoomScrolling = false
        scrollZoomGesture = ScrollZoom.Gesture()
        scrollGestureWasZoom = false
        // The image layer's in-flight state dies with the window too.
        dropImageSelection()
        imageGesture = nil
        imageGestureStartImages = nil
        mixedMove = nil
    }

    // MARK: - Panning the endless canvas

    private var isPanning: Bool { (isSpacePanning || isMiddlePanning) && lastPanPoint != nil }

    /// Shifts the current page's pan offset: the marks on screen shift by the
    /// opposite of `delta` and their stored points never change. The offset is
    /// page space, so a screen drag is divided by the zoom — panning keeps
    /// following the pointer at any zoom.
    func pan(byPointerDelta delta: CGSize) {
        board.pan(by: CGSize(width: -delta.width / zoom, height: -delta.height / zoom))
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if isSpacePanning || event.buttonNumber == 2 {
            isMiddlePanning = event.buttonNumber == 2
            lastPanPoint = convert(event.locationInWindow, from: nil)
            reassertCursor() // pan drag starts → closed hand (S3)
            return
        }
        // The select tool (V) claims the page's image layer, the way the
        // editor's canvas does: the image is content you select and transform,
        // and it needs no modifier to remember (B4, the owner's second pass).
        if state.tool == .select, !event.modifierFlags.contains(.command) {
            // The mixed move runs FIRST (T4/S3): a selection holding both
            // kinds must move together without the press collapsing it —
            // `grabBoardImage` clears the mark selection and
            // `super.mouseDown` collapses it, and both must never see this
            // press.
            if beginMixedMove(at: convert(event.locationInWindow, from: nil)) { return }
            if grabBoardImage(at: convert(event.locationInWindow, from: nil)) { return }
        }
        // A press that did not take the image stack moves the focus away from
        // it (the owner: "la imagen nunca pierde el borde azul de edicion
        // aunque no este el foco en esa marca"). The border marks what the next
        // gesture acts on, so drawing or selecting a mark drops it.
        dropImageSelection()
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if isPanning {
            let point = convert(event.locationInWindow, from: nil)
            if let last = lastPanPoint {
                pan(byPointerDelta: CGSize(width: point.x - last.x, height: point.y - last.y))
            }
            lastPanPoint = point
            return
        }
        // The MIXED move's live application (T4/S3+S6): the travel the group
        // is ALLOWED to take — the captures' own placement clamp decides,
        // and the marks take that same clamped travel so the two kinds stop
        // as ONE at the page edge and never drift apart — applied to the
        // images through `movePageImages` and to the marks beside them.
        if let moving = mixedMove {
            let viewPoint = convert(event.locationInWindow, from: nil)
            let pagePoint = viewTransform.point(toPage: viewPoint)
            let travel = CGSize(width: pagePoint.x - moving.grab.x, height: pagePoint.y - moving.grab.y)
            let starts = moving.imageIndices.compactMap { index in
                moving.startImages.indices.contains(index) ? moving.startImages[index].rect : nil
            }
            guard starts.count == moving.imageIndices.count else { return }
            let allowed = board.allowedGroupTravel(
                at: moving.imageIndices, from: starts, by: travel,
                clampedTo: viewTransform.rect(toPage: bounds)
            )
            board.movePageImages(
                at: moving.imageIndices, from: starts, by: allowed,
                clampedTo: viewTransform.rect(toPage: bounds)
            )
            updateMovingSelectedMarks(
                to: CGPoint(x: moving.grab.x + allowed.width, y: moving.grab.y + allowed.height)
            )
            needsDisplay = true
            return
        }
        // The image gesture's live application: the whole drag is ONE value
        // change per layer it moves, applied per event and clamped by the model.
        if let gesture = imageGesture {
            let viewPoint = convert(event.locationInWindow, from: nil)
            switch gesture {
            case let .move(indices, grab):
                // The pointer's page-space travel since the grab, applied to the
                // placements the drag started from: one point of travel is one
                // page point at any zoom, so the grabbed layer stays under the
                // pointer and every other member keeps its place in the group.
                let pagePoint = viewTransform.point(toPage: viewPoint)
                let travel = CGSize(width: pagePoint.x - grab.x, height: pagePoint.y - grab.y)
                let starts = indices.compactMap { index in
                    imageGestureStartImages.flatMap { images in
                        images.indices.contains(index) ? images[index].rect : nil
                    }
                }
                guard starts.count == indices.count else { break }
                board.movePageImages(
                    at: indices, from: starts, by: travel, clampedTo: imageGestureCanvas
                )
            case let .resize(index, handle, startViewRect):
                // The resize runs in the layer's OWN frame — the grip rules are
                // the editor's, and a turned capture resizes along its own axes
                // (image-frame-rotation S3). Shift holds the shape, the way it
                // does everywhere the V tool resizes (B4).
                let layer = board.currentPage.images[index]
                let ownNow = layer.point(fromPage: viewTransform.point(toPage: viewPoint))
                let region = event.modifierFlags.contains(.shift)
                    ? EditorCropRule.lockedRegion(
                        from: startViewRect, dragging: handle, to: ownNow, in: imageGestureCanvas)
                    : EditorCropRule.region(
                        from: startViewRect, dragging: handle, to: ownNow, in: imageGestureCanvas)
                board.placePageImage(onLayer: index, at: region, clampedTo: imageGestureCanvas)
            case let .rotate(index, startRotation, startAngle):
                let centre = viewTransform.point(fromPage: board.currentPage.images[index].centre)
                let angle = atan2(viewPoint.y - centre.y, viewPoint.x - centre.x)
                board.rotatePageImage(onLayer: index, to: startRotation + (angle - startAngle))
            }
            needsDisplay = true
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        // The mixed move's ONE commit (T4/S4): the marks' half applies without
        // its own history report (`finishMovingSelectedMarksWithoutHistory`),
        // the captures already sit clamped on the layer, and ONE mixed entry
        // carries both halves to the undo stream. A gesture that moved
        // nothing — neither marks nor stack — is no entry at all.
        if let moving = mixedMove {
            let movedMarks = finishMovingSelectedMarksWithoutHistory()
            let after = board.currentPage.images
            mixedMove = nil
            if !movedMarks.isEmpty || after != moving.startImages {
                onBoardMixedMove?(moving.startImages, after, board.currentIndex)
            }
            needsDisplay = true
            return
        }
        if imageGesture != nil {
            // One edit per drag, reported with the stack the page carried when
            // the gesture began: a move and a resize are single steps on the
            // undo stream, and the restore puts back the exact stack (S6).
            let before = imageGestureStartImages ?? []
            imageGestureStartImages = nil
            // The gesture is over: the value change already sits on the layer
            // (applied live and clamped by the model). No journal step here —
            // see the undo note on `deleteBoardImageIfSelected`.
            imageGesture = nil
            needsDisplay = true
            noteBoardImageEdit(before: before)
            return
        }
        let wasPanning = isPanning
        if event.buttonNumber == 2 {
            isMiddlePanning = false
            lastPanPoint = nil
            if wasPanning { reassertCursor() } // drag end → open hand (space held) or the tool cursor
            return
        }
        lastPanPoint = nil
        if wasPanning { reassertCursor() }
        super.mouseUp(with: event)
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Escape clears the PAGE, and the page's image layer is part of it.
        // The overlay's clear knows strokes only, so the layer used to survive
        // a gesture whose hint promises "esc clear page". A mark selection
        // still goes first — one stray click never costs the page — and, like
        // every other image-lane edit (⌫, ⌥-drag), removing the layer is not
        // journalled.
        if event.keyCode == 53 {
            let hadMarkSelection = !selectedMarkIDs.isEmpty
            super.keyDown(with: event)
            if !hadMarkSelection { removePageImageOnEscape() }
            return
        }
        // Space pans (the app-wide convention); holding it never draws.
        if event.keyCode == 49 {
            if !event.isARepeat {
                isSpacePanning = true
                reassertCursor() // space held → open hand (S3)
            }
            return
        }
        let modifiers = event.modifierFlags
        // ⌫ — with the page's image layer selected (and no mark selection to
        // take the key first), the layer goes away.
        if event.keyCode == 51 || event.keyCode == 117, deleteBoardImageIfSelected() { return }
        // ⌥← / ⌥→ reorder the current page inside the board.
        if modifiers.contains(.option), !modifiers.contains(.command) {
            switch event.charactersIgnoringModifiers {
            case "\u{F702}": // ⌥←
                moveCurrentPageLeft()
                return
            case "\u{F703}": // ⌥→
                moveCurrentPageRight()
                return
            default:
                break
            }
        }
        if modifiers.contains(.command), let characters = event.charactersIgnoringModifiers {
            switch characters {
            case "\u{F702}": // ⌘←
                selectPreviousPage()
                return
            case "\u{F703}": // ⌘→
                selectNextPage()
                return
            case "\u{7F}": // ⌘⌫
                deleteCurrentPage()
                return
            case "0": // ⌘0 — pan and zoom back together (T5/S5)
                resetPageView()
                return
            case "+", "=": // ⌘+ / ⌘=
                zoomPageIn()
                return
            case "-", "_": // ⌘−
                zoomPageOut()
                return
            case "b", "B": // ⌘B
                togglePageBackground()
                return
            case "]": // ⌘] — Bring Forward; ⌥⌘] — Bring to Front (S1)
                if modifiers.contains(.option) {
                    arrange(.bringToFront)
                } else {
                    arrange(.bringForward)
                }
                return
            case "[": // ⌘[ — Send Backward; ⌥⌘[ — Send to Back (S1)
                if modifiers.contains(.option) {
                    arrange(.sendToBack)
                } else {
                    arrange(.sendBackward)
                }
                return
            default:
                break
            }
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            isSpacePanning = false
            // Space release → the tool cursor, or the closed hand if a pan
            // drag is still running.
            reassertCursor()
            return
        }
        super.keyUp(with: event)
    }

    /// A hard clear wipes the presented page's whole journal with no undo
    /// step left behind (the deactivate-path `canvas.clear()` and the
    /// toolbar's clear both land here), so every bare-path record naming
    /// this page is dead: the journal guard would refuse each one, but the
    /// records would still linger and accumulate across the board's open
    /// lifetime. Dropping them here keeps the record stacks bounded by the
    /// live history — the other pages' records stay, their journals are
    /// untouched.
    override func clear() {
        super.clear()
        let wipedPage = board.currentIndex
        clearUndoPages.removeAll { $0 == wipedPage }
        clearRedoPages.removeAll { $0 == wipedPage }
        batchUndoPages.removeAll { $0 == wipedPage }
        batchRedoPages.removeAll { $0 == wipedPage }
    }
}

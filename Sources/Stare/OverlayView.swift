import AppKit
import StareCore

/// Draws one display's marks and turns mouse and keyboard input into a
/// `DrawingSession`. Coordinates are top-left origin, local to the display.
/// The whiteboard subclass swaps the coordinate origin for the page's pan
/// offset through the `panOffset` hook and paints its own background, so both
/// layers share one input path.
class OverlayView: NSView {
    let state: EditorState
    /// The session is also *replaced* whole (the boot-scoped restore on
    /// re-entry and after a relaunch, `OverlayController.restoreDrawingSessions`),
    /// and that path bypasses every incremental mutation below that calls
    /// `noteBlurInterestChanged` explicitly. The observer is the one funnel that
    /// cannot miss a restore: any new session — restored, cleared, page-swapped
    /// — re-reports blur interest here, so a restored blur mark starts capturing
    /// frames again instead of painting the neutral fallback.
    var session = DrawingSession() {
        didSet { noteBlurInterestChanged() }
    }
    var onEscape: (() -> Void)?
    /// Reports a committed mark so the controller can undo across displays.
    /// Reports a committed mark so the controller can undo across displays.
    var onCommit: ((Stroke) -> Void)?
    /// Command-Z is global: the controller owns the undo history.
    var onUndo: (() -> Void)?
    /// Shift-Command-Z is global for the same reason.
    var onRedo: (() -> Void)?
    /// Marks removed by the eraser, so the undo history can drop them too.
    var onErase: (([UUID]) -> Void)?
    /// A committed transform of an existing mark (move, scale, rotate), so the
    /// global history records it in real order: one drag is one undo step.
    var onTransform: ((Stroke) -> Void)?
    /// A committed group move (T6b/S8): every mark of a multi-selection moved
    /// together in one drag. The session journalled the batch, so the global
    /// history records it as ONE entry — one ⌘Z returns every mark, ⇧⌘Z moves
    /// them again.
    var onBatchTransform: (([Stroke]) -> Void)?
    /// A mark deleted with the cursor, so the global history can hand it to
    /// the owning display's redo stack.
    var onDelete: ((UUID) -> Void)?
    /// Escape with nothing selected: clears this layer's marks (the whiteboard's
    /// current page) and stays in drawing mode. The clear goes into the global
    /// history as one undoable step (T4/S5), so the controller routes it and
    /// a later Command-Z can restore everything it removed.
    var onClearMarks: (() -> Void)?
    /// This view selected a mark: the controller clears the selection on every
    /// other display, so at most one mark is selected in the whole app.
    var onSelectionChanged: ((UUID) -> Void)?
    /// Asks for a capture: nil means the whole display, a rect means that area.
    var onCaptureRequest: ((CGRect?) -> Void)?
    /// Asks to capture the front window only, the mark space of this display
    /// included. Separate from `onCaptureRequest` because the target is not a
    /// rectangle the user dragged: it is whatever window the server puts first.
    /// Nil where there are no windows to shoot — on the whiteboard — so `⌥S`
    /// there falls through to the board capture it always did.
    var onCaptureWindowRequest: (() -> Void)?
    /// Latest live frames per display, owned by the controller. Blur marks
    /// paint the real screen content from here; nil in headless renders.
    weak var liveFrameSource: LiveFrameSource?
    /// Which display this view draws, so the frame source can be queried.
    var displayID: CGDirectDisplayID = 0
    /// Blur marks appear and disappear through several paths (drag, commit,
    /// undo, erase, clear); the live frame source needs a signal each time.
    var onBlurMarksChanged: (() -> Void)?
    /// The whiteboard bridge: every session mutation is handed to the board so
    /// its pages stay authoritative. Nil in the plain overlay.
    var boardSink: ((DrawingSession) -> Void)?

    // MARK: Area capture freeze (S11, T2b slice A)

    /// The frozen-frame lifecycle of the area drag (S11/T2b slice A). Pure
    /// lifecycle in StareCore; this view holds the image and paints it as the
    /// drag's base. The frozen base is stocked in the background — taken when
    /// the controller builds this canvas and refreshed after each area capture
    /// — so a `⇧S` drag freezes on a frame that already exists instead of
    /// waiting out a capture that starts with the drag itself (whose latency
    /// is longer than most drags). The per-drag ask survives only as the
    /// fallback for arming with no stocked frame. The board composes its own
    /// base at the arm through the same lifecycle (R5), not through a stock.
    private(set) var areaFrame = AreaCaptureFrameState()
    /// The frozen frame itself. Only read through `frozenAreaBase`, which
    /// gates on the lifecycle, so a stale image can never paint.
    private var areaFrameImage: CGImage?
    /// The token whose capture is in flight — the drag the arriving frame
    /// belongs to. Nil while nothing is on its way. One capture at a time: a
    /// re-arm while a frame is still on its way queues its ask behind the
    /// in-flight landing, so every landing is unambiguously the capture the
    /// view itself asked for and the state can reject it by token.
    private var areaFrameCaptureInFlight: AreaCaptureFrameState.Token?
    /// A pending drag armed while a capture was still in flight and owes its
    /// own ask once that landing comes home.
    private var areaFrameAskQueued = false
    /// Asks the controller to capture this display once for the drag's base —
    /// the fallback for a drag that finds no stocked frame. Every canvas with
    /// freeze-capable chrome carries it: the controller decides WHAT the base
    /// is (a screen capture on the display canvases; the board's own composed
    /// page on the board's, never Screen Recording — R5).
    var onAreaSelectionFrame: (() -> Void)?
    /// Asks the controller to capture this display to stock the drag's base
    /// ahead of any drag. The controller calls `stockAreaFrame` when it builds
    /// the canvas (activation, display rebuilds) and the view asks again after
    /// each area capture; nil on the board, whose base is composed at the arm
    /// itself — the page cannot change while the drag owns the pointer, so
    /// there is nothing to pre-arm.
    var onAreaSelectionStockFrame: (() -> Void)?

    /// The frame stocked for the next drag: captured in the background when
    /// the canvas is built and refreshed after each area capture. Truthful
    /// staleness contract: the screen as it was when drawing mode was entered,
    /// refreshed after each capture — never swapped under a drag already
    /// running on it. `clear()` (the leaving-the-overlay path) drops it, so a
    /// new session never inherits the previous one's pixels.
    private var areaFrameStock: CGImage?
    /// Whether a stock capture is in flight — one at a time, so a landing
    /// always answers the ask the view itself made.
    private var stockCaptureInFlight = false

    /// The drag's frozen base while one is frozen, nil otherwise. Also the
    /// base an area capture composes over, so the captured pixels are exactly
    /// the frame the user framed, even if the screen changed mid-drag.
    var frozenAreaBase: CGImage? {
        guard areaFrame.phase == .frozen else { return nil }
        return areaFrameImage
    }

    /// The area drag started: freeze on the stocked frame when there is one —
    /// instantly, no capture in the way — and only otherwise ask for one as
    /// the fallback (a stock capture that failed, a session that was cleared,
    /// or `⇧S` inside a still-flying first capture). Called from
    /// `beginAreaSelection` (the `⇧S` path). While a capture is still in
    /// flight (an `Esc`-and-re-arm inside one capture's latency), the ask
    /// queues behind its landing — the in-flight frame then lands as a
    /// superseded token and the state rejects it, instead of becoming the new
    /// drag's base.
    func beginAreaFrameFreeze() {
        let token = areaFrame.begin()
        areaFrameImage = nil
        if let stock = areaFrameStock {
            // The frame already exists: the drag freezes on it at once, and a
            // later stock landing replaces the stock for the next drag —
            // never the base under this one.
            areaFrameImage = stock
            areaFrame.land(token)
            needsDisplay = true
            invalidateLiveBlurMarks()
            return
        }
        guard areaFrameCaptureInFlight == nil else {
            areaFrameAskQueued = true
            return
        }
        areaFrameAskQueued = false
        askForAreaFrame(token)
    }

    /// Asks the controller for the frame and remembers which drag it will
    /// belong to, so the landing can be told apart from any other.
    private func askForAreaFrame(_ token: AreaCaptureFrameState.Token) {
        areaFrameCaptureInFlight = token
        onAreaSelectionFrame?()
    }

    /// Arms the stocked base: captures this display once in the background so
    /// a later `⇧S` freezes on a frame that already exists. One at a time; the
    /// controller calls this when the canvas is built, the view calls it again
    /// after each area capture. Without Screen Recording the capture fails and
    /// the stock stays empty, which leaves the fallback drag ask as today's
    /// whole behavior.
    func stockAreaFrame() {
        guard let onAreaSelectionStockFrame, !stockCaptureInFlight else { return }
        stockCaptureInFlight = true
        onAreaSelectionStockFrame()
    }

    /// The stocked frame landed (or failed). Only answers the ask the view
    /// itself made: a nil failure keeps whatever is stocked (nothing newer is
    /// available), and a landing that arrives after `clear()` dropped the
    /// stock is discarded, so it can never carry into a fresh session.
    func landStockFrame(_ image: CGImage?) {
        guard stockCaptureInFlight else { return }
        stockCaptureInFlight = false
        guard let image else { return }
        areaFrameStock = image
        Diag.log("area frame stocked \(image.width)x\(image.height)")
    }

    /// The requested frame landed (or failed). Called on the main thread by
    /// the controller after the capture returns; the landing is stamped with
    /// the token whose ask was in flight, so a frame belonging to a drag that
    /// already ended — or that was superseded by an `Esc`-and-re-arm — is
    /// stale and dropped by the lifecycle, never painted.
    func landAreaFrame(_ image: CGImage?) {
        let landing = areaFrameCaptureInFlight
        areaFrameCaptureInFlight = nil
        let queuedAsk = areaFrameAskQueued
        areaFrameAskQueued = false

        guard areaFrame.phase == .pending else { return }

        // A queued ask means the pending drag armed while an earlier capture
        // was still in flight: this landing can only be that older capture.
        // Drop it and let the pending drag ask its own frame now.
        if queuedAsk {
            if let token = areaFrame.pendingToken { askForAreaFrame(token) }
            return
        }

        guard let landing, landing == areaFrame.pendingToken else { return }
        guard let image else {
            // The capture failed (no Screen Recording, unavailable display):
            // release the pending state and let the drag run live, as before
            // the freeze existed — never waiting on a base that will not come.
            releaseAreaFrame()
            return
        }
        areaFrameImage = image
        areaFrame.land(landing)
        needsDisplay = true
        // Existing blur marks must re-source from the frozen base at once, so
        // what they blur is what the user is framing.
        invalidateLiveBlurMarks()
    }

    /// Releases the frozen base: on capture, on a stray click, on `Esc` (the
    /// drag cancel), on leaving the overlay (`clear`) and on deactivation
    /// (deactivate → clearAll → clear). The overlay goes back to exactly what
    /// it was. The stocked frame is not part of the drag's lifecycle: a
    /// cancelled drag keeps it (the screen under the overlay has not changed),
    /// and `clear` drops it explicitly (see below).
    func releaseAreaFrame() {
        guard areaFrame.release() || areaFrameImage != nil else { return }
        areaFrameImage = nil
        areaFrameAskQueued = false
        needsDisplay = true
    }

    // MARK: Area capture memory and loupe (S11, T2b slice B)

    /// The last confirmed area of this canvas, session-scoped: the next `⇧S`
    /// pre-loads it as the starting marquee, a plain `Return` confirms and
    /// captures it with no drag, and starting a drag replaces it. Cleared when
    /// the overlay deactivates (`clear`). Nothing persists to disk, nothing in
    /// Settings.
    private var areaMemory = AreaCaptureMemory()

    /// The pointer while area mode is armed (S4), so the guides and the loupe
    /// can follow it. It is set the moment the mode arms — read straight off
    /// the screen's pointer, no click needed — on every `mouseMoved` (the
    /// armed state tracks the pointer without a drag), and on every drag move;
    /// nil the moment the mode leaves or the pointer leaves this display, so
    /// the chrome never outlives the armed state or the pointer's presence on
    /// it. The guides read it too: both pieces are the pointer's own chrome.
    private var areaPointerPoint: CGPoint?

    /// Whether this canvas remembers its confirmed areas (S11/T2b slice B):
    /// the next `⇧S` pre-loads the last rectangle and plain `Return` captures
    /// it. The controller sets it on the drawing overlay's display canvases
    /// only. The board draws the SAME live chrome (R5 made the loupe one
    /// system with the rest) but never remembers: the board's view space
    /// moves with the page's pan and zoom, so a remembered view-space
    /// rectangle would frame different page content after a pan — the S11
    /// display-only scope rule for the memory, kept while the chrome unified.
    var isAreaCaptureCanvas = false

    /// The page this display's edits belong to in the global history: nil on
    /// the plain overlay, which has no pages. The whiteboard's current page
    /// index rides on the clear and batch-move entries (T4/S5, T6b/S8), so
    /// undo and redo reach the page the change happened on instead of
    /// whichever page the display happens to present when the entry pops.
    var historyPage: Int? { nil }

    /// Page-space hook: view space minus this offset equals page space, so
    /// stroke points stored in page space keep their position on screen. Zero
    /// in the plain overlay, the current page's offset on the whiteboard.
    var panOffset: CGSize { .zero }

    /// Page-space hook: 1 everywhere but the whiteboard, which shows the
    /// current page's zoom (T5/S5).
    var zoom: CGFloat { 1 }

    /// The one mapping between page space and view space this layer draws
    /// with: `view = (page − offset) × zoom`, straight from StareCore — the
    /// arithmetic never spreads through the view.
    var viewTransform: BoardTransform {
        BoardTransform(offset: panOffset, zoom: zoom)
    }

    /// Converts a view point into page space, the space stroke points live in.
    func pagePoint(_ viewPoint: CGPoint) -> CGPoint {
        viewTransform.point(toPage: viewPoint)
    }

    /// Converts a page-space point back into view space.
    func viewPoint(fromPage point: CGPoint) -> CGPoint {
        viewTransform.point(fromPage: point)
    }

    /// Converts a page-space rect into view space, for dirty rectangles.
    func viewRect(fromPage rect: CGRect) -> CGRect {
        viewTransform.rect(fromPage: rect)
    }

    /// Converts a view rect into page space — what a screen region covers in
    /// page space, for culling and the dot grid.
    func pageRect(fromView rect: CGRect) -> CGRect {
        viewTransform.rect(toPage: rect)
    }

    /// Notifies the whiteboard bridge that the session changed.
    func noteSessionChanged() {
        boardSink?(session)
    }

    /// Reports a committed batch transform (T6b/S8). A hook rather than the
    /// property itself so the whiteboard can record the page the move
    /// happened on before the report leaves; the base path is exactly the
    /// controller's wiring call.
    func noteBatchCommitted(_ strokes: [Stroke]) {
        onBatchTransform?(strokes)
    }

    static let textFont = font(ofSize: OverlayStyle.textSize)

    /// The system UI font at `size`, the one shape every text size takes.
    static func font(ofSize size: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: .regular)
    }
    private static let eraserRadius: CGFloat = 8

    private var textField: NSTextField?
    /// The committed text mark the open editor is changing (S1/S2 of
    /// odd/tasks/text-editing.md), nil while a new text is typed. It is not
    /// drawn while its editor is open: the editor shows it.
    private var editingText: Stroke?
    /// Where the open editor's first line starts, in view space: its first
    /// glyph's left edge and its line box's top. The editor is kept on it as
    /// it grows, so the text never moves while it is typed.
    private var textAnchor: CGPoint = .zero
    private var laserTimer: Timer?
    private var pointerLocation: CGPoint?
    /// Current scale of the click pulse, shared by every display and pushed
    /// in by the controller's timer. 1 whenever nobody clicked.
    private var pointerPulseScale: CGFloat = 1
    private var isSelectingArea = false
    private var selectionOrigin: CGPoint?
    private var selectionRect: CGRect?
    private var lastPointerChange = Date()
    /// The idle fade's clock: the real time, replaced by tests so a still
    /// pointer's fade can be stepped without waiting.
    var clock: () -> Date = Date.init
    /// The idle-fade alpha the highlight was last invalidated at.
    private var pointerAlphaShown: CGFloat = 1
    /// Pointer mode paints only the highlight: no marks, no frame, no hint.
    var showsOnlyPointer = false {
        didSet { needsDisplay = true }
    }

    /// Bounds of committed marks, computed once, so a redraw never rebuilds a
    /// path just to decide whether a stroke is visible. Page space, so the
    /// whiteboard clears it when the presented page changes. Rotated marks
    /// store their rotated bounds, which is what culling needs.
    var committedBounds: [UUID: CGRect] = [:]
    private var lastDragPoint: CGPoint?
    private var lastStraight = false
    private var lastInputTimestamp: TimeInterval = 0

    // MARK: - Mark selection (T11/S6)

    /// The marks this view has selected, primary first. One mark from a plain
    /// click; the array grows when a marquee (T6/S8) selects several or ⇧
    /// adds one. `selectedMarkID` stays the primary the single-mark chrome and
    /// the drag act on; when the array holds several, the chrome draws only
    /// each mark's box and drags still address the primary alone.
    private(set) var selectedMarkIDs: [UUID] = []

    /// The primary selected mark, if any. At most one display holds a selection
    /// in the whole app: selecting reports through `onSelectionChanged` so the
    /// controller clears the selection on every other display.
    var selectedMarkID: UUID? { selectedMarkIDs.first }
    /// The drag in progress on the selected mark. Every frame transforms the
    /// untouched snapshot into a preview; the session is journalled exactly
    /// once, on mouse up, so one drag is one undo step.
    private var selectionDrag: SelectionDrag?

    /// The marquee drag (T6/S8): a select-tool drag that began on empty canvas
    /// selects every mark it intersects when it ends. The origin and the live
    /// rect are view space; `marqueeAdditive` remembers ⇧ at drag start. Nil
    /// origin means no marquee runs and the rect never draws.
    private var marqueeOrigin: CGPoint?
    private var marqueeRect: CGRect?
    private var marqueeAdditive = false
    /// Untouched drag-start snapshot the preview is transformed from.
    private var selectionOriginal: Stroke?
    /// The transformed mark drawn live on top during a drag.
    private var selectionPreview: Stroke?
    /// Group move (T6b/S8): the untouched snapshots of every selected mark,
    /// non-empty only while a group move drag runs on a multi-selection. Each
    /// frame translates them all by the same delta; the session is journalled
    /// exactly once, as one batch, on mouse up.
    private var groupOriginals: [Stroke] = []
    /// The translated previews matching `groupOriginals`, same order.
    private var groupPreviews: [Stroke] = []

    /// What a drag on the selected mark does. The handle decides: the body
    /// moves, a corner resizes, the knob rotates. A corner drag deforms the mark
    /// — each axis follows the pointer on its own — and holding ⇧ holds the
    /// shape it had. That rule is `MarkTransform`'s.
    private enum SelectionDrag {
        case move(start: CGPoint)
        case scale(handle: MarkHandle)
        case rotate(startAngle: CGFloat)
    }

    /// Extra reach when grabbing a mark with the cursor, so a click near a
    /// mark selects instead of missing.
    static let selectionHitRadius: CGFloat = 10

    /// Gives the selection up: no handles remain and no stale id survives a
    /// page change or a clear.
    func clearSelection() {
        guard !selectedMarkIDs.isEmpty || selectionDrag != nil || selectionOriginal != nil
            || selectionPreview != nil || marqueeOrigin != nil else { return }
        selectedMarkIDs = []
        selectionDrag = nil
        selectionOriginal = nil
        selectionPreview = nil
        groupOriginals = []
        groupPreviews = []
        marqueeOrigin = nil
        marqueeRect = nil
        marqueeAdditive = false
        needsDisplay = true
    }

    init(frame: NSRect, state: EditorState, onEscape: @escaping () -> Void) {
        self.state = state
        self.onEscape = onEscape
        super.init(frame: frame)
        // No layer backing: a stroke is a handful of paths, and direct drawing
        // into the window's backing store avoids a Core Animation transaction
        // per mouse event.
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OverlayView is created in code only")
    }

    // Top-left origin, so stroke points map directly onto screen and capture
    // coordinates without a flip.
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The panel must take key status on click so tool keys and Escape work
    /// while the app itself never shows a window or a Dock icon.
    override var needsPanelToBecomeKey: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        // `.mouseMoved` is the delivery half of the armed area mode (S4): the
        // guides and the loupe are the pointer's crosshair and must follow the
        // pointer before any click, so the canvas has to hear bare moves. The
        // window already opts in (`acceptsMouseMovedEvents`), the way the
        // editor canvas and the cards solved the same need; the only other
        // answer a move gets is the cursor re-assertion below — no second
        // ambient `NSCursor` path is added.
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
                owner: self,
                userInfo: nil
            )
        )
    }

    /// `.activeAlways` keeps the tool cursor working even when the app is not the
    /// active one, which cursor rectangles alone do not allow.
    override func cursorUpdate(with event: NSEvent) {
        reassertCursor()
    }

    /// The cursor an active canvas gesture (pan, zoom) shows instead of the
    /// tool cursor (S3). Nil in the plain overlay and whenever no gesture
    /// runs; the board view sets it at gesture start and clears it on every
    /// exit path (drag end, space release, scroll end, view disappearing).
    /// While set, every cursor re-assertion below shows it, so moving the
    /// pointer mid-gesture never flashes the tool cursor back.
    var gestureCursor: NSCursor? { nil }

    /// The cursor this canvas answers with right now — the ONE decision
    /// every reassertion draws from. While an area selection is armed the
    /// SYSTEM crosshair answers regardless of which tool is selected
    /// (S5: "el cursor siempre debe ser la cruz" — armed area mode is a
    /// drafting state whose on-canvas chrome is the crosshair, so the
    /// pointer must never contradict it); outside area mode the same
    /// decision answers exactly what it always answered: the gesture
    /// cursor while one runs, the tool cursor otherwise. There is no
    /// second ambient `NSCursor` path: arming (`beginAreaSelection`) and
    /// every disarm (capture, Esc, Return) re-assert through
    /// `reassertCursor` below, so leaving area mode restores the tool's
    /// own cursor through this same single decision.
    func answeredCursor() -> NSCursor {
        if isSelectingArea { return .crosshair }
        return gestureCursor ?? cursorForTool
    }

    func reassertCursor() {
        answeredCursor().set()
    }

    /// Each tool shouts what it does (T2/S2): the pure per-tool choice is
    /// `Tool.cursor` in StareCore; this serves the matching `NSCursor`.
    private var cursorForTool: NSCursor {
        Self.cursor(for: state.tool.cursor, ink: state.ink)
    }

    /// The role → `NSCursor` mapping, `internal` so the self test exercises
    /// the real path the canvas shows. System cursors where one genuinely
    /// does the tool's job: the arrow for the edit cursor, the I-beam for
    /// text, and the crosshair — the drafting cursor — for the drafting
    /// tools (line, and since S7 arrow, rectangle and ellipse, and since
    /// S1 blur and spotlight). Every other role is a small glyph drawn here,
    /// centred on the hotspot (the highlighter nib on its chisel edge): a white core over a dark outline reads on
    /// light and on dark canvases, and no new asset files exist. The glyph
    /// for each role is schematic — it says the tool's shape, not the
    /// toolbar's exact SF Symbol — which is the documented "dentro de lo
    /// posible" trade (see `ToolCursor`). S1 retired the blur's dot grid and
    /// the spotlight's beam glyph: their roles answer the crosshair, so the
    /// drawn art was unreachable.
    /// `ink` tints the glyphs that show the active colour — today only the
    /// highlighter's nib; every other role ignores it.
    static func cursor(for role: ToolCursor, ink: Ink = .yellow) -> NSCursor {
        switch role {
        case .editArrow: .arrow
        case .textIBeam: .iBeam
        case .lineCrosshair, .arrowCrosshair, .rectangleCrosshair, .ellipseCrosshair,
            .blurCrosshair, .spotlightCrosshair: .crosshair
        case .penDot: penDotCursor
        case .markerBeam: markerNibCursor(ink)
        case .numberRings: numberRingsCursor
        case .laserSpark: laserSparkCursor
        case .eraserRing: eraserRingCursor
        }
    }

    /// The five drawn cursors, built once each and served straight off a
    /// case-of-a-case (T2/S2), never through a role-keyed dictionary: a
    /// hash-table lookup on this enum proved unreliable in some runtimes
    /// (iterations matched while bucket lookups answered nil), so the
    /// mapping stays a switch — the compiler enforces coverage, the runtime
    /// compares nothing. The `?? .crosshair` guards a builder change only.
    private static let penDotCursor = ToolGlyphCursor.cursor(for: .penDot) ?? .crosshair
    /// One highlighter nib per ink, built once each, picked by the ink's
    /// position in `Ink.allCases` (no hash lookup, for the same reason).
    private static let markerNibCursors: [NSCursor] = Ink.allCases.map {
        ToolGlyphCursor.cursor(for: .markerBeam, ink: $0) ?? .crosshair
    }

    private static func markerNibCursor(_ ink: Ink) -> NSCursor {
        markerNibCursors[Ink.allCases.firstIndex(of: ink) ?? 0]
    }
    private static let numberRingsCursor = ToolGlyphCursor.cursor(for: .numberRings) ?? .crosshair
    private static let laserSparkCursor = ToolGlyphCursor.cursor(for: .laserSpark) ?? .crosshair
    private static let eraserRingCursor = ToolGlyphCursor.cursor(for: .eraserRing) ?? .crosshair

    /// The roles a drawn 16-pt glyph serves (S1's contract pin): the drawn
    /// set and the identity-served set must together cover every cursor
    /// role exactly once, so the contract cannot silently lose one.
    static func isGlyphServed(_ role: ToolCursor) -> Bool {
        switch role {
        case .penDot, .markerBeam, .numberRings, .laserSpark, .eraserRing: true
        case .editArrow, .textIBeam, .lineCrosshair,
            .arrowCrosshair, .rectangleCrosshair, .ellipseCrosshair,
            .blurCrosshair, .spotlightCrosshair: false
        }
    }

    override func mouseEntered(with event: NSEvent) {
        reassertCursor()
        // The armed area mode's chrome is the pointer's, so a pointer that
        // enters this display from another one places the crosshair at once,
        // without waiting for the first `mouseMoved` tick inside.
        if isSelectingArea {
            updateAreaPointer(at: convert(event.locationInWindow, from: nil))
        }
    }

    override func mouseMoved(with event: NSEvent) {
        // Re-assert the cursor on every move: cursor rectangles only fire
        // when the pointer crosses a boundary, which is why the cursor used to
        // change only after jumping to another display. A gesture cursor (S3)
        // wins while it is set.
        reassertCursor()
        // Armed area mode follows the pointer with no click (S4): the guides
        // and the loupe are the pointer's crosshair, so the move itself is
        // where their chrome lives. Before the mode is armed a move has no
        // drawing meaning.
        guard isSelectingArea else { return }
        updateAreaPointer(at: convert(event.locationInWindow, from: nil))
    }

    private func updateAreaPointer(at point: CGPoint) {
        guard areaPointerPoint != point else { return }
        areaPointerPoint = point
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        // The pointer left this display: the armed mode's crosshair and loupe
        // draw nothing here until it returns (a pointer that is not on this
        // display has no crosshair to draw, and the other display's canvas is
        // the one that answers).
        if isSelectingArea, areaPointerPoint != nil {
            areaPointerPoint = nil
            needsDisplay = true
        }
        guard let previous = pointerLocation else { return }
        pointerLocation = nil
        setNeedsDisplay(pointerRect(around: previous, scale: pointerPulseScale))
    }

    // MARK: - Session

    var isEmpty: Bool { session.isEmpty }

    /// The session fades laser marks using the user's configured lifetime.
    func syncPreferences() {
        session.laserLifetime = state.laserLifetime
        window?.invalidateCursorRects(for: self)
        reassertCursor()
    }

    func clear() {
        // S9: a clear is another way area mode leaves — the palette's Clear
        // button (`clearAll`) runs while the view stays alive, and the
        // deactivation clear runs ahead of it. Without the disarm, the armed
        // crosshair (`answeredCursor`), the armed shroud (`drawSelection`)
        // and the armed state itself would survive on a session that no
        // longer exists — a sticky crosshair the next session inherits. The
        // disarm goes through the same path a cancelled drag uses, so the
        // single answered-cursor decision restores the tool's own cursor.
        if isSelectingArea { cancelAreaSelection() }
        session.clear()
        committedBounds.removeAll()
        clearSelection()
        finishTextEditing(commit: false)
        stopLaserTimer()
        releaseAreaFrame()
        // The stocked frame never survives a cleared session: `clear` is also
        // the deactivation path, so the next session starts with no base at
        // all and arms its own fresh stock. The in-flight flag goes with it,
        // so a refresh landing that arrives after the clear is discarded
        // instead of restocking a session that already ended.
        areaFrameStock = nil
        stockCaptureInFlight = false
        areaMemory.clear()
        areaPointerPoint = nil
        // The lean ⌘⇧4 session's flag goes with the canvases it armed (S7):
        // a clear is a session boundary either way, and a stale flag must
        // never colour a later ⇧-armed gesture in a real drawing session.
        isLeanAreaSession = false
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
    }

    /// The Escape clear (T4/S5): the whole layer goes as ONE undoable step of
    /// the global history — the session journals the batch, so a later
    /// Command-Z restores the exact marks and Shift-Command-Z clears them
    /// again. An empty layer reports false and adds no history step.
    @discardableResult
    func clearForUndo() -> Bool {
        let removedAny = session.clearForUndo()
        committedBounds.removeAll()
        clearSelection()
        finishTextEditing(commit: false)
        stopLaserTimer()
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return removedAny
    }

    /// Drops selected ids that are no longer in the session, keeping the
    /// primary consistent — a history jump or an erase must not leave handles
    /// pointing at marks that are gone. A still-live selection just shrinks.
    private func pruneSelection() {
        let live = Set(session.strokes.map(\.id))
        let kept = selectedMarkIDs.filter { live.contains($0) }
        guard kept != selectedMarkIDs else { return }
        selectedMarkIDs = kept
        needsDisplay = true
    }

    /// Restores a selection snapshot taken before a page-routed history op
    /// borrowed another page's session (T4/S5, T6b/S8): the presented page's
    /// selection must survive the borrow untouched, and the setter is kept
    /// controllable here instead of being opened up wholesale.
    func restoreSelection(_ ids: [UUID]) {
        selectedMarkIDs = ids
    }

    /// Global undo of the Escape clear (T4/S5): the batch the clear removed
    /// comes back exactly as it was. The guard keeps the global order and the
    /// session's journal from drifting — a popped clear entry can never undo
    /// a different change than the one it names.
    @discardableResult
    func undoClearedMarks() -> Bool {
        guard session.canUndoClear, session.undo() else { return false }
        pruneSelection()
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// Global redo of the Escape clear (T4/S5): the restored batch goes away
    /// again, with the same session agreement as the undo side.
    @discardableResult
    func redoClearedMarks() -> Bool {
        guard session.canRedoClear, session.redo() else { return false }
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// Global undo of the group move (T6b/S8): the batch the drag moved comes
    /// back in one step. The guard keeps the global order and the session's
    /// journal from drifting — a popped batch entry can never undo a different
    /// change than the one it names, just like the clear entry above.
    @discardableResult
    func undoBatchMove() -> Bool {
        guard session.canUndoBatchMove, session.undo() else { return false }
        pruneSelection()
        committedBounds.removeAll()
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// Global redo of the group move (T6b/S8): the undone batch moves again,
    /// with the same session agreement as the undo side.
    @discardableResult
    func redoBatchMove() -> Bool {
        guard session.canRedoBatchMove, session.redo() else { return false }
        committedBounds.removeAll()
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// Discards the mark being dragged, if any.
    @discardableResult
    func discardActiveMark() -> Bool {
        guard session.active != nil else { return false }
        session.undo()
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// Puts back the mark the global history undid on this display. The redo
    /// journal answers by id, so a transform undone here reapplies too — the
    /// old guard on `undoneStrokes` could not see transform entries.
    @discardableResult
    func redoMark(id: UUID) -> Bool {
        guard session.canRedo(markWithID: id), session.redo() else { return false }
        committedBounds.removeValue(forKey: id)
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// Reverses the newest change to the mark with this id, used by the global
    /// undo history: a draw goes away, a transform restores its geometry. The
    /// guard keeps the global order and the session's journal from drifting —
    /// the controller only pops an entry when the session agrees it is next.
    @discardableResult
    func undoMark(id: UUID) -> Bool {
        guard session.canUndo(markWithID: id), session.undo() else { return false }
        pruneSelection()
        committedBounds.removeValue(forKey: id)
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    /// ⌫ with a selection: every selected mark goes away through
    /// `remove(id:)`, so the session's redo journal holds them and the global
    /// history can restore each one.
    @discardableResult
    func deleteSelectedMark() -> Bool {
        var removed: [UUID] = []
        for id in selectedMarkIDs {
            guard session.strokes.contains(where: { $0.id == id }), session.remove(id: id) else { continue }
            committedBounds.removeValue(forKey: id)
            onDelete?(id)
            removed.append(id)
        }
        guard !removed.isEmpty else { return false }
        pruneSelection()
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        Diag.log("delete mark count=\(removed.count) ids=\(removed.prefix(3).map { $0.uuidString.prefix(8) }.joined(separator: ","))")
        return true
    }

    /// Removes a specific committed mark, used by the global undo history.
    @discardableResult
    func removeMark(id: UUID) -> Bool {
        guard session.remove(id: id) else { return false }
        committedBounds.removeValue(forKey: id)
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        return true
    }

    // MARK: - Live blur

    /// Live frames are only worth capturing while a blur mark is visible on
    /// this display, committed or being dragged.
    var hasLiveBlurMarks: Bool {
        session.active?.tool == .blur || session.strokes.contains { $0.tool == .blur }
    }

    /// A new live frame arrived: repaint the blur marks only. A frame cannot
    /// change anything else, so canvases without blur marks never redraw. The
    /// invalidation uses the rotated bounding box: a rotated blur patch draws
    /// outside its unrotated one, and repaintng only `bounds` would tear it.
    func invalidateLiveBlurMarks() {
        guard hasLiveBlurMarks else { return }
        for stroke in session.strokes where stroke.tool == .blur {
            setNeedsDisplay(stroke.displayBounds)
        }
        if let active = session.active, active.tool == .blur {
            setNeedsDisplay(active.displayBounds)
        }
    }

    /// Tells the frame source that blur interest may have changed; this is
    /// also what stops its timer when the last blur mark disappears.
    private func noteBlurInterestChanged() {
        onBlurMarksChanged?()
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        // A press without Shift is believed: a stuck modifier only ever adds
        // Shift, never takes it away.
        if !event.modifierFlags.contains(.shift) { keyboardShift = false }
        // The window under the pointer owns the keyboard so tool keys always
        // apply to the display being drawn on.
        window?.makeKey()
        window?.makeFirstResponder(self)
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = pagePoint(viewPoint)
        lastDragPoint = point
        lastStraight = false
        lastInputTimestamp = event.timestamp
        Diag.log("mouseDown \(Int(point.x)),\(Int(point.y)) tool=\(state.tool.rawValue)")

        if isSelectingArea {
            selectionOrigin = viewPoint
            selectionRect = CGRect(origin: viewPoint, size: .zero)
            areaPointerPoint = viewPoint
            needsDisplay = true
            return
        }

        switch state.tool {
        case .eraser:
            finishPendingTextEditing()
            erase(at: point)
            return
        case .text:
            beginTextEditing(at: point, viewPoint: viewPoint)
            return
        case .select:
            finishPendingTextEditing()
            // S1: a double-click on a text opens it for editing.
            if event.clickCount >= 2, let text = textMark(at: point, reach: selectionReach) {
                beginEditing(text)
                return
            }
            beginSelection(
                at: point,
                viewPoint: viewPoint,
                shift: event.modifierFlags.contains(.shift)
            )
            return
        default:
            // A mark of another tool must not leave a text editor behind: it
            // would keep its field as a subview and swallow what is underneath.
            finishPendingTextEditing()
        }

        // The redaction the user chose rides the mark from birth (T6b), so a
        // mark drawn here previews and saves with the same primitive.
        let placed = session.begin(
            at: point,
            tool: state.tool,
            ink: state.ink,
            fill: state.shapesFilled,
            arrowHead: state.arrowHeadStyle,
            redactionStyle: state.redactionStyle,
            spotlightShape: state.spotlightShape,
            pressureInk: state.penPressure,
            pressure: event.stylusPressure,
            weight: state.sizeWeight(for: state.tool)
        )
        if state.tool.isTransient { startLaserTimer() }
        noteBlurInterestChanged()
        noteSessionChanged()
        if state.tool.commitsImmediately {
            // A numbered step commits inside `begin`, so `mouseUp` never runs
            // for it. The badge is wider than the small drag dirty band: it has
            // to be invalidated at its own display bounds here, or only the
            // band around the click point repaints and the badge shows as a
            // clipped square without its digit until the next full redraw.
            committedBounds[placed.id] = placed.displayBounds
            setNeedsDisplay(viewRect(fromPage: placed.displayBounds))
            // And the commit has to reach the global history exactly once,
            // through the same report a drag-committed mark makes at mouse up
            // (mouseUp never runs for a click tool, so this cannot double):
            // one ⌘Z removes exactly this badge and ⇧⌘Z brings it back.
            onCommit?(placed)
        } else {
            setNeedsDisplay(dirtyRect(around: viewPoint, other: nil))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if isSelectingArea {
            let point = convert(event.locationInWindow, from: nil)
            guard let origin = selectionOrigin else { return }
            selectionRect = AreaSelectionGeometry.rect(
                from: origin,
                to: point,
                square: event.modifierFlags.contains(.shift),
                bounds: bounds
            )
            areaPointerPoint = point
            needsDisplay = true
            return
        }

        // Editing an existing mark: the handle decides, the preview follows.
        // A marquee drag (T6/S8) only grows its own rectangle, never a preview.
        if state.tool == .select {
            if marqueeOrigin != nil {
                updateMarquee(at: convert(event.locationInWindow, from: nil))
                return
            }
            if selectionDrag != nil {
                updateSelectionPreview(
                    at: pagePoint(convert(event.locationInWindow, from: nil)),
                    keepingShape: event.modifierFlags.contains(.shift)
                )
                return
            }
            return
        }

        if state.tool == .eraser {
            let viewPoint = convert(event.locationInWindow, from: nil)
            lastDragPoint = pagePoint(viewPoint)
            erase(at: lastDragPoint ?? .zero)
            return
        }

        let shift = event.modifierFlags.contains(.shift)
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = adjusted(pagePoint(viewPoint), shift: shift)
        let straight = straightConstraint(shift)
        let previousPoint = lastDragPoint
        // A shape or a line is defined by its endpoints, so its whole preview
        // changes on every move: invalidating only the last segment leaves the
        // previous previews painted, which is what looked like a dashed trail.
        // A Shift-straight pen or highlighter line is the same: the line from
        // the start to the pointer changes whole on every move, so it repaints
        // like a shape — repainting only around the pointer left pieces of the
        // old lines behind and the new one half drawn.
        let previousShapeBounds = state.tool.usesEndpointsOnly || (straight && lastStraight)
            ? session.active?.bounds : nil

        lastDragPoint = point
        lastInputTimestamp = event.timestamp
        session.extend(to: point, straight: straight, pressure: event.stylusPressure)

        if let previousShapeBounds, let currentShapeBounds = session.active?.bounds {
            let union = previousShapeBounds.union(currentShapeBounds).insetBy(dx: -4, dy: -4)
            setNeedsDisplay(viewRect(fromPage: union))
        } else if state.tool.usesEndpointsOnly || straight != lastStraight {
            lastStraight = straight
            needsDisplay = true
        } else {
            setNeedsDisplay(dirtyRect(around: viewPoint, other: previousPoint.map(viewPoint(fromPage:))))
        }
    }

    /// Shift means a straight line for freehand tools and a square or circle for
    /// shapes.
    private func adjusted(_ point: CGPoint, shift: Bool) -> CGPoint {
        guard shift, state.tool == .rectangle || state.tool == .ellipse,
              let start = session.active?.points.first else { return point }
        return PathBuilder.squareConstraint(from: start, to: point)
    }

    private func straightConstraint(_ shift: Bool) -> Bool {
        guard state.tool == .pen || state.tool == .highlighter else { return false }
        return keyboardShift ?? shift
    }

    /// Shift as the keyboard's own flagsChanged events last said, nil while
    /// none has reached this view since it took the keyboard. The straight
    /// line trusts it over a mouse event's flags: those come from the HID
    /// system state, which was seen holding a phantom right Shift (with a
    /// remapper's virtual keyboard) after the keyboard had reported the key
    /// released, and every mark kept coming out straight.
    private var keyboardShift: Bool?
    private var resignKeyObserver: NSObjectProtocol?

    /// Shift pressed or released while another window has the keyboard never
    /// reaches this view, so what it last heard goes stale the moment its
    /// window loses the keyboard.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let resignKeyObserver { NotificationCenter.default.removeObserver(resignKeyObserver) }
        resignKeyObserver = nil
        keyboardShift = nil
        guard let window else { return }
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboardShift = nil }
        }
    }

    /// Shift pressed or released mid-drag, without a move: a pen or
    /// highlighter mark switches between its straight line and its freehand
    /// path at once. The line lasts exactly as long as Shift is held.
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        keyboardShift = event.modifierFlags.contains(.shift)
        guard let active = session.active, active.tool == .pen || active.tool == .highlighter else { return }
        let straight = straightConstraint(event.modifierFlags.contains(.shift))
        guard straight != lastStraight else { return }
        session.setStraight(straight)
        lastStraight = straight
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if isSelectingArea {
            let rect = selectionRect
            isSelectingArea = false
            selectionOrigin = nil
            selectionRect = nil
            areaPointerPoint = nil
            needsDisplay = true
            // S5: disarm restores the tool's own cursor through the same
            // single answered-cursor path.
            reassertCursor()
            if let rect, AreaSelectionGeometry.isCaptureWorthy(rect) {
                // The capture runs first, while the frozen base still holds:
                // it composes over the frame the user framed, not over live
                // pixels the screen may have changed to mid-drag.
                onCaptureRequest?(rect)
                // S11/T2b slice B: the confirmed area becomes the next `⇧S`'s
                // starting marquee — on area-capture canvases only.
                if isAreaCaptureCanvas { areaMemory.confirm(rect) }
            } else {
                Diag.log("capture area too small, ignored")
                // S7/T7: a lean one-gesture session has nothing left after a
                // release that captured nothing — it closes the way Esc does,
                // never parked as an inert, tool-cursored drawing surface.
                if isLeanAreaSession { onEscape?() }
            }
            // Released on capture and on a stray click alike: the frozen base
            // never outlives the drag.
            releaseAreaFrame()
            // The capture consumed the drag's frame: re-stock in the
            // background so the next ⇧S again freezes on a frame that already
            // exists.
            stockAreaFrame()
            return
        }

        // Editing a mark: the pointer's final position is applied before the
        // preview is journalled exactly once, so one drag is one undo step,
        // never one per mouse event. A marquee drag ends by selecting what its
        // rectangle intersects (T6/S8).
        if state.tool == .select {
            if marqueeOrigin != nil {
                finishMarqueeSelection(at: convert(event.locationInWindow, from: nil))
            } else {
                updateSelectionPreview(
                    at: pagePoint(convert(event.locationInWindow, from: nil)),
                    keepingShape: event.modifierFlags.contains(.shift)
                )
                commitSelectionDrag()
            }
            return
        }

        // Click tools are committed by their own path: numbered steps when
        // placed, text when the editor confirms. Committing here would close the
        // text mark the click just opened.
        guard !state.tool.isClickTool else { return }

        let shift = event.modifierFlags.contains(.shift)
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = adjusted(pagePoint(viewPoint), shift: shift)
        // A release reports no pressure (the stylus has left), so the last
        // point keeps the press the drag ended with.
        session.extend(
            to: point, straight: straightConstraint(shift),
            pressure: session.active?.pressures?.last ?? 1)
        session.commit()
        if let committed = session.strokes.last {
            committedBounds[committed.id] = committed.bounds
            onCommit?(committed)
        }
        lastDragPoint = nil
        lastStraight = false
        Diag.log("commit strokes=\(session.strokes.count)")
        // Full redraw: the first mark also removes the armed frame at the edges.
        needsDisplay = true
        noteBlurInterestChanged()
        noteSessionChanged()
    }

    // MARK: - Area selection

    /// Internal for the tests: the `⇧S` entry point itself is what a test
    /// drives, so the freeze arms through the real path, not a parallel one.
    func beginAreaSelection() {
        finishPendingTextEditing()
        isSelectingArea = true
        selectionOrigin = nil
        // S11/T2b slice B: the last confirmed area pre-loads as the starting
        // marquee — a plain `Return` captures it with no drag, and starting a
        // drag replaces it. The whiteboard never pre-loads.
        selectionRect = isAreaCaptureCanvas ? areaMemory.preload : nil
        // S4: the chrome is the pointer's and must be present from the
        // moment the mode arms — no click, no move needed — so the pointer's
        // own location is read straight off the screen right here, the same
        // way the pointer highlight syncs (`NSEvent.mouseLocation` through
        // the window's convert). A pointer not over this display converts
        // out of bounds and paints nothing here until it moves onto it.
        // From here on every `mouseMoved` lands the point (and a pointer
        // entering this display places it through `mouseEntered`).
        areaPointerPoint = areaPointerFromScreen()
        // S5: armed → the crosshair answers from the moment the mode arms.
        reassertCursor()
        // The drag runs on a frame that was stocked ahead of it — the screen
        // as it was when drawing mode was entered, refreshed after each
        // capture. Only when none is on hand does it ask for its own frame.
        beginAreaFrameFreeze()
        needsDisplay = true
        Diag.log("area selection started preload=\(selectionRect != nil)")
    }

    /// The pointer's location in this view, read off the screen (never an
    /// `NSCursor` path — the cursor answers stay untouched): the armed mode's
    /// chrome must be present at arm time, before any `mouseMoved` arrives.
    /// Nil when there is no window to convert through.
    private func areaPointerFromScreen() -> CGPoint? {
        guard let window else { return nil }
        return convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    }

    private func cancelAreaSelection() {
        isSelectingArea = false
        selectionOrigin = nil
        selectionRect = nil
        areaPointerPoint = nil
        releaseAreaFrame()
        needsDisplay = true
        // S5: disarm restores the tool's own cursor through the same single
        // answered-cursor path.
        reassertCursor()
        Diag.log("area selection cancelled")
    }

    /// `Return` on the pre-loaded marquee (S11/T2b slice B): the remembered
    /// rectangle is captured exactly like a finished drag — over the frozen
    /// base, then released — and stays remembered for the next `⇧S`.
    private func confirmPreloadedArea(_ rect: CGRect) {
        isSelectingArea = false
        selectionOrigin = nil
        selectionRect = nil
        areaPointerPoint = nil
        needsDisplay = true
        // S5: disarm restores the tool's own cursor through the same single
        // answered-cursor path (before the capture consumes the frame).
        reassertCursor()
        onCaptureRequest?(rect)
        if isAreaCaptureCanvas {
            areaMemory.confirm(rect)
        }
        releaseAreaFrame()
        stockAreaFrame()
        Diag.log("area selection confirmed by return \(rect)")
    }

    // MARK: - Editing marks (T11/S6)

    /// Selection geometry reached by the pointer answers with screen-sized
    /// reach: the hit radius and handle size are view points, so they map into
    /// page space through the layer's own transform.
    private var selectionReach: CGFloat { viewTransform.pageLength(Self.selectionHitRadius) }
    private var selectionHandleSize: CGFloat { viewTransform.pageLength(MarkSelection.defaultHandleSize) }

    /// Which handle a page-space point grabs: the handle size and the rotation
    /// knob's offset are measured in screen points and mapped through the
    /// layer's own transform, so what a click hits is exactly what the chrome
    /// draws.

    /// Page-space size of a view-space length, shared by the eraser and the
    /// chrome (1 in the plain overlay, 1/zoom on the board).
    var pageLengthForScreen: CGFloat { viewTransform.pageLength(1) }

    /// The rotation knob's offset above the box, in page units: the number the
    /// chrome draws with and the number a click grabs with must be this same
    /// value. Dividing the screen offset by the zoom keeps the knob at a
    /// constant screen distance from the box, like every other piece of chrome.
    var selectionRotationHandleOffset: CGFloat {
        viewTransform.pageLength(MarkSelection.defaultRotationHandleOffset)
    }

    /// Whether a press on the SELECTED mark's chrome — the dashed frame
    /// `drawSelectedMarkChrome` paints, its four handles and the rotation
    /// knob — would land on the mark (T7, owner's report: a mark above an
    /// image lost those presses to the image beneath). It resolves through
    /// the one geometry the chrome draws and `beginSelection` asks for a
    /// left press — `MarkSelection.handle(at:)` with the screen-sized
    /// handle size and the knob offset mapped through the layer's own
    /// transform — so what the chrome draws over and what the press edits
    /// are the same truth, never a second geometry. Only the mark the
    /// single-mark chrome acts on (the primary) answers; a multi-selection
    /// grabs through the ink reach as it always has.
    func selectedMarkChromeGrabs(_ markID: UUID, at point: CGPoint) -> Bool {
        guard selectedMarkID == markID,
              let stroke = session.strokes.first(where: { $0.id == markID })
        else { return false }
        return MarkSelection(stroke: stroke).handle(
            at: point,
            handleSize: selectionHandleSize,
            rotationHandleOffset: selectionRotationHandleOffset
        ) != nil
    }

    /// A click with the edit cursor. A handle of the already selected mark wins
    /// first, ⇧ or not: ⇧ is the shape-preserving resize, so a ⇧-press on a
    /// corner edits the mark instead of dropping it out of the selection. Then
    /// ⇧ on the body toggles the mark in or out of the selection (T6/S8) and an
    /// empty canvas starts an additive marquee; without ⇧ the topmost mark under
    /// the pointer (newest first) arms its move drag right away —
    /// select-and-move is one gesture — and empty canvas starts the marquee
    /// selection instead, so a drag over an area selects every mark it
    /// intersects when it ends. A marquee that never decides at the start: the
    /// selection only changes at release.
    private func beginSelection(at point: CGPoint, viewPoint: CGPoint, shift: Bool) {
        if let id = selectedMarkID, let selected = session.strokes.first(where: { $0.id == id }),
           let handle = MarkSelection(stroke: selected).handle(
               at: point,
               handleSize: selectionHandleSize,
               rotationHandleOffset: selectionRotationHandleOffset
           ),
           handle != .body || !shift {
            startSelectionDrag(handle, on: selected, at: point)
            return
        }

        if shift {
            // ⇧ on a mark toggles it; ⇧ on empty canvas arms an additive
            // marquee. The selection only grows or shrinks one step here.
            if let hit = session.strokes.last(where: {
                $0.isSelectedByCursor(at: point, radius: selectionReach)
            }) {
                var selection = MarkMultiSelection(ids: selectedMarkIDs)
                selection.toggle(hit.id)
                selectedMarkIDs = selection.ids
                if let primary = selection.first { onSelectionChanged?(primary) }
                needsDisplay = true
            } else {
                beginMarquee(at: viewPoint, additive: true)
            }
            return
        }

        guard let hit = session.strokes.last(where: {
            $0.isSelectedByCursor(at: point, radius: selectionReach)
        }) else {
            // Empty canvas: the drag decides — a grown marquee selects what it
            // intersects (T6/S8), a release without growth is today's plain
            // click that gives the selection up.
            beginMarquee(at: viewPoint, additive: false)
            return
        }
        var selection = MarkMultiSelection(ids: selectedMarkIDs)
        if !selection.contains(hit.id) {
            // A mark outside the selection: today's behaviour — the selection
            // collapses to it, and the drag moves it alone.
            selection.replace(with: hit.id)
            selectedMarkIDs = selection.ids
            onSelectionChanged?(hit.id)
        }
        // A mark already part of a multi-selection starts the group move, not
        // a collapse (T6b/S8): only dashed boxes are visible there, so the
        // body alone is grabbed — resize and rotation are one-mark edits.
        let handle: MarkHandle = selection.count > 1
            ? .body
            : MarkSelection(stroke: hit).handle(
                at: point,
                handleSize: selectionHandleSize,
                rotationHandleOffset: selectionRotationHandleOffset
            ) ?? .body
        startSelectionDrag(handle, on: hit, at: point)
    }

    // MARK: - Marquee selection (T6/S8)

    /// Arms the selection marquee: the selection itself only changes when the
    /// drag ends, so a marquee that intersects nothing leaves it as it was.
    private func beginMarquee(at viewPoint: CGPoint, additive: Bool) {
        marqueeOrigin = viewPoint
        marqueeAdditive = additive
        marqueeRect = CGRect(origin: viewPoint, size: .zero)
        needsDisplay = true
        Diag.log("marquee \(additive ? "additive" : "replace") started")
    }

    /// Grows the live marquee rectangle and repaints the band it moved across.
    private func updateMarquee(at viewPoint: CGPoint) {
        guard let origin = marqueeOrigin else { return }
        let previous = marqueeRect
        marqueeRect = PathBuilder.normalizedRect(from: origin, to: viewPoint)
        var dirty = (previous ?? marqueeRect!).union(marqueeRect!)
        dirty = dirty.insetBy(dx: -4, dy: -4)
        setNeedsDisplay(dirty)
    }

    /// Ends the marquee: the drag's view-space rectangle maps into page space
    /// through the layer's own transform, so on a panned or zoomed board it
    /// selects exactly the marks under what the user drew over (T6/S8). A drag
    /// that never grew is a plain click on empty canvas — today's behaviour:
    /// the selection is given up. A grown marquee that intersects nothing
    /// changes nothing at all, and the move drags never run here, so nothing
    /// is moved and no history step is added.
    /// Lets a subclass claim the layers the marquee touches (image-frame-rotation
    /// owner's report: the marquee selected marks and left the captures alone).
    /// Default: nothing, so the overlay and every other canvas keep their
    /// mark-only marquee. Returns whether it selected anything.
    func marqueeSelectedLayers(in pageRect: CGRect, additive: Bool) -> Bool { false }

    private func finishMarqueeSelection(at endView: CGPoint) {
        guard let origin = marqueeOrigin else { return }
        let additive = marqueeAdditive
        let rect = PathBuilder.normalizedRect(from: origin, to: endView)
        marqueeOrigin = nil
        marqueeRect = nil
        marqueeAdditive = false
        needsDisplay = true

        guard rect.width >= 4, rect.height >= 4 else {
            // A click, not a marquee: give the selection up, the way an empty
            // click always did.
            clearSelection()
            return
        }
        let pageRect = viewTransform.rect(toPage: rect)
        let intersected = MarkMultiSelection.ids(intersectingMarquee: pageRect, in: session.strokes)
        let tookLayers = marqueeSelectedLayers(in: pageRect, additive: additive)
        guard !intersected.isEmpty else {
            if tookLayers {
                Diag.log("marquee selected layers only")
                return
            }
            // A marquee over nothing moves nothing and leaves the selection
            // exactly as it was — no history step, no drag.
            Diag.log("marquee empty, selection kept")
            return
        }
        var selection = MarkMultiSelection(ids: selectedMarkIDs)
        let before = selection
        if additive { selection.add(intersected) } else { selection.replace(with: intersected) }
        selectedMarkIDs = selection.ids
        if before != selection, let primary = selection.first {
            onSelectionChanged?(primary)
        }
        Diag.log("marquee selected=\(selection.ids.count) additive=\(additive)")
        needsDisplay = true
    }

    /// Arms the drag the grabbed handle asks for. The mark's untouched
    /// snapshot is kept: every preview frame transforms it from scratch, which
    /// is what makes a drag idempotent.
    private func startSelectionDrag(_ handle: MarkHandle, on stroke: Stroke, at point: CGPoint) {
        selectionOriginal = stroke
        selectionPreview = nil
        groupOriginals = []
        groupPreviews = []
        switch handle {
        case .body:
            selectionDrag = .move(start: point)
            // T6b/S8: a move on a multi-selection drags every member. A
            // single selected mark keeps today's one-mark path untouched —
            // the group arrays stay empty and the drag commits through
            // the same `replace` it always did.
            if selectedMarkIDs.count > 1 {
                groupOriginals = selectedMarkIDs.compactMap { id in
                    session.strokes.first(where: { $0.id == id })
                }
            }
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            selectionDrag = .scale(handle: handle)
        case .rotation:
            let anchor = stroke.anchor
            selectionDrag = .rotate(startAngle: atan2(point.y - anchor.y, point.x - anchor.x))
        }
    }

    /// One preview frame from the untouched snapshot. ⇧ is the shape-preserving
    /// gesture: the corner drag deforms the mark unless it is held.
    private func updateSelectionPreview(at point: CGPoint, keepingShape: Bool) {
        guard let drag = selectionDrag, let original = selectionOriginal else { return }
        switch drag {
        case let .move(start):
            let delta = CGPoint(x: point.x - start.x, y: point.y - start.y)
            selectionPreview = MarkTransform.translated(original, by: delta)
            // T6b/S8: every member of the group follows the same delta, from
            // its own untouched snapshot.
            if !groupOriginals.isEmpty {
                groupPreviews = groupOriginals.map { MarkTransform.translated($0, by: delta) }
            }
        case let .scale(handle):
            selectionPreview = MarkTransform.scaled(
                original,
                dragging: handle,
                to: point,
                keepingShape: keepingShape
            )
        case let .rotate(startAngle):
            let anchor = original.anchor
            let angle = atan2(point.y - anchor.y, point.x - anchor.x) - startAngle
            selectionPreview = MarkTransform.rotated(original, by: angle)
        }
        needsDisplay = true
    }

    /// Ends the drag: the preview replaces the committed mark exactly once, so
    /// the global history sees one transform, not one per mouse event.
    private func commitSelectionDrag() {
        let group = groupOriginals
        defer {
            selectionDrag = nil
            selectionOriginal = nil
            selectionPreview = nil
            groupOriginals = []
            groupPreviews = []
            needsDisplay = true
        }
        // Group move (T6b/S8): the whole multi-selection is replaced through
        // the session's batch op — ONE journal op — and the selection stays
        // exactly as it was. The controller turns the callback into ONE
        // global-history entry, so ⌘Z returns every mark and ⇧⌘Z moves them
        // again.
        if group.count > 1 {
            guard groupPreviews.count == group.count,
                  groupPreviews != group,
                  session.replaceBatch(groupPreviews) else { return }
            for stroke in groupPreviews {
                committedBounds[stroke.id] = stroke.displayBounds
            }
            noteBlurInterestChanged()
            noteSessionChanged()
            noteBatchCommitted(groupPreviews)
            Diag.log("transform batch count=\(groupPreviews.count)")
            return
        }
        guard let preview = selectionPreview, let original = selectionOriginal,
              preview != original, session.replace(preview) else {
            if selectionPreview != nil && session.strokes.first(where: { $0.id == selectedMarkID }) == nil {
                clearSelection()
            }
            return
        }
        committedBounds[preview.id] = preview.displayBounds
        onTransform?(preview)
        noteBlurInterestChanged()
        noteSessionChanged()
        Diag.log("transform \(preview.tool.rawValue) rotation=\(preview.rotation)")
    }

    // MARK: - The board's mixed group move (T2)

    /// Arms the marks' half of the board's MIXED move (T2/S3): a selection
    /// holding marks AND captures moves as one drag. The board's gesture owns
    /// the history entry (`.boardMove`, T3), so the marks' own journal
    /// reports (`noteBatchCommitted`, `onTransform`) must stay out of this
    /// path — the move previews run through the existing drag state and the
    /// commit is taken without journalling (see
    /// `finishMovingSelectedMarksWithoutHistory`).
    ///
    /// Takes the untouched snapshot of EVERY selected mark into
    /// `groupOriginals` — a single selected mark included, which the ordinary
    /// 2+ group-move path leaves empty — and arms `.move` through the same
    /// `startSelectionDrag(_:on:at:)` every selection drag arms through, so
    /// the preview drawing needs no new code.
    @discardableResult
    func beginMovingSelectedMarks(at pagePoint: CGPoint) -> Bool {
        guard !selectedMarkIDs.isEmpty,
            let primary = session.strokes.first(where: { $0.id == selectedMarkIDs[0] })
        else { return false }
        startSelectionDrag(.body, on: primary, at: pagePoint)
        // `startSelectionDrag` snapshots the mark selection for the 2+ path;
        // the mixed move includes a lone selected mark as its whole group.
        groupOriginals = selectedMarkIDs.compactMap { id in
            session.strokes.first(where: { $0.id == id })
        }
        return true
    }

    /// One preview frame of the marks' half of the mixed move (T2): the same
    /// preview the ordinary group move shows, with the shape always kept —
    /// a move deforms nothing.
    func updateMovingSelectedMarks(to pagePoint: CGPoint) {
        updateSelectionPreview(at: pagePoint, keepingShape: false)
    }

    /// Ends the marks' half of the mixed move WITHOUT reporting it to the
    /// global history (T2/T3): the same tail `commitSelectionDrag` runs for a
    /// group — `session.replaceBatch`, `committedBounds`,
    /// `noteBlurInterestChanged`, `noteSessionChanged` — but there is no
    /// `noteBatchCommitted` and no `onTransform`, because the board's gesture
    /// owns the ONE `.boardMove` history entry that restores both kinds.
    /// Returns the applied previews (empty when nothing moved), and clears
    /// the drag state exactly like the ordinary commit does.
    @discardableResult
    func finishMovingSelectedMarksWithoutHistory() -> [Stroke] {
        let group = groupOriginals
        let previews = groupPreviews
        defer {
            selectionDrag = nil
            selectionOriginal = nil
            selectionPreview = nil
            groupOriginals = []
            groupPreviews = []
            needsDisplay = true
        }
        guard !group.isEmpty, previews.count == group.count, previews != group,
            session.replaceBatch(previews)
        else { return [] }
        for stroke in previews {
            committedBounds[stroke.id] = stroke.displayBounds
        }
        noteBlurInterestChanged()
        noteSessionChanged()
        Diag.log("mixed move batch count=\(previews.count)")
        return previews
    }

    /// Whether a press at the page-space point lands inside the BODY of a
    /// selected mark rather than on one of its handles (T2/S5): the grip rule
    /// lives in this one place, sharing the very `MarkSelection`, handle size
    /// and rotation-knob offset `beginSelection` resolves presses with, so a
    /// press on a handle always edits one mark and is never grouped travel.
    /// A press that neither handle nor box names is answered `true` — the
    /// caller has already resolved the press on the mark, so its ink reach is
    /// the body as far as the gesture is concerned.
    func pressGrabsSelectedMarkBody(at pagePoint: CGPoint) -> Bool {
        guard let primaryID = selectedMarkID,
            let stroke = session.strokes.first(where: { $0.id == primaryID })
        else { return false }
        let handle = MarkSelection(stroke: stroke).handle(
            at: pagePoint,
            handleSize: selectionHandleSize,
            rotationHandleOffset: selectionRotationHandleOffset
        )
        return handle == nil || handle == .body
    }

    /// Applies the mark's rotation about its anchor to a branch that draws its
    /// own geometry, the same rule the capture compositor uses.
    private func withMarkRotation(_ stroke: Stroke, in context: CGContext, _ body: () -> Void) {
        guard stroke.rotation != 0 else {
            body()
            return
        }
        context.saveGState()
        context.concatenate(Stroke.rotationTransform(around: stroke.anchor, by: stroke.rotation))
        body()
        context.restoreGState()
    }

    private func drawSelection(in context: CGContext) {
        guard isSelectingArea else { return }

        guard let rect = selectionRect, rect.width > 0, rect.height > 0 else {
            context.setFillColor(CGColor(gray: 0, alpha: 0.18))
            context.fill(bounds)
            return
        }

        let shroud = CGMutablePath()
        shroud.addRect(bounds)
        shroud.addRect(rect)
        context.setFillColor(CGColor(gray: 0, alpha: 0.32))
        context.addPath(shroud)
        context.fillPath(using: .evenOdd)

        context.setStrokeColor(state.ink.cgColor(alpha: 0.95))
        context.setLineWidth(2)
        context.addRect(rect)
        context.strokePath()
    }

    /// The area drag's dotted guides (S4): while area mode is armed — both
    /// before and during the drag — the pointer carries THE crosshair, one
    /// vertical and one horizontal dotted rule through the pointer, out to
    /// THIS display's edges, so the eye can follow a line to the edge before
    /// clicking, and during the drag exactly one rule per axis exists — the
    /// pointer's; the origin's rule the first version drew is gone. The rules
    /// come from `AreaCaptureGuides.guides(at:bounds:)` from the pointer's
    /// own point — chrome, not commitment: what the capture crops with is
    /// still the `selectionRect` alone, which the guides never read — and
    /// the type has already clipped them to `bounds`, so none of them can
    /// imply an edge outside this display. Subdued chrome: a dim dark rule
    /// under a grey (S5) dotted top stroke — the same
    /// dark-under/bright-on-top trick the loupe's ring and the drawn cursors
    /// use — it reads on light and on dark content and never fights the
    /// frame. View chrome only: never a `Stroke`, never in
    /// `committedBounds`, never in the capture.
    private func drawAreaGuides(in context: CGContext) {
        guard state.showAreaGuides, isSelectingArea else { return }
        // T3/R5: the shared `AreaCaptureGuides.paint` pass — one paint pass for
        // every capture surface, never a second copy of the strokes.
        AreaCaptureGuides.paint(
            AreaCaptureGuides.guides(at: areaPointerPoint, bounds: bounds),
            in: context)
    }

    /// The selection marquee (T6/S8): a thin accent rectangle over the drag it
    /// belongs to, with no fill — the marks under it stay visible. It draws only
    /// while a select-tool drag is actually running, never otherwise.
    private func drawMarquee(in context: CGContext) {
        guard state.tool == .select, marqueeOrigin != nil, let rect = marqueeRect,
              rect.width > 0, rect.height > 0 else { return }
        context.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.55, blue: 1, alpha: 0.9))
        context.setLineWidth(1)
        context.addRect(rect)
        context.strokePath()
    }

    /// The area drag's magnifier (S11/T2b slice B): a loupe over the frozen
    /// frame following the pointer, with a crosshair through the pixel being
    /// chosen. It reads the frozen frame only — without Screen Recording there
    /// is no frozen frame, so there is nothing truthful to magnify and the
    /// loupe stays absent, leaving the drag live exactly as before the freeze.
    /// Board canvases ask their own composed base (R5), so a board drag's
    /// loupe magnifies the page the user frames. View chrome only: the
    /// capture composes from the frozen base and the marks, so the loupe can
    /// never enter the captured image.
    /// The loupe's plan right now — the pure geometry the shared
    /// `AreaCaptureLoupe` answers for this pointer over this frozen base, nil
    /// when nothing truthful magnifies. Read by the tests at "the rects the
    /// surface will draw" level and by `drawAreaLoupe`, so the painter and
    /// the observation are never two answers.
    var loupePlan: AreaCaptureLoupe.Plan? {
        guard state.showAreaLoupe, isSelectingArea, let point = areaPointerPoint,
            let base = frozenAreaBase else { return nil }
        return AreaCaptureLoupe.plan(
            at: point,
            bounds: bounds,
            framePixelSize: CGSize(width: base.width, height: base.height),
            pixelsPerPoint: CGFloat(base.width) / max(bounds.width, 1))
    }

    private func drawAreaLoupe(in context: CGContext) {
        guard let base = frozenAreaBase, let plan = loupePlan,
            base.cropping(to: plan.source) != nil else { return }
        AreaCaptureLoupe.paint(plan: plan, frameImage: base, in: context)
    }

    // MARK: - Eraser

    private func erase(at point: CGPoint) {
        // The eraser is a screen-sized circle: at any zoom it erases what is
        // under the pointer, so its page-space radius follows the zoom.
        let removed = session.erase(at: point, radius: Self.eraserRadius * pageLengthForScreen)
        guard !removed.isEmpty else { return }
        for id in removed { committedBounds.removeValue(forKey: id) }
        onErase?(removed)
        noteBlurInterestChanged()
        noteSessionChanged()
        Diag.log("erase count=\(removed.count) remaining=\(session.strokes.count)")
        needsDisplay = true
    }

    // MARK: - Text

    private func beginTextEditing(at pagePoint: CGPoint, viewPoint: CGPoint) {
        finishTextEditing(commit: true)
        // S2: a click on a text edits it instead of stacking a new one on it.
        if let existing = textMark(at: pagePoint, reach: 0) {
            beginEditing(existing)
            return
        }
        // S15 slice A: the next text starts at the size of the last committed
        // one instead of the shipped 20-pt field. The ink is always the
        // palette's: it already persists the last pick, and a remembered copy
        // would outvote the colour the user just chose.
        let remembered = session.lastTextStyle
        let ink = state.ink
        // The field shows what the mark will measure at, so remembering a
        // size never misleads the user about the text they are typing.
        let font = remembered.map { Self.font(ofSize: $0.fontSize) } ?? Self.textFont
        // S3: the text tool's cursor is the I-beam, whose hotspot is its
        // vertical centre, so the first line is centred on the click and
        // starts at its x. The mark is anchored where the text really starts.
        let anchor = CGPoint(x: viewPoint.x, y: viewPoint.y - Self.lineHeight(of: font) / 2)
        session.begin(at: self.pagePoint(anchor), tool: .text, ink: ink)
        openTextEditor(text: "", font: font, ink: ink, anchor: anchor)
        Diag.log("text editing started")
    }

    /// S1/S2: opens a committed text mark in the editor, at its place, size
    /// and ink, with the caret after its last character. The mark itself is
    /// hidden until the editor closes.
    private func beginEditing(_ stroke: Stroke) {
        finishTextEditing(commit: true)
        guard stroke.tool == .text, let text = stroke.text, let origin = stroke.points.first else { return }
        clearSelection()
        editingText = stroke
        // The mark's font is page space; the editor is a view-space control.
        let font = Self.font(ofSize: Self.textFont(for: stroke).pointSize * zoom)
        openTextEditor(text: text, font: font, ink: stroke.ink, anchor: viewPoint(fromPage: origin))
        needsDisplay = true
        Diag.log("text editing reopened chars=\(text.count)")
    }

    /// The topmost text mark under `point` (page space), if any.
    private func textMark(at point: CGPoint, reach: CGFloat) -> Stroke? {
        session.strokes.last { $0.tool == .text && $0.isSelectedByCursor(at: point, radius: reach) }
    }

    private func openTextEditor(text: String, font: NSFont, ink: Ink, anchor: CGPoint) {
        let field = NSTextField(frame: CGRect(origin: anchor, size: CGSize(width: 40, height: 30)))
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = NSColor(cgColor: ink.cgColor()) ?? .white
        field.stringValue = text
        field.delegate = self
        // S4: several lines, never scrolled: the box grows with the text.
        field.usesSingleLineMode = false
        field.cell?.wraps = false
        field.cell?.isScrollable = false
        field.cell?.lineBreakMode = .byClipping
        addSubview(field)
        textField = field
        textAnchor = anchor
        window?.makeFirstResponder(field)
        if let editor = field.currentEditor() {
            editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        }
        fitTextField()
    }

    /// S4: sizes the open editor to what is typed, on every keystroke, and
    /// keeps its first line on the anchor so the text never moves.
    private func fitTextField() {
        guard let field = textField else { return }
        let font = field.font ?? Self.textFont
        let typed = field.currentEditor()?.string ?? field.stringValue
        let measured = Self.measuredSize(of: typed.isEmpty ? " " : typed, font: font)
        let inset = field.cell?.drawingRect(forBounds: field.bounds).origin ?? .zero
        // Room for the caret after the last character, and the cell's own
        // padding on both sides.
        field.setFrameSize(CGSize(
            width: ceil(measured.width) + 2 * inset.x + Self.caretRoom,
            height: ceil(measured.height) + 2 * max(inset.y, 0) + 2
        ))
        field.layoutSubtreeIfNeeded()
        let start = textStart(in: field)
        field.setFrameOrigin(CGPoint(
            x: field.frame.origin.x + textAnchor.x - start.x,
            y: field.frame.origin.y + textAnchor.y - start.y
        ))
    }

    /// Where the field's text really starts, in view space: the field
    /// editor's first glyph while it edits, the cell's text area otherwise.
    private func textStart(in field: NSTextField) -> CGPoint {
        if let editor = field.currentEditor() as? NSTextView, let container = editor.textContainer {
            let origin = convert(editor.textContainerOrigin, from: editor)
            return CGPoint(x: origin.x + container.lineFragmentPadding, y: origin.y)
        }
        let area = field.cell?.drawingRect(forBounds: field.bounds) ?? field.bounds
        return convert(CGPoint(x: area.minX + 2, y: area.minY), from: field)
    }

    /// Spare width after the last character, so the caret is never clipped.
    private static let caretRoom: CGFloat = 6

    /// The height of one line of `font`, the step between a text's lines.
    static func lineHeight(of font: NSFont) -> CGFloat {
        NSLayoutManager().defaultLineHeight(for: font)
    }

    /// The box `text` takes in `font`: its widest line by all its lines. A
    /// trailing newline counts as the empty line the caret sits on.
    static func measuredSize(of text: String, font: NSFont) -> CGSize {
        let measuring = text.hasSuffix("\n") ? text + " " : text
        return (measuring as NSString).size(withAttributes: [.font: font])
    }

    /// S4: Shift+Return breaks the line instead of confirming.
    func breakTextLine(in textView: NSTextView) {
        textView.insertNewlineIgnoringFieldEditor(nil)
        fitTextField()
    }

    /// The id of the committed text the open editor is changing, if any.
    var editingTextID: UUID? { editingText?.id }

    /// Gives the text being typed the palette's current ink, field and mark
    /// alike, and keeps it open. Called when the ink changes mid-edit.
    func applyInkToPendingText() {
        guard let field = textField, session.active?.tool == .text else { return }
        session.setActiveTextInk(state.ink)
        field.textColor = NSColor(cgColor: state.ink.cgColor()) ?? .white
    }

    /// Confirms whatever is open in the text editor. Called when the tool
    /// changes or another mark starts, so an unfinished text can never linger.
    func finishPendingTextEditing() {
        finishTextEditing(commit: true)
    }

    /// Confirms or discards the text mark in progress. Empty text never becomes
    /// a mark: a stray click must not leave an invisible box behind.
    ///
    /// `typed` must come from the field editor while it is live: the cell behind
    /// an editing NSTextField is not guaranteed to hold the latest keystrokes.
    private func finishTextEditing(commit: Bool, text: String? = nil) {
        guard let field = textField else { return }
        let typed = text ?? field.currentEditor()?.string ?? field.stringValue
        let fieldFont = field.font
        Diag.log(
            "text finish commit=\(commit) explicit=\(text != nil) chars=\(typed.count) active=\(session.active?.tool.rawValue ?? "nil") strokes=\(session.strokes.count)"
        )
        textField = nil
        field.removeFromSuperview()

        if let original = editingText {
            editingText = nil
            finishEditing(original, commit: commit, typed: typed, font: fieldFont)
            window?.makeFirstResponder(self)
            needsDisplay = true
            return
        }

        guard session.active?.tool == .text else {
            needsDisplay = true
            return
        }

        if commit, !typed.isEmpty {
            let size = Self.measuredSize(of: typed, font: fieldFont ?? Self.textFont)
            // The field is a view-space editor: its measured size is screen
            // points, while the text mark stores page-space points.
            session.setActiveText(
                typed,
                size: CGSize(width: size.width / zoom, height: size.height / zoom)
            )
            session.commit()
            if let committed = session.strokes.last {
                committedBounds[committed.id] = committed.bounds
                onCommit?(committed)
                // S15 slice A: the size of the text that just committed
                // becomes the next text's remembered default.
                if let fontSize = fieldFont?.pointSize {
                    session.rememberTextStyle(.init(fontSize: fontSize))
                }
            }
        } else {
            session.undo()
        }

        window?.makeFirstResponder(self)
        needsDisplay = true
        noteSessionChanged()
        Diag.log("text editing finished commit=\(commit) strokes=\(session.strokes.count)")
    }

    /// S5: closes the edit of a committed text as one history step. An
    /// unchanged or cancelled edit records nothing; an emptied text goes away
    /// the way ⌫ removes a mark, so the history can bring it back.
    private func finishEditing(_ original: Stroke, commit: Bool, typed: String, font: NSFont?) {
        guard commit, typed != original.text else { return }
        if typed.isEmpty {
            guard session.remove(id: original.id) else { return }
            committedBounds.removeValue(forKey: original.id)
            onDelete?(original.id)
            noteSessionChanged()
            Diag.log("text edit emptied, mark removed")
            return
        }
        var edited = original
        edited.text = typed
        let size = Self.measuredSize(of: typed, font: font ?? Self.textFont)
        // The editor measures in view space; the mark stores page space.
        edited.textSize = CGSize(width: size.width / zoom, height: size.height / zoom)
        guard session.replace(edited) else { return }
        committedBounds[edited.id] = edited.displayBounds
        onTransform?(edited)
        noteSessionChanged()
        Diag.log("text edited chars=\(typed.count)")
    }

    // MARK: - Laser

    private func startLaserTimer() {
        guard laserTimer == nil else { return }
        laserTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Date()
            if self.session.pruneTransient(now: now) {
                self.noteSessionChanged()
            }
            self.needsDisplay = true
            if !self.session.strokes.contains(where: { $0.tool.isTransient }) {
                self.stopLaserTimer()
            }
        }
    }

    private func stopLaserTimer() {
        laserTimer?.invalidate()
        laserTimer = nil
    }

    // MARK: - Cursor frame

    /// The frame is a mode, not a mark: it follows the pointer and is never
    /// captured as a drawing.
    /// One tracking tick from the controller's timer, used in pointer mode where
    /// the window ignores mouse events and therefore receives none. `pulseScale`
    /// is the click pulse multiplier the controller computes for every display.
    func followPointerFromScreen(pulseScale: CGFloat = 1) {
        guard showsOnlyPointer, let window else { return }
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        followPointer(at: convert(windowPoint, from: nil), pulseScale: pulseScale)
    }

    /// One tick with a known view point: the same pointer update the
    /// screen-following tick ends in, used where the pointer location comes
    /// from somewhere other than the mouse (the self test).
    func followPointer(at point: CGPoint, pulseScale: CGFloat = 1) {
        updatePointer(to: point, pulseScale: pulseScale)
    }

    func syncPointerFromScreen() {
        guard showsOnlyPointer, let window else {
            if pointerLocation != nil {
                pointerLocation = nil
                needsDisplay = true
            }
            return
        }
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        updatePointer(to: convert(windowPoint, from: nil), pulseScale: pointerPulseScale)
    }

    private func updatePointer(to point: CGPoint, pulseScale: CGFloat) {
        let previous = pointerLocation
        let previousScale = pointerPulseScale
        let moved = previous != point
        // The pulse must not reset the idle fade: only movement does.
        if moved { lastPointerChange = clock() }
        // The idle fade is computed when the highlight is drawn, so a still
        // pointer fades only if this tick asks for the redraw: it does while
        // the alpha falls and once more when it lands, then stays quiet.
        let alpha = idleAlpha
        guard moved || previousScale != pulseScale || alpha != pointerAlphaShown else { return }
        pointerAlphaShown = alpha
        pointerLocation = point
        pointerPulseScale = pulseScale
        // The pulse grows and settles even while the pointer stands still, so
        // both the previous and the current highlight area are invalidated.
        var rect = pointerRect(around: point, scale: pulseScale)
        if let previous {
            rect = rect.union(pointerRect(around: previous, scale: previousScale))
        }
        setNeedsDisplay(rect)
    }

    /// The invalidation rect comes from the appearance itself
    /// (`PointerHighlightRenderer.extent`), never from local constants, so it
    /// always covers whatever the renderer paints for the chosen style.
    private func pointerRect(around point: CGPoint, scale: CGFloat = 1) -> CGRect {
        let appearance = state.pointerStyle.appearance(ink: state.ink)
        return PointerHighlightRenderer
            .extent(for: appearance, pulseScale: scale)
            .offsetBy(dx: point.x, dy: point.y)
    }

    /// Small rect covering the last input segment, so a drag never rebuilds the
    /// whole path of the mark in progress.
    private func dirtyRect(around point: CGPoint, other: CGPoint?) -> CGRect {
        let padding = session.active.map { Self.liveDirtyPadding(for: $0, zoom: zoom) }
            ?? (state.tool == .highlighter ? 14.0 : 6.0)
        var rect = CGRect(x: point.x, y: point.y, width: 0, height: 0)
        if let other {
            rect = rect.union(CGRect(x: other.x, y: other.y, width: 0, height: 0))
        }
        return rect.insetBy(dx: -padding, dy: -padding)
    }

    /// How far, in view points, the drag's dirty band reaches past its last
    /// segment: half the ink's width at its size and zoom plus an antialiasing
    /// margin, never less than the fixed band the default sizes always had
    /// (it also absorbs the smoothing curve bending past the segment). A fixed
    /// band alone clipped the two largest highlighter sizes into squares.
    static func liveDirtyPadding(for stroke: Stroke, zoom: CGFloat) -> CGFloat {
        let floor: CGFloat = stroke.tool == .highlighter ? 14 : 6
        return max(floor, stroke.lineWidth * zoom / 2 + 2)
    }

    /// Milliseconds between the input event and the frame that paints it.
    private func notePaintLatency() {
        guard lastInputTimestamp > 0 else { return }
        let delta = (ProcessInfo.processInfo.systemUptime - lastInputTimestamp) * 1000
        Diag.log("paintDeltaMs=\(String(format: "%.1f", delta))")
    }

    // MARK: - Keyboard

    // MARK: - S3: the app-wide Edit menu

    /// S3: the app's Edit menu reaches ⌘Z and ⇧⌘Z through the responder
    /// chain, and NSWindow already answers `undo:` by handing the keystroke to
    /// its own undo manager — an empty one over a drawing surface. The overlay
    /// therefore answers both itself, with exactly the route its own keys run,
    /// so installing the Edit menu can never take ⌘Z away from the canvas it
    /// has always undone. The whiteboard implements neither and keeps what it
    /// had (no ⌘Z of its own), and text fields get the standard route.
    @objc func undo(_ sender: Any?) {
        if let onUndo {
            onUndo()
        } else {
            session.undo()
            noteSessionChanged()
            needsDisplay = true
        }
    }

    @objc func redo(_ sender: Any?) {
        if let onRedo {
            onRedo()
        } else {
            session.redo()
            noteSessionChanged()
            needsDisplay = true
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            if isSelectingArea {
                // S7/T7: the lean ⌘⇧4 session has no drawing session behind it
                // — Esc closes the whole lean session through the same
                // `onEscape` every overlay window's `deactivate` runs, so
                // nothing is captured and the screen goes back to the app that
                // had focus. A ⇧S gesture in drawing mode has a session to hand
                // control back to: only the gesture cancels, exactly as before.
                let leanSession = isLeanAreaSession
                cancelAreaSelection()
                if leanSession { onEscape?() }
                return
            }
            // With marks selected, Escape first gives the selection up instead
            // of clearing, so one stray click never costs the session.
            if !selectedMarkIDs.isEmpty {
                clearSelection()
                return
            }
            // The drawing hint promises "esc to clear": clear this layer's
            // marks and keep drawing — the hint stays up and the next stroke
            // can be drawn right away. Leaving drawing mode stays on ⌥⇧A and
            // the Done button, never on Escape.
            onClearMarks?()
            return
        }

        // Return on the pre-loaded area marquee (S11/T2b slice B): the last
        // confirmed area is captured again, no drag needed. Before this,
        // Return fell through to `super.keyDown` untouched — the field editor
        // owns Return while text editing (and arming an area drag finishes
        // text editing first), so nothing else loses it. Without a remembered
        // rectangle, mid-drag, and on the whiteboard (which never pre-loads),
        // Return keeps today's fall-through.
        if event.keyCode == 36, isSelectingArea, selectionOrigin == nil,
            isAreaCaptureCanvas, let rect = selectionRect,
            AreaSelectionGeometry.isCaptureWorthy(rect)
        {
            confirmPreloadedArea(rect)
            return
        }

        let characters = event.charactersIgnoringModifiers ?? ""

        if event.modifierFlags.contains(.command) {
            if characters.lowercased() == "z" {
                if event.modifierFlags.contains(.shift) {
                    if let onRedo {
                        onRedo()
                    } else {
                        session.redo()
                        noteSessionChanged()
                        needsDisplay = true
                    }
                } else if let onUndo {
                    onUndo()
                } else {
                    session.undo()
                    noteSessionChanged()
                    needsDisplay = true
                }
                return
            }
            super.keyDown(with: event)
            return
        }

        // ⌫ / Delete with the cursor: the selected mark goes away through the
        // session, so the global history sees the deletion like any other edit.
        if state.tool == .select, event.keyCode == 51 || event.keyCode == 117 {
            deleteSelectedMark()
            return
        }

        // ⌥S captures the front window. Checked before the tool router so a
        // rebound tool key can never shadow the capture keys, and only when the
        // display can serve it: the whiteboard has no handler, and there ⌥S must
        // keep meaning what it meant before — a capture of the board itself.
        // ⇧ is excluded on purpose, so ⌥⇧S stays the area drag it always was.
        if characters.lowercased() == "s",
            event.modifierFlags.contains(.option),
            !event.modifierFlags.contains(.shift),
            let onCaptureWindowRequest
        {
            onCaptureWindowRequest()
            return
        }

        // tool-size-keys S1: `[` and `]` step the size. ⌘-carrying presses
        // are the board's layer order (⌘[ / ⌘]). ⌥ is allowed on purpose: on
        // Spanish and other layouts the brackets are typed with it, and
        // `characters` is already the layout's answer (US ⌥[ types “).
        if characters == "[" || characters == "]",
            event.modifierFlags.intersection([.command, .control]).isEmpty {
            stepSize(by: characters == "]" ? 1 : -1)
            return
        }

        if let character = characters.first {
            // Routing goes through the live tool-shortcut map (T8/S6): a
            // shortcut edited in Settings routes here too.
            switch state.shortcutRouter.resolve(character) {
            case .tool(let tool):
                // toolbar-style-strip S2: pressed again, a styled tool
                // cycles its style instead.
                state.pressToolKey(tool)
                // The pointer may be resting: the new tool's cursor (T2/S2)
                // must show now, not only after the next mouse move.
                reassertCursor()
                return
            case .ink(let ink):
                state.ink = ink
                return
            case .none:
                break
            }
            if character.lowercased() == "s" {
                if event.modifierFlags.contains(.shift) {
                    beginAreaSelection()
                } else {
                    onCaptureRequest?(nil)
                }
                return
            }
            // S15 slice A: the style keys the plain keys leave free. They sit
            // after the live shortcut router on purpose — a rebound tool entry
            // keeps winning over a plain digit — and after the ink digits.
            // `9` toggles whether the next shape is filled; `0` cycles the
            // next arrow's head. Style of the coming mark, nothing persisted,
            // armed from anywhere the way the ink digits are.
            // With marks selected the keys restyle THOSE marks, one undo step
            // each; a selection without a shape (or an arrow) arms as before.
            if character == "9", restyleSelection(SelectionStyle.toggledFill) {
                return
            }
            if character == "0", restyleSelection(SelectionStyle.cycledArrowHead) {
                return
            }
            if character == "9" {
                state.shapesFilled.toggle()
                Diag.log("shapes filled \(state.shapesFilled)")
                return
            }
            if character == "0" {
                state.arrowHeadStyle = state.arrowHeadStyle.next
                Diag.log("arrow head \(state.arrowHeadStyle.rawValue)")
                return
            }
        }

        super.keyDown(with: event)
    }

    // MARK: - Size keys (tool-size-keys S1/S4/S5)

    /// `[`/`]`: with marks selected they are resized one step, as one undo
    /// step (S4); otherwise the armed tool's own size steps (S2) — the text
    /// tool's is the remembered size its next field opens at (S15).
    func stepSize(by delta: Int) {
        if !selectedMarkIDs.isEmpty {
            resizeSelection(by: delta)
            return
        }
        let tool = state.tool
        let step: Int?
        if tool == .text {
            let current = (session.lastTextStyle?.fontSize ?? OverlayStyle.textSize) / OverlayStyle.textSize
            let next = MarkSize.step(MarkSize.nearestStep(to: current), by: delta)
            session.rememberTextStyle(.init(fontSize: OverlayStyle.textSize * MarkSize.weights[next]))
            step = next
        } else {
            step = state.stepSize(of: tool, by: delta)
        }
        showHint(EditorState.sizeHint(for: tool, step: step), seconds: 1.2)
    }

    /// The selected marks one size step larger or smaller, through the same
    /// session ops and history callbacks a selection drag commits with.
    private func resizeSelection(by delta: Int) {
        commitSelectionEdit(selectedMarks.compactMap { MarkSize.resized($0, by: delta) })
    }

    /// `9`/`0` over a selection: true when the selection held marks of the
    /// kind `restyle` answers for (even if none needed to change), so the
    /// key is spent; false lets the key arm the next mark's style.
    private func restyleSelection(_ restyle: ([Stroke]) -> [Stroke]?) -> Bool {
        guard !selectedMarkIDs.isEmpty, let changed = restyle(selectedMarks) else { return false }
        commitSelectionEdit(changed)
        return true
    }

    private var selectedMarks: [Stroke] {
        selectedMarkIDs.compactMap { id in session.strokes.first { $0.id == id } }
    }

    /// Commits edited selected marks as one undo step, through the same
    /// session ops and history callbacks a selection drag commits with.
    private func commitSelectionEdit(_ resized: [Stroke]) {
        guard !resized.isEmpty else { return }
        if resized.count == 1, let mark = resized.first {
            guard session.replace(mark) else { return }
            committedBounds[mark.id] = mark.displayBounds
            onTransform?(mark)
        } else {
            guard session.replaceBatch(resized) else { return }
            for mark in resized { committedBounds[mark.id] = mark.displayBounds }
            noteBatchCommitted(resized)
        }
        noteBlurInterestChanged()
        noteSessionChanged()
        needsDisplay = true
        Diag.log("edit selection count=\(resized.count)")
    }

    // MARK: - Drawing mode hint

    private var hintUntil: Date?
    private var hintMessage = ""

    /// Drawing mode is an invisible layer by design, so the first moment of the
    /// session needs a visible signal: a pill that names the way out.
    func showIntroHint() {
        // The two shortcuts come from the bindings themselves, so this hint
        // cannot drift from what the app answers to: `displayTitle` is the same
        // ⌃⌥⇧⌘-ordered formatter Settings uses.
        showHint(
            "Drawing · esc to clear · \(HotkeyAction.pin.defaultBinding.displayTitle) pin · \(HotkeyAction.drawOverlay.defaultBinding.displayTitle) exit",
            seconds: 2.2
        )
    }

    /// Same pill, used for things the user must know without a dialog: a missing
    /// permission, for instance, must never interrupt what they are doing.
    func showHint(_ message: String, seconds: TimeInterval) {
        hintMessage = message
        hintUntil = Date().addingTimeInterval(seconds)
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.hintUntil = nil
            self?.needsDisplay = true
        }
        Diag.log("hint: \(message)")
    }

    /// Read by the route tests (S7/T7): whether the drawing-mode hint pill is
    /// up right now — the pill `showHint` put there, before it expires.
    var isHintShowing: Bool {
        guard let until = hintUntil else { return false }
        return Date() < until
    }

    /// A thick translucent band with a bright edge on both sides and a soft
    /// glow, drawn by the one production renderer (`PointerHighlightRenderer`)
    /// from the `PointerStyle` chosen in Settings and the current ink, so the
    /// overlay and the Settings preview draw identical pixels. The idle fade
    /// is folded in here as a context alpha around the renderer call; the
    /// renderer itself knows nothing about fading. A style whose click
    /// animation is rotate turns the shape with the same pulse envelope:
    /// each unit of pulse scale past 1 turns it
    /// `clickRotateRadiansPerScale` radians, so the pulse's peak (1.35×)
    /// turns it ≈0.42 rad ≈ 24° and it returns to rest with the pulse.
    private func drawCursorFrame(in context: CGContext) {
        // Pointer highlight is its own mode; it is never part of drawing.
        guard showsOnlyPointer, let point = pointerLocation else { return }

        let style = state.pointerStyle
        let appearance = style.appearance(ink: state.ink)
        // The pulse grows and settles even while the pointer stands still, so
        // the rotation rides the same envelope as the scale animation.
        // Rotate tilts the shape and leaves the size alone: a rotate click that
        // also grew read as a jump next to the reference, where the shape only
        // turns. Scale keeps the pulse's growth and never turns.
        let tilts = style.clickAnimation == .rotate
        let pulseScale: CGFloat = tilts ? 1 : pointerPulseScale
        let rotation: CGFloat = tilts
            ? (pointerPulseScale - 1) * Self.clickRotateRadiansPerScale
            : 0
        let alpha = idleAlpha
        guard alpha < 1 else {
            PointerHighlightRenderer.draw(
                in: context,
                center: point,
                appearance: appearance,
                pulseScale: pulseScale,
                rotation: rotation
            )
            return
        }
        context.saveGState()
        context.setAlpha(alpha)
        PointerHighlightRenderer.draw(
            in: context,
            center: point,
            appearance: appearance,
            pulseScale: pulseScale,
            rotation: rotation
        )
        context.restoreGState()
    }

    /// Radians of click-rotate turn per unit of pulse scale past 1: the peak
    /// pulse (1.35×) turns the shape ≈0.21 rad ≈ 12°, the tilt the reference
    /// shows, while the size stays where the user put it.
    private static let clickRotateRadiansPerScale: CGFloat = 0.6

    /// Fades the highlight down when the pointer has been still, so a shared
    /// screen is not permanently framed. The drop is the stored amount (S6);
    /// the default reproduces the fixed quarter it drew before — the switch
    /// governs whether it fades, the amount governs how far it falls.
    private var idleAlpha: CGFloat {
        guard state.pointerFadeWhenIdle, showsOnlyPointer else { return 1 }
        return state.pointerStyle.idleFadeAlpha(idleFor: clock().timeIntervalSince(lastPointerChange))
    }

    private func drawHint() {
        guard let until = hintUntil, Date() < until else { return }
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        HintPill.draw(hintMessage, in: HintPill.frame(for: hintMessage, in: bounds, top: 28), context: context)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if showsOnlyPointer {
            drawCursorFrame(in: context)
            return
        }

        drawFrozenAreaBase(in: context)
        drawBackground(in: context, dirty: dirtyRect)
        drawLayers(in: context, dirty: dirtyRect)

        notePaintLatency()

        drawDrawingFrame(in: context)
        drawSelection(in: context)
        drawAreaGuides(in: context)
        drawMarquee(in: context)
        drawSelectedMarkChrome(in: context)
        drawAreaLoupe(in: context)
        drawHint()
    }

    /// The area drag's frozen base (S11/T2b slice A): one Stare capture of the
    /// display, painted under the marks for the duration of the drag, so what
    /// the user frames cannot change under them. Nil on every path that is
    /// not a frozen area drag, where this draws nothing at all.
    private func drawFrozenAreaBase(in context: CGContext) {
        guard let image = frozenAreaBase, bounds.width > 0, bounds.height > 0 else { return }
        // Bottom-left pixel origin under a top-left view origin: flip before
        // drawing, the same way `drawBlur` lands its source frame.
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: bounds.size))
        context.restoreGState()
    }

    /// The layer under the marks. Empty in the transparent overlay; the
    /// whiteboard paints the current page's background and its dot grid here —
    /// both only inside the dirty rect, so a per-frame paint stays cheap.
    func drawBackground(in context: CGContext, dirty dirtyRect: NSRect) {}

    /// The one seam between the background and the chrome (S2): every layer
    /// that lives in page space over the board paints here. The default body
    /// is today's mark paint, the whole `drawMarks` stack in its original
    /// order, so any subclass that does not override it — the transparent
    /// overlay, the pinned window, the capture card — keeps its behaviour
    /// byte for byte. The whiteboard overrides it to paint its image layers
    /// and its marks interleaved in the page's one stacking order.
    func drawLayers(in context: CGContext, dirty dirtyRect: NSRect) {
        drawMarks(in: context, dirty: dirtyRect)
    }

    /// Every mark on the layer, in page space, translated by the pan offset.
    /// `dirtyRect` is in view space; the context is shifted so page-space
    /// points land where the user sees them, which is what makes panning and
    /// display changes never move stored marks.
    func drawMarks(in context: CGContext, dirty dirtyRect: NSRect) {
        let transform = viewTransform
        let pageDirty = transform.rect(toPage: dirtyRect)
        context.saveGState()
        context.concatenate(transform.cgAffineTransform)
        drawTransientMarks(in: context)
        for stroke in session.strokes where !stroke.tool.isTransient {
            drawCommittedMark(stroke, in: context, pageDirty: pageDirty)
        }
        drawPendingMarks(in: context)
        context.restoreGState()
    }

    /// The transient marks — the laser and its trail — beneath the committed
    /// ones, exactly where they have always painted: they are not page
    /// content, so no committed mark or layer can ever end up above them below
    /// the stack's own geometry. Runs in page space (the caller has
    /// concatenated the page transform).
    func drawTransientMarks(in context: CGContext) {
        let now = Date()
        for stroke in session.strokes where stroke.tool.isTransient {
            render(stroke, in: context, now: now)
        }
    }

    /// One committed mark among the layers: the body the committed loop of
    /// `drawMarks` runs for every stroke — the live preview taking over the
    /// paint, the committed-bounds cache and the dirty-rect culling — factored
    /// out so `drawLayers` implementations can paint marks interleaved with
    /// other layers without copying the loop. Runs in page space (the caller
    /// has concatenated the page transform).
    @discardableResult
    func drawCommittedMark(_ stroke: Stroke, in context: CGContext, pageDirty: CGRect) -> Bool {
        // The live preview of a transform takes over: the mark is drawn
        // transformed on top instead of both versions at once.
        if let preview = selectionPreview, stroke.id == preview.id { return false }
        // The text being edited shows in its editor, never twice.
        if stroke.id == editingText?.id { return false }
        if !groupPreviews.isEmpty, groupPreviews.contains(where: { $0.id == stroke.id }) { return false }
        let box = committedBounds[stroke.id] ?? {
            let computed = stroke.displayBounds
            committedBounds[stroke.id] = computed
            return computed
        }()
        // A spotlight's dim spans the whole canvas, so it can never be
        // culled by its own bounds — only its hole is local.
        guard stroke.tool == .spotlight || box.intersects(pageDirty) else { return false }
        render(stroke, in: context)
        return true
    }

    /// The paint over the whole committed stack once its members are done:
    /// the mark still in hand and the live previews. None of these are page
    /// content anywhere yet — no order entry names them — so like before T2
    /// they paint on top of wherever the committed marks end.
    func drawPendingMarks(in context: CGContext) {
        if let active = session.active {
            // T8b: the mark in hand is the only in-progress mark, and the
            // phase is passed explicitly — the renderer never guesses it
            // from the stroke's shape or point count.
            render(active, in: context, phase: .inProgress)
        }
        if let preview = selectionPreview, !groupPreviews.contains(where: { $0.id == preview.id }) {
            render(preview, in: context)
        }
        for preview in groupPreviews {
            render(preview, in: context)
        }
    }

    /// The selection chrome over the selected mark: a dashed box, four corner
    /// squares and the rotation knob, following the mark as it now looks
    /// (preview included). View chrome only — it never enters the session, so
    /// a capture never contains it and `committedBounds` never grows for it.
    /// With several marks selected (T6/S8) each one gets its dashed box, while
    /// the handles and the rotation knob only draw for a single selection —
    /// resize and rotation are one-mark edits.
    private func drawSelectedMarkChrome(in context: CGContext) {
        guard state.tool == .select, let primary = selectedMarkID, !selectedMarkIDs.isEmpty else { return }
        let multi = selectedMarkIDs.count > 1
        guard let stroke = selectionPreview ?? session.strokes.first(where: { $0.id == primary }) else { return }

        let selection = MarkSelection(stroke: stroke)

        // Several selected: dashed boxes around every other mark, no handles —
        // a drag can still only move the primary. Then the primary wears the
        // one shared frame, exactly as a lone selection would.
        if multi {
            let accent = CGColor(srgbRed: 0.25, green: 0.55, blue: 1, alpha: 1)
            let transform = viewTransform
            context.saveGState()
            context.concatenate(transform.cgAffineTransform)
            let unit = transform.pageLength(1)
            for id in selectedMarkIDs.dropFirst() {
                // During a group move (T6b/S8) a member's box follows its
                // live preview, never the stale committed geometry.
                guard let other = groupPreviews.first(where: { $0.id == id })
                    ?? session.strokes.first(where: { $0.id == id }) else { continue }
                let box = MarkSelection(stroke: other)
                context.saveGState()
                context.setStrokeColor(accent)
                context.setLineWidth(1.5 * unit)
                context.setLineDash(phase: 0, lengths: [5 * unit, 4 * unit])
                context.addRect(box.unrotatedBounds)
                context.strokePath()
                context.restoreGState()
            }
            context.restoreGState()
        }

        drawSelectionChrome(selection, in: context)
    }

    /// The ONE frame a selection wears (image-frame-rotation S1): dashed box,
    /// corner handles and the rotation knob, in page space with strokes sized in
    /// view points so they keep their on-screen size at any zoom. A mark's
    /// selection and a capture's both come through here, so the two frames
    /// cannot drift apart.
    func drawSelectionChrome(
        _ selection: MarkSelection, in context: CGContext, withHandles: Bool = true
    ) {
        let accent = CGColor(srgbRed: 0.25, green: 0.55, blue: 1, alpha: 1)
        let transform = viewTransform

        context.saveGState()
        // Chrome geometry is page space — the same space the marks live in —
        // but every stroke of it sizes itself in view points divided back into
        // page units, so the handles keep their on-screen size at any zoom:
        // they neither shrink to nothing when zoomed out nor grow when zoomed
        // in. The shape's geometry scales; the chrome does not.
        context.concatenate(transform.cgAffineTransform)
        let unit = transform.pageLength(1)

        context.saveGState()
        context.concatenate(
            Stroke.rotationTransform(around: selection.anchor, by: selection.rotation)
        )
        context.setStrokeColor(accent)
        context.setLineWidth(1.5 * unit)
        context.setLineDash(phase: 0, lengths: [5 * unit, 4 * unit])
        context.addRect(selection.unrotatedBounds)
        context.strokePath()
        context.restoreGState()

        guard withHandles else {
            context.restoreGState()
            return
        }
        for (handle, point) in selection.handlePoints(
            rotationHandleOffset: selectionRotationHandleOffset
        ) {
            if handle == .rotation {
                let radius = 5 * unit
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                context.setStrokeColor(accent)
                context.setLineWidth(1.5 * unit)
                context.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                context.strokePath()
            } else {
                let half = 4 * unit
                let square = CGRect(x: point.x - half, y: point.y - half, width: half * 2, height: half * 2)
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(square)
                context.setStrokeColor(accent)
                context.setLineWidth(1.5 * unit)
                context.stroke(square)
            }
        }
        context.restoreGState()
    }

    /// Which preference decides the frame at this layer's edges: the drawing
    /// overlay follows the drawing frame, the whiteboard its own border
    /// preference (S2) — the two are never coupled. The frame is chrome of
    /// the DRAWING session ("displays armed for the whole session"), so it
    /// stays off on the lean ⌘⇧4 area-session canvases (S7/T7): the gesture's
    /// arms show only the crosshair, the frozen frame and the magnifier, and
    /// drawing mode and the board never set the lean flag, so their own
    /// surfaces answer exactly as before.
    var isLeanAreaSession = false
    var showsEdgeFrame: Bool { !isLeanAreaSession && state.showArmedFrame }

    /// A thin frame in the current ink marks every armed display for the whole
    /// drawing session, so it is always clear which screens will take a mark.
    /// S13 (T10): the frame's corners follow the one `DisplayBorderShape`
    /// decision — an external display keeps its 10 pt frame untouched; the
    /// built-in panel's frame carries that panel's corner radius instead of
    /// a fixed rounding that never matched the glass («en el externo esta
    /// bien asi pero en el de la mac no tiene el mismo radio el borde
    /// superior»). The whiteboard's board view inherits this through its
    /// `showsEdgeFrame` override (same rule, same single decision).
    func drawDrawingFrame(in context: CGContext) {
        guard showsEdgeFrame else { return }
        let rect = bounds.insetBy(dx: 3, dy: 3)
        context.setStrokeColor(state.ink.cgColor(alpha: 0.45))
        context.setLineWidth(3)
        let path = DisplayBorderShape.edgeFramePath(
            for: rect,
            displayID: displayID,
            fallbackRadius: 10)
        context.addPath(path)
        context.strokePath()
    }

    private func render(
        _ stroke: Stroke,
        in context: CGContext,
        now: Date = Date(),
        phase: MarkRenderer.Phase = .committed
    ) {
        if stroke.tool == .text {
            withMarkRotation(stroke, in: context) { drawText(stroke) }
            return
        }
        if stroke.tool == .blur {
            withMarkRotation(stroke, in: context) { drawBlur(stroke, in: context) }
            return
        }
        if stroke.tool == .spotlight {
            if phase == .inProgress {
                // T8b: while the drag is in hand the spotlight previews as
                // the ellipse tool does — same outline, thickness and ink,
                // no dim anywhere; the dim is only ever the committed look.
                MarkRenderer.draw(
                    stroke: stroke,
                    in: context,
                    opacity: stroke.opacity(at: now, laserLifetime: session.laserLifetime),
                    canvas: viewTransform.rect(toPage: bounds),
                    phase: .inProgress
                )
            } else {
                drawSpotlight(stroke, in: context)
            }
            return
        }
        MarkRenderer.draw(
            stroke: stroke,
            in: context,
            opacity: stroke.opacity(at: now, laserLifetime: session.laserLifetime)
        )
    }

    /// Live spotlight: everything outside the mark's region dims, over the
    /// whole visible canvas. Marks live in page space, so the canvas is the
    /// visible view rect mapped back into page space — under the board's
    /// pan and zoom the dim still covers everything the user sees, exactly
    /// what the capture composites. The renderer turns the hole with the
    /// mark; nothing here wraps the call in the rotation.
    private func drawSpotlight(_ stroke: Stroke, in context: CGContext) {
        MarkRenderer.drawSpotlight(
            stroke,
            canvas: viewTransform.rect(toPage: bounds),
            in: context
        )
    }

    /// The image a blur mark diffuses, with its pixels per view point. While
    /// an area drag is frozen (S11/T2b slice A), the mark reads the frozen
    /// frame: the content the user is framing, not the screen as it changes
    /// mid-drag. Otherwise the drawing overlay reads the display's latest
    /// live frame — the real screen content under the transparent layer
    /// (T5/S3). The whiteboard overrides this: its blur diffs the board's own
    /// content (S1). Nil draws the neutral fallback patch (no frame yet, or
    /// Screen Recording denied).
    func blurSource(for stroke: Stroke) -> (image: CGImage, pixelsPerPoint: CGFloat)? {
        if let frozen = frozenAreaBase {
            return (frozen, CGFloat(frozen.width) / max(bounds.width, 1))
        }
        guard let frame = liveFrameSource?.frame(for: displayID), bounds.width > 0 else { return nil }
        return (frame, CGFloat(frame.width) / max(bounds.width, 1))
    }

    /// Live blur: a blur mark shows the content underneath it, gaussian
    /// blurred, from the image `blurSource` provides. That image covers view
    /// space while the mark's stored points are page space, so on a panned
    /// page the crop reads the region the board shows the patch at
    /// (`pagePoint - offset`) — the same placement the capture compositor
    /// produces. With no source (the first instants of a drag, or Screen
    /// Recording denied) a neutral translucent fill with a thin border still
    /// shows where the mark is, and nothing crashes or paints garbage.
    private func drawBlur(_ stroke: Stroke, in context: CGContext) {
        guard let first = stroke.points.first, let last = stroke.points.last else { return }
        let rect = PathBuilder.normalizedRect(from: first, to: last)
        guard rect.width > 0, rect.height > 0 else { return }

        // The mark's points are page space; the source image is view space.
        let transform = viewTransform
        let viewRect = transform.rect(fromPage: rect)

        if let source = blurSource(for: stroke) {
            let image = source.image
            let scale = source.pixelsPerPoint
            let pixelRect = CGRect(
                x: viewRect.minX * scale,
                // Bottom-left pixel origin under a top-left view origin.
                y: CGFloat(image.height) - viewRect.maxY * scale,
                width: viewRect.width * scale,
                height: viewRect.height * scale
            )
            if let patch = MarkRenderer.redactionPatch(
                image,
                pixelRect: pixelRect,
                style: stroke.redactionStyle,
                scale: scale
            ) {
                // The crop may cover less than the full rect when the mark
                // reaches past the image: draw it at the intersection, clipped
                // to the mark. The context is flipped for overlay space, so an
                // image drawn plainly would land upside down; unflip it inside
                // the rectangle. The context draws in page space, so the
                // landed view rect is placed back at its page position.
                let landed = pixelRect.intersection(
                    CGRect(x: 0, y: 0, width: image.width, height: image.height)
                )
                let landedView = CGRect(
                    x: landed.minX / scale,
                    y: (CGFloat(image.height) - landed.maxY) / scale,
                    width: landed.width / scale,
                    height: landed.height / scale
                )
                let landedPage = transform.rect(toPage: landedView)
                context.saveGState()
                context.clip(to: rect)
                context.translateBy(x: landedPage.minX, y: landedPage.maxY)
                context.scaleBy(x: 1, y: -1)
                context.draw(patch, in: CGRect(origin: .zero, size: landedPage.size))
                context.restoreGState()
                return
            }
        }

        // Fallback: no frame yet, or Screen Recording denied.
        context.saveGState()
        context.setFillColor(CGColor(gray: 0.5, alpha: 0.3))
        context.fill(rect)
        context.setStrokeColor(CGColor(gray: 0, alpha: 0.7))
        context.setLineWidth(2)
        context.addRect(rect.insetBy(dx: 1, dy: 1))
        context.strokePath()
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
        context.setLineWidth(1)
        context.addRect(rect.insetBy(dx: 2, dy: 2))
        context.strokePath()
        context.restoreGState()
    }

    private func drawText(_ stroke: Stroke) {
        guard let text = stroke.text, !text.isEmpty, let origin = stroke.points.first else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.textFont(for: stroke),
            .foregroundColor: NSColor(cgColor: stroke.ink.cgColor()) ?? .white,
        ]
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    /// The stroke's own `textSize` sets the font size (matching the capture
    /// compositor's rule): a scaled mark renders at the size its scaled box
    /// describes, and an unscaled mark measures back out to the editing font.
    static func textFont(for stroke: Stroke) -> NSFont {
        let base = OverlayStyle.textSize
        guard let text = stroke.text, !text.isEmpty,
              let size = stroke.textSize, size.width > 0
        else { return textFont }
        let width = (text as NSString).size(withAttributes: [.font: textFont]).width
        guard width > 0.001 else { return textFont }
        return NSFont.systemFont(ofSize: base * size.width / width, weight: .regular)
    }
}

extension OverlayView: NSTextFieldDelegate {
    /// What a command typed in the text editor does (S4): Return confirms,
    /// Shift+Return (or Option+Return) starts a new line, Escape cancels
    /// without leaving drawing mode.
    enum TextCommand: Equatable {
        case commit, lineBreak, cancel, passThrough
    }

    static func textCommand(for selector: Selector, modifiers: NSEvent.ModifierFlags) -> TextCommand {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            return modifiers.contains(.shift) ? .lineBreak : .commit
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertLineBreak(_:)):
            return .lineBreak
        case #selector(NSResponder.cancelOperation(_:)):
            return .cancel
        default:
            return .passThrough
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        Diag.log("text command \(selector) chars=\(textView.string.count)")
        switch Self.textCommand(for: selector, modifiers: NSApp.currentEvent?.modifierFlags ?? []) {
        case .commit:
            finishTextEditing(commit: true, text: textView.string)
            return true
        case .lineBreak:
            breakTextLine(in: textView)
            return true
        case .cancel:
            finishTextEditing(commit: false)
            return true
        case .passThrough:
            return false
        }
    }

    /// S4: the box follows every keystroke, growing and shrinking.
    func controlTextDidChange(_ notification: Notification) {
        fitTextField()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView
        // Clicking away confirms, the same as typing Return.
        finishTextEditing(commit: true, text: editor?.string)
    }
}

// MARK: - Tool glyph cursors (T2/S2)

/// The cursors no system shape can claim: a 16-pt image per glyph role, drawn
/// here instead of shipped as assets. Every glyph but one is centred on the
/// hotspot, so the mark still lands exactly under the pointer regardless of
/// how the image coordinate system faces; the highlighter's nib is the
/// exception, its hotspot on the chisel edge. Each is stroked dark-first-white-on-top so
/// it reads on a light and on a dark canvas. The switch below is the drawn/
/// system table itself: a system-served role answers nil — really nil, so
/// no blank image can ever be dressed up as a glyph — and a drawn role is
/// built here. One exhaustive switch, no default.
private enum ToolGlyphCursor {
    /// Canvas every glyph is drawn on, and the hotspot at its centre.
    private static let canvasSide: CGFloat = 16

    /// Where the highlighter's chisel edge lands once the nib is tilted: the
    /// stroke starts here, the way a pen's starts at its tip.
    static let markerNibHotSpot = CGPoint(x: 4.25, y: 13.25)

    static func cursor(for role: ToolCursor, ink: Ink = .yellow) -> NSCursor? {
        let image: NSImage
        switch role {
        case .penDot, .markerBeam, .numberRings, .laserSpark, .eraserRing:
            image = NSImage(size: NSSize(width: canvasSide, height: canvasSide), flipped: true) { _ in
                draw(role, ink: ink)
                return true
            }
        case .editArrow, .textIBeam, .lineCrosshair,
            .arrowCrosshair, .rectangleCrosshair, .ellipseCrosshair,
            .blurCrosshair, .spotlightCrosshair:
            return nil // system roles: AppKit answers, nothing to draw
        }
        let centre = canvasSide / 2
        let hotSpot: CGPoint
        switch role {
        case .markerBeam: hotSpot = markerNibHotSpot
        case .penDot, .numberRings, .laserSpark, .eraserRing, .editArrow, .textIBeam,
            .lineCrosshair, .arrowCrosshair, .rectangleCrosshair, .ellipseCrosshair,
            .blurCrosshair, .spotlightCrosshair:
            hotSpot = CGPoint(x: centre, y: centre)
        }
        return NSCursor(image: image, hotSpot: hotSpot)
    }

    private static func draw(_ role: ToolCursor, ink: Ink) {
        switch role {
        case .penDot: drawPenDot()
        case .markerBeam: drawMarkerNib(ink: ink)
        case .numberRings: drawNumberRings()
        case .laserSpark: drawSpark()
        case .eraserRing: drawEraserRing()
        case .editArrow, .textIBeam, .lineCrosshair,
            .arrowCrosshair, .rectangleCrosshair, .ellipseCrosshair,
            .blurCrosshair, .spotlightCrosshair:
            break // system roles: AppKit answers, nothing to draw
        }
    }

    // MARK: The shared read-on-both-themes trick

    /// Strokes the path twice: thick in dark first — the outline that keeps
    /// the glyph readable on a light background — then thin in white on top
    /// for a dark background. One path, one pass per theme trick. The widths
    /// tune down for roles that draw several rings close together (the
    /// number's circle-in-circle), where the default weight would weld the
    /// two circles into one thick ring.
    private static func outline(
        _ path: NSBezierPath, dark: NSColor = .black, light: NSColor = .white,
        darkWidth: CGFloat = 3.0, lightWidth: CGFloat = 1.25
    ) {
        let outline = path.copy() as! NSBezierPath
        for stroke in [outline, path] {
            stroke.lineCapStyle = .round
            stroke.lineJoinStyle = .round
        }
        outline.lineWidth = darkWidth
        dark.setStroke()
        outline.stroke()
        path.lineWidth = lightWidth
        light.setStroke()
        path.stroke()
    }

    /// A filled dot: a larger dark disc with the light core on top — a fill
    /// cannot use the thick-outline trick, so the shape is built from two
    /// concentric circles instead.
    private static func dot(centre: NSPoint, radius: CGFloat) {
        NSColor.black.setFill()
        circle(centre: centre, radius: radius + 0.9).fill()
        NSColor.white.setFill()
        circle(centre: centre, radius: radius).fill()
    }

    private static func line(_ from: NSPoint, _ to: NSPoint) {
        outline(NSBezierPath(points: from, to: to))
    }

    // MARK: The glyphs

    /// Freehand ink: a filled dot sitting exactly on the hotspot (the owner's
    /// pen shape) — the pointer's own tip is the point the stroke starts from.
    private static func drawPenDot() {
        dot(centre: NSPoint(x: 8, y: 8), radius: 2.0)
    }

    /// The highlighter: the Markup highlighter tilted 45° (the owner's pick,
    /// option B of the cursor canvas) — a white body and collar running up
    /// to the top right, the chisel tip at the bottom left in the active
    /// ink. Drawn upright about the canvas centre, then turned and nudged so
    /// the chisel edge lands on `markerNibHotSpot`. A dark edge on every
    /// part keeps it readable on a light canvas; the white body carries it
    /// on a dark one.
    private static func drawMarkerNib(ink: Ink) {
        let turn = NSAffineTransform()
        turn.translateX(by: -0.5, yBy: 2)
        turn.translateX(by: 8, yBy: 8)
        turn.rotate(byDegrees: 45)
        turn.translateX(by: -8, yBy: -8)
        NSGraphicsContext.saveGraphicsState()
        turn.concat()
        let body = NSBezierPath(roundedRect: NSRect(x: 6, y: 1.2, width: 4, height: 6.4), xRadius: 0.8, yRadius: 0.8)
        let collar = NSBezierPath(roundedRect: NSRect(x: 5.6, y: 7.6, width: 4.8, height: 2), xRadius: 0.4, yRadius: 0.4)
        let tip = NSBezierPath()
        tip.move(to: NSPoint(x: 6.4, y: 9.6))
        tip.line(to: NSPoint(x: 9.6, y: 9.6))
        tip.line(to: NSPoint(x: 9.6, y: 11.6))
        tip.line(to: NSPoint(x: 6.4, y: 13.6))
        tip.close()
        let rgb = ink.rgb
        let inkColour = NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        for (path, fill) in [(body, NSColor.white), (collar, NSColor.white), (tip, inkColour)] {
            path.lineWidth = 1.1
            path.lineJoinStyle = .round
            fill.setFill()
            path.fill()
            NSColor.black.setStroke()
            path.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The laser: one bright dot with rays, the transient trail's spark.
    private static func drawSpark() {
        dot(centre: NSPoint(x: 8, y: 8), radius: 1.7)
        line(NSPoint(x: 8, y: 2.4), NSPoint(x: 8, y: 4.4)) // north
        line(NSPoint(x: 8, y: 11.6), NSPoint(x: 8, y: 13.6)) // south
        line(NSPoint(x: 2.4, y: 8), NSPoint(x: 4.4, y: 8)) // west
        line(NSPoint(x: 11.6, y: 8), NSPoint(x: 13.6, y: 8)) // east
    }

    /// The eraser: an EMPTY circle centred on the hotspot — border only, no
    /// fill (the owner's eraser shape) — the sweep area it removes, drawn so
    /// the pixels under the pointer stay visible through it.
    private static func drawEraserRing() {
        outline(circle(centre: NSPoint(x: 8, y: 8), radius: 5.0))
    }

    /// The numbered badge: a circle inside a circle (the owner's count shape).
    /// Both rings stroke thin, so the two circles stay two circles at 16 pt
    /// instead of welding into one thick ring.
    private static func drawNumberRings() {
        let ringWidths = (darkWidth: CGFloat(2.2), lightWidth: CGFloat(1.0))
        outline(circle(centre: NSPoint(x: 8, y: 8), radius: 5.9), darkWidth: ringWidths.darkWidth, lightWidth: ringWidths.lightWidth)
        outline(circle(centre: NSPoint(x: 8, y: 8), radius: 2.7), darkWidth: ringWidths.darkWidth, lightWidth: ringWidths.lightWidth)
    }

    // MARK: Path helpers

    private static func circle(centre: NSPoint = NSPoint(x: 8, y: 8), radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
    }
}

extension NSBezierPath {
    fileprivate convenience init(points: NSPoint, to: NSPoint) {
        self.init()
        move(to: points)
        line(to: to)
    }
}

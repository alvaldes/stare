import CoreGraphics
import Foundation

/// The one mapping between a board page's space and the view's space
/// (T5/S5): `view = (page − offset) × zoom`. At zoom 1 it reduces to the old
/// translation-only rule (`page = view + offset`), so a page that never zooms
/// keeps its stored points exactly where they were. The mapping lives here,
/// in StareCore, instead of arithmetic spread through the view — the view,
/// the selection chrome and the capture compositor all read it from this one
/// place.
public struct BoardTransform: Equatable, Sendable {
    /// The zoom range: 0.25× reads a page-wide view on any display, 8× is close
    /// enough to draw a fine detail. ⌘0 returns to 1.
    public static let minZoom: CGFloat = 0.25
    public static let maxZoom: CGFloat = 8
    /// One ⌘+ / ⌘− press moves the zoom by this factor.
    public static let zoomStep: CGFloat = 1.25

    public static let identity = BoardTransform(offset: .zero, zoom: 1)

    /// How far the page origin sits from the display's top-left corner, in page
    /// units (the pan offset).
    public var offset: CGSize
    public var zoom: CGFloat

    public init(offset: CGSize = .zero, zoom: CGFloat = 1) {
        self.offset = offset
        self.zoom = zoom
    }

    /// The zoom clamped into the stated range.
    public var clamped: BoardTransform {
        BoardTransform(offset: offset, zoom: min(max(zoom, Self.minZoom), Self.maxZoom))
    }

    /// A zoom to `target` anchored at `anchor`, a **view** point: the page
    /// point under the anchor never moves, so whatever is under the pointer
    /// stays under the pointer. A clamped target that changes nothing returns
    /// the transform itself.
    public func zoomed(to target: CGFloat, anchoredAt anchor: CGPoint) -> BoardTransform {
        let destination = min(max(target, Self.minZoom), Self.maxZoom)
        guard destination != zoom else { return self }
        // page(anchor-before) == page(anchor-after):
        //   anchor/z1 + o1 == anchor/z0 + o0
        let offset = CGSize(
            width: offset.width + anchor.x * (1 / zoom - 1 / destination),
            height: offset.height + anchor.y * (1 / zoom - 1 / destination)
        )
        return BoardTransform(offset: offset, zoom: destination)
    }

    /// A page-space point's place in the view.
    public func point(fromPage point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - offset.width) * zoom, y: (point.y - offset.height) * zoom)
    }

    /// The page-space point under a view point: what a stroke at that screen
    /// position stores.
    public func point(toPage point: CGPoint) -> CGPoint {
        CGPoint(x: point.x / zoom + offset.width, y: point.y / zoom + offset.height)
    }

    /// A page-space rect's place in the view (dirty rects, capture crops).
    public func rect(fromPage rect: CGRect) -> CGRect {
        let origin = point(fromPage: CGPoint(x: rect.minX, y: rect.minY))
        let end = point(fromPage: CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(
            x: min(origin.x, end.x),
            y: min(origin.y, end.y),
            width: abs(end.x - origin.x),
            height: abs(end.y - origin.y)
        )
    }

    /// The page-space rect under a view rect: what a region of the view
    /// covers in page space (culling, grid painting).
    public func rect(toPage rect: CGRect) -> CGRect {
        let origin = point(toPage: CGPoint(x: rect.minX, y: rect.minY))
        let end = point(toPage: CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(
            x: min(origin.x, end.x),
            y: min(origin.y, end.y),
            width: abs(end.x - origin.x),
            height: abs(end.y - origin.y)
        )
    }

    /// A page-space length's size in the view.
    public func length(fromPage length: CGFloat) -> CGFloat {
        length * zoom
    }

    /// A view-space length's size in page space: what a screen-constant size
    /// (handle squares, hit radii) measures in page units.
    public func pageLength(_ length: CGFloat) -> CGFloat {
        length / zoom
    }

    /// The transform a CGContext concatenates so page-space drawing lands in
    /// view space.
    public var cgAffineTransform: CGAffineTransform {
        CGAffineTransform(translationX: -offset.width, y: -offset.height)
            .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
    }

    /// ⌘ + scroll zoom (S1): a zoom step from a scroll event's delta, anchored
    /// at a view point like every other zoom — the same one model of zoom
    /// (`BoardTransform`), never a second state. Without the command
    /// (`isZooming` false) the transform is returned untouched: plain scroll
    /// never changes the zoom.
    public func zoomed(forScrollDelta delta: CGFloat, isZooming: Bool, anchoredAt anchor: CGPoint) -> BoardTransform {
        guard isZooming else { return self }
        return zoomed(to: zoom * ScrollZoom.zoomFactor(forScrollDelta: delta), anchoredAt: anchor)
    }
}

/// ⌘ + scroll zoom (S1): the pure scroll-delta → zoom-step decision, kept in
/// StareCore next to the zoom model it feeds. Scrolling up (positive delta)
/// zooms in, scrolling down zooms out, and the factor is continuous in the
/// delta so trackpad precision scrolling and mouse wheel notches both feel
/// like steps of the same zoom.
public enum ScrollZoom: Sendable {
    /// The accumulated precise-scroll points that amount to one
    /// `BoardTransform.zoomStep`. A mouse wheel notch reports ~10 points, so
    /// one notch lands between one and two keyboard steps; trackpad events
    /// report small fractions and accumulate smoothly.
    public static let pointsPerStep: CGFloat = 8

    /// The multiplicative zoom factor a scroll event's precise delta applies:
    /// `zoomStep ^ (delta / pointsPerStep)`. A zero or non-finite delta changes
    /// nothing (factor 1).
    public static func zoomFactor(forScrollDelta delta: CGFloat) -> CGFloat {
        guard delta.isFinite, delta != 0 else { return 1 }
        return pow(BoardTransform.zoomStep, delta / pointsPerStep)
    }

    /// `NSEvent.Phase` without AppKit (v0.5/S2): the raw values are AppKit's
    /// real ones — a bit set, probed against `NSEvent.Phase` on this machine:
    /// began 1, stationary 2, changed 4, ended 8, cancelled 16, mayBegin 32.
    /// A live trackpad scroll event reports `.changed` (4); the gesture-closing
    /// values are `.ended` (8) and `.cancelled` (16). The view maps AppKit's
    /// numbers straight onto these (same numbering), so a wrong value here
    /// would close the gesture on every event or never close it — the bit
    /// indices this table once carried did exactly that. A synthesized
    /// `CGEvent(scrollWheelEvent2Source:)` maps its
    /// `scrollWheelEventScrollPhase` field 1 → `.began`, 2 → `.changed`,
    /// 4 → `.ended`, 8 → `.cancelled`, and its
    /// `scrollWheelEventMomentumPhase` field 1 → momentum begin,
    /// 2 → momentum continued, 3 → momentum end (probe-verified), which is
    /// what the selftest and hardware-shaped tests drive.
    public enum Phase: Int, Sendable {
        case none = 0
        case began = 1
        case stationary = 2
        case changed = 4
        case ended = 8
        case cancelled = 16
        case mayBegin = 32
    }

    /// `NSEvent.MomentumPhase` without AppKit (v0.5/S2): the momentum phase
    /// shares `NSEvent.Phase`'s bit numbering (probed through
    /// `NSEvent(cgEvent:)` on this machine): begin 1, stationary 2,
    /// continued 4 (the changed bit), end 8 (the ended bit). Every nonzero
    /// value therefore decodes to a named momentum case the gesture rejects;
    /// none of them falls through to `.none`, which would zoom the flick.
    public enum MomentumPhase: Int, Sendable {
        case none = 0
        case begin = 1
        case stationary = 2
        case continued = 4
        case end = 8
    }

    /// One scroll event reduced to the properties the gesture's own state
    /// machine decides on (v0.5/S2): the content-directed delta, the phase
    /// pair that says whether a live gesture exists, and the device's
    /// natural-scrolling preference. Pure values keep StareCore free of AppKit.
    public struct Event: Equatable, Sendable {
        /// `NSEvent.scrollingDeltaY`: content-directed, already normalised
        /// against the device by AppKit.
        public var deltaY: CGFloat
        /// `NSEvent.phase`.
        public var phase: ScrollZoom.Phase
        /// `NSEvent.momentumPhase`.
        public var momentumPhase: ScrollZoom.MomentumPhase

        public init(
            deltaY: CGFloat,
            phase: ScrollZoom.Phase = .none,
            momentumPhase: ScrollZoom.MomentumPhase = .none
        ) {
            self.deltaY = deltaY
            self.phase = phase
            self.momentumPhase = momentumPhase
        }
    }

    /// What one scroll event does to the zoom (v0.5/S2): either it feeds the
    /// one zoom model a multiplicative factor, or the gesture holds.
    public enum Decision: Equatable, Sendable {
        /// Multiply the zoom by `factor` (anchored, clamped, through
        /// `BoardTransform` as every other zoom is).
        case zoom(factor: CGFloat)
        /// The event moves no zoom state.
        case noZoom
    }

    /// ⌘ + scroll gesture state machine (v0.5/S2): the pure rule that keeps a
    /// whole gesture monotonic on top of the one shared factor. Three
    /// mechanisms, all the gesture's own state:
    ///
    /// - **Direction lock.** Inside a precise-delta gesture the deltas carry
    ///   the fingers' micro-movements, so small opposite-signed deltas
    ///   interleave with the dominant direction; under the multiplicative
    ///   mapping each one visibly kicks the zoom back. The first nonzero
    ///   delta latches the direction, and an event against it zooms nothing
    ///   until the opposite evidence outweighs the jitter threshold — only
    ///   then does the gesture deliberately continue the other way.
    /// - **Momentum rejection.** After the fingers lift (`phase == .ended`)
    ///   AppKit keeps delivering deltas with `momentumPhase != .none`; they
    ///   belong to no live gesture and must not zoom, or a flick overshoots
    ///   the zoom the user asked for.
    /// - **Direction preserved, not normalised.** `scrollingDeltaY` is
    ///   content-directed, so the two natural-scrolling settings report
    ///   opposite signs for the same physical flick. Normalising through
    ///   `isDirectionInvertedFromDevice` would make the settings agree, but it
    ///   would invert the direction for whoever is on the default setting —
    ///   the owner's machine among them — and a zoom that reverses overnight is
    ///   worse than one that differs between devices. The raw delta keeps the
    ///   mapping this board already had. The factor itself stays the one shared
    ///   function, so a trackpad's fractions and a wheel's notches feed
    ///   `BoardTransform` through the same zoom model.
    public struct Gesture: Sendable {
        /// Opposite points a gesture must show before they count as a
        /// deliberate direction change rather than jitter: one full zoom
        /// step's worth of scrolling. Jitter deltas are small and arrive
        /// interleaved with consistent deltas (which reset the accounting),
        /// while a wheel notch or a firm reversal crosses it in one event.
        public static let reversalThresholdPoints: CGFloat = ScrollZoom.pointsPerStep

        /// The direction locked while the gesture runs: +1 zooming in, −1
        /// zooming out, nil while no gesture is live.
        private var lockedDirection: CGFloat?
        /// Opposite points seen since the last consistent event: the
        /// evidence that the user is deliberately changing direction.
        private var reversalPoints: CGFloat = 0

        public init() {}

        /// Decides what `event` does to the zoom (v0.5/S2).
        public mutating func decide(for event: ScrollZoom.Event) -> ScrollZoom.Decision {
            // Momentum belongs to no live gesture: reject it before touching
            // any state, so the flick never overshoots and the lock waits
            // untouched for the gesture's own phases.
            guard event.momentumPhase == .none else { return .noZoom }
            // Whatever the delta below decided, the gesture's phases close
            // it here: the next gesture may zoom the other way.
            defer {
                if event.phase == .ended || event.phase == .cancelled {
                    lockedDirection = nil
                    reversalPoints = 0
                }
            }
            // The delta stays as AppKit reports it: see the "direction
            // preserved" note above — normalising across the natural-scrolling
            // setting would have flipped the zoom for the default setting.
            let delta = event.deltaY
            guard delta.isFinite, delta != 0 else { return .noZoom }
            let sign: CGFloat = delta > 0 ? 1 : -1
            if let locked = lockedDirection {
                if locked == sign {
                    // Consistent with the lock: the opposite evidence was
                    // jitter, forget it.
                    reversalPoints = 0
                } else {
                    // Against the lock: hold unless the opposite evidence
                    // says the user is deliberately changing direction.
                    reversalPoints += abs(delta)
                    guard reversalPoints >= Self.reversalThresholdPoints else { return .noZoom }
                    lockedDirection = sign
                    reversalPoints = 0
                }
            } else {
                // The gesture's first nonzero delta latches the direction.
                lockedDirection = sign
            }
            return .zoom(factor: ScrollZoom.zoomFactor(forScrollDelta: delta))
        }
    }
}

/// The Freeform-style dot grid over a board page (T6/S6). Dots live in page
/// space — they pan and zoom with the content — at the base pitch from the
/// page origin, with a screen-anchored size and colour that read on both a
/// white and a black page.
public enum DotGrid: Sendable {
    /// Page points between dots at zoom 1.
    public static let spacing: CGFloat = 24
    /// The on-screen pitch never drops below this many view points, whatever
    /// the zoom: at very low zoom a fixed spacing turns into mush, so the grid
    /// coarsens by powers of two instead.
    public static let minimumScreenSpacing: CGFloat = 12
    /// A dot's radius on screen, in view points — never scaled with the zoom.
    public static let dotRadius: CGFloat = 1.1

    /// The page-space pitch the board shows at `zoom`: the first power-of-two
    /// multiple of the base spacing whose on-screen pitch is readable. The
    /// result keeps `spacing · zoom` in [minimum, 2 × minimum) while it can,
    /// and above that is the base spacing again — density stays readable at
    /// every zoom level without ever growing the dot count.
    public static func pageSpacing(atZoom zoom: CGFloat) -> CGFloat {
        guard zoom > 0, zoom.isFinite else { return spacing }
        var pitch = spacing
        while pitch * zoom < minimumScreenSpacing {
            pitch *= 2
        }
        return pitch
    }

    /// The dots inside a page-space rect, on the pitch (anchored at the page
    /// origin), in row-major order. The view passes its dirty rect so a
    /// per-frame paint only enumerates what needs repainting.
    public static func dots(in rect: CGRect, spacing: CGFloat) -> [CGPoint] {
        guard rect.width > 0, rect.height > 0, spacing > 0, spacing.isFinite else { return [] }
        let firstX = (rect.minX / spacing).rounded(.down) * spacing
        let firstY = (rect.minY / spacing).rounded(.down) * spacing
        var dots: [CGPoint] = []
        var y = firstY
        while y <= rect.maxY {
            var x = firstX
            while x <= rect.maxX {
                let dot = CGPoint(x: x, y: y)
                if rect.contains(dot) { dots.append(dot) }
                x += spacing
            }
            y += spacing
        }
        return dots
    }

    /// The dots visible on a page at `zoom`, within the page-space rect.
    public static func dots(in rect: CGRect, zoom: CGFloat) -> [CGPoint] {
        dots(in: rect, spacing: pageSpacing(atZoom: zoom))
    }
}

/// A whiteboard page's solid background. Three choices: white, black, or
/// follow the system — white in light mode, black in dark mode. The choice is
/// a value of the page itself, so the page keeps its own identity (⌘B knows
/// whether the user picked a colour or the page still follows the theme); the
/// concrete colour is resolved against the appearance wherever one is
/// consumed — paint, capture base, beneath-blur image. Inks are never
/// remapped, so a mark colour that vanishes against the background is the
/// user's call.
public enum BoardBackground: String, CaseIterable, Codable, Equatable, Sendable {
    /// Follows the system appearance: light → white, dark → black.
    case system
    case white
    case black

    /// The concrete page colour: a system page resolves against `isDark`, an
    /// explicit choice is itself.
    public func resolved(isDark: Bool) -> BoardBackground {
        switch self {
        case .system: isDark ? .black : .white
        case .white: .white
        case .black: .black
        }
    }

    /// The colour this background paints with `isDark` as the appearance.
    public func cgColor(isDark: Bool) -> CGColor {
        resolved(isDark: isDark).cgColor
    }

    /// The explicit colour of a white or black page. A `.system` page has no
    /// colour of its own: production callers pass the appearance through
    /// `cgColor(isDark:)`; this parameterless form resolves `.system` as white
    /// (light mode) only so explicit-choice call sites keep compiling.
    public var cgColor: CGColor {
        switch self {
        case .system, .white: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }

    public var displayName: String {
        switch self {
        case .system: "Follow the system"
        case .white: "White"
        case .black: "Black"
        }
    }

    public var toggled: BoardBackground {
        self == .white ? .black : .white
    }

    /// A solid, opaque image at display pixel size: the base a page's capture
    /// composes over, so a whiteboard capture is never transparent and never
    /// shows the desktop hidden behind the board. A `.system` page resolves
    /// against `isDark` at capture time, so the result is always concrete.
    public func captureBase(width: Int, height: Int, isDark: Bool) -> CGImage? {
        resolved(isDark: isDark).captureBase(width: width, height: height)
    }

    /// The explicit-choice form of the capture base; `.system` resolves as
    /// white (light mode). See `cgColor` for why this form exists.
    public func captureBase(width: Int, height: Int) -> CGImage? {
        guard width >= 1, height >= 1,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.setFillColor(cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

/// One entry of a page's stacking order (S2): marks and image layers kept in
/// ONE list, bottom first — the way Excalidraw keeps every element in a single
/// ordered list instead of one pile per kind. Identified by the mark's or the
/// layer's own id, so an undo, a delete or a redo can never leave a dangling
/// entry behind.
public enum BoardLayer: Hashable, Sendable {
    case mark(UUID)
    case image(UUID)
}

/// The four explicit order actions (S1): the only things that move a layer, and
/// the reason selecting one never does (S3).
public enum BoardLayerOrder: Sendable {
    /// ⌘] — one step up.
    case bringForward
    /// ⌘[ — one step down.
    case sendBackward
    /// ⌥⌘] — above everything.
    case bringToFront
    /// ⌥⌘[ — beneath everything.
    case sendToBack
}

/// One whiteboard page: its own marks (own `DrawingSession`, so undo, redo and
/// the numbered sequence restart per page), its own background colour and its
/// own pan offset over the endless canvas.
///
/// Stroke points are stored in **page space** (top-left origin, the same
/// `CoordinateMapping` conventions the overlay uses): `viewPoint = pagePoint -
/// offset`. Changing the display or the window size never moves existing marks.
public struct BoardPage: Equatable, Sendable {
    public var session: DrawingSession
    public var background: BoardBackground
    /// How far the page origin sits from the display's top-left corner.
    public var offset: CGSize
    /// Screen zoom of this page's canvas (T5/S5): `view = (page − offset) × zoom`.
    /// A view that never zooms keeps 1, where the mapping is the old rule.
    public var zoom: CGFloat
    /// The page's image layers, in paste order (T2b, several per page):
    /// pasting a capture APPENDS a layer, so a page carries as many as it was
    /// given — the LAST entry is the topmost, and the one a fresh edits lane
    /// and the selection act on. Layers draw above the page colour and
    /// beneath the marks, in page space through `BoardImage`, so they pan and
    /// zoom with the page, and every capture and blur includes them. A
    /// session value like the pages themselves — kept in paste order so the
    /// undo seam restores the whole stack; a layer WITH a durable source
    /// (`BoardImage.source`) rides the boot archive back through `persisted`,
    /// and a layer without one does not (S6).
    public var images: [BoardImage]

    /// The stacking order as the user set it (S2): marks and image layers in
    /// one list, bottom first. Never written by anything but the four actions,
    /// so selecting, dragging or pasting cannot reorder the page behind the
    /// user's back (S3). Entries whose layer is gone are dropped and new layers
    /// are slotted in when `zOrder` reads it — the stored form may therefore be
    /// stale, and that is deliberate: nothing has to maintain it.
    public private(set) var layerOrder: [BoardLayer]

    /// The page's draw order, bottom first: the set order with the layers it no
    /// longer has dropped and the layers it gained since slotted in where the
    /// page already put their kind. A page nobody has reordered draws exactly
    /// what it drew before the order became explicit — the images beneath one
    /// another in paste order, and every mark above them in draw order.
    public var zOrder: [BoardLayer] {
        let markIDs = session.strokes.map(\.id)
        let imageIDs = images.map(\.id)
        let marks = Set(markIDs)
        let layers = Set(imageIDs)
        var kept = layerOrder.filter { layer in
            switch layer {
            case let .mark(id): return marks.contains(id)
            case let .image(id): return layers.contains(id)
            }
        }
        // Membership by id, never by array, so a stack handed in twice can
        // never produce the same entry twice.
        var seenImages = Set<UUID>()
        var seenMarks = Set<UUID>()
        for layer in kept {
            switch layer {
            case let .mark(id): seenMarks.insert(id)
            case let .image(id): seenImages.insert(id)
            }
        }
        // A layer pasted since the order was last read goes above the other
        // images and BENEATH every mark — an earlier capture raised above the
        // marks does not move the next paste up with it (S6). One entry per id,
        // even when the stack a caller hands in repeats one.
        var missingImages: [UUID] = []
        for id in imageIDs where !seenImages.contains(id) {
            seenImages.insert(id)
            missingImages.append(id)
        }
        if !missingImages.isEmpty {
            let firstMark = kept.firstIndex { layer in
                if case .mark = layer { return true }
                return false
            } ?? kept.count
            let lastImageBelow = kept[..<firstMark].lastIndex { layer in
                if case .image = layer { return true }
                return false
            }
            kept.insert(
                contentsOf: missingImages.map(BoardLayer.image),
                at: lastImageBelow.map { $0 + 1 } ?? firstMark
            )
        }
        // A mark drawn since then is the newest thing on the page: on top.
        var missingMarks: [UUID] = []
        for id in markIDs where !seenMarks.contains(id) {
            seenMarks.insert(id)
            missingMarks.append(id)
        }
        kept.append(contentsOf: missingMarks.map(BoardLayer.mark))
        return kept
    }

    /// The page's full view mapping, in one place: everything that maps between
    /// page space and view space reads this.
    public var transform: BoardTransform {
        BoardTransform(offset: offset, zoom: zoom)
    }

    public init(
        session: DrawingSession = DrawingSession(),
        background: BoardBackground = .white,
        offset: CGSize = .zero,
        zoom: CGFloat = 1,
        images: [BoardImage] = [],
        layerOrder: [BoardLayer] = []
    ) {
        self.session = session
        self.background = background
        self.offset = offset
        self.zoom = zoom
        self.images = images
        self.layerOrder = layerOrder
    }

    /// Replaces the page's stacking order outright — how the four actions land
    /// (S1). The caller passes the ORIGINAL order it computed the move from
    /// (`zOrder`), so a stale stored form is normalized in the same step.
    mutating func setLayerOrder(_ order: [BoardLayer]) {
        layerOrder = order
    }
}

/// Per display: the ordered pages of one whiteboard, plus which one is
/// presented. A class on purpose — the overlay and the view share the same
/// instance, so every mutation lands in one place and closing the board keeps
/// the pages alive without any write-back sync.
public final class WhiteboardPages {
    public private(set) var pages: [BoardPage]
    public private(set) var currentIndex: Int

    /// Starts with a single page on the given background. The default stays
    /// `.white` here; the controller passes the page-colour preference so a
    /// fresh board starts on the user's choice (system by default).
    public init(background: BoardBackground = .white) {
        pages = [BoardPage(background: background)]
        currentIndex = 0
    }

    public var count: Int { pages.count }
    public var currentPage: BoardPage { pages[currentIndex] }

    /// The live session of the view is authoritative while its page is
    /// presented: the view hands it back here after every change and when the
    /// page or the panel changes, so the page keeps its marks.
    public func adopt(_ session: DrawingSession) {
        pages[currentIndex].session = session
    }

    /// › — moves on, or creates a new page past the last one inheriting the
    /// current page's background. Returns whether a page was created.
    @discardableResult
    public func selectNext() -> Bool {
        if currentIndex == pages.count - 1 {
            let inherited = pages[currentIndex].background
            pages.append(BoardPage(background: inherited))
            currentIndex += 1
            return true
        }
        currentIndex += 1
        return false
    }

    /// ‹ — moves back one page. At the first page it stays put and returns
    /// false: nothing is created behind the user. Returns whether it moved.
    @discardableResult
    public func selectPrevious() -> Bool {
        guard currentIndex > 0 else { return false }
        currentIndex -= 1
        return true
    }

    /// Moves to the page at `index`. A valid index is always accepted (even the
    /// already-presented one) and `currentIndex` then names it; anything out of
    /// range is refused and the board is left exactly as it was. Returns
    /// whether the board presents the requested page.
    @discardableResult
    public func select(index: Int) -> Bool {
        guard index >= 0, index < pages.count else { return false }
        currentIndex = index
        return true
    }

    /// ⌘⌫ — deletes the current page. The board can never go empty, so with a
    /// single page the delete is refused and nothing changes; callers disable
    /// the affordance for that case. Returns whether a page was deleted.
    @discardableResult
    public func deleteCurrentPage() -> Bool {
        guard pages.count > 1 else { return false }
        pages.remove(at: currentIndex)
        // Deleting the last page pulls the index back into range; deleting any
        // other page hands the slot to the page that followed it.
        if currentIndex == pages.count { currentIndex -= 1 }
        return true
    }

    /// ⌥← — swaps the current page with the one before it. At the first page
    /// there is nothing to the left, so it is refused and nothing changes.
    /// Returns whether the page moved. The page itself (marks, background,
    /// offset, identity) stays exactly what it was and remains current.
    @discardableResult
    public func moveCurrentPageLeft() -> Bool {
        guard currentIndex > 0 else { return false }
        pages.swapAt(currentIndex, currentIndex - 1)
        currentIndex -= 1
        return true
    }

    /// ⌥→ — swaps the current page with the one after it. At the last page
    /// there is nothing to the right, so it is refused. Returns whether the
    /// page moved.
    @discardableResult
    public func moveCurrentPageRight() -> Bool {
        guard currentIndex < pages.count - 1 else { return false }
        pages.swapAt(currentIndex, currentIndex + 1)
        currentIndex += 1
        return true
    }

    /// ⌘B — flips only the current page between white and black. A page that
    /// follows the system resolves against `isDark` first, so the flip starts
    /// from the colour the user actually sees and lands on the opposite
    /// explicit choice; an explicit page just flips.
    public func toggleBackground(isDark: Bool = false) {
        pages[currentIndex].background = pages[currentIndex].background.resolved(isDark: isDark).toggled
    }

    /// Shifts the current page's pan offset. `pan` adds to the offset: after
    /// `pan(by: d)` a point drawn on screen moves by `-d`.
    public func pan(by delta: CGSize) {
        let offset = pages[currentIndex].offset
        pages[currentIndex].offset = CGSize(width: offset.width + delta.width, height: offset.height + delta.height)
    }

    /// Sets the current page's pan offset outright, used by tests and panning resets.
    public func setOffset(_ offset: CGSize) {
        pages[currentIndex].offset = offset
    }

    /// The current page's zoom.
    public var zoom: CGFloat { pages[currentIndex].zoom }

    /// The current page's full page ↔ view mapping.
    public var viewTransform: BoardTransform { pages[currentIndex].transform }

    /// Zooms the current page to `target`, anchored at `anchor` (a view point):
    /// the page point under the anchor never moves. The target is clamped into
    /// the zoom range. Returns whether the page's view changed.
    @discardableResult
    public func zoom(to target: CGFloat, anchoredAt anchor: CGPoint) -> Bool {
        let current = pages[currentIndex].transform
        let updated = current.zoomed(to: target, anchoredAt: anchor)
        guard updated != current else { return false }
        pages[currentIndex].offset = updated.offset
        pages[currentIndex].zoom = updated.zoom
        return true
    }

    /// ⌘0 — restores the current page's pan and zoom together: offset back to
    /// zero and zoom back to one. Marks never move (their stored points are
    /// page space), so nothing else changes.
    public func resetView() {
        pages[currentIndex].offset = .zero
        pages[currentIndex].zoom = 1
    }

    // MARK: - The page image stack (T2b/S2)

    /// The current page's TOPMOST image layer — the one the selection and a
    /// fresh edit refer to by default — or nil when the page carries none.
    public var topImage: BoardImage? { pages[currentIndex].images.last }

    /// Pastes `image` as a NEW layer on the current page's stack: appended
    /// ON TOP of the stack, centred in the visible view area at the image's
    /// own pixel size, clamped into that area by the editor's own clamp
    /// (`BoardImage.pasted`), stored in page space so it pans and zooms with
    /// the page. `source` is where the pixels came from (S3): a capture
    /// picked from the history, or dragged off a card, carries its durable
    /// identity and so survives the quit; a layer pasted WITHOUT one — ⌘V of
    /// an image that came from nowhere, no history entry and no file —
    /// carries nil, and that is what makes it session-only (S6): the save
    /// records nothing for it. Pasting never takes another layer away.
    /// Returns the new topmost layer, or nil for a degenerate image.
    @discardableResult
    public func paste(
        _ image: CGImage, inView visibleViewRect: CGRect, source: BoardImageSource? = nil
    ) -> BoardImage? {
        guard image.width > 0, image.height > 0 else { return nil }
        let layer = BoardImage.pasted(
            image, inView: visibleViewRect, transform: pages[currentIndex].transform, source: source)
        pages[currentIndex].images.append(layer)
        return layer
    }

    /// Moves the current page's TOPMOST image layer by `delta` page points,
    /// clamped into `visible` — the page-space rect the gesture clamps against
    /// (the visible area, captured when the drag began). Returns whether it
    /// moved. Mutators refer to the topmost layer exactly where a selection —
    /// which pastes reset to the newest layer — does.
    @discardableResult
    public func movePageImage(by delta: CGSize, clampedTo visible: CGRect) -> Bool {
        movePageImage(onLayer: pages[currentIndex].images.count - 1, by: delta, clampedTo: visible)
    }

    /// Moves the image layer at `index` of the current page's stack by `delta`
    /// page points, clamped into `visible` the same way the topmost form is.
    /// An index the stack does not hold is refused. Returns whether the layer
    /// exists and it moved.
    @discardableResult
    public func movePageImage(onLayer index: Int, by delta: CGSize, clampedTo visible: CGRect) -> Bool {
        guard imageLayer(at: index) != nil else { return false }
        let destination = imageLayer(at: index)!.rect.applying(
            CGAffineTransform(translationX: delta.width, y: delta.height)
        )
        return editPageImage(onLayer: index, to: destination, clampedTo: visible)
    }

    /// Moves EVERY named image layer of the current page's stack by ONE travel —
    /// a drag on a selection of several captures, the image stack's share of the
    /// group move the marks already had (T6b/S8). `starts` are the placements
    /// the drag began from, parallel to `indices`: the move is applied as a
    /// travel from those frozen rects, so every drag event lands one answer
    /// instead of re-adding the whole travel to an already-moved layer.
    ///
    /// The travel is clamped so that NO member leaves `visible`: the group stops
    /// as ONE at the edge, the way it travels as one. Clamping each layer on its
    /// own would squeeze the arrangement instead — the member nearest the edge
    /// would stay put while the rest kept travelling.
    ///
    /// Returns whether any layer moved.
    @discardableResult
    public func movePageImages(
        at indices: [Int], from starts: [CGRect], by travel: CGSize, clampedTo visible: CGRect
    ) -> Bool {
        guard !indices.isEmpty, indices.count == starts.count else { return false }
        let members = zip(indices, starts).compactMap { index, start in
            imageLayer(at: index).map { (index: index, start: start, rotation: $0.rotation) }
        }
        guard members.count == indices.count else { return false }
        let allowed = allowedGroupTravel(at: indices, from: starts, by: travel, clampedTo: visible)
        var moved = false
        for member in members {
            let destination = member.start.offsetBy(dx: allowed.width, dy: allowed.height)
            if placePageImage(onLayer: member.index, at: destination, clampedTo: visible) {
                moved = true
            }
        }
        return moved
    }

    /// The largest travel EVERY member of a group can take together (T1, the
    /// board's mixed move shares it): the app's own placement clamp answers
    /// per member along each axis — translation is separable — and the group
    /// keeps the smallest answer in the direction the drag is going. The
    /// marks that travel with the captures take this same answer, so the
    /// whole mixed group stops as ONE at the page edge (S6) instead of
    /// taking its placement clamps on its own and drifting apart.
    ///
    /// A group the stack cannot fully name — a `starts`/`indices` count
    /// mismatch, or an index the stack does not hold — answers `travel`
    /// unchanged, exactly the way `movePageImages` refuses such moves.
    public func allowedGroupTravel(
        at indices: [Int], from starts: [CGRect], by travel: CGSize, clampedTo visible: CGRect
    ) -> CGSize {
        guard indices.count == starts.count else { return travel }
        let members = zip(indices, starts).compactMap { index, start in
            imageLayer(at: index).map { (index: index, start: start, rotation: $0.rotation) }
        }
        guard members.count == indices.count else { return travel }
        var allowed = travel
        for member in members {
            let landing = CanvasComposition.clampedPlacement(
                member.start.offsetBy(dx: travel.width, dy: travel.height),
                rotation: member.rotation,
                in: visible
            )
            let taken = CGPoint(
                x: landing.minX - member.start.minX,
                y: landing.minY - member.start.minY
            )
            allowed.width = travel.width >= 0
                ? min(allowed.width, taken.x)
                : max(allowed.width, taken.x)
            allowed.height = travel.height >= 0
                ? min(allowed.height, taken.y)
                : max(allowed.height, taken.y)
        }
        return allowed
    }

    /// Replaces the current page's TOPMOST image layer's placement outright —
    /// a corner resize drag's live application, or a move's destination —
    /// clamped into `visible` by the same clamp a paste uses. Returns whether
    /// the page had a layer to place and the placement changed anything.
    @discardableResult
    public func placePageImage(at rect: CGRect, clampedTo visible: CGRect) -> Bool {
        placePageImage(onLayer: pages[currentIndex].images.count - 1, at: rect, clampedTo: visible)
    }

    /// Replaces the image layer at `index` of the current page's stack outright,
    /// clamped into `visible` the same way — a drag on that layer's grips or
    /// interior. An index the stack does not hold is refused. Returns whether
    /// the layer exists and the placement changed anything.
    @discardableResult
    public func placePageImage(onLayer index: Int, at rect: CGRect, clampedTo visible: CGRect) -> Bool {
        editPageImage(onLayer: index, to: rect, clampedTo: visible)
    }

    /// The image layer of the current page's stack at `index`, or nil past the
    /// stack's reach — every per-layer read guards through this.
    private func imageLayer(at index: Int) -> BoardImage? {
        guard index >= 0, index < pages[currentIndex].images.count else { return nil }
        return pages[currentIndex].images[index]
    }

    /// Applies one placement to the layer at `index` — clamped into `visible`
    /// by the same clamp a paste uses — so a move and a resize share ONE edit
    /// path per layer. Returns whether the layer exists and the placement
    /// changed anything.
    @discardableResult
    private func editPageImage(onLayer index: Int, to rect: CGRect, clampedTo visible: CGRect) -> Bool {
        guard let layer = imageLayer(at: index) else { return false }
        var updated = layer
        // A turned layer is clamped on the shape the user sees, not on the box it
        // would occupy without turning (image-frame-rotation S3).
        updated.rect = CanvasComposition.clampedPlacement(rect, rotation: layer.rotation, in: visible)
        guard updated != layer else { return false }
        pages[currentIndex].images[index] = updated
        return true
    }

    /// Turns the image layer at `index` to `rotation` radians about its own
    /// centre — the placement's angle, not a new placement (image-frame-rotation
    /// S2). An index the stack does not hold is refused, and so is an angle that
    /// changes nothing. Returns whether the layer exists and it turned.
    @discardableResult
    public func rotatePageImage(onLayer index: Int, to rotation: CGFloat) -> Bool {
        guard let layer = imageLayer(at: index) else { return false }
        guard layer.rotation != rotation else { return false }
        var updated = layer
        updated.rotation = rotation
        pages[currentIndex].images[index] = updated
        return true
    }

    /// Puts a page's image stack back EXACTLY as it was (the undo seam): the
    /// whole stack the page carries — paste order included — never a single
    /// layer. An empty stack clears the page. Returns whether anything
    /// changed, so a popped entry that no longer applies reports itself as
    /// spent.
    @discardableResult
    public func restorePageImages(_ images: [BoardImage], at index: Int) -> Bool {
        guard pages.indices.contains(index) else { return false }
        guard pages[index].images != images else { return false }
        pages[index].images = images
        return true
    }

    /// ⌫ — removes the current page's TOPMOST image layer. Returns whether
    /// there was one to remove.
    @discardableResult
    public func removePageImage() -> Bool {
        removePageImage(onLayer: pages[currentIndex].images.count - 1)
    }

    /// ⌫ on a chosen layer: removes the image layer at `index` of the current
    /// page's stack and NONE other — the earlier pastes stay. An index the
    /// stack does not hold is refused. Returns whether a layer was removed.
    @discardableResult
    public func removePageImage(onLayer index: Int) -> Bool {
        guard imageLayer(at: index) != nil else { return false }
        pages[currentIndex].images.remove(at: index)
        return true
    }

    /// Escape's clear tail (S7): removes EVERY image layer of the current
    /// page, whatever the stack held. Returns whether the page held any.
    @discardableResult
    public func removeAllPageImages() -> Bool {
        guard !pages[currentIndex].images.isEmpty else { return false }
        pages[currentIndex].images.removeAll()
        return true
    }

    // MARK: - The page's stacking order (S1–S4)

    /// The current page's draw order, bottom first: marks and image layers in
    /// ONE list (S2). Read it to paint, to hit-test and to name what a selection
    /// is; the four actions below are the only writers.
    public var zOrder: [BoardLayer] { pages[currentIndex].zOrder }

    /// The layer a pasted image sits at — the bridge between the view's
    /// per-layer indices and the order's ids.
    public func layer(forImageAt index: Int) -> BoardLayer? {
        imageLayer(at: index).map { .image($0.id) }
    }

    /// Applies one of the four order actions (S1) to `layer`. A layer the page
    /// does not carry, and a move the layer's end of the order cannot make, are
    /// both refused without touching anything (S4). Returns whether the order
    /// actually changed.
    @discardableResult
    public func reorder(_ layer: BoardLayer, _ action: BoardLayerOrder) -> Bool {
        let order = pages[currentIndex].zOrder
        guard let index = order.firstIndex(of: layer) else { return false }
        var updated = order
        switch action {
        case .bringForward:
            guard index < order.count - 1 else { return false }
            updated.swapAt(index, index + 1)
        case .sendBackward:
            guard index > 0 else { return false }
            updated.swapAt(index, index - 1)
        case .bringToFront:
            guard index < order.count - 1 else { return false }
            updated.remove(at: index)
            updated.append(layer)
        case .sendToBack:
            guard index > 0 else { return false }
            updated.remove(at: index)
            updated.insert(layer, at: 0)
        }
        guard updated != order else { return false }
        pages[currentIndex].setLayerOrder(updated)
        return true
    }

    /// Puts a page's stacking order back EXACTLY as it was (the undo seam,
    /// S5): the whole order — marks and image layers, bottom first — at the
    /// page the undo entry names, never one move of it. Mirrors
    /// `restorePageImages(_:at:)` on the image side: an index the pages do not
    /// hold, and an order that changes nothing, are both refused so a stale
    /// entry reports itself spent. Returns whether the order changed.
    @discardableResult
    public func restoreLayerOrder(_ order: [BoardLayer], at index: Int) -> Bool {
        guard pages.indices.contains(index) else { return false }
        guard pages[index].zOrder != order else { return false }
        pages[index].setLayerOrder(order)
        return true
    }
}

/// The persisted form of one image layer (board persistence S2): the layer's
/// own id, the rect and the rotation it was left in, the `order` it holds in
/// the page's stack (bottom first — the index `BoardPage.images` keeps), and
/// the `source` that says where the pixels live — a capture-history file name
/// or a file's path. The pixels NEVER enter the archive (S2): the layer
/// resolves through `CaptureHistoryStore.image(for:)` on restore, and a
/// source the store no longer answers costs exactly that layer (S4).
public struct PersistedBoardImage: Codable, Equatable, Sendable {
    public let id: UUID
    public let rect: CGRect
    public let rotation: CGFloat
    public let order: Int
    public let source: BoardImageSource

    public init(id: UUID, rect: CGRect, rotation: CGFloat, order: Int, source: BoardImageSource) {
        self.id = id
        self.rect = rect
        self.rotation = rotation
        self.order = order
        self.source = source
    }
}

/// The persisted form of one board page (T10/S11): the page's marks (see
/// `DrawingSession.persistedStrokes` — already without transient laser marks),
/// its background, its pan offset and its zoom, and its image layers'
/// records (board persistence S2). The optional `images` is the format's
/// tolerance: a page an OLDER build stored carries no key, and it decodes as
/// none — a page with no image layers, what those pages were anyway. The
/// records carry placement and source, never pixels (S2).
public struct PersistedBoardPage: Codable, Equatable, Sendable {
    public var strokes: [PersistedStroke]
    public var background: BoardBackground
    public var offset: CGSize
    public var zoom: CGFloat
    public var images: [PersistedBoardImage]?
    /// The page's draw order, bottom first — the stack the user arranged (S1),
    /// as `"mark:<uuid>"` / `"image:<uuid>"` tokens. Mark ids round-trip in
    /// `PersistedStroke.id`, so the interleaving comes back exactly as it was
    /// left, not just the images' order among themselves. Optional because a
    /// document written before this field existed carries none: it decodes as
    /// none, and the page draws what an unarranged page draws.
    public var layerOrder: [String]?

    public init(
        strokes: [PersistedStroke], background: BoardBackground, offset: CGSize, zoom: CGFloat,
        images: [PersistedBoardImage]? = nil, layerOrder: [String]? = nil
    ) {
        self.strokes = strokes
        self.background = background
        self.offset = offset
        self.zoom = zoom
        self.images = images
        self.layerOrder = layerOrder
    }

    /// Lenient decoding for the two fields this feature added: a damaged image
    /// record or order list drops ITSELF, never the page — decoding has to
    /// tolerate a field the writer never produced, because the alternative is
    /// the whole archive failing and the owner's marks, backgrounds and pages
    /// coming back as a fresh whiteboard. The three original fields stay
    /// required: a page without its marks is not a page.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        strokes = try container.decode([PersistedStroke].self, forKey: .strokes)
        background = try container.decode(BoardBackground.self, forKey: .background)
        offset = try container.decode(CGSize.self, forKey: .offset)
        zoom = try container.decode(CGFloat.self, forKey: .zoom)
        images = (try? container.decodeIfPresent([PersistedBoardImage].self, forKey: .images)) ?? nil
        layerOrder = (try? container.decodeIfPresent([String].self, forKey: .layerOrder)) ?? nil
    }
}

/// The persisted form of one display's whole board (T10/S11): the ordered
/// pages and which one was presented when the session was saved.
public struct PersistedBoard: Codable, Equatable, Sendable {
    public var pages: [PersistedBoardPage]
    public var currentIndex: Int

    public init(pages: [PersistedBoardPage], currentIndex: Int) {
        self.pages = pages
        self.currentIndex = currentIndex
    }
}

/// The page's stacked composition in ONE walked order (T2b/S2): the same order
/// the view paints, walked once, so a capture the user brought above a mark
/// lands above it in the pixels the capture saves, too.
public extension BoardPage {
    /// The layers strictly below `layer` in this page's order — what a blur
    /// mark may diffuse, and nothing else.
    func layersBeneath(_ layer: BoardLayer) -> [BoardLayer] {
        let order = zOrder
        guard let index = order.firstIndex(of: layer) else { return [] }
        return Array(order[..<index])
    }

    /// Composes the page over `base` in its stacking order: marks and image
    /// layers interleaved exactly as `zOrder` puts them, bottom first. Marks
    /// compose in runs, so `diffusesContent` only ever sees what is already
    /// beneath them — a blur diffuses the layers under it and never one the
    /// user brought above it.
    func composed(
        over base: CGImage,
        scale: CGFloat,
        diffusesContent: Bool = false
    ) -> CGImage? {
        let strokesByID = Dictionary(session.strokes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let imagesByID = Dictionary(images.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var current = base
        var pending: [Stroke] = []

        func flushMarks() -> Bool {
            guard !pending.isEmpty else { return true }
            guard let composited = MarkCompositor.composite(
                marks: pending,
                over: current,
                scale: scale,
                diffusesContent: diffusesContent,
                offset: offset,
                zoom: zoom
            ) else { return false }
            current = composited
            pending.removeAll()
            return true
        }

        for layer in zOrder {
            switch layer {
            case let .mark(id):
                guard let stroke = strokesByID[id] else { continue }
                pending.append(stroke)
            case let .image(id):
                guard let image = imagesByID[id] else { continue }
                guard flushMarks() else { return nil }
                guard let next = image.composited(over: current, transform: transform, scale: scale)
                else { return nil }
                current = next
            }
        }
        guard flushMarks() else { return nil }
        return current
    }
}

/// The stored-form seam for board pages (T10/S11).
extension BoardPage {
    /// The stored form of the page: its non-transient marks, its background,
    /// its pan, its zoom, and one record per image layer that CARRIES a
    /// durable source (S2). A layer without one — a foreign clipboard paste,
    /// S6 — leaves nothing here: it cannot survive the quit, because there is
    /// nowhere the restore could get its pixels from. A page with NO records
    /// at all writes nil — the older builds' own shape — so a legacy page
    /// round-trips value-equal through a save that never had image layers.
    public var persisted: PersistedBoardPage {
        let records = images.enumerated().compactMap { order, layer in
            layer.source.map { source in
                PersistedBoardImage(
                    id: layer.id, rect: layer.rect, rotation: layer.rotation,
                    order: order, source: source)
            }
        }
        return PersistedBoardPage(
            strokes: session.persistedStrokes.map(\.persisted),
            background: background,
            offset: offset,
            zoom: zoom,
            images: records.isEmpty ? nil : records,
            layerOrder: Self.tokens(for: layerOrder)
        )
    }

    /// The page's order as the persisted tokens, or nil for an empty order —
    /// the shape an older build wrote, so a page nobody arranged round-trips
    /// value-equal.
    private static func tokens(for order: [BoardLayer]) -> [String]? {
        guard !order.isEmpty else { return nil }
        return order.map { layer in
            switch layer {
            case let .mark(id): return "mark:\(id.uuidString)"
            case let .image(id): return "image:\(id.uuidString)"
            }
        }
    }

    /// One token back to a layer. An unknown kind or an unusable id drops the
    /// token: `zOrder` also drops any layer the page no longer has, so a
    /// foreign document cannot make the page draw a layer it never had.
    private static func layer(from token: String) -> BoardLayer? {
        guard let separator = token.firstIndex(of: ":"),
            let id = UUID(uuidString: String(token[token.index(after: separator)...]))
        else { return nil }
        switch token[..<separator] {
        case "mark": return .mark(id)
        case "image": return .image(id)
        default: return nil
        }
    }

    /// Rebuilds the page from its stored form: marks come back exactly as
    /// they were saved, with the numbered sequence continuing per page, and
    /// every image layer whose `source` the resolver answers comes back too
    /// (S1) — at its saved rect, rotation and order, under its saved id.
    /// `resolvingImage` (S3) turns a source into pixels: history capture
    /// names through the persisted store, file paths through the file itself.
    /// A source it cannot answer — the capture evicted, the history cleared,
    /// the file gone — costs that ONE layer (S4): the layer is skipped, its
    /// neighbours restore, and the page stays usable.
    public init(persisted page: PersistedBoardPage, resolvingImage: (BoardImageSource) -> CGImage?) {
        var restoredImages: [BoardImage] = []
        let records = (page.images ?? []).enumerated().sorted {
            $0.element.order == $1.element.order
                ? $0.offset < $1.offset
                : $0.element.order < $1.element.order
        }
        for record in records {
            guard let image = resolvingImage(record.element.source) else {
                // S4: missing pixels cost exactly this layer — the failure is
                // logged by the resolver, and no placeholder or half-built
                // layer takes the missing capture's place.
                continue
            }
            restoredImages.append(BoardImage(
                id: record.element.id, image: image, rect: record.element.rect,
                rotation: record.element.rotation, source: record.element.source))
        }
        self.init(
            session: .restored(strokes: page.strokes.compactMap(Stroke.init(persisted:))),
            background: page.background,
            offset: page.offset,
            zoom: page.zoom,
            images: restoredImages,
            layerOrder: (page.layerOrder ?? []).compactMap(Self.layer(from:))
        )
    }
}

/// The stored-form seam for the board (T10/S11).
public extension WhiteboardPages {
    /// The stored form of the whole board: every page in order, without any
    /// transient mark, and which page was presented.
    func persistedBoard() -> PersistedBoard {
        PersistedBoard(pages: pages.map(\.persisted), currentIndex: currentIndex)
    }

    /// Rebuilds a board from its stored form: the same pages, in the same
    /// order, presenting the page that was presented — and the image layers
    /// too now (S1), through `BoardPage.init(persisted:resolvingImage:)`. A stored board with no
    /// pages — or one whose current index names a page it does not have — is
    /// clamped into a state a fresh board can be: one page, at index 0. A nil
    /// stored board builds a fresh single page on `fallbackBackground`, the
    /// same thing a board without stored state has always opened with.
    convenience init(
        restoring stored: PersistedBoard,
        fallbackBackground: BoardBackground,
        resolvingImage: (BoardImageSource) -> CGImage?
    ) {
        guard !stored.pages.isEmpty else {
            self.init(background: fallbackBackground)
            return
        }
        // The index is clamped before anything indexes with it, so a partial
        // or foreign document can never trap the board.
        let currentIndex = min(max(stored.currentIndex, 0), stored.pages.count - 1)
        self.init(background: stored.pages[currentIndex].background)
        pages = stored.pages.map { BoardPage(persisted: $0, resolvingImage: resolvingImage) }
        self.currentIndex = currentIndex
    }
}

/// The board's share of the capture store's pinning (T7/S10): every
/// capture-history file name the board's layers name, across every page, in
/// no particular order. This is the ONE derivation both ends of the safety
/// rule read:
///
///   - the controller reconciles the store's pins to exactly this set, so the
///     pin never accumulates beyond what the board actually holds (a layer
///     removed twice, a page deleted, a board closed over a different one all
///     shrink the set back); and
///   - eviction, `remove` and `clear` in the capture store protect precisely
///     these files, because they are the ones a board's restore will ask for
///     by name through `BoardImageSource.captureHistory`.
///
/// Only records are asked, so the answer is exactly what a save persists and
/// a restore resolves — a layer without a durable source cannot name a file
/// in the first place.
public extension PersistedBoard {
    var captureHistoryFileNames: Set<String> {
        var names: Set<String> = []
        for page in pages {
            for record in page.images ?? [] {
                if case let .captureHistory(fileName) = record.source {
                    names.insert(fileName)
                }
            }
        }
        return names
    }
}

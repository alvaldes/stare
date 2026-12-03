import AppKit
import QuartzCore
import StareCore

/// One pinned capture image (T4/S6): a borderless always-on-top window that
/// floats the captured pixels over any app — draggable, faded by the scroll (R1:
/// any percentage between almost invisible and fully visible), resizable by
/// dragging a border, and closed by its one control. Its lifecycle is its own:
/// several coexist, each closes itself, and none of them belongs to a drawing
/// session, so they outlive the overlay.
/// Local only — nothing here touches disk.
final class PinnedImageWindow: NSPanel {
    /// The pin CAN be key, and only for the pointer's sake: macOS honours a
    /// window's own cursors (cursor rects, and a `NSCursor.set` the system will
    /// not override) only for the KEY window, so with `false` here the owner saw
    /// the plain arrow over a pin whose log said `openHand, key=false,
    /// active=true` — our answer was right and the window server threw it away.
    /// The decision and its price are the owner's: while the pointer is over the
    /// pin it holds the key, and keystrokes typed with the pointer there go
    /// nowhere. It is still a `.nonactivatingPanel`, so taking the key never
    /// activates Stare, and the key goes back to whatever held it as soon as
    /// the pointer leaves.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Fired when this window closes itself, so its owner takes it off the
    /// list — the same hand-off the capture card's onDismiss does.
    var onClosed: (() -> Void)?

    /// Fired on every size the human gives the pin by hand (B8), so the
    /// coordinator opens the next one at that size.
    var onUserResize: ((CGSize) -> Void)?

    /// Tests wait on this settle before they judge the alpha (B6/R1).
    private var isClosing = false

    init(image: CGImage, placement: CGRect) {
        super.init(
            contentRect: placement,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // An accessory app loses activation whenever the user clicks another
        // one; the pinned image must stay exactly where it is.
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // The pin moves and resizes itself (the surface's own drag sessions):
        // a borderless panel has no resize frame, so the window's background
        // drag would eat the corner drags the human uses to resize it (B8).
        isMovableByWindowBackground = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true

        let view = PinnedImageView(frame: CGRect(origin: .zero, size: placement.size), image: image)
        view.onClose = { [weak self] in self?.closeSelf() }
        contentView = view
        startFocusObserving()
        Diag.log("pin image shown \(image.width)x\(image.height)")
    }

    /// Test helper with production parity: the view draws and routes, and the
    /// test needs the same view a pin produces.
    var pinnedView: PinnedImageView? { contentView as? PinnedImageView }

    /// The pin's opacity, said where the human can read it (R1): while the
    /// scroll moves the alpha, this child panel carries the exact percentage.
    /// Nil until the readout exists.
    private(set) var opacityReadout: PinnedImageOpacityReadout?

    /// Says the percentage the alpha sits at, on the readout's own full-alpha
    /// panel that rides INSIDE the pin's top row (T6: R9), and restarts the
    /// pill's stay. The pill speaks from where the pin is standing NOW (R15)
    /// — never from where it first appeared. A closing pin says nothing more.
    func showOpacityReadout() {
        guard isVisible, !isClosing else { return }
        let readout = opacityReadout ?? {
            let panel = PinnedImageOpacityReadout(inside: frame, on: screen)
            addChildWindow(panel, ordered: .above)
            opacityReadout = panel
            return panel
        }()
        readout.follow(pinFrame: frame)
        readout.say(percentage: Int((alphaValue * 100).rounded()))
    }

    /// The pin leaves: its pill must not linger — nothing scheduled may fire,
    /// and the panel comes off the screen beside the pin that owned it.
    private func takeReadoutDown() {
        guard let readout = opacityReadout else { return }
        readout.cancelHide()
        removeChildWindow(readout)
        readout.orderOut(nil)
        opacityReadout = nil
    }

    /// Closes itself, fading out first (B6), and tells its owner once the fade
    /// is done — so the coordinator's list never holds a window that is gone,
    /// and the last thing the human sees is the pin dissolving instead of
    /// blinking out. A second press during the fade changes nothing.
    func closeSelf() {
        guard !isClosing else { return }
        isClosing = true
        animateAlpha(to: 0) { [weak self] in self?.finishClose() }
    }

    /// Puts the pin on screen with a fade instead of in one step (B6).
    func fadeIn() {
        alphaValue = 0
        orderFrontRegardless()
        animateAlpha(to: 1) {}
    }

    private func finishClose() {
        let handler = onClosed
        onClosed = nil
        close()
        handler?()
    }

    /// One fade, on the platform's own animator so a busy display link or a
    /// stalled frame never leaves the pin half transparent.
    private func animateAlpha(to value: CGFloat, completion: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = PinnedImageFade.duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = value
        } completionHandler: {
            completion()
        }
    }

    override func close() {
        takeReadoutDown()
        stopFocusObserving()
        super.close()
        Diag.log("pin image closed")
    }

    // MARK: - The readout's ride (T10: R15)

    // R15: "cuando muevo el pin el % se queda fijo donde estaba y no se va con el
    // pin." Two time bombs the pill had: its screen origin was derived once, at
    // its panel's creation, and only ever re-SAYn (`say` never re-placed it), and
    // its child window's own tracking follows the parent's ORIGIN — the pin's
    // bottom-left — so every frame change that moved that origin (a resize) left
    // the pill at an offset the pin's top row no longer named. Both are gone:
    // the pill is re-placed from the pin's CURRENT frame whenever the frame
    // changes, run even while the pill is hidden, so the next `say` speaks from
    // wherever the pin is standing — and it stands in the pin's top row OF THAT
    // frame, never at an offset from an old corner.
    private func repositionReadout() {
        guard let readout = opacityReadout, !isClosing else { return }
        readout.follow(pinFrame: frame)
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        repositionReadout()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        repositionReadout()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool, animate animateFlag: Bool) {
        super.setFrame(frameRect, display: flag, animate: animateFlag)
        repositionReadout()
    }

    // MARK: - The cursors' focus round trip (T11: R16)

    // R16: "funciona pero cuando pierde el foco y regreso al pin ya no salen los
    // cursores." Measured against the pre-fix tree: the monitor was NOT the
    // casualty (its only removal path is the view leaving its window, which a
    // focus change is not) and no stale state was stored — what the pin lacked
    // was any mechanism keyed to the ACTIVATION round trip itself (the pin's
    // panel is never-key and non-activating, so the focus swap it survives is
    // the app's). The fix: the app's own reactivation re-answers the pin's
    // cursor at the spot it last answered.
    private var focusObserver: NSObjectProtocol?

    private func startFocusObserving() {
        guard focusObserver == nil else { return }
        focusObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pinnedView?.noteFocusRegained() }
        }
    }

    private func stopFocusObserving() {
        guard let observer = focusObserver else { return }
        NotificationCenter.default.removeObserver(observer)
        focusObserver = nil
    }

    deinit {
        if let observer = focusObserver { NotificationCenter.default.removeObserver(observer) }
    }
}

/// The pinned window's surface: the capture at the window's size with the one
/// control that closes it — drawn always, never only on hover (T4 pin fix): a
/// pin that hides its way out until the pointer arrives reads as uncloseable,
/// exactly what the human reported. Everything else on the surface is the
/// window drag. Flipped like the capture card, because the control is laid out
/// from the top.
final class PinnedImageView: NSView {
    var onClose: (() -> Void)?

    private let image: CGImage

    init(frame: NSRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PinnedImageView is created in code only")
    }

    override var isFlipped: Bool { true }

    /// The surface runs its own drag sessions (B8): the body moves the window,
    /// the perimeter resizes it, and AppKit's background drag would swallow the
    /// second one — a borderless panel has no resize frame of its own.
    override var mouseDownCanMoveWindow: Bool { false }

    /// The drag in progress: what the press landed on, and where it started, so
    /// every drag event is measured from the same place.
    private enum Drag {
        case moving(frame: CGRect, from: CGPoint)
        case resizing(frame: CGRect, from: CGPoint, edge: PinnedImageResize.Edge)
    }

    private var drag: Drag?

    /// The pin this surface belongs to, when it has one — a test builds a view
    /// with no window to draw and hit-test.
    private var pinWindow: PinnedImageWindow? { window as? PinnedImageWindow }

    // MARK: - Actions

    override func mouseDown(with event: NSEvent) {
        setPointerCursor(at: event.locationInWindow)
        let point = convert(event.locationInWindow, from: nil)
        if PinnedImageControls.rect(for: .close, in: bounds).contains(point) {
            onClose?()
            return
        }
        guard let window else { return }
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        if let edge = PinnedImageResize.edge(at: point, in: bounds) {
            drag = .resizing(frame: window.frame, from: screenPoint, edge: edge)
        } else {
            drag = .moving(frame: window.frame, from: screenPoint)
        }
    }

    /// Every drag is measured from the screen point the press started at, so a
    /// long drag never accumulates rounding: the body moves the window, the
    /// perimeter hands the delta to `PinnedImageResize` and applies the frame it
    /// decides (B8).
    override func mouseDragged(with event: NSEvent) {
        guard let window, let drag else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        switch drag {
        case let .moving(frame, start):
            window.setFrameOrigin(
                CGPoint(
                    x: (frame.minX + point.x - start.x).rounded(),
                    y: (frame.minY + point.y - start.y).rounded()))
        case let .resizing(frame, start, edge):
            let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? frame
            let resized = PinnedImageResize.frame(
                from: frame, edge: edge,
                drag: CGSize(width: point.x - start.x, height: point.y - start.y),
                in: screen)
            window.setFrame(resized, display: true)
            pinWindow?.onUserResize?(resized.size)
            Diag.log("pin image resized by hand \(resized.width)x\(resized.height)")
        }
    }

    override func mouseUp(with event: NSEvent) { drag = nil }

    // MARK: - Cursors (T7: R11, R12)

    /// The cursor the surface hands the pointer at `point` (the view's own
    /// top-down space): the frame-resize cursor of the zone `PinnedImageResize`
    /// itself names (R11), the open hand over the body and the closed hand
    /// while its drag is under way (R12), and the plain arrow over the ✕ — in
    /// every case read from the SAME zone decision the press uses, so the
    /// cursor and the behaviour cannot disagree.
    func cursor(at point: CGPoint) -> NSCursor {
        if let drag {
            switch drag {
            case .moving:
                return .closedHand
            case let .resizing(_, _, edge):
                return Self.resizeCursor(for: edge)
            }
        }
        if PinnedImageControls.rect(for: .close, in: bounds).contains(point) { return .arrow }
        if let edge = PinnedImageResize.edge(at: point, in: bounds) {
            return Self.resizeCursor(for: edge)
        }
        return .openHand
    }

    /// The frame-resize cursor of one resize zone: the same edge the drag will
    /// hold, so the shape a human sees names the way that band resizes.
    static func resizeCursor(for edge: PinnedImageResize.Edge) -> NSCursor {
        switch edge {
        case .left: return .frameResize(position: .left, directions: .all)
        case .right: return .frameResize(position: .right, directions: .all)
        case .top: return .frameResize(position: .top, directions: .all)
        case .bottom: return .frameResize(position: .bottom, directions: .all)
        case .topLeft: return .frameResize(position: .topLeft, directions: .all)
        case .topRight: return .frameResize(position: .topRight, directions: .all)
        case .bottomLeft: return .frameResize(position: .bottomLeft, directions: .all)
        case .bottomRight: return .frameResize(position: .bottomRight, directions: .all)
        }
    }

    /// Sets the cursor for the pointer's own window point — the one path the
    /// event handlers and the monitor both take — and records the spot, so the
    /// focus round trip (R16) knows where the pin last answered.
    private var lastAnsweredPoint: NSPoint?

    /// Whatever held the key when the pointer arrived, so leaving the pin gives
    /// it back instead of leaving the app with no key window.
    private weak var previousKeyWindow: NSWindow?

    private func setPointerCursor(at windowPoint: NSPoint) {
        lastAnsweredPoint = windowPoint
        let point = convert(windowPoint, from: nil)
        let answer = cursor(at: point)
        answer.set()
        // Measured, not assumed: the owner sees the wrong cursor (or none) and
        // the harness cannot see a real pointer, so every answer says what it
        // decided and where — `STARE_DIAG=1` turns it on.
        Diag.log(
            "pin cursor \(answer === NSCursor.openHand ? "openHand" : answer === NSCursor.closedHand ? "closedHand" : answer === NSCursor.arrow ? "arrow" : "resize") at \(Int(point.x)),\(Int(point.y)) bounds \(Int(bounds.width))x\(Int(bounds.height)) key=\(window?.isKeyWindow == true) active=\(NSApp.isActive)"
        )
    }

    /// The app regained the focus (T11: R16): the window server handed the
    /// cursor back at the arrow, and the `cursorUpdate` stream a focus round
    /// trip breaks is not going to speak first — the pin answers again at the
    /// spot it last answered, and its next real event re-answers it from
    /// wherever the pointer then is.
    func noteFocusRegained() {
        if cursorMonitor == nil, window != nil { installCursorMonitor() }
        guard let lastAnsweredPoint else { return }
        setPointerCursor(at: lastAnsweredPoint)
    }

    /// The local event monitor that answers every pointer event this pin
    /// receives. The pin's panel is a never-key, non-activating window, so
    /// AppKit never honours its cursor rectangles and never delivers its
    /// `cursorUpdate` — the same lesson the toolbar and the capture card
    /// learned — so the surface answers the pointer's moves itself. Installed
    /// for this window only (it goes when the view leaves the window), and
    /// answered through `cursor(at:)`, so the monitor and the press can never
    /// hand back different cursors.
    private var cursorMonitor: Any?

    /// The local event monitor that answers every pointer event this pin
    /// receives (see `viewDidMoveToWindow`): installed for this window only,
    /// answered through `cursor(at:)`, so the monitor and the press can never
    /// hand back different cursors.
    private func installCursorMonitor() {
        guard cursorMonitor == nil else { return }
        guard let theWindow = window else { return }
        cursorMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .cursorUpdate, .leftMouseDragged, .leftMouseUp]
        ) { [weak self, weak theWindow] event in
            guard let self, let theWindow, event.window === theWindow else { return event }
            self.setPointerCursor(at: event.locationInWindow)
            return event
        }
    }

    private func removeCursorMonitor() {
        if let cursorMonitor { NSEvent.removeMonitor(cursorMonitor) }
        cursorMonitor = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeCursorMonitor()
        guard window != nil else { return }
        installCursorMonitor()
    }

    // The delivery half of the pin's cursors (T11: R16): the same
    // `.activeAlways` tracking area every other cursor surface of the app uses
    // — the overlay canvas, the toolbar bar and panel, the cards, the editor
    // canvas — the one mechanism AppKit honours on a never-key window
    // regardless of which app owns the focus, and the one that survives a
    // focus round trip with the pointer's crossings intact. Without it the
    // monitor's event stream had nothing keyed to the surface to resurrect it.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func mouseEntered(with event: NSEvent) {
        takeKeyForTheCursor()
        setPointerCursor(at: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        giveTheKeyBack()
    }

    /// The pointer's arrival: hold the key so the window server honours the
    /// cursor this pin answers (R16, owner's decision). `.nonactivatingPanel`
    /// keeps the app itself unactivated.
    private func takeKeyForTheCursor() {
        guard let window, !window.isKeyWindow else { return }
        let holder = NSApp.keyWindow
        window.makeKey()
        if window.isKeyWindow, holder !== window { previousKeyWindow = holder }
        Diag.log("pin took the key for its cursors, previous=\(previousKeyWindow != nil)")
        window.invalidateCursorRects(for: self)
    }

    /// The pointer's departure: the key goes back to whoever had it, so typing
    /// with the pointer anywhere else reaches the app underneath.
    private func giveTheKeyBack() {
        guard let window, window.isKeyWindow else { return }
        // Never `resignKey()`: AppKit documents that as the framework's own
        // call, and the window server may keep the pin key — after which
        // keystrokes typed at the app underneath land on a panel that ignores
        // them and are lost (native review R3-001, CRITICAL). Hand the key to
        // whoever held it; if nobody did, there was no key window before the
        // pointer arrived either, so staying key regresses nothing.
        if let previousKeyWindow, previousKeyWindow.isVisible {
            previousKeyWindow.makeKey()
        }
        previousKeyWindow = nil
        Diag.log("pin gave the key back")
    }

    /// The cursor, the way AppKit wants it on a key window: one rect per zone,
    /// answered from the SAME band geometry the press uses. This is what makes
    /// the cursor survive every pointer move without a monitor: AppKit asks for
    /// the rects itself. The monitor stays as the belt to this braces.
    override func resetCursorRects() {
        super.resetCursorRects()
        // The body goes FIRST: AppKit hands back the last rect added that holds
        // the point, so the bands and the ✕ must come after it to win their
        // own spots.
        addCursorRect(bounds.insetBy(dx: PinnedImageResize.band, dy: PinnedImageResize.band), cursor: .openHand)
        for edge in Self.allEdges {
            addCursorRect(bandRect(for: edge), cursor: Self.resizeCursor(for: edge))
        }
        addCursorRect(PinnedImageControls.rect(for: .close, in: bounds), cursor: .arrow)
    }

    /// One resize band's rectangle, in the view's own top-down space — the
    /// corners own their squares and the sides stop where the corners begin,
    /// which is the same partition `PinnedImageResize.edge(at:in:)` decides.
    private func bandRect(for edge: PinnedImageResize.Edge) -> CGRect {
        let band = PinnedImageResize.band
        let b = bounds
        switch edge {
        case .left:
            return CGRect(x: b.minX, y: b.minY + band, width: band, height: b.height - 2 * band)
        case .right:
            return CGRect(x: b.maxX - band, y: b.minY + band, width: band, height: b.height - 2 * band)
        case .top:
            return CGRect(x: b.minX + band, y: b.minY, width: b.width - 2 * band, height: band)
        case .bottom:
            return CGRect(x: b.minX + band, y: b.maxY - band, width: b.width - 2 * band, height: band)
        case .topLeft:
            return CGRect(x: b.minX, y: b.minY, width: band, height: band)
        case .topRight:
            return CGRect(x: b.maxX - band, y: b.minY, width: band, height: band)
        case .bottomLeft:
            return CGRect(x: b.minX, y: b.maxY - band, width: band, height: band)
        case .bottomRight:
            return CGRect(x: b.maxX - band, y: b.maxY - band, width: band, height: band)
        }
    }

    private static let allEdges: [PinnedImageResize.Edge] = [
        .left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight,
    ]

    override func mouseMoved(with event: NSEvent) {
        setPointerCursor(at: event.locationInWindow)
    }

    override func cursorUpdate(with event: NSEvent) {
        setPointerCursor(at: event.locationInWindow)
    }

    override func scrollWheel(with event: NSEvent) {
        handleScroll(deltaY: event.scrollingDeltaY, momentum: !event.momentumPhase.isEmpty)
    }

    /// The scroll IS the opacity gesture (R1): the scrolled points map straight
    /// on the alpha through `PinnedImageGeometry.continuousOpacity`, so the pin
    /// can rest at any percentage between the almost-invisible floor and full
    /// alpha. Split out of the event so the rule is drivable without
    /// synthesizing a scroll event; a `momentum` event is the trackpad's
    /// coasting tail — the hardware's residual motion after the hand let go, not
    /// a request to keep fading — so it answers everything but does not move
    /// anything.
    func handleScroll(deltaY: CGFloat, momentum: Bool = false) {
        guard deltaY != 0, let window, !momentum else { return }
        window.alphaValue = PinnedImageGeometry.continuousOpacity(window.alphaValue, delta: deltaY)
        pinWindow?.showOpacityReadout()
        Diag.log("pin image opacity \(window.alphaValue)")
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        // The window's frame carries the image's aspect exactly, so the
        // surface is the image.
        context.saveGState()
        context.translateBy(x: 0, y: bounds.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -bounds.midY)
        context.draw(image, in: bounds)
        context.restoreGState()

        drawControl(.close, symbol: "xmark", in: context)
    }

    /// One round control: a translucent dark circle with the glyph, readable
    /// over anything the capture might show. The glyph is drawn at a size that
    /// keeps air to the disc's rim (R10: "no se ve bien la x no tiene
    /// sufiencete espacio corrigelo") — it never touches the edge.
    private func drawControl(_ kind: PinnedImageControls.Kind, symbol: String, in context: CGContext) {
        let rect = PinnedImageControls.rect(for: kind, in: bounds)
        let circle = CGPath(ellipseIn: rect, transform: nil)
        context.setFillColor(CGColor(gray: 0.05, alpha: 0.78))
        context.addPath(circle)
        context.fillPath()
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: kind.rawValue) else { return }
        let sized = glyph.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold)) ?? glyph
        let point = NSPoint(x: rect.midX - sized.size.width / 2, y: rect.midY - sized.size.height / 2)
        let tinted = NSImage(size: sized.size, flipped: false) { _ in
            sized.draw(in: NSRect(origin: .zero, size: sized.size))
            NSColor.white.set()
            NSRect(origin: .zero, size: sized.size).fill(using: .sourceAtop)
            return true
        }
        tinted.draw(at: point, from: .zero, operation: .sourceOver, fraction: 1)
    }
}

/// The pin's opacity, said on the readout pill that lives INSIDE the pin's top
/// row, to the left of the ✕ (T6: R9) — never in a corner beside the pin any
/// more. It still rides its own full-alpha child panel, because the pin at its
/// 20 % floor cannot carry a readable number — the pill's own alpha IS the
/// number's visibility (a number drawn on the pin's surface would fade away
/// with the pin) — but the panel is placed within the pin's own frame now, so
/// the human sees the percentage in the pin's top row at every opacity.
final class PinnedImageOpacityReadout: NSPanel {
    /// The pill's surface: a dark capsule with the percentage centred in it on
    /// both axes (R15: "no esta centrado con su fondo negro") — the text's own
    /// measured size sits at the capsule's middle, not clumped to an edge.
    private final class Pill: NSView {
        var said: String = "" { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let radius = bounds.height / 2
            let capsule = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
            context.addPath(capsule)
            context.setFillColor(CGColor(gray: 0.08, alpha: 0.92))
            context.fillPath()
            let draw = NSAttributedString(
                string: said,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: NSColor.white
                ])
            let size = draw.size()
            draw.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
        }
    }

    private let pill: Pill
    var text: String? { pill.said == "" ? nil : pill.said }

    /// Inside the pin's top row, in the pin's own LEFT corner at the ✕'s inset
    /// (`PinnedImageControls.readoutRect`, spoken in the pin's own top-down
    /// space and mapped into screen coordinates y-grows-upward). Clamped
    /// inside the pin's own frame — the readout can never sit outside the pin
    /// again (R9) — and, the pin living wholly inside its screen, nothing more
    /// is needed to keep it on screen.
    init(inside pinFrame: CGRect, on screen: NSScreen?) {
        let size = CGSize(width: PinnedImageControls.readoutWidth, height: PinnedImageControls.readoutHeight)
        let origin = Self.origin(inside: pinFrame, size: size)
        pill = Pill(frame: CGRect(origin: .zero, size: size))
        super.init(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // One over its pin, so the pill never hides the pin or hides behind it.
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = true
        contentView = pill
    }

    /// The screen origin the pill takes inside `pinFrame` (the pill's own size
    /// given): the readout's row slot in the pin's top-down space, mapped into
    /// y-grows-upward screen coordinates, clamped inside the pin's own frame —
    /// the readout can never sit outside the pin again (R9).
    private static func origin(inside pinFrame: CGRect, size: CGSize) -> NSPoint {
        let row = PinnedImageControls.readoutRect(in: CGRect(origin: .zero, size: pinFrame.size))
        var origin = NSPoint(
            x: pinFrame.minX + row.minX,
            y: pinFrame.maxY - row.minY - size.height)
        origin.x = max(pinFrame.minX, min(origin.x, pinFrame.maxX - size.width))
        origin.y = max(pinFrame.minY, min(origin.y, pinFrame.maxY - size.height))
        return origin
    }

    /// Re-placed wherever the pin currently stands (T10: R15): the same
    /// top-row left corner computed from the pin's CURRENT frame, so every move
    /// and every resize carries the pill with the pin, and hiding keeps its
    /// place for the next time it speaks.
    func follow(pinFrame: CGRect) {
        setFrameOrigin(Self.origin(inside: pinFrame, size: frame.size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PinnedImageOpacityReadout is created in code only")
    }

    /// Says the percentage, fully visible, and stays until the stay is over.
    func say(percentage: Int) {
        pill.said = "\(percentage) %"
        alphaValue = 1
        orderFrontRegardless()
        scheduleHide()
    }

    private var hideWork: DispatchWorkItem?

    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + PinnedImageGeometry.opacityReadoutStay, execute: work)
    }

    /// Goes down with the fading animation (the same one the pin itself uses).
    func hide() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = PinnedImageFade.duration
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self, self.alphaValue == 0 else { return }
            self.orderOut(nil)
        }
    }

    /// The pin is going away: nothing scheduled may fire after it.
    func cancelHide() {
        hideWork?.cancel()
    }
}
/// Owns every pinned image of the app: the coordinator outlives the overlay's
/// branches and the drawing sessions, so a pinned capture keeps floating no
/// matter what modes open and close around it. Shared, because the capture
/// card, the menu and the global shortcuts must all float into the same set.
final class PinnedImageCoordinator {
    /// The one coordinator the production paths share. Detached instances
    /// (tests) exist alongside it and never mix with it.
    static let shared = PinnedImageCoordinator()

    /// Every window that is pinned right now, oldest first — the last entry
    /// is the frontmost, which is what a lock toggle hits. Detached instances
    /// keep this list to themselves.
    private(set) var windows: [PinnedImageWindow] = []

    /// What the pin shortcuts say when they cannot act (T4 closing fix):
    /// the coordinator reports, the app layer shows the pill on the display
    /// under the pointer. Nil default, so detached test instances never
    /// open a window of their own.
    var onFeedback: ((PinnedImageFeedback) -> Void)?

    /// The size the human last gave a pin by hand or by scroll (B8), in memory
    /// only — the pin contract stays disk-free. A pin opens at that size instead
    /// of the opening cap, which is what "different sizes as need it" asks for.
    private(set) var rememberedSize: CGSize?

    deinit {
        for window in windows { window.onClosed = nil }
    }

    /// Floats one capture. `nil` screen means "where the user is": the screen
    /// under the pointer, falling back to the main screen. The placement is
    /// decided by `PinnedImageGeometry`: the window opens fitted, beside the
    /// capture card's corner — never centred on the display — and wholly
    /// inside its screen.
    func pin(_ image: CGImage, on screen: NSScreen?) {
        guard let bounds = screen?.visibleFrame ?? Self.screenAtPointer()?.visibleFrame, !bounds.isEmpty else {
            Diag.log("pin image skipped: no screen to place it on")
            return
        }
        let size = PinnedImageGeometry.initialSize(
            imageSize: CGSize(width: image.width, height: image.height),
            bounds: bounds.size,
            remembered: rememberedSize
        )
        let placement = CGRect(
            origin: PinnedImageGeometry.initialOrigin(size: size, in: bounds),
            size: size
        )
        let window = PinnedImageWindow(image: image, placement: placement)
        window.onClosed = { [weak self, weak window] in
            self?.windows.removeAll { $0 === window }
        }
        window.onUserResize = { [weak self] size in self?.rememberedSize = size }
        windows.append(window)
        window.fadeIn()
    }

    /// The latest capture of the session, from the history the overlay
    /// records into. The always-pin primitive the overlay's card path and
    /// `OverlayController.pinLatestCapture` use — the ⌥⇧I toggle is
    /// `togglePin(from:)`. Nothing delivered yet is a logged no-op: the
    /// shortcut pressed before any capture changes nothing on screen.
    func pinLatestCapture(from history: CaptureHistory) {
        guard let entry = history.entries.first else {
            Diag.log("pin image skipped: no capture in the session yet")
            return
        }
        pin(entry.image, on: nil)
    }

    /// The keyboard pin (⌥⇧I), per `PinnedImagePinRule` (T4 closing fix):
    /// with pins on screen the press takes the frontmost one down — locked
    /// or not, the keyboard reaches a click-through window where the pointer
    /// cannot; only a clear screen pins the session's latest capture, and
    /// nothing captured yet is a reportable no-op instead of a silent key.
    /// The card's pin button (`pin`) is the deliberate multi-pin path.
    func togglePin(from history: CaptureHistory) {
        switch PinnedImagePinRule.keyboardPin(hasPinnedImages: !windows.isEmpty, hasCaptures: !history.entries.isEmpty) {
        case .dismissTopmost:
            let topmost = windows.last
            Diag.log("pin image dismissed by the keyboard, \(windows.count) was floating")
            topmost?.closeSelf()
        case .pin:
            pin(history.entries.first!.image, on: nil)
        case .nothingToPin:
            Diag.log("pin image skipped: no capture in the session yet")
            onFeedback?(.nothingCapturedYet)
        }
    }

    /// The windows count right now, what the tests observe and the statuses
    /// report.
    var windowCount: Int { windows.count }

    /// Closes everything this coordinator owns.
    /// R6b (L8): the pins leave the shot like the cards do — the visible ones
    /// are ordered out, remembered, and brought back when the capture is over.
    /// A pin that closes during the gesture (its own timer) is never
    /// resurrected: the restore only touches windows still in the list.
    private var heldForCapture: [PinnedImageWindow] = []

    func hideForCapture() -> [PinnedImageWindow] {
        let visible = windows.filter(\.isVisible)
        heldForCapture = visible
        for window in visible { window.orderOut(nil) }
        return visible
    }

    func restoreAfterCapture() {
        let held = heldForCapture
        heldForCapture = []
        for window in held where windows.contains(where: { $0 === window }) {
            window.orderFrontRegardless()
        }
    }

    func closeAll() {
        for window in windows {
            window.onClosed = nil
            window.close()
        }
        windows.removeAll()
    }

    /// The screen the pointer is on, the fallback a `nil` screen resolves to.
    private static func screenAtPointer() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(location) } ?? NSScreen.main
    }
}

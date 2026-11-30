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
    override var canBecomeKey: Bool { false }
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
        Diag.log("pin image shown \(image.width)x\(image.height)")
    }

    /// Test helper with production parity: the view draws and routes, and the
    /// test needs the same view a pin produces.
    var pinnedView: PinnedImageView? { contentView as? PinnedImageView }

    /// The pin's opacity, said where the human can read it (R1): while the
    /// scroll moves the alpha, this child panel carries the exact percentage.
    /// Nil until the readout exists.
    private(set) var opacityReadout: PinnedImageOpacityReadout?

    /// Says the percentage the alpha sits at, on the pill's own full-alpha
    /// panel (the pin at 20 % cannot carry a readable number), and restart the
    /// pill's stay. A closing pin says nothing more.
    func showOpacityReadout() {
        guard isVisible, !isClosing else { return }
        let readout = opacityReadout ?? {
            let panel = PinnedImageOpacityReadout(beside: frame, in: screen)
            addChildWindow(panel, ordered: .above)
            opacityReadout = panel
            return panel
        }()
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
        super.close()
        Diag.log("pin image closed")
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
    /// over anything the capture might show.
    private func drawControl(_ kind: PinnedImageControls.Kind, symbol: String, in context: CGContext) {
        let rect = PinnedImageControls.rect(for: kind, in: bounds)
        let circle = CGPath(ellipseIn: rect, transform: nil)
        context.setFillColor(CGColor(gray: 0.05, alpha: 0.78))
        context.addPath(circle)
        context.fillPath()
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: kind.rawValue) else { return }
        let point = NSPoint(x: rect.midX - glyph.size.width / 2, y: rect.midY - glyph.size.height / 2)
        let tinted = NSImage(size: glyph.size, flipped: false) { _ in
            glyph.draw(in: NSRect(origin: .zero, size: glyph.size))
            NSColor.white.set()
            NSRect(origin: .zero, size: glyph.size).fill(using: .sourceAtop)
            return true
        }
        tinted.draw(at: point, from: .zero, operation: .sourceOver, fraction: 1)
    }
}

/// The pin's opacity, said where the human can read it (R1): while the scroll
/// moves the alpha, a small pill beside the pin carries the exact percentage.
/// It lives on its own full-alpha child panel because the pin at 20 % cannot
/// carry a readable number — the panel's own alpha IS the number's visibility
/// (a pill drawn on the pin's surface would fade away with the pin).
final class PinnedImageOpacityReadout: NSPanel {
    /// The pill's surface: a dark capsule with the centered percentage.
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
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let draw = NSAttributedString(
                string: said,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: NSColor.white,
                    .paragraphStyle: paragraph
                ])
            draw.draw(at: NSPoint(x: 0, y: (bounds.height - draw.size().height) / 2))
        }
    }

    private let pill: Pill
    var text: String? { pill.said == "" ? nil : pill.said }

    /// Beside the pin: a little above its top-left corner, inside the screen
    /// the pin lives on. The position is taken once at birth — children move
    /// with their parents, so the pill follows the pin from here on.
    init(beside pinFrame: CGRect, in screen: NSScreen?) {
        let size = CGSize(width: 54, height: 22)
        var origin = NSPoint(x: pinFrame.minX - 6, y: pinFrame.maxY + 4)
        if let visible = (screen ?? NSScreen.main)?.visibleFrame {
            origin.x = max(visible.minX, min(origin.x, visible.maxX - size.width))
            origin.y = max(visible.minY, min(origin.y, visible.maxY - size.height))
        }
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

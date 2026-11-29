import AppKit
import QuartzCore
import StareCore

/// One pinned capture image (T4/S6): a borderless always-on-top window that
/// floats the captured pixels over any app — draggable, resizable by scroll,
/// opacity-steppable by ⌥-scroll, and closed by its one control. Its lifecycle
/// is its own: several coexist, each closes itself, and none of them belongs
/// to a drawing session, so they outlive the overlay.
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

    /// Set while the closing fade runs, so a second press on the ✕ cannot
    /// start a second close.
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
        handleScroll(
            deltaY: event.scrollingDeltaY,
            optionDown: event.modifierFlags.contains(.option)
        )
    }

    /// Scroll resizes, ⌥-scroll steps opacity. Split out of the event so the
    /// resize and opacity rules are drivable in a test without synthesizing a
    /// scroll event.
    func handleScroll(deltaY: CGFloat, optionDown: Bool) {
        guard deltaY != 0, let window else { return }
        if optionDown {
            window.alphaValue = PinnedImageGeometry.steppedOpacity(window.alphaValue, direction: deltaY)
            Diag.log("pin image opacity \(window.alphaValue)")
            return
        }
        guard let screen = window.screen ?? NSScreen.main else { return }
        let steps: CGFloat = deltaY > 0 ? 1 : -1
        let frame = PinnedImageGeometry.resizedFrame(window.frame, steps: steps, in: screen.visibleFrame)
        window.setFrame(frame, display: true)
        pinWindow?.onUserResize?(frame.size)
        Diag.log("pin image resize \(frame.width)x\(frame.height)")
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

import AppKit

import StareCore

/// S8 (capture-hotkeys, log L20): the shape the app picker's blue border
/// follows — the highlighted window's own rounded outline, never the square
/// rectangle it used to be. («se crea un borde azul pero debe de tener el
/// mismo borde redondeado que las app».)
enum AppPickerWindowShape {
    /// The corner radius the border follows. macOS publishes no API for a
    /// window's own corner radius (it is only reachable through private
    /// frameworks), so the border uses this documented constant instead —
    /// the radius a standard macOS window's corners carry (macOS 11 and
    /// later; a plain title-bar window measures 10 pt). This is THE ONE
    /// PLACE for the value, so a later, better measurement can correct it
    /// in a single edit. The border is drawn around the whole window rect
    /// with one shared radius — per-window geometry is never guessed.
    static let standardWindowCornerRadius: CGFloat = 10

    /// The border's own width: the ring the picker has always drawn.
    static let borderWidth: CGFloat = 2

    /// The border ring for a window's own rect in the panel's local space:
    /// inset by half the line width so the stroke sits just inside the
    /// window's edges, and rounded with the window's own corners (S8).
    /// A window narrower or shorter than its corner radius clamps the
    /// radius instead of handing `roundedRect` a negative one.
    static func borderPath(for windowRect: NSRect) -> NSBezierPath {
        let ring = windowRect.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)
        let radius = max(
            min(standardWindowCornerRadius, ring.width / 2, ring.height / 2),
            0)
        let path = NSBezierPath(roundedRect: ring, xRadius: radius, yRadius: radius)
        path.lineWidth = borderWidth
        return path
    }

    /// S14 (capture-hotkeys, L25): the same rounded ring as a FILL path —
    /// the wash's clip. The dimmed wash is painted through this, so no
    /// square corner of it shows outside the ring («el backdrop se pasa de
    /// los bordes y parece un mal recorte»): the wash's outline IS the
    /// border's outline, one path, one shape decision.
    static func washPath(for windowRect: NSRect) -> NSBezierPath {
        let wash = borderPath(for: windowRect)
        // The wash sits under the ring: the ring strokes half its line
        // width outside its own path, so the wash fills the SAME path — the
        // stroke's inner half covers the hairline gap, no wash outside.
        return wash
    }
}

/// T4/S3 (capture-hotkeys): the app picker surface — a transparent,
/// borderless, NON-ACTIVATING panel covering one attached screen's whole
/// frame. The configuration is the display picker's (`DisplayPickerWindow`),
/// which can become key without activating Stare, so the app the user was in
/// keeps its focus and the capture never changes what the user is about to
/// shoot beyond what the drawing overlay already does. There is ONE panel
/// per screen, so every on-screen window on every display can be highlighted
/// and chosen (S3: only windows that are on screen can be chosen).
///
/// THE PICKER IS NOT AN OVERLAY SURFACE — the same decision the display
/// picker documents: `OverlayController.isAnyOverlaySurfaceActive` is
/// unaffected while it is up, so a click's capture run is never refused for
/// the picker's sake. The reverse is guarded instead: the sheet refuses to
/// open while an overlay surface IS active, and every overlay mode's own
/// entry (activate, board, pointer mode, the display picker) closes an app
/// picker that is up, so the two kinds of surface never fight each other or
/// a live overlay.
///
/// HOVER DECISION: `mouseMoved` is only delivered to the KEY window, and
/// only one panel of the set is key — event routing alone would dead-spot
/// every other screen's hover. The controller therefore polls the pointer
/// with a timer (the pointer highlight mode's own precedent —
/// `NSEvent.mouseLocation` is permission-free) and re-resolves the highlight
/// every tick against the LIVE window list, not a snapshot: the highlight is
/// a promise the click must keep, so what the user saw under the pointer is
/// what their click takes. `mouseMoved` is also routed when the key panel
/// receives it, as a belt behind the poll.
///
/// NOTHING OF THE PICKER IS EVER CAPTURED, by the own-window exclusion
/// (`ScreenContent.excludesOwnWindow`, which stays in force for every
/// capture) — the picker's panels are Stare's own windows, so they are out
/// of the pixels whether or not they have left the screen yet. The click
/// path therefore runs the capture FIRST (B11/T12): the old close-FIRST
/// rule — the belt over that exclusion — made a click wait for ALL panels'
/// synchronous `orderOut` before a pixel was even asked for, protecting
/// nothing. The close now belongs to the capture seam:
/// `OverlayController.captureChosenWindow(_:)`, the one
/// deliver-through-the-tail seam for a chosen window, runs it once the
/// pixels exist and before the delivery, so the panels are still gone when
/// the card is shown.
final class AppPickerWindow: NSPanel {
    /// The picker covers the whole screen while the user chooses, so it takes
    /// the safe screen-cover level: above the work, below the Dock, the menu bar
    /// and a launcher. A picker left standing must never be the only thing on
    /// screen (see `OverlayWindow.screenCoverLevel`).
    static let panelLevel = OverlayWindow.screenCoverLevel

    init(contentFrame: NSRect) {
        super.init(
            // Absolute screen coordinates (bottom-left origin), as
            // NSWindow.init(contentRect:) takes them.
            contentRect: contentFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        level = Self.panelLevel
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        animationBehavior = .none
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }

    /// Esc is the whole keyboard contract of this picker: nothing captured,
    /// nothing in history, the picker gone. `keyDown` routes it the same
    /// place every other route reaches — the controller's `cancel` — which
    /// is also the method the tests drive, because xctest cannot exercise a
    /// real window's responder chain (the route tests' note).
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            (contentView as? AppPickerContentView)?.controller.cancel()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// The picker's content: a transparent view covering its screen that draws
/// the accent ring (and a light wash inside it) around the highlighted
/// window's own rect when there is one, and nothing when there is not — a
/// point over no eligible window resolves to nothing, so the highlight
/// clears (S3). The ring follows the window's own rounded corners (S8),
/// and the shared hover (S10) rides the same highlight on the same window.
final class AppPickerContentView: NSView {
    let controller: AppPickerController

    /// The hover that rides the highlight (S10): the shared pill over the
    /// window the ring is around. Hidden whenever there is no highlight —
    /// it rides it, never shows by itself.
    let hoverView = PickerHoverView()

    init(controller: AppPickerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        hoverView.isHidden = true
        addSubview(hoverView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        if let refusal = controller.refusalMessage {
            drawRefusalPill(refusal)
        }
        guard let highlight = controller.highlighted,
              let windowOrigin = window?.frame.origin else { return }
        // The candidate's bounds arrive in the CG window list's global space
        // (top-left origin); the pure `FrontWindowDisplay` mapping turns one
        // of those rects into AppKit's global bottom-left space, and the
        // panel's own origin places it in this view.
        let global = FrontWindowDisplay.appKitFrame(
            cgWindowBounds: highlight.bounds,
            primaryScreenTop: controller.primaryScreenTop)
        let local = global.offsetBy(dx: -windowOrigin.x, dy: -windowOrigin.y)

        // S14 (T11): the wash is clipped to the SAME rounded path the border
        // traces — the wash's outline is the ring's outline, one path, so
        // no square corner of wash shows outside it (all esmalte dentro del
        // anillo). The clip is saved/restored around the wash fill, so the
        // refusal pill (drawn earlier on other visits of `draw`) and the
        // ring stroke never inherit a clip they did not ask for.
        if let context = NSGraphicsContext.current {
            context.saveGraphicsState()
            AppPickerWindowShape.washPath(for: local).setClip()
            NSColor.black.withAlphaComponent(0.15).setFill()
            local.fill()
            context.restoreGraphicsState()
        }
        NSColor.controlAccentColor.setStroke()
        // S8: the ring is the window's own rounded outline, not a rectangle.
        AppPickerWindowShape.borderPath(for: local).stroke()
    }

    /// The highlight's own refresh — what the controller's repaint asks of
    /// every panel. S10: the hover rides the same highlight, so the shared
    /// pill (the same hover, the same text) is placed centred on the part of
    /// the highlighted window THIS panel covers, and hidden whenever there
    /// is no highlight (or no cover on this panel at all).
    func refreshHighlight() {
        var hoveredRegion: NSRect?
        if let highlight = controller.highlighted,
           let windowOrigin = window?.frame.origin {
            let global = FrontWindowDisplay.appKitFrame(
                cgWindowBounds: highlight.bounds,
                primaryScreenTop: controller.primaryScreenTop)
            let local = global.offsetBy(dx: -windowOrigin.x, dy: -windowOrigin.y)
            let covered = local.intersection(bounds)
            if !covered.isEmpty { hoveredRegion = covered }
        }
        if let hoveredRegion {
            hoverView.isHidden = false
            hoverView.fit(inside: hoveredRegion)
        } else {
            hoverView.isHidden = true
        }
        needsDisplay = true
    }

    /// R3-004: the unbuildable-ring click said why — this pill, in the show
    /// hint's own visual vocabulary (a dark rounded caption over the
    /// surface), near the top of the screen the panel covers.
    private func drawRefusalPill(_ message: String) {
        let text = message as NSString
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let size = text.size(
            withAttributes: [.font: font, .foregroundColor: NSColor.white])
        let pill = CGRect(
            x: bounds.midX - size.width / 2 - 12,
            y: bounds.maxY - 44,
            width: size.width + 24,
            height: 26)
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 13, yRadius: 13).fill()
        text.draw(
            at: CGPoint(x: pill.minX + 12, y: pill.midY - size.height / 2),
            withAttributes: [.font: font, .foregroundColor: NSColor.white])
    }

    /// The point conversion the panel's routes share: NSEvent coordinates
    /// arrive in view space (bottom-left origin, local); the resolution and
    /// the store of window bounds speak the CG window list's global
    /// top-left space. One constant — the primary screen's top edge — joins
    /// the two.
    private func cgPoint(from event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        let origin = window?.frame.origin ?? .zero
        return CGPoint(
            x: origin.x + local.x,
            y: controller.primaryScreenTop - (origin.y + local.y))
    }

    /// S1 (v0.6, the owner's click): the FIRST click on the picker is a
    /// capture, never a click AppKit keeps to activate the surface. The panel
    /// is a `.nonactivatingPanel` and only the host screen's panel is made key
    /// at open time, so a click that arrives while the panel is not key is the
    /// window's first mouse — which AppKit answers by consuming it, unless the
    /// view says it accepts it. Without this the click only worked on the
    /// hover pill's own `NSTextField` (a control accepts the first mouse), and
    /// anywhere else on the surface did nothing at all: the same swallow the
    /// display picker's borders had. One click, one capture, everywhere.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The click path: one click on the picker surface routes to the
    /// controller's click — the SAME method the tests drive.
    override func mouseDown(with event: NSEvent) {
        controller.click(at: cgPoint(from: event))
    }

    /// The belt behind the poll: when the key panel does receive
    /// `mouseMoved`, resolve the same way.
    override func mouseMoved(with event: NSEvent) {
        controller.pointerMoved(at: cgPoint(from: event))
    }
}

/// T4/S3 (see `AppPickerWindow` for the panel, hover and closing rules, and
/// the surface decision). The controller owns the panel set and the
/// highlight; the OverlayController installs the two outcomes at open time,
/// so this class knows nothing about delivery: `click` resolves the window
/// under the point and hands the built `WindowCaptureTarget` back — the
/// close is the capture seam's own step there (B11/T12: pixels first, the
/// close between them and the delivery) — `cancel` closes and hands an
/// empty result back, and a click where nothing is eligible does NEITHER —
/// the picker stays up (S3's click that neither captures nor cancels).
final class AppPickerController {
    private let windows: () -> [WindowCandidate]
    private let ownPID: Int32
    private let makeTarget: (WindowCandidate) -> WindowCaptureTarget?
    private let screenFrames: [CGRect]
    private var panels: [AppPickerWindow] = []
    private var contentViews: [AppPickerContentView] = []
    private var pointerTimer: Timer?

    /// The candidate under the pointer right now, resolved through
    /// `AppPickerResolution` — Stare's own windows are in the real list but
    /// are never this value (S6), and a point over nothing eligible leaves
    /// it nil, so the ring clears. Test surface: what the user sees ringed.
    private(set) var highlighted: WindowCandidate?

    var onSelect: (WindowCaptureTarget) -> Void
    var onCancel: () -> Void

    /// R3-004: the refusal the last unbuildable-ring click said, while it is
    /// showing (the click's own panel draws it in the showHint pill's style).
    /// Test surface and drawn state in one; nil whenever nothing was refused.
    private(set) var refusalMessage: String?

    /// Test surface: each open panel's content view, in the panels' own
    /// order — the ring (S8) and the hover riding it (S10) are read through
    /// these views in the route tests.
    func contentViewsForTesting() -> [AppPickerContentView] { contentViews }

    /// R3-005: the pointer poll's clock seam — injectable so the route tests
    /// pin the throttling without waiting on real time.
    var pollTickClock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private(set) var isShowing = false
    private(set) var isClosed = false

    /// R3-005: the poll's throttle history — where the last enumeration ran
    /// in the window list's space, and when (the injectable clock's own
    /// units). Both nil until the poll's first tick so that the open-time
    /// resolution is not a poll tick — the first tick always enumerates.
    private var lastEnumeratedPoint: CGPoint?
    private var lastEnumeratedClock: TimeInterval?

    /// The primary screen's top edge in AppKit coordinates, the one constant
    /// that maps the CG window list's top-left space into AppKit's. Read by
    /// the content views for their own conversions.
    let primaryScreenTop: CGFloat

    init(
        screenFrames screenFrameValues: [CGRect],
        candidates: @escaping () -> [WindowCandidate],
        ownPID: Int32,
        primaryScreenTop: CGFloat,
        makeTarget: @escaping (WindowCandidate) -> WindowCaptureTarget?,
        onSelect: @escaping (WindowCaptureTarget) -> Void,
        onCancel: @escaping () -> Void
    ) {
        screenFrames = screenFrameValues
        windows = candidates
        self.ownPID = ownPID
        self.primaryScreenTop = primaryScreenTop
        self.makeTarget = makeTarget
        self.onSelect = onSelect
        self.onCancel = onCancel

        // One panel per screen, each covering its own screen's whole frame —
        // so any on-screen window on any display can be highlighted and
        // clicked (S3), and a window spanning two displays shows its ring on
        // both.
        panels = screenFrames.map { AppPickerWindow(contentFrame: $0) }
        contentViews = panels.map { panel in
            let view = AppPickerContentView(controller: self)
            panel.contentView = view
            return view
        }
    }

    /// Shows every panel and starts the pointer poll. `hostFrame` is the
    /// screen the pointer is on — that panel takes key focus (so Esc works);
    /// the others are reachable by click, and their windows highlight via
    /// the poll.
    func show(hostFrame: CGRect) {
        for (index, panel) in panels.enumerated() {
            panel.setFrame(screenFrames[index], display: false)
            panel.orderFrontRegardless()
            if panel.frame == hostFrame {
                panel.makeKeyAndOrderFront(nil)
                panel.makeFirstResponder(contentViews[index])
            }
        }
        isShowing = true
        isClosed = false
        startPointerTimer()
        // The open-time resolution is its own act, not a poll tick: the
        // throttle's history belongs to the poll's ticks, so the first tick
        // after open re-enumerates even if the pointer has not moved (the
        // answer does not exist yet) — but the ring is honest from the
        // moment the panels appear.
        resolveHighlight(at: pollPointer())
    }

    /// The pointer in the window list's global top-left space, as the poll
    /// sees it. `NSEvent.mouseLocation` is AppKit global (bottom-left
    /// origin); one constant joins the two.
    private func pollPointer() -> CGPoint {
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: primaryScreenTop - location.y)
    }

    private func stopPointerTimer() {
        pointerTimer?.invalidate()
        pointerTimer = nil
    }

    private func startPointerTimer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self, self.isShowing, !self.isClosed else { return }
            self.pointerMoved(at: self.pollPointer())
        }
    }

    /// The highlight's one resolution act: re-enumerate the live list and
    /// repaint the views whose ring may have changed. A point over no
    /// eligible window clears the highlight (the resolution answers nil) —
    /// and a moved ring takes the unbuildable-ring refusal with it, since
    /// the pill only ever described the ring it sat on.
    private func resolveHighlight(at point: CGPoint) {
        let window = AppPickerResolution.windowAt(point, in: windows(), excluding: ownPID)
        if window?.windowID != highlighted?.windowID {
            highlighted = window
            refusalMessage = nil
            repaint()
        }
    }

    /// The highlight's repaint for a change: every panel's view re-resolves
    /// its ring and the hover riding it (S10), so a window's highlight — ring
    /// and hover alike — shows on every screen it touches.
    private func repaint() {
        for view in contentViews { view.refreshHighlight() }
    }

    /// The timer tick's own throttle (R3-005, the review's 60 Hz finding):
    /// the poll used to re-enumerate the live window list every tick for the
    /// whole time the picker was up. Now `pointerMoved` — the tick's one
    /// entry — first asks the pure `AppPickerPointerPoll` whether the answer
    /// it holds can have changed: a pointer settled where the last
    /// enumeration already answered (inside the ring it drew, or over
    /// nothing at all) re-enumerates none of the 60 Hz ticks; real movement
    /// past the highlight's own resolution, a pointer outside a stale ring,
    /// or the idle staleness tick does.
    func pointerMoved(at point: CGPoint) {
        guard isShowing, !isClosed else { return }
        let now = pollTickClock()
        let sinceLast = lastEnumeratedClock.map { now - $0 }
        guard AppPickerPointerPoll.shouldEnumerate(
            pointer: point,
            highlightedRect: highlighted?.bounds,
            lastEnumeratedPoint: lastEnumeratedPoint,
            secondsSinceLastEnumeration: sinceLast)
        else { return }
        lastEnumeratedPoint = point
        lastEnumeratedClock = now
        resolveHighlight(at: point)
    }

    /// The click path — and the test path. A point over an eligible window
    /// hands the built target to the capture seam WITHOUT closing first
    /// (B11/T12: the panels cost the capture nothing — they are Stare's own
    /// windows, excluded from the pixels by PID — and the close runs inside
    /// the seam, after the pixels and before any delivery); a point over
    /// nothing eligible (or
    /// an eligible window whose bounds no display holds) does NOTHING — no
    /// capture, no cancel, the picker stays up (S3).
    ///
    /// R3-004 (review-3ff0ece8607a6998): the second of those was two cases
    /// sharing one silence. A click over nothing eligible is honest — there
    /// was no ring, so nothing was promised. A click on a ring whose target
    /// cannot be built used to return exactly the same: the promise broke
    /// with nothing said. Now that ring is dropped and the refusal is said
    /// (`unbuildableTargetRefusal`, drawn by the panel's content view), the
    /// picker staying up exactly as the honest nothing-click does.
    func click(at point: CGPoint) {
        guard !isClosed else { return }
        let window = AppPickerResolution.windowAt(point, in: windows(), excluding: ownPID)
        guard let window else { return }
        guard let target = makeTarget(window) else {
            highlighted = nil
            refusalMessage = OverlayController.unbuildableTargetRefusal
            repaint()
            return
        }
        onSelect(target)
    }

    /// The `Esc` path — and the test path. A clean cancel: nothing captured,
    /// no clipboard touch, no history entry, no card; the picker is gone.
    func cancel() {
        guard !isClosed else { return }
        close()
        onCancel()
    }

    func close() {
        guard !isClosed else { return }
        isShowing = false
        isClosed = true
        highlighted = nil
        stopPointerTimer()
        for panel in panels { panel.orderOut(nil) }
    }
}

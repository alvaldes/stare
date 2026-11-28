import AppKit

import StareCore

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
/// NOTHING OF THE PICKER IS EVER CAPTURED: the click path closes ALL its
/// panels FIRST — so it is never in the captured pixels even if the
/// own-window exclusion (`ScreenContent.excludesOwnWindow`, which stays in
/// force for every capture) were out of the picture — and only then runs
/// `OverlayController.captureChosenWindow(_:)`, the one
/// deliver-through-the-tail seam for a chosen window.
final class AppPickerWindow: NSPanel {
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
        level = .screenSaver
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
/// clears (S3).
final class AppPickerContentView: NSView {
    let controller: AppPickerController

    init(controller: AppPickerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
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

        NSColor.black.withAlphaComponent(0.15).setFill()
        local.fill()
        NSColor.controlAccentColor.setStroke()
        let ring = NSBezierPath(rect: local.insetBy(dx: 1, dy: 1))
        ring.lineWidth = 2
        ring.stroke()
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
/// under the point, closes the picker when there IS one and hands the built
/// `WindowCaptureTarget` back, `cancel` closes and hands an empty result
/// back, and a click where nothing is eligible does NEITHER — the picker
/// stays up (S3's click that neither captures nor cancels).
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

    private(set) var isShowing = false
    private(set) var isClosed = false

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
        followPointer()
    }

    /// The pointer tick: re-resolve against the LIVE window list and
    /// repaint the views whose ring may have changed. A point over no
    /// eligible window clears the highlight (the resolution answers nil).
    private func followPointer() {
        let location = NSEvent.mouseLocation
        // NSEvent.mouseLocation is AppKit global (bottom-left origin); the
        // window list is top-left. One constant joins the two.
        pointerMoved(at: CGPoint(x: location.x, y: primaryScreenTop - location.y))
    }

    private func startPointerTimer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.followPointer()
        }
    }

    private func stopPointerTimer() {
        pointerTimer?.invalidate()
        pointerTimer = nil
    }

    /// The highlight's repaint for a change: every panel's view redraws, so
    /// a window's ring shows on every screen it touches.
    private func repaint() {
        for view in contentViews { view.needsDisplay = true }
    }

    /// The hover path — and the test path. Resolves `point` (already in the
    /// CG window-list's global space) against the live list.
    func pointerMoved(at point: CGPoint) {
        guard isShowing, !isClosed else { return }
        let window = AppPickerResolution.windowAt(point, in: windows(), excluding: ownPID)
        if window?.windowID != highlighted?.windowID {
            highlighted = window
            repaint()
        }
    }

    /// The click path — and the test path. A point over an eligible window
    /// closes the picker FIRST (it is never in the pixels) and hands the
    /// built target to the capture seam; a point over nothing eligible (or
    /// an eligible window whose bounds no display holds) does NOTHING — no
    /// capture, no cancel, the picker stays up (S3).
    func click(at point: CGPoint) {
        guard !isClosed else { return }
        let window = AppPickerResolution.windowAt(point, in: windows(), excluding: ownPID)
        guard let window, let target = makeTarget(window) else { return }
        close()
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

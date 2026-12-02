import AppKit

import StareCore

/// One attached display joined to the id the picker's borders answer to.
/// `PickerDisplay` is the pure StareCore value the S2 decisions test with; the
/// app side reads `NSScreen.screens` and carries the pair, so a chosen border
/// names the exact `CGDirectDisplayID` `OverlayController.captureFullDisplay`
/// captures.
struct AttachedDisplay: Equatable {
    let displayID: CGDirectDisplayID
    let display: PickerDisplay
}

/// T9/S9 (capture-hotkeys, log L20): the multi-display capture picker —
/// BORDERS, NOT THUMBNAILS. S9 superseded S2's thumbnail picker («no quiero
/// que sea seleccionado esos preview que salen sino que quiero que se muestre
/// un borde azul en las pantallas»): one borderless, NON-ACTIVATING panel per
/// attached display — the configuration Spotlight's HUD uses, which can
/// become key without activating Stare — covering that display's own frame
/// and drawing a blue border around it. The REAL screen showing through the
/// transparent panel is the chooser's map; there is no preview capture left
/// to go stale (the fresh-at-click-time capture rule is unchanged, L7).
/// Hovering a display adds the shared hover (「Click to capture」 — S9, the
/// same hover the app picker carries, S10) and a click on that display
/// delivers it; `Esc` cancels with nothing captured, nothing written, no
/// history entry and no card. The one-display path never reaches this picker
/// at all (S2: capture immediately, no UI at all).
///
/// THE DELIVERED IMAGE IS A FRESH FULL-RESOLUTION CAPTURE TAKEN AT CLICK
/// TIME (L7's decision, unchanged): the border is only the chooser's map.
/// On click the capture runs FIRST (B11/T12): the picker's panels are
/// Stare's own windows and the capture already excludes them by PID
/// (`ScreenContent.excludesOwnWindow`, which stays in force for every
/// capture), so the old close-FIRST rule — the belt over that exclusion —
/// made a click wait for both panels' synchronous
/// `orderOut` before a pixel was even asked for, and protected nothing
/// doing it. The close now belongs to the capture seam:
/// `OverlayController.captureFullDisplay(displayID:)`, the one capture
/// entry, runs it once the pixels exist and before the delivery, so the
/// panels are still gone when the card is shown — the user never sees a
/// picker over the card.
///
/// HOVER DECISION: `mouseMoved` is only delivered to the KEY window — the
/// app picker's own precedent — so the controller polls the pointer with a
/// timer while it is up (`NSEvent.mouseLocation`, permission-free) and moves
/// the hover across the panels. The poll is a 60 Hz containment check
/// against the panels' own frames: no window-list enumeration, nothing to
/// throttle (`AppPickerPointerPoll` is the app picker's concern — its
/// answer here is always "the panel under the pointer").
final class DisplayPickerWindow: NSPanel {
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
    /// nothing in history, the picker gone. `keyDown` routes it the same place
    /// every other route reaches — the controller's `cancel` — which is also
    /// the method the tests drive, because xctest cannot exercise a real
    /// window's responder chain (see the picker controller tests' note).
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            (contentView as? DisplayPickerBorderView)?.controller.cancel()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// One display's surface: the panel covers the display's own frame, and the
/// border view draws the blue border around THAT display (S9) over the real
/// screen showing through — an external display's border stays square; the
/// built-in panel's border follows that panel's rounded corners, from the
/// one `DisplayBorderShape` decision (S12, T10). A display the pointer is
/// over carries the light wash and the shared hover pill; a click anywhere
/// on it delivers that display.
final class DisplayPickerBorderView: NSView {
    let controller: DisplayPickerController
    let displayID: CGDirectDisplayID

    /// The shared hover (S9/S10), sitting inside the display's own frame
    /// while the pointer is over this border — one text, the same as the app
    /// picker's hover. Hidden whenever this display is not hovered.
    let hover = PickerHoverView()

    private var isHovering = false

    init(
        frame: NSRect, displayID: CGDirectDisplayID,
        controller: DisplayPickerController
    ) {
        self.displayID = displayID
        self.controller = controller
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        hover.isHidden = true
        addSubview(hover)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        // S9: every display shows its blue border, always; the light wash is
        // the hover's own addition, so the real screen behind stays readable.
        // S12 (T10): the border's shape is the ONE `DisplayBorderShape`
        // decision — square on an external display, the built-in panel's
        // rounded corners on the built-in one — and the hover's wash fills
        // exactly the same path it belongs to (S14's clip rule, carried by
        // the same one path).
        // The ring is inset by the stroke's own half-width on both passes, so
        // the full stroke stays inside the panel's glass instead of half of it
        // falling on the display's edge.
        let ring = DisplayBorderShape.borderPath(
            for: bounds.insetBy(dx: 4, dy: 4), displayID: displayID)
        if isHovering {
            NSColor.black.withAlphaComponent(0.15).setFill()
            ring.fill()
        }
        // L27: the accent alone reads thinner where it crosses a light
        // backdrop (the menu bar at the top of the built-in panel) than where
        // it crosses a dark one, even at an identical 2 pt. A dark bed under
        // the accent evens the two out: the line is the same weight against
        // anything beneath it.
        ring.lineWidth = 4
        NSColor.black.withAlphaComponent(0.45).setStroke()
        ring.stroke()
        ring.lineWidth = 2
        NSColor.controlAccentColor.setStroke()
        ring.stroke()
    }

    /// The hover's refresh — what the controller's poll asks of every border.
    /// The hovered display carries the shared pill, centred inside the
    /// display it describes (S11: the pill's anchor is the region's centre
    /// on both axes); the region is the same inset of the border's own
    /// rounded shape, so a built-in panel's pill clears the corners too.
    /// The others are bare borders.
    func refreshHover() {
        let hovering = controller.hoveredDisplayID == displayID
        guard hovering != isHovering else { return }
        isHovering = hovering
        if hovering {
            hover.isHidden = false
            hover.fit(inside: DisplayBorderShape.hoverRegion(in: bounds, displayID: displayID))
        } else {
            hover.isHidden = true
        }
        needsDisplay = true
    }

    /// S1 (v0.6): the first click on a border is a capture, exactly as the app
    /// picker's surface now is. The panel is a `.nonactivatingPanel` and only
    /// the pointer's display is made key at open time, so a click on any other
    /// border is that panel's first mouse, which AppKit consumes unless the
    /// view accepts it. One click, one capture, on every display.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The click path: one click on the border routes to the controller's
    /// choose path — the SAME method the tests drive — which hands the
    /// display id to the capture seam. The close is the capture seam's own
    /// step now (B11/T12, between the pixels and the delivery), not this
    /// click's: pixels first, the panels gone by the time anything is
    /// delivered.
    override func mouseDown(with event: NSEvent) {
        controller.choose(displayID: displayID)
    }

    /// The belt behind the poll: when the key panel does receive a
    /// `mouseMoved`, resolve the same way (the app picker's rule).
    override func mouseMoved(with event: NSEvent) {
        controller.pointerMoved(at: screenPoint(from: event))
    }

    private func screenPoint(from event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        let origin = window?.frame.origin ?? .zero
        return CGPoint(x: origin.x + local.x, y: origin.y + local.y)
    }
}

/// T9/S9 (see `DisplayPickerWindow` for the borders-not-thumbnails decision,
/// the hover and the closing rule). The controller owns one panel per
/// display; the OverlayController installs the two outcomes at open time, so
/// this class knows nothing about delivery: `choose` hands the display id to
/// the capture seam — which closes the picker itself, B11 (T12), between the
/// pixels and the delivery — and `cancel` closes and hands an empty result
/// back.
final class DisplayPickerController {
    private var panels: [CGDirectDisplayID: DisplayPickerWindow] = [:]
    private var borders: [CGDirectDisplayID: DisplayPickerBorderView] = [:]
    private var pointerTimer: Timer?

    var onSelect: (CGDirectDisplayID) -> Void
    var onCancel: () -> Void

    private(set) var isShowing = false
    private(set) var isClosed = false

    /// The displays' own frames, in the call site's order — the geometry S9's
    /// borders are drawn around (one frame per display, absolute), and the
    /// route tests' surface for "one border per display".
    private(set) var displayFrames: [CGRect]

    /// The display the pointer is over right now, or nil when it is over no
    /// display's border — the hovered display carries the shared hover
    /// (S9). Test surface: what the user sees hovered.
    private(set) var hoveredDisplayID: CGDirectDisplayID?

    init(
        cardFrames: [CGRect],
        displayIDs: [CGDirectDisplayID],
        onSelect: @escaping (CGDirectDisplayID) -> Void,
        onCancel: @escaping () -> Void
    ) {
        displayFrames = cardFrames
        self.onSelect = onSelect
        self.onCancel = onCancel
        // S9: no title and no thumbnail travel with a display any more — the
        // hover's one text is the shared "Click to capture" (S9/S10) and no
        // preview is ever shown. Opening the picker therefore costs no
        // capture: the only capture is the fresh one at click time.
        for (index, frame) in cardFrames.enumerated() where index < displayIDs.count {
            let displayID = displayIDs[index]
            let panel = DisplayPickerWindow(contentFrame: frame)
            panel.contentView = DisplayPickerBorderView(
                frame: NSRect(origin: .zero, size: frame.size),
                displayID: displayID,
                controller: self)
            panels[displayID] = panel
            borders[displayID] = panel.contentView as? DisplayPickerBorderView
        }
    }

    func show() {
        guard !isShowing else { return }
        for panel in panels.values { panel.orderFrontRegardless() }
        // The panel the pointer already rests on takes key focus, so Esc
        // works without a click first; the others are reachable by click,
        // and their hovers move via the poll.
        let mouse = NSEvent.mouseLocation
        let host = panels.first { $0.value.frame.contains(mouse) } ?? panels.first
        host?.value.makeKeyAndOrderFront(nil)
        if let host {
            host.value.makeFirstResponder(borders[host.key])
        }
        isShowing = true
        isClosed = false
        startPointerTimer()
        // The open-time resolution is its own act: the hover is where the
        // pointer already is from the moment the panels appear.
        pointerMoved(at: mouse)
    }

    /// The hover's one resolution act: which border's frame holds the
    /// pointer. The point arrives in AppKit's global space —
    /// `NSEvent.mouseLocation`'s own, the same space the display frames are
    /// absolute coordinates in — and the route tests drive it directly.
    /// A point over no display's border hovers nothing and every hover hides.
    func pointerMoved(at point: CGPoint) {
        guard isShowing, !isClosed else { return }
        let hovered = panels.first { $0.value.frame.contains(point) }?.key
        guard hovered != hoveredDisplayID else { return }
        hoveredDisplayID = hovered
        for border in borders.values { border.refreshHover() }
    }

    private func startPointerTimer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self, self.isShowing, !self.isClosed else { return }
            self.pointerMoved(at: NSEvent.mouseLocation)
        }
    }

    /// The click path — and the test path. Hands the display id to the
    /// capture seam WITHOUT closing first (B11/T12): the panels cost the
    /// capture nothing — they are Stare's own windows, excluded from the
    /// pixels by PID — and the close runs inside the capture seam, after
    /// the pixels and before any delivery. A second click can never add a
    /// capture: the whole run is synchronous on the main thread, and the
    /// seam's close marks the picker closed before the run loop ever gets
    /// the next event. The same rule holds when the capture is later
    /// refused by the "already showing" rule (R3-001): the click said what
    /// it wanted, the refusal is surfaced, and no picker is ever left
    /// floating over a live surface — the seam closed it and dropped its
    /// controller reference.
    func choose(displayID: CGDirectDisplayID) {
        guard !isClosed else { return }
        onSelect(displayID)
    }

    /// The `Esc` path — and the test path. A clean cancel: nothing captured,
    /// no clipboard touch, no history entry, no card; the picker is gone.
    func cancel() {
        guard !isClosed else { return }
        close()
        onCancel()
    }

    func close() {
        isShowing = false
        isClosed = true
        hoveredDisplayID = nil
        pointerTimer?.invalidate()
        pointerTimer = nil
        for panel in panels.values { panel.orderOut(nil) }
    }

    /// Test surface: the border a user would click through, keyed by the
    /// display id the border answers to.
    func border(for displayID: CGDirectDisplayID) -> DisplayPickerBorderView? {
        borders[displayID]
    }
}

import AppKit
import Combine
import StareCore
import SwiftUI

/// Palette content view. It no longer turns a drag on any non-control area into
/// a window drag: the bar moves by its `⠇⠇` gripper alone, so a stray press on
/// the pill can never walk the bar away from where the user put it.
final class ToolbarHostingView: NSHostingView<ToolbarView> {

    /// Set by `ToolbarPanel`. Called whenever the hosted SwiftUI content has
    /// reached a fitting size the window is not showing yet, while attached
    /// to a window, so the panel can take the content's new size.
    var onFittingSizeChange: (() -> Void)?

    // MARK: Toolbar cursor (T2/S3)

    /// Over any part of the bar that is not the gripper the cursor is the
    /// arrow: the whole content is one arrow cursor rect, and the gripper's
    /// own deeper rect (open hand, closed hand while dragging) wins over its
    /// slot. `.activeAlways` mirrors the overlay's tracking area: the bar
    /// floats above other apps, so its pointer must hold while Stare is not
    /// the active one, which cursor rectangles alone do not allow.
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Only the areas this class installs: the hosting view's SwiftUI
        // content keeps its own.
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    /// The gripper's own tracking area speaks for its rect, so the arrow here
    /// never fights the hand: when the pointer is inside the gripper's frame
    /// this handler stands down whatever order AppKit delivers in.
    override func cursorUpdate(with event: NSEvent) {
        if let gripper = gripperView, gripper.frameInWindow.contains(event.locationInWindow) { return }
        NSCursor.arrow.set()
    }

    /// The gripper subview, if present: the representable nests it below
    /// SwiftUI's intermediate views, so the lookup walks the tree — shallow,
    /// and only ever runs on a cursor boundary crossing.
    private var gripperView: ToolbarGripperView? {
        var stack: [NSView] = [self]
        while let view = stack.popLast() {
            if let gripper = view as? ToolbarGripperView { return gripper }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }


    private var lastReportedFittingSize: NSSize = .zero
    private var intrinsicSizeObservation: NSKeyValueObservation?

    /// Why these hooks and not re-fitting at each state change: every path
    /// that redraws the bar — an orientation flip, a tool-set change, page
    /// controls joining, extra actions appearing — ends here, so no change
    /// site can be missed; re-fitting in each site would have to track every
    /// `@Published` field and still miss the next one.
    /// The signal the `.intrinsicContentSize` sizing option rests on is the
    /// hosting view's own `intrinsicContentSize`: when the SwiftUI content's
    /// fitting size changes, `NSHostingView` publishes a new value, and
    /// `NSView.intrinsicContentSize` is KVO-observable, so observing it reads
    /// the change directly. `layout()` covers a size change that reaches a
    /// layout pass through any other route; both dedupe against the last
    /// reported size.
    private func observeIntrinsicSize() {
        intrinsicSizeObservation = observe(
            \.intrinsicContentSize,
            options: [.initial]
        ) { [weak self] _, _ in
            guard let self else { return }
            // NSView property observations deliver on the main thread.
            MainActor.assumeIsolated { self.reportFittingSizeIfChanged() }
        }
    }

    override func layout() {
        super.layout()
        reportFittingSizeIfChanged()
    }

    private func reportFittingSizeIfChanged() {
        guard let onFittingSizeChange, window != nil else { return }
        let fit = fittingSize
        guard fit != lastReportedFittingSize else { return }
        lastReportedFittingSize = fit
        onFittingSizeChange()
    }

    required init(rootView: ToolbarView) {
        super.init(rootView: rootView)
        observeIntrinsicSize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ToolbarHostingView is created in code only")
    }
}

/// Floating, draggable tool palette. Non-activating so that picking a tool
/// never steals focus from the app underneath.
final class ToolbarPanel: NSPanel {
    /// The keys the panel persists its anchor and screen under. Shared with
    /// `SelfTest`, which builds a live palette to pin the resize behaviour
    /// and therefore saves and restores anything this writes.
    static let anchorKey = "toolbarAnchor"
    static let screenKey = "toolbarScreen"

    /// Posted by `requestPositionReset` (T8/S6): the palette forgets where the
    /// user dragged it and opens where a fresh install opens it.
    static let resetPositionNotification = Notification.Name("stare.toolbar.resetPosition")

    /// Clears the saved palette anchor and screen, so the palette lands where
    /// a fresh install places it, and repositions a visible palette at once.
    static func requestPositionReset() {
        UserDefaults.standard.removeObject(forKey: anchorKey)
        UserDefaults.standard.removeObject(forKey: screenKey)
        NotificationCenter.default.post(name: resetPositionNotification, object: nil)
    }

    private let state: EditorState

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(
        state: EditorState,
        onUndo: @escaping () -> Void,
        onRedo: @escaping () -> Void,
        onClear: @escaping () -> Void,
        onDone: @escaping () -> Void,
        onPreviousPage: (() -> Void)? = nil,
        onNextPage: (() -> Void)? = nil,
        onDeletePage: (() -> Void)? = nil,
        onOverflowToggle: (() -> Void)? = nil
    ) {
        self.state = state
        overflowFrameBox = OverflowFrameBox()
        let frameBox = overflowFrameBox
        toolCellFrameBox = ToolCellFrameBox()
        let cellBox = toolCellFrameBox
        let hosting = ToolbarHostingView(
            rootView: ToolbarView(
                state: state,
                onUndo: onUndo,
                onRedo: onRedo,
                onClear: onClear,
                onDone: onDone,
                onPreviousPage: onPreviousPage,
                onNextPage: onNextPage,
                onDeletePage: onDeletePage,
                onOverflowToggle: onOverflowToggle,
                onOverflowFrame: { frame in frameBox.frame = frame },
                onToolCellFrame: { tool, frame in cellBox.frames[tool] = frame }
            )
        )
        hosting.sizingOptions = [.intrinsicContentSize]
        let size = hosting.fittingSize

        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Above the drawing layer: the palette must stay clickable while the
        // overlay covers the whole display.
        level = SurfaceLevel.palette
        // Associated with the Space where drawing started, instead of following
        // the user across Spaces.
        collectionBehavior = [
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true

        contentView = hosting
        setContentSize(size)

        // From here on the window follows the content: the hooks on the
        // hosting view fire whenever the bar's fitting size changes while it
        // is on screen.
        hosting.onFittingSizeChange = { [weak self] in
            self?.requestContentFit()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(persistAnchor),
            name: NSWindow.didMoveNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePositionReset),
            name: Self.resetPositionNotification,
            object: nil
        )
        // T9/S12: a Settings change to the orientation or the border re-docks
        // the bar at once. The saved drag anchor belonged to the previous
        // choice, so the same reset path the gripper's right-click uses
        // clears it and lands the bar on the new border's default spot.
        state.$toolbarOrientation
            .dropFirst()
            .sink { _ in
                Self.requestPositionReset()
                // Flipping the stacking direction also changes the panel's
                // size; re-dock once the window has taken the new size.
                DispatchQueue.main.async { Self.requestPositionReset() }
            }
            .store(in: &settingCancellables)
        state.$toolbarBorder
            .dropFirst()
            .sink { _ in Self.requestPositionReset() }
            .store(in: &settingCancellables)
        // toolbar-style-strip S1: the strip follows the armed tool, its
        // styles and the bar's axis. @Published fires before the value
        // lands, so the update reads it on the next turn.
        Publishers.Merge5(
            state.$captureSelection.map { _ in () },
            state.$toolbarOrientation.map { _ in () },
            state.$toolbarBorder.map { _ in () },
            state.$toolbarTools.map { _ in () },
            state.$revealedStyleTool.map { _ in () }
        )
        .dropFirst()
        .sink { [weak self] in DispatchQueue.main.async { self?.updateStyleStrip() } }
        .store(in: &settingCancellables)
    }

    // MARK: - The style strip (toolbar-style-strip S1)

    /// Where each tool cell sits, as SwiftUI reports it (window top-left).
    final class ToolCellFrameBox {
        var frames: [Tool: CGRect] = [:]
    }

    private let toolCellFrameBox: ToolCellFrameBox
    private(set) var styleStripPanel: ToolStylePanel?

    /// True while the bar's overflow panel is open: the two would open on
    /// the same side, so the strip steps aside until it closes (A2).
    var isStyleStripSuppressed = false {
        didSet { if oldValue != isStyleStripSuppressed { updateStyleStrip() } }
    }

    /// Shows the strip beside the bar while a click has it open
    /// (`visibleStyleStripTool`, L8), centred on that tool's cell (or on the
    /// `⁞` when the tool lives behind it), and hides it otherwise — also
    /// while the bar itself is off screen. It comes in and leaves animated.
    func updateStyleStrip() {
        guard isVisible, !isStyleStripSuppressed, let tool = state.visibleStyleStripTool,
              let screen = screen ?? NSScreen.main else {
            hideStyleStrip(animated: isVisible)
            return
        }
        let panel = styleStripPanel ?? ToolStylePanel(
            state: state, vertical: state.toolbarOrientation == .vertical)
        styleStripPanel = panel
        panel.setVertical(state.toolbarOrientation == .vertical)
        let anchorRect = styleAnchorScreenRect(for: tool)
        let anchor = anchorRect.map { CGPoint(x: $0.midX, y: $0.midY) }
        let target = panel.frame(
            beside: frame,
            border: state.toolbarBorder.docked(for: state.toolbarOrientation),
            screen: screen,
            anchor: anchor ?? CGPoint(x: frame.midX, y: frame.midY)
        )
        // Shown first, then made a child, so the entrance slide is the
        // panel's own and the child link only carries later bar drags.
        if panel.parent != nil { removeChildWindow(panel) }
        panel.present(at: target, barFrame: frame, reduceMotion: Self.reducesMotion)
        addChildWindow(panel, ordered: .above)
        startStyleHoverTracking()
    }

    private func hideStyleStrip(animated: Bool) {
        stopStyleHoverTracking()
        guard let panel = styleStripPanel else { return }
        if panel.parent != nil { removeChildWindow(panel) }
        panel.dismiss(barFrame: frame, reduceMotion: Self.reducesMotion, animated: animated, then: {})
    }

    /// The Reduce Motion setting: the strip still fades, but does not slide.
    private static var reducesMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// A frame in the window's top-left space (SwiftUI's `.global`), in
    /// screen coordinates.
    private func screenRect(ofWindowTopLeftFrame frame: CGRect) -> CGRect? {
        guard let hosting = contentView else { return nil }
        let bottomLeft = CGRect(
            x: frame.minX, y: hosting.bounds.height - frame.maxY,
            width: frame.width, height: frame.height)
        return convertToScreen(bottomLeft)
    }

    /// The cell the strip belongs to, on screen: the tool's own, or its
    /// guest cell beside the `⁞` when it lives behind it (L9); the `⁞` only
    /// until that cell has reported its frame.
    func styleAnchorScreenRect(for tool: Tool) -> CGRect? {
        if let cell = toolCellFrameBox.frames[tool] { return screenRect(ofWindowTopLeftFrame: cell) }
        return overflowFrameBox.frame.flatMap { screenRect(ofWindowTopLeftFrame: $0) }
    }

    // MARK: Hover over the cell and the strip (L8)

    // The bar and the strip are non-key panels over the overlay and the
    // board, where SwiftUI's `onHover` never reports: so the panel reads
    // the pointer itself while the strip is open, and tells the state when
    // it enters or leaves the cell and the strip.
    private var styleHoverTimer: Timer?
    private var pointerOnStyleAnchor = false
    private var pointerOnStyleStrip = false
    /// How often the pointer is read while the strip is open.
    static let styleHoverInterval: TimeInterval = 0.05

    private func startStyleHoverTracking() {
        guard styleHoverTimer == nil, let tool = state.revealedStyleTool else { return }
        // The first reading is the state's own starting point (a click puts
        // the pointer on the cell; a pick from the extras panel does not),
        // so only later changes are reported.
        (pointerOnStyleAnchor, pointerOnStyleStrip) = pointerPlaces(for: tool)
        let timer = Timer(timeInterval: Self.styleHoverInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readStyleHover() }
        }
        RunLoop.main.add(timer, forMode: .common)
        styleHoverTimer = timer
    }

    private func stopStyleHoverTracking() {
        styleHoverTimer?.invalidate()
        styleHoverTimer = nil
    }

    /// Where the pointer is, in screen coordinates; the tests hand in their own.
    var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }

    private func pointerPlaces(for tool: Tool) -> (anchor: Bool, strip: Bool) {
        let pointer = pointerLocation()
        let onAnchor = styleAnchorScreenRect(for: tool)?.insetBy(dx: -2, dy: -2).contains(pointer) ?? false
        let onStrip = styleStripPanel.map { $0.isVisible && $0.frame.insetBy(dx: -2, dy: -2).contains(pointer) }
            ?? false
        return (onAnchor, onStrip)
    }

    /// One reading: reports a change of place to the state.
    func readStyleHover() {
        guard let tool = state.revealedStyleTool else {
            stopStyleHoverTracking()
            return
        }
        let (onAnchor, onStrip) = pointerPlaces(for: tool)
        if onAnchor != pointerOnStyleAnchor {
            pointerOnStyleAnchor = onAnchor
            state.setStyleAnchorHovered(onAnchor, for: tool)
        }
        if onStrip != pointerOnStyleStrip {
            pointerOnStyleStrip = onStrip
            state.setStyleStripHovered(onStrip)
        }
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in self?.updateStyleStrip() }
    }

    override func orderFront(_ sender: Any?) {
        super.orderFront(sender)
        DispatchQueue.main.async { [weak self] in self?.updateStyleStrip() }
    }

    override func orderOut(_ sender: Any?) {
        hideStyleStrip(animated: false)
        super.orderOut(sender)
    }

    private var settingCancellables: Set<AnyCancellable> = []

    /// Where the more button sits, in the window's top-left space as SwiftUI
    /// reports it. Held in a box because the view is built before `super.init`
    /// runs, so nothing may touch `self` yet.
    final class OverflowFrameBox {
        var frame: CGRect?
    }

    private let overflowFrameBox: OverflowFrameBox

    /// The same frame in screen coordinates, or nil before the first layout
    /// pass. The extras panel centres on it, so the panel reads as opened by
    /// that button rather than by the bar's far end.
    func overflowButtonScreenCentre() -> CGPoint? {
        guard let frame = overflowFrameBox.frame,
              let hosting = contentView else { return nil }
        let topLeft = CGRect(
            x: frame.minX,
            y: hosting.bounds.height - frame.maxY,
            width: frame.width,
            height: frame.height
        )
        let inScreen = convertToScreen(topLeft)
        return CGPoint(x: inScreen.midX, y: inScreen.midY)
    }

    /// The same reported frame in standard window coordinates (origin
    /// bottom-left), or nil before the first layout pass. The overflow close
    /// rule reads it so a press over the more button is left to that button's
    /// own toggle instead of closing the panel the toggle is about to flip
    /// (S12/L31); the placement path reads the identical frame flipped to
    /// screen coordinates.
    func overflowButtonWindowFrame() -> CGRect? {
        guard let frame = overflowFrameBox.frame,
              let hosting = contentView else { return nil }
        return CGRect(
            x: frame.minX,
            y: hosting.bounds.height - frame.maxY,
            width: frame.width,
            height: frame.height
        )
    }

    /// Schedules a resize to the content's fitting size off the current
    /// update: the hooks fire while SwiftUI is still settling, and changing
    /// the window frame mid-pass would re-enter the layout it answers.
    private func requestContentFit() {
        // No `isVisible` guard: a bar whose orientation or tool set changed while
        // it was off screen still has to take the new shape, or it comes back up
        // with the old size and the new content clipped inside it — which is what
        // "switching to vertical kept the horizontal height" looked like.
        DispatchQueue.main.async { [weak self] in
            self?.refitToContentFittingSize()
        }
    }

    /// Resizes the window to the hosted content's fitting size while the bar
    /// is on screen (T8/S10, T9/S12 live): a Settings change to the
    /// orientation or the tool set changes the CONTENT, and the window must
    /// follow. One anchor path drives both placing and resizing — the same
    /// relative centre anchor that placed the bar (the persisted one if the
    /// user dragged it, the border's default otherwise) feeds
    /// `ToolbarGripperSpec.barRect`, so a dragged bar keeps its anchor
    /// through a resize and the rect's clamp alone re-docks a bar the resize
    /// would push off-screen. No second positioning model.
    private func refitToContentFittingSize() {
        guard let hosting = contentView as? ToolbarHostingView else { return }
        let newSize = hosting.fittingSize
        guard newSize != frame.size else { return }
        guard let screen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let border = state.toolbarBorder.docked(for: state.toolbarOrientation)
        let anchor = savedAnchor()
            ?? ToolbarGripperSpec.defaultAnchor(border: border, screenFrame: screen.frame)
        let rect = ToolbarGripperSpec.barRect(
            barSize: newSize,
            anchor: anchor,
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame
        )
        setFrame(rect, display: true)
        updateStyleStrip()
    }

    /// Re-anchors a visible palette at the fresh-install spot immediately, so the
    /// Settings action is seen and not just stored for next time.
    ///
    /// It places at the DEFAULT anchor for the current dock rather than asking
    /// `savedAnchor()` again: every programmatic move re-persists an anchor on
    /// `didMove`, so the reset that runs after a resize would otherwise re-anchor
    /// on the intermediate position it just made — which is how a column ended up
    /// parked in the middle of the screen after a placement change. The border is
    /// coerced to one the orientation can actually sit on for the same reason.
    /// The reset target (T6/S9): the screen the bar rests on — the display
    /// the mode's canvas covers, since the palette follows it and no stored
    /// placement choice exists to consult any more (the same answer the
    /// refit path takes when the panel has no window server screen yet): the
    /// pointer's display.
    @objc private func handlePositionReset() {
        guard isVisible else { return }
        let border = state.toolbarBorder.docked(for: state.toolbarOrientation)
        guard let target = screen ?? screenUnderPointer() else { return }
        let anchor = ToolbarGripperSpec.defaultAnchor(border: border, screenFrame: target.frame)
        let rect = ToolbarGripperSpec.barRect(
            barSize: frame.size,
            anchor: anchor,
            screenFrame: target.frame,
            visibleFrame: target.visibleFrame
        )
        setFrame(rect, display: true)
        UserDefaults.standard.removeObject(forKey: Self.anchorKey)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        styleStripPanel?.orderOut(nil)
    }

    /// Places the palette on `display` — the ONE display the mode's canvas
    /// covers (T6/S8/S9): the drawing display while drawing, the board's
    /// display while the board is open — so the "Palette opens" choice has
    /// no meaning and its row is retired. Moving it between displays keeps
    /// the offset, so it lands near the same place on whichever screen the
    /// work is on. Nil keeps the panel's own pointer fallback, and with
    /// nothing saved the bar rests at the default anchor of the chosen
    /// border (T9/S12) — the same centre-and-clamp math
    /// `ToolbarGripperSpec.barRect` pins for the tests.
    func positionNearDisplay(_ display: NSScreen?) {
        guard let target = display ?? screenUnderPointer() else { return }
        // The bar may have changed shape while the panel was off screen. Take
        // the content's own size first: positioning a stale one would clamp the
        // new content into the old frame.
        adoptContentFittingSize()

        let border = state.toolbarBorder.docked(for: state.toolbarOrientation)
        let anchor = savedAnchor()
            ?? ToolbarGripperSpec.defaultAnchor(border: border, screenFrame: target.frame)
        let rect = ToolbarGripperSpec.barRect(
            barSize: frame.size,
            anchor: anchor,
            screenFrame: target.frame,
            visibleFrame: target.visibleFrame
        )
        setFrameOrigin(rect.origin)
    }

    /// Takes the hosted content's current fitting size, if it differs from the
    /// window's. Split out because both the first placement and the resize path
    /// need it, and both must never trust `frame.size` to describe the content.
    private func adoptContentFittingSize() {
        guard let hosting = contentView as? ToolbarHostingView else { return }
        let fit = hosting.fittingSize
        guard fit.width > 0, fit.height > 0, fit != frame.size else { return }
        setFrame(CGRect(origin: frame.origin, size: fit), display: false)
    }

    private func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    /// Stored as a fraction of the screen frame so it survives resolution and
    /// display changes.
    @objc private func persistAnchor() {
        guard let screen = screen ?? NSScreen.main else { return }
        UserDefaults.standard.set(screen.localizedName, forKey: Self.screenKey)
        let anchor = CGPoint(
            x: (frame.midX - screen.frame.minX) / screen.frame.width,
            y: (frame.midY - screen.frame.minY) / screen.frame.height
        )
        UserDefaults.standard.set([anchor.x, anchor.y], forKey: Self.anchorKey)
    }

    private func savedAnchor() -> CGPoint? {
        guard let values = UserDefaults.standard.array(forKey: Self.anchorKey) as? [Double],
              values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }
}

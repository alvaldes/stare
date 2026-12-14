import AppKit
import Combine
import StareCore
import SwiftUI
import UniformTypeIdentifiers

/// The paste-style capture history panel (T2a/S2), re-shaped as the full-width
/// bottom sheet (B3/S1): a non-activating borderless panel above every other
/// Stare surface — the board, the toolbar and the capture cards included —
/// spanning the screen's visible frame width, anchored flush to its bottom
/// edge, at a fixed 0.42 height, showing the newest captures first in a grid,
/// one metadata line per capture, keyboard navigation (arrows move, Return
/// picks, Esc closes), click to pick, and a Clear button that empties the
/// store and deletes the stored captures.
final class CaptureHistoryPanel: NSPanel {
    /// Above the whiteboard (`.screenSaver`) and the capture cards
    /// (`.screenSaver + 2`): every Stare surface sits behind the history.
    static let panelLevel = SurfaceLevel.sheet

    /// The sheet's fixed height rule (B3/S1): 0.42 of the screen's VISIBLE
    /// height — inside `visibleFrame`, so the Dock and the notch stay clear.
    static let sheetHeightFraction: CGFloat = 0.42

    /// The shelf's floor (S1: "never less than one card row plus the header").
    /// One row is the thumbnail (aspect-fit inside its width, capped at 4:3's
    /// height for the reference row) + the caption line, the gap and the
    /// cell's own padding (t + 4 + 12 + 12 = t + 28); above it the header row
    /// and its top padding (22 + 16); under it the sheet's bottom padding
    /// (16). `t + 92`, where t is the thumbnail preference's width.
    static func minimumShelfHeight(thumbnailSize: Double) -> CGFloat {
        CGFloat(thumbnailSize) + 92
    }

    /// The floor at the shipped default preference (170 pt) — what a test or
    /// call without a preference pins against.
    static let defaultMinimumShelfHeight = minimumShelfHeight(thumbnailSize: HistoryPreference.defaultThumbnailSize)

    /// Degenerate pre-show size, replaced by `showPanel`'s anchored frame on
    /// every open. Kept for the no-screen fallback nothing else in AppKit can
    /// avoid (a borderless window needs SOME frame at init).
    static let fallbackContentSize = CGSize(width: 1200, height: 420)

    let model: CaptureHistoryPanelModel

    /// The delivery seam (T2a): what picking does with the capture's image.
    /// Defaults to the clipboard (PNG + TIFF); T2b can route a pick into the
    /// whiteboard without reworking the panel.
    var onPick: (CGImage) -> Void {
        get { model.onPick }
        set { model.onPick = newValue }
    }

    /// Runs when the panel hides (Esc, a pick, the toggle-off), so the owner
    /// can return key focus to the surface that was working before it.
    var onHidden: (() -> Void)?

    /// The pick's durable-identity seam (board persistence S5): what picking
    /// a stored capture carries BEYOND the image — the entry's file name in
    /// the persisted history, as `BoardImageSource.captureHistory`. The
    /// overlay wires it into its board route, so a capture picked onto a page
    /// keeps its identity and survives the quit (S1). nil (unwired, the
    /// plain single-image contract a pick has always kept) routes the pick
    /// through `onPick` instead; exactly one of the two runs per pick.
    var onPickWithSource: ((CGImage, BoardImageSource) -> Void)?

    // MARK: The context menu's seams (S2)

    /// The editor handoff (S2): what the menu's Edit does. The overlay wires
    /// `openCaptureEditor` — the ONE handoff the capture card and the session
    /// history share — so an edit from the persisted history opens the editor
    /// exactly like a card click. nil (a panel built without a wire) offers
    /// Edit disabled instead of an item that would silently do nothing.
    var onEdit: ((CGImage) -> Void)? {
        get { model.onEdit }
        set { model.onEdit = newValue }
    }

    /// The Finder reveal seam (S2): what Reveal in Finder does with the
    /// validated file URL. Default to `NSWorkspace`'s file viewer selecting;
    /// tests inject a witness.
    var onReveal: (URL) -> Void {
        get { model.onReveal }
        set { model.onReveal = newValue }
    }

    init(
        store: CaptureHistoryStore,
        thumbnailSize: @escaping () -> Double = { HistoryPreference.defaultThumbnailSize },
        pickTarget: @escaping () -> CaptureHistoryPickTarget = { .clipboard },
        dateStyle: @escaping () -> HistoryDateStyle = { .standard },
        setDateStyle: @escaping (HistoryDateStyle) -> Void = { _ in },
        dateStyleChanges: @escaping () -> AnyPublisher<HistoryDateStyle, Never>? = { nil },
        onPick: @escaping (CGImage) -> Void = CaptureHistoryPanel.copyToPasteboard,
        onPickWithSource: ((CGImage, BoardImageSource) -> Void)? = nil,
        onEdit: ((CGImage) -> Void)? = nil,
        onFloat: ((CGImage) -> Void)? = nil,
        onReveal: @escaping (URL) -> Void = CaptureHistoryPanel.revealInFinder,
        onSaveCopy: @escaping (CGImage) -> Void = CaptureHistoryPanelModel.saveACopyThroughPanel
    ) {
        model = CaptureHistoryPanelModel(
            store: store,
            thumbnailSize: thumbnailSize,
            pickTarget: pickTarget,
            dateStyle: dateStyle,
            setDateStyle: setDateStyle,
            dateStyleChanges: dateStyleChanges,
            onPick: onPick,
            onClose: {},
            onEdit: onEdit,
            onFloat: onFloat,
            onReveal: onReveal,
            onSaveCopy: onSaveCopy
        )
        super.init(
            contentRect: CGRect(origin: .zero, size: Self.fallbackContentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = Self.panelLevel
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        let hosting = CaptureHistoryPanelHostingView(rootView: CaptureHistoryPanelContent(model: model))
        hosting.sizingOptions = []
        // The sheet's content tracks the window's frame, so the slide never
        // lays content out at a stale size (B3: sizingOptions stay [], too —
        // SwiftUI must never resize the window mid-animation).
        hosting.autoresizingMask = [.width, .height]
        contentView = hosting
        self.hostingView = hosting
        setContentSize(Self.fallbackContentSize)

        // The model outlives nothing: closing routes back to the panel, so
        // picking (or Esc) hides the window it came from.
        model.onClose = { [weak self] in self?.hide() }
        model.onPickWithSource = onPickWithSource
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private var hostingView: CaptureHistoryPanelHostingView?

    /// Opens (or refreshes) the panel: newest first, selected on the newest,
    /// spanning the screen under the pointer's visible frame flush to its
    /// bottom (B3), and key so the keyboard works. The hosting view takes
    /// first responder, or every key event in the window's real dispatch path
    /// dies: `NSHostingView` declines first responder by default, and with
    /// nobody responder the arrows, Return and Esc reach nothing.
    ///
    /// The slide (B3, net-new): the sheet rises from just below the bottom
    /// edge with a short ease-out, and only at the END of the open does it
    /// become key and take first responder — a window that went key mid-slide
    /// would eat keys while its frame was still moving. The sheet re-derives
    /// its target from `screenUnderPointer()` on EVERY open, so a display
    /// added or a setting changed since the last open is honoured.
    func showPanel() {
        model.refresh()
        let target = Self.frame(on: screenUnderPointer())
        setContentSize(target.size)
        guard Self.animates else {
            // The synchronous path — the plain order the tests drive: place,
            // front, key, first responder, monitors. Same as the pre-B3 open
            // apart from the anchored frame.
            setFrame(target, display: true)
            orderFrontRegardless()
            makeKey()
            if let hostingView {
                makeFirstResponder(hostingView)
            }
            installKeyMonitor()
            installOutsideClickMonitors()
            model.beginObservingDateStyle()
            Diag.log(
                "history shown entries=\(model.entries.count) selected=\(model.selectedIndex.map(String.init) ?? "nil") key=\(isKeyWindow)" +
                    " frame=\(target)"
            )
            return
        }
        isSlideOpening = true
        setFrame(Self.offscreenFrame(from: target), display: false)
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.openDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            self.setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.isSlideOpening else { return }
            isSlideOpening = false
            guard isVisible else { return } // closed mid-slide: hide() owns the close
            setFrame(target, display: false)
            makeKey()
            if let hostingView {
                makeFirstResponder(hostingView)
            }
            installKeyMonitor()
            installOutsideClickMonitors()
            model.beginObservingDateStyle()
            Diag.log(
                "history shown entries=\(model.entries.count) selected=\(model.selectedIndex.map(String.init) ?? "nil") key=\(isKeyWindow)" +
                    " frame=\(target)"
            )
        })
    }

    // MARK: The slide (B3)

    /// Slide only in the real app: `NSAnimationContext`'s completion runs on
    /// the main run loop, which the test harness (`swift test`, `--selftest`)
    /// never spins — an un-spun loop would leave the open not-yet-key and the
    /// close not-yet-hidden at assertion time. `isRunning` is true only under
    /// `app.run()` (main.swift), so headless runs take the synchronous path
    /// above and every pinned behaviour is frame- and hook-exact as before.
    static var animates: Bool { NSApp?.isRunning ?? false }

    /// The slide's entrance: a short ease-out rise off the bottom edge.
    static var openDuration: TimeInterval { 0.22 }

    /// The slide's exit: a short ease-in sink, matched half-feel shorter, a
    /// faster get-out-of-the-way than the entrance.
    static var closeDuration: TimeInterval { 0.18 }

    /// The frame a slide starts from (or exits through): the anchored frame's
    /// size, just below its bottom edge. Below the screen's visible bottom —
    /// that is the point: the shelf appears to rise off the screen itself.
    private static func offscreenFrame(from anchored: CGRect) -> CGRect {
        CGRect(origin: CGPoint(x: anchored.minX, y: anchored.minY - anchored.height), size: anchored.size)
    }

    /// True while the entrance slide is in flight: `hide()` called then takes
    /// the synchronous path (monitors off, order out, hook once) instead of
    /// fighting the open's frames.
    private var isSlideOpening = false

    /// True while the exit slide is in flight: a second `hide()` is a no-op,
    /// so `onHidden` still fires exactly once per close.
    private var isSlideClosing = false

    /// A screen-configuration or Space change while the sheet is visible
    /// re-derives the anchored frame on the screen under the pointer (the
    /// controller's `screenParametersChanged`/`activeSpaceChanged` observers
    /// call this; B3/S1). The slide is an ENTRANCE gesture: the re-place is
    /// never animated.
    func repositionIfVisible() {
        guard isVisible, !isSlideClosing else { return }
        let anchored = Self.frame(on: screenUnderPointer())
        if isPeekingForDrag {
            frameBeforePeek = anchored
            setFrame(Self.peekFrame(from: anchored), display: true)
            return
        }
        setFrame(anchored, display: true)
    }

    // MARK: The drag peek

    /// How much of the sheet stays on screen while a row's drag is out of it:
    /// a strip that reads as "still here, only stepped aside", not closed.
    static let peekVisibleHeight: CGFloat = 28

    /// The peek's sink: quick, so the drop target behind is free before the
    /// pointer gets there.
    static var peekDuration: TimeInterval { 0.2 }

    /// The peek's rise back once the drop is done: the entrance's own feel.
    static var unpeekDuration: TimeInterval { openDuration }

    /// The frame the sheet sinks to while a drag is out of it: same size,
    /// lowered so only `peekVisibleHeight` stays above its anchored bottom.
    static func peekFrame(from anchored: CGRect) -> CGRect {
        CGRect(
            origin: CGPoint(x: anchored.minX, y: anchored.minY - anchored.height + peekVisibleHeight),
            size: anchored.size
        )
    }

    /// True from the moment a row's drag leaves the sheet until that drag ends.
    private(set) var isPeekingForDrag = false

    /// The frame the sheet had before it peeked: the one it rises back to.
    private var frameBeforePeek: CGRect?

    /// A row's drag has left the sheet: step mostly out of the way so the
    /// drop can land on whatever sits behind it (another app, the desktop).
    /// The sheet stays open — its monitors and its selection are untouched.
    func beginDragPeek() {
        guard isVisible, !isPeekingForDrag, !isSlideClosing else { return }
        isPeekingForDrag = true
        let anchored = frame
        frameBeforePeek = anchored
        Diag.log("history peeks for a drag")
        moveForPeek(to: Self.peekFrame(from: anchored), duration: Self.peekDuration, timing: .easeIn)
    }

    /// The drag ended (dropped or cancelled): rise back to where the sheet was.
    /// A sheet that closed meanwhile stays closed.
    func endDragPeek() {
        guard isPeekingForDrag else { return }
        isPeekingForDrag = false
        let restore = frameBeforePeek
        frameBeforePeek = nil
        guard isVisible, !isSlideClosing, let restore else { return }
        Diag.log("history rises back after the drag")
        moveForPeek(to: restore, duration: Self.unpeekDuration, timing: .easeOut)
    }

    private func moveForPeek(to target: CGRect, duration: TimeInterval, timing: CAMediaTimingFunctionName) {
        guard Self.animates else {
            setFrame(target, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: timing)
            context.allowsImplicitAnimation = true
            self.animator().setFrame(target, display: true)
        }
    }

    func hide() {
        hide(suppressingAnimation: false)
    }

    /// Closes the panel. `suppressingAnimation` (R6b) skips the exit slide and
    /// takes the synchronous path: a capture press asks for the pixels within
    /// the same turn, so a shot fired while the sheet was up cannot wait out
    /// a 0.18 s slide (and must not shoot the sheet still sliding out of the
    /// screen). Only the slide is put off — the monitors leave, the date-style
    /// observing stops, the window orders out and `onHidden` runs exactly as
    /// every close runs them. `suppressingAnimation` is the capture's
    /// condition, not the user's: the Esc, the pick and the toggle-off close
    /// slide as they always did.
    func hide(suppressingAnimation: Bool) {
        isPeekingForDrag = false
        frameBeforePeek = nil
        removeKeyMonitor()
        removeOutsideClickMonitors()
        model.endObservingDateStyle()
        // A hide during the exit slide is not another close: the hook has
        // still not run, and a second run would double it (B3: exactly once).
        guard !isSlideClosing else { return }
        if isVisible, !suppressingAnimation, Self.animates, !isSlideOpening {
            isSlideClosing = true
            let exit = Self.offscreenFrame(from: frame)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Self.closeDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                context.allowsImplicitAnimation = true
                self.setFrame(exit, display: true)
            }, completionHandler: { [weak self] in
                guard let self else { return }
                isSlideClosing = false
                orderOut(nil)
                onHidden?()
            })
            return
        }
        orderOut(nil)
        onHidden?()
    }

    // MARK: Clicking outside (B2)

    /// The monitors that close the panel on the first click anywhere else —
    /// Maccy's behaviour, which is what a paste-style palette teaches a user to
    /// expect: the panel does not need Esc or a second shortcut to get out of
    /// the way. (B3 re-derivation: with the sheet spanning the bottom strip,
    /// "else" is anything outside that strip — a click anywhere in it keeps
    /// the sheet open.)
    ///
    /// Two monitors because one cannot see both worlds: a LOCAL one for clicks
    /// inside Stare (another of our windows, or the board) and a GLOBAL one for
    /// clicks in every other app. Mouse events need no accessibility grant;
    /// the keyboard monitor is the one that would.
    private var outsideClickMonitor: Any?
    private var globalOutsideClickMonitor: Any?

    /// Whether a click closes the panel: anything that is not the panel itself
    /// and not inside its frame. Kept as a value rule so the decision is
    /// testable without windows, monitors or a screen.
    nonisolated static func hides(forClickOnPanelWindow windowIsPanel: Bool, insidePanelFrame: Bool) -> Bool {
        !(windowIsPanel || insidePanelFrame)
    }

    private func installOutsideClickMonitors() {
        removeOutsideClickMonitors()
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            self?.handleClickOutside(event)
            return event
        }
        globalOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleClickOutside(nil)
            }
        }
    }

    private func removeOutsideClickMonitors() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let globalOutsideClickMonitor { NSEvent.removeMonitor(globalOutsideClickMonitor) }
        outsideClickMonitor = nil
        globalOutsideClickMonitor = nil
    }

    /// A click on the panel belongs to the panel; one inside its frame is a
    /// near miss the user still reads as the panel's — and since B3 that frame
    /// is the full-width bottom strip, so the clause reads: a click anywhere
    /// in the bottom strip keeps the sheet open. Everything else closes it,
    /// and the click itself goes on to whatever it landed on.
    private func handleClickOutside(_ event: NSEvent?) {
        guard isVisible else { return }
        let hides = Self.hides(
            forClickOnPanelWindow: event?.window === self,
            insidePanelFrame: frame.contains(NSEvent.mouseLocation)
        )
        guard hides else { return }
        Diag.log("history closed by an outside click")
        hide()
    }

    // MARK: Keyboard monitoring

    /// A local monitor as well as the responder chain: SwiftUI can move the
    /// window's first responder after the panel is key, and a key that lands
    /// nowhere is exactly the bug the owner hit twice. The monitor sees the
    /// event before the window does, so the mapping below runs once, never
    /// twice.
    private var keyMonitor: Any?

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// The one key mapping: Esc closes, the arrows walk the grid (↓/→ toward the
    /// older captures, because the grid reads newest first), Return picks.
    /// Anything with Command or Control is somebody else's and passes through.
    /// Returns whether the event was consumed.
    /// The B10 probe, off unless asked for: `STARE_HISTORY_KEY_PROBE=1` in the
    /// environment makes every key the panel receives log the code, the entry
    /// count and the selection before and after. A probe that ran always would
    /// grow the log on every arrow press for the rest of the app's life.
    static let keyProbeEnabled = ProcessInfo.processInfo.environment["STARE_HISTORY_KEY_PROBE"] == "1"

    func handleKey(_ event: NSEvent) -> Bool {
        // Command and Control belong to the app's menus and its own shortcuts.
        guard event.modifierFlags.intersection([.command, .control]).isEmpty else { return false }
        let probeIndex = model.selectedIndex.map(String.init) ?? "nil"
        if Self.keyProbeEnabled {
            Diag.log("history key keyCode=\(event.keyCode) entries=\(model.entries.count) before=\(probeIndex)")
        }
        defer {
            if Self.keyProbeEnabled {
                Diag.log("history key keyCode=\(event.keyCode) after=\(model.selectedIndex.map(String.init) ?? "nil")")
            }
        }
        switch event.keyCode {
        case 53: // Esc
            // S7: with something armed, Esc backs out of the confirmation
            // first; only a second Esc closes the sheet.
            if model.disarmConfirmation() { return true }
            hide()
            return true
        case 123: // ←: one entry newer
            model.moveSelection(-1)
            return true
        case 124: // →: one entry older
            model.moveSelection(1)
            return true
        case 126: // ↑: one ROW newer — the cell directly above, as the grid draws it
            model.moveSelection(rows: -1)
            return true
        case 125: // ↓: one ROW older — the cell directly below, as the grid draws it
            model.moveSelection(rows: 1)
            return true
        case 36, 76: // Return, keypad Enter
            model.pickSelected()
            return true
        default:
            return false
        }
    }

    /// The anchored bottom-sheet frame inside `screen`'s visible frame (B3):
    /// full visible width, flush to the visible bottom, at the fixed height
    /// rule — never below one card row plus the header, never over the screen.
    /// Kept screen-free below so the rule is value-testable without displays.
    static func frame(on screen: NSScreen?) -> CGRect {
        guard let screen else {
            return CGRect(origin: .zero, size: fallbackContentSize)
        }
        return sheetFrame(inVisibleFrame: screen.visibleFrame)
    }

    /// The height rule, value side: `0.42 × visible.height`, floored at one
    /// card row plus the header, clamped to the visible height it lives in.
    static func sheetFrame(inVisibleFrame visible: CGRect, minimumHeight: CGFloat = defaultMinimumShelfHeight) -> CGRect {
        let height = min(max(visible.height * sheetHeightFraction, minimumHeight), visible.height)
        return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: height)
    }

    private func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    /// Today's delivery, the same shape the overlay's capture tail writes:
    /// both PNG and TIFF, because some apps take PNG and others only TIFF.
    static func copyToPasteboard(_ image: CGImage) {
        let representation = NSBitmapImageRep(cgImage: image)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        if let png = representation.representation(using: .png, properties: [:]) {
            pasteboard.setData(png, forType: .png)
        }
        if let tiff = representation.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }

    /// The context menu's Copy File Path (S2): the validated file URL as the
    /// pasteboard's file URL and its path as the string — the two shapes
    /// Finder and the plain text field each read natively.
    static func copyFilePath(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.fileURL, .string], owner: nil)
        pasteboard.writeObjects([url as NSURL])
        pasteboard.setString(url.path, forType: .string)
    }

    /// The context menu's Reveal in Finder (S2) default: select the validated
    /// file in the workspace's file viewer.
    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// The keyboard: arrows move the selection, Return picks it, Esc closes.
final class CaptureHistoryPanelHostingView: NSHostingView<CaptureHistoryPanelContent> {
    /// The panel is key, so the view must actually take focus: accept first
    /// responder explicitly, or the key events never reach `keyDown`.
    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard window?.isVisible == true else {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 53, 123, 124, 125, 126, 36, 76:
            // Install the panel as the router instead of duplicating the
            // mapping: the monitor normally consumes these first.
            if let panel = window as? CaptureHistoryPanel {
                _ = panel.handleKey(event)
                return
            }
            super.keyDown(with: event)
        default:
            super.keyDown(with: event)
        }
    }

    private var model: CaptureHistoryPanelModel {
        rootView.model
    }
}

/// The panel's model: the entries newest first, the selection, and the
/// keyboard routing, all observable so the SwiftUI content re-renders.
@MainActor
final class CaptureHistoryPanelModel: ObservableObject {
    @Published private(set) var entries: [PersistedCaptureEntry] = []
    @Published private(set) var selectedIndex: Int?

    /// True when there is nothing to show: the content renders its empty
    /// state instead of the grid.
    var isEmpty: Bool { entries.isEmpty }

    var selectedEntry: PersistedCaptureEntry? {
        selectedIndex.flatMap { entries.indices.contains($0) ? entries[$0] : nil }
    }

    private let store: CaptureHistoryStore

    /// The delivery seam (T2a): what picking hands the capture's image to.
    /// The panel's default is the clipboard; the owner can inject a whiteboard
    /// route (T2b) without reworking the panel.
    var onPick: (CGImage) -> Void

    /// The pick's durable-identity seam (board persistence S5): what picking
    /// hands the capture's identity to — the entry's file name in the
    /// persisted history, as `BoardImageSource.captureHistory`, next to the
    /// image. The overlay wires both; exactly one runs per pick — this one
    /// when set, `onPick` otherwise (the plain single-image contract).
    /// Optional, because the model must keep its unwired single-image
    /// behaviour for whoever wires only `onPick`.
    var onPickWithSource: ((CGImage, BoardImageSource) -> Void)?
    var onClose: () -> Void
    /// The context menu's seams (S2) — see the panel's own doc comments.
    var onEdit: ((CGImage) -> Void)?
    /// B1/S3: the history's door to the floating image. The owner's words: the
    /// float pin image "also needs to be able to access from the history
    /// context menu" — nil until the overlay wires it, so a panel built without
    /// it offers no door that would do nothing.
    var onFloat: ((CGImage) -> Void)?
    var onReveal: (URL) -> Void
    var onSaveCopy: (CGImage) -> Void

    /// The grid cell width in points (B1). Read from the preferences on every
    /// `refresh()`, so a change made in Settings reaches the next open: the
    /// panel is a session-long window and its content must not pin a value
    /// chosen before the user touched the slider.
    @Published private(set) var thumbnailSize: Double
    private let thumbnailSizeProvider: () -> Double

    /// Where a click goes right now (S1, S7): the footer names it. Read through
    /// the owner's closure because only the overlay knows whether the board is
    /// the pick's destination.
    private let pickTargetProvider: () -> CaptureHistoryPickTarget

    /// S1/S7: what the footer says the click and the Return key do.
    var pickTarget: CaptureHistoryPickTarget { pickTargetProvider() }

    /// S3/S10: the ONE persisted date style the panel shows and edits. Read
    /// from the preferences on every open and on every re-read, written back
    /// through `dateStyleWriter`, and followed while the sheet stands open —
    /// the panel keeps no state of its own for it, so the switch in Settings
    /// and the switch in the header cannot drift apart.
    @Published private(set) var dateStyle: HistoryDateStyle
    private let dateStyleProvider: () -> HistoryDateStyle
    private let dateStyleWriter: (HistoryDateStyle) -> Void
    private let dateStyleChanges: () -> AnyPublisher<HistoryDateStyle, Never>?
    private var dateStyleSubscription: AnyCancellable?

    /// S3: the sections the grid draws for the current style.
    func sections(now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> [CaptureHistorySection] {
        CaptureHistoryGrouping.sections(for: entries, style: dateStyle, now: now, calendar: calendar, locale: locale)
    }

    /// S10: writing the switch writes the preference. The panel's own state
    /// follows it, so the binding is the same value the Settings row edits.
    func setDateStyle(_ style: HistoryDateStyle) {
        guard style != dateStyle else { return }
        dateStyle = style
        dateStyleWriter(style)
        Diag.log("history date style=\(style.rawValue)")
    }

    /// S10: the other direction — Settings changes the value while the sheet
    /// stands open, and the panel follows without being reopened. Subscribed on
    /// open and dropped on close, so a hidden panel hears nothing.
    func beginObservingDateStyle() {
        guard dateStyleSubscription == nil, let changes = dateStyleChanges() else { return }
        dateStyleSubscription = changes.sink { [weak self] style in
            guard let self, style != dateStyle else { return }
            dateStyle = style
            Diag.log("history date style observed=\(style.rawValue)")
        }
    }

    func endObservingDateStyle() {
        dateStyleSubscription = nil
    }

    init(
        store: CaptureHistoryStore,
        thumbnailSize: @escaping () -> Double = { HistoryPreference.defaultThumbnailSize },
        pickTarget: @escaping () -> CaptureHistoryPickTarget = { .clipboard },
        dateStyle: @escaping () -> HistoryDateStyle = { .standard },
        setDateStyle: @escaping (HistoryDateStyle) -> Void = { _ in },
        dateStyleChanges: @escaping () -> AnyPublisher<HistoryDateStyle, Never>? = { nil },
        onPick: @escaping (CGImage) -> Void,
        onClose: @escaping () -> Void,
        onEdit: ((CGImage) -> Void)? = nil,
        onFloat: ((CGImage) -> Void)? = nil,
        onReveal: @escaping (URL) -> Void = CaptureHistoryPanel.revealInFinder,
        onSaveCopy: @escaping (CGImage) -> Void = CaptureHistoryPanelModel.saveACopyThroughPanel
    ) {
        self.store = store
        self.thumbnailSizeProvider = thumbnailSize
        self.thumbnailSize = thumbnailSize()
        self.pickTargetProvider = pickTarget
        self.dateStyleProvider = dateStyle
        self.dateStyle = dateStyle()
        self.dateStyleWriter = setDateStyle
        self.dateStyleChanges = dateStyleChanges
        self.onPick = onPick
        self.onClose = onClose
        self.onEdit = onEdit
        self.onFloat = onFloat
        self.onReveal = onReveal
        self.onSaveCopy = onSaveCopy
    }

    /// Reloads from the store and starts selected on the newest capture.
    /// The re-read bumps `revision` (see it below) so the sheet re-reads
    /// visible content, not stale cells, and a caller may refresh it
    /// mid-session — the overlay's rewrite seam runs exactly this call the
    /// moment an in-place save lands (editor-save-in-place, the open-sheet
    /// rule).
    func refresh() {
        thumbnailSize = thumbnailSizeProvider()
        dateStyle = dateStyleProvider()
        entries = store.entries
        selectedIndex = entries.isEmpty ? nil : 0
        armedForDelete = nil
        armedForClear = false
        revision &+= 1
        Diag.log("history refresh entries=\(entries.count) selected=\(selectedIndex.map(String.init) ?? "nil" ) revision=\(revision)")
    }

    /// The re-read's stamp (editor-save-in-place, the open-sheet rule):
    /// an in-place save keeps the entry's id and — without a crop — every
    /// field, so an equal cell input would be a skipped SwiftUI re-render
    /// with the OLD pixels still on screen (the owner's report one, the
    /// preview half). The grid's content keys its identity on this revision
    /// (the single identity change at the grid, the placement the Settings
    /// history pane's Clear re-read already uses for its own post-mutation
    /// re-read), so every re-read rebuilds the cells and the thumbnails
    /// re-read the store.
    @Published private(set) var revision = 0

    /// Selects `index` outright; an out-of-bounds index is ignored. A walk
    /// away from a cell also disarms its pending Delete confirmation: the
    /// confirming click has to be an immediate one on the same cell.
    func select(at index: Int) {
        guard entries.indices.contains(index) else { return }
        armedForDelete = nil
        armedForClear = false
        selectedIndex = index
    }

    /// Arrow navigation: moves the selection by `delta`, clamped so it never
    /// leaves the entries.
    /// How many cells the grid shows per row, reported by the view. The vertical
    /// arrows move by a row — in a three-column grid the second element under the
    /// first is the FOURTH, not the second — so the model has to know the width
    /// the grid actually got.
    private(set) var columnCount = 1

    /// Recomputes the row width from the grid's measured width and the same
    /// adaptive minimum the `GridItem` uses.
    func updateColumnCount(forGridWidth width: CGFloat) {
        let minimum = CGFloat(thumbnailSize)
        let spacing: CGFloat = 10
        guard width > 0 else { return }
        let columns = max(1, Int((width + spacing) / (minimum + spacing)))
        guard columns != columnCount else { return }
        columnCount = columns
        Diag.log("history grid columns=\(columns) width=\(Int(width))")
    }

    /// "3 / 12" — the selection's place in the history, or nil when nothing is
    /// selected. The header shows it so the focus is legible, not only outlined.
    var selectionPosition: String? {
        guard let index = selectedIndex, !entries.isEmpty else { return nil }
        return "\(index + 1) / \(entries.count)"
    }

    func moveSelection(_ delta: Int) {
        guard let current = selectedIndex else {
            Diag.log("history move ignored: nothing selected")
            return
        }
        let next = min(max(current + delta, 0), entries.count - 1)
        // Walking the grid disarms a pending Delete confirmation: the
        // confirming click has to be an immediate one on the same cell. The
        // header's armed Clear goes with it (S5: an arrow disarms).
        armedForDelete = nil
        armedForClear = false
        selectedIndex = next
        Diag.log("history move delta=\(delta) from=\(current) to=\(next) entries=\(entries.count)")
    }

    /// ↑/↓: the selection one row up or down in the grid as it is drawn.
    /// Grouped by day every section starts a new row, so the row is found
    /// through the sections; the ungrouped grid is one section, where this is
    /// exactly `moveSelection(±columnCount)`.
    func moveSelection(rows: Int) {
        guard let current = selectedIndex else {
            Diag.log("history move ignored: nothing selected")
            return
        }
        let target = CaptureHistoryGridNavigation.index(
            from: current,
            movingRows: rows,
            sectionSizes: sections().map(\.items.count),
            columns: columnCount)
        moveSelection(target - current)
    }

    /// Picks `index`: the capture's image goes through the identity seam
    /// when one is wired (S5 — the entry's file name rides the pick, so a
    /// capture picked onto the board survives the quit), through the plain
    /// `onPick` otherwise, exactly one of the two — and the panel closes. An
    /// entry without a loadable image is skipped.
    func pick(at index: Int) {
        guard entries.indices.contains(index),
              let image = store.image(for: entries[index])
        else { return }
        // S5: a pick is a walk away from whatever was armed.
        armedForDelete = nil
        armedForClear = false
        if let onPickWithSource, !entries[index].fileName.isEmpty {
            onPickWithSource(image, .captureHistory(fileName: entries[index].fileName))
        } else {
            onPick(image)
        }
        onClose()
    }

    /// Return: picks whatever the arrows selected.
    func pickSelected() {
        guard let index = selectedIndex else { return }
        pick(at: index)
    }

    /// The Clear button (S2a): empties the store — deleting the stored
    /// captures — and the model with it.
    ///
    /// S5 gives it the two steps the Delete already had, because this is the
    /// ONE control on the sheet that removes everything at once, files
    /// included: the first click ARMS — the button turns red and names how
    /// many captures it would remove — and the second empties the store. One
    /// click cannot lose the history by accident. Returns whether the store
    /// was emptied (true) or the click only armed it (false).
    @discardableResult
    func armOrConfirmClear() -> Bool {
        guard !store.entries.isEmpty else { return false }
        guard armedForClear else {
            armedForDelete = nil
            // Arming is the moment the count has to be true. A capture can
            // arrive while the sheet stands open — a global hotkey does not
            // wait for the panel — so the list is reconciled with the store
            // BEFORE the button names what it would remove: a click that
            // deletes more than the label said is the same accident as a
            // click that deletes without asking.
            syncEntriesWithStore()
            armedForClear = true
            Diag.log("history clear armed entries=\(entries.count)")
            return false
        }
        armedForClear = false
        store.clear()
        refresh()
        Diag.log("history cleared")
        return true
    }

    /// Re-reads the list from the store without the re-read's disarm (S5):
    /// `refresh()` drops an armed confirmation, and arming runs this instead.
    /// The revision still bumps, so the grid rebuilds and the grid, the label
    /// and the store all name the same set of captures.
    private func syncEntriesWithStore() {
        let stored = store.entries
        guard stored != entries else { return }
        entries = stored
        selectedIndex = entries.isEmpty ? nil : 0
        revision &+= 1
        Diag.log("history reconciled entries=\(entries.count)")
    }

    /// S5: the header's label — what the click would do, with the count an
    /// armed Clear is about to lose. Read from the store, because that is what
    /// the confirming click empties. The singular reads "1 capture" (the
    /// plural of one is not a plural).
    var clearButtonTitle: String {
        HistoryClearConfirmation.title(armed: armedForClear, count: store.entries.count)
    }

    /// Whether anything on the sheet is waiting for its confirming click (S5,
    /// S7): the cell's Delete or the header's Clear.
    var hasArmedConfirmation: Bool { armedForDelete != nil || armedForClear }

    /// Esc's first job (S7): drop the armed confirmation instead of closing
    /// the sheet — a user who armed a destructive click has to be able to
    /// back out of it without losing the panel. Returns whether something was
    /// armed and is now disarmed.
    @discardableResult
    func disarmConfirmation() -> Bool {
        guard hasArmedConfirmation else { return false }
        armedForDelete = nil
        armedForClear = false
        Diag.log("history confirmation disarmed")
        return true
    }

    /// The FULL read behind `entry`, from the session cache or the stored
    /// file (session cache first, then the stored file), or nil when the file
    /// is gone (a corrupt entry the index kept). Not what a cell paints since
    /// S8 — the picture draws the reduced `thumbnail(for:boxWidth:)` read —
    /// this is the road the real capture is handed out on: the drag layer,
    /// the pick and the context menu. The panel keeps no per-entry decode of
    /// its own: every re-render asks the store again, so a rewritten file (no
    /// cache survived the rewrite — see `CaptureHistoryStore.rewrite`)
    /// reaches the caller as a fresh decode of what is on disk.
    func image(for entry: PersistedCaptureEntry) -> CGImage? {
        store.image(for: entry)
    }

    /// The reduced read a cell draws (S8): a thumbnail AT THE WIDTH THE CELL
    /// ACTUALLY PAINTS — `boxWidth` in points scaled by the screen's backing
    /// factor to pixels, clamped to at least one pixel and never larger than
    /// the capture itself (a small capture is drawn whole, not poured into a
    /// bigger box) — decoded once and cached per entry and size by the store.
    /// The main-screen scale is the render this panel draws into.
    /// The full read stays on `image(for:)` for the drag layer, the pick and
    /// the context menu, which hand out the real capture. A rewritten entry
    /// meets no stale small pixels either: the store's rewrite evicts this
    /// entry's thumbnails with the full image's, so the next read is a decode
    /// of the file that is now on disk (the open-sheet rule).
    func thumbnail(for entry: PersistedCaptureEntry, boxWidth: CGFloat) -> CGImage? {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        var maxPixelSize = max(1, Int((boxWidth * scale).rounded()))
        let captureEdge = max(entry.pixelWidth, entry.pixelHeight)
        if captureEdge > 0 {
            maxPixelSize = min(maxPixelSize, captureEdge)
        }
        return store.thumbnail(for: entry, maxPixelSize: maxPixelSize)
    }

    /// The one box every cell reserves for its picture (B2/S1). Read from the
    /// same preference the grid's columns are built from, so a Settings change
    /// moves the cells and their shape together; it never reads a capture's
    /// own proportions, which is what keeps the grid one shape.
    var thumbnailBox: CGSize {
        CaptureHistoryThumbnail.box(forWidth: CGFloat(thumbnailSize))
    }

    func close() {
        onClose()
    }

    // MARK: The right-click context menu (S2)

    /// True when the header's Clear is armed for its confirming click (S5).
    /// One value for the whole gesture: any walk away — an arrow, a selection,
    /// a pick, a re-read — puts it back.
    @Published private(set) var armedForClear = false

    /// One entry ID armed for a two-click Delete, nil when nothing is armed.
    /// The first Delete arms — the cell then shows the confirm line and the
    /// menu's item reads "Confirm Delete" — and the second Delete on the
    /// SAME entry removes it: one click cannot lose work. Any walk away
    /// (a selection, an arrow move, a refresh) disarms.
    @Published private(set) var armedForDelete: UUID?

    func isArmedForDelete(_ entry: PersistedCaptureEntry) -> Bool {
        armedForDelete == entry.id
    }

    /// T7/S10 (the verifier's first advisory): whether `entry` is pinned by a
    /// board layer — the read the cell's × offer runs. A pinned row offers NO
    /// × at all: the control's every click is refused, so the honest one-click
    /// answer is to not offer it; the context menu stays the surface that
    /// names the reason ("Delete · in use by a whiteboard layer").
    func isPinned(_ entry: PersistedCaptureEntry) -> Bool {
        store.isPinned(entry)
    }

    /// The context menu's actions, in the order the menu shows them.
    enum CaptureHistoryContextAction: CaseIterable, Equatable {
        case edit
        /// B1/S3: the history's own road to the floating pin — the second of
        /// the two entries the owner asked the floating image to have.
        case float
        case copyImage
        case copyFilePath
        case revealInFinder
        case saveCopy
        case delete

        var title: String {
            switch self {
            case .edit: return "Edit"
            case .float: return "Pin to screen"
            case .copyImage: return "Copy Image"
            case .copyFilePath: return "Copy File Path"
            case .revealInFinder: return "Reveal in Finder"
            case .saveCopy: return "Save a Copy…"
            case .delete: return "Delete"
            }
        }
    }

    /// One item of the menu (S2): its title, its enabled state, and the
    /// routing the click runs. The menu exists in exactly one shape — the
    /// cell's SwiftUI menu and the tests both derive from this list, so the
    /// titles, the order and the routing cannot drift apart.
    struct CaptureHistoryMenuItem: Identifiable {
        var id: CaptureHistoryContextAction { action }
        let action: CaptureHistoryContextAction
        let title: String
        let isEnabled: Bool
        let perform: () -> Void
    }

    /// The cell's context menu for `index`: the actions in the decided order,
    /// Edit first and Float right behind it — the two doors that open the
    /// capture somewhere. A file action is DISABLED (not absent) when the
    /// store has no validated URL for the entry, so the menu cannot offer an
    /// item that would fail after being offered; Edit is disabled until an
    /// editor handoff is wired and the image loads, and Float the same way.
    func menuItems(for index: Int) -> [CaptureHistoryMenuItem] {
        guard entries.indices.contains(index) else { return [] }
        let entry = entries[index]
        let image = store.image(for: entry)
        let fileURL = store.fileURL(for: entry)
        return CaptureHistoryContextAction.allCases.map { action in
            let title: String
            let isEnabled: Bool
            switch action {
            case .edit:
                title = CaptureHistoryContextAction.edit.title
                isEnabled = onEdit != nil && image != nil
            case .float:
                title = CaptureHistoryContextAction.float.title
                isEnabled = onFloat != nil && image != nil
            case .copyImage:
                title = CaptureHistoryContextAction.copyImage.title
                isEnabled = image != nil
            case .copyFilePath, .revealInFinder:
                title = action.title
                isEnabled = fileURL != nil
            case .saveCopy:
                title = CaptureHistoryContextAction.saveCopy.title
                isEnabled = image != nil
            case .delete:
                // T7/S10: a capture a board layer pins refuses the Delete —
                // its pixels are still somebody's whiteboard work. Disabled,
                // not absent, per the same honesty the file actions have:
                // the menu never offers an item that would fail after being
                // offered, and the reason is named on the item itself.
                if store.isPinned(entry) {
                    title = "Delete · in use by a whiteboard layer"
                    isEnabled = false
                } else {
                    title = armedForDelete == entry.id ? "Confirm Delete" : "Delete"
                    isEnabled = true
                }
            }
            return CaptureHistoryMenuItem(
                action: action,
                title: title,
                isEnabled: isEnabled,
                perform: { [weak self] in self?.perform(action, at: index) }
            )
        }
    }

    /// Runs one menu action against `index` (S2). Every action re-reads its
    /// own precondition through the store — the menu only ever opens the
    /// door, the store decides what is true.
    /// Round four S1: an action that ACTED closes the sheet exactly the way a
    /// pick does — `pick` runs `onPick` then `onClose`, and every acting
    /// action here runs its act then the same `onClose`, which is the seam
    /// the panel's hide and its focus restore ride. What stays open does so
    /// on purpose: the arming Delete is the confirmation gesture's first
    /// half, and a guard that found nothing to act on left the sheet where
    /// the user was looking.
    func perform(_ action: CaptureHistoryContextAction, at index: Int) {
        guard entries.indices.contains(index) else { return }
        let entry = entries[index]
        let fileURL = store.fileURL(for: entry)
        // Whether the action truly acted: a refusal is no action, and no
        // action closes no sheet.
        var acted = false
        switch action {
        case .edit:
            guard let onEdit, let image = store.image(for: entry) else { return }
            onEdit(image)
            acted = true
        case .float:
            guard let onFloat, let image = store.image(for: entry) else { return }
            onFloat(image)
            acted = true
        case .copyImage:
            guard let image = store.image(for: entry) else { return }
            CaptureHistoryPanel.copyToPasteboard(image)
            acted = true
        case .copyFilePath:
            guard let fileURL else { return }
            CaptureHistoryPanel.copyFilePath(fileURL)
            acted = true
        case .revealInFinder:
            guard let fileURL else { return }
            onReveal(fileURL)
            acted = true
        case .saveCopy:
            guard let image = store.image(for: entry) else { return }
            onSaveCopy(image)
            acted = true
        case .delete:
            // The first click only arms — the confirmation has nowhere else
            // to happen but on the sheet still standing (round four S1).
            guard performDelete(at: index, entry: entry) else { return }
            acted = true
        }
        Diag.log("history menu \(action) index=\(index)")
        // Round four S1: the acted action closes the sheet like the pick does.
        guard acted else { return }
        onClose()
    }

    /// The Delete rule: the first click ARMS, the second on the same entry
    /// removes it through the store — entry, file, cache and index all go —
    /// and the model refreshes so the count follows. Returns whether the
    /// removal ran (true) or the click only armed (false): the caller reads
    /// it as \"an action happened\", which is what closes the sheet (S1).
    ///
    /// T7/S10: a PINNED entry never reaches the store's remove — the entry's
    /// pixels are what a board layer names — so neither road into the delete
    /// even arms for it (the context menu item is disabled for exactly that
    /// reason, and the cell's × answers the same refusal here).
    @discardableResult
    private func performDelete(at index: Int, entry: PersistedCaptureEntry) -> Bool {
        // S5: a click on a cell disarms the header's armed Clear — one
        // confirmation at a time, on the thing the user is looking at. Both
        // roads into a cell's Delete run this, so the menu's first Delete
        // click cannot leave a Clear armed behind it.
        armedForClear = false
        guard !store.isPinned(entry) else { return false }
        if armedForDelete == entry.id {
            armedForDelete = nil
            store.remove(entry)
            refresh()
            return true
        }
        armedForDelete = entry.id
        Diag.log("history delete armed index=\(index)")
        return false
    }

    /// The cell's own delete control (S2): the × in the thumbnail's corner runs
    /// the SAME two-click arming the context menu's Delete runs — one
    /// `armedForDelete` for both roads, so the cell and the menu can never
    /// disagree about what is armed. Unlike a menu action (round four S1: an
    /// acted action closes the sheet like a pick), the sheet STAYS OPEN: the
    /// × is the grid's own control, and closing the panel over a deletion the
    /// user may want to repeat hides the result of their click. Returns whether
    /// the entry was removed (true) or the click only armed it (false).
    @discardableResult
    func armOrConfirmCellDelete(at index: Int) -> Bool {
        guard entries.indices.contains(index) else { return false }
        // S5: a click on a cell disarms the header's armed Clear — one
        // confirmation at a time, on the thing the user is looking at.
        armedForClear = false
        let removed = performDelete(at: index, entry: entries[index])
        Diag.log("history cell delete index=\(index) removed=\(removed)")
        return removed
    }

    /// The shipped Save a Copy… (S2): a save panel names the destination and
    /// the PNG is written there. Nothing is added to the histories — the copy
    /// is a copy, not a new capture. A cancelled panel changes nothing.
    static func saveACopyThroughPanel(_ image: CGImage) {
        guard let data = CaptureFile.data(for: image, format: .png) else {
            Diag.log("history save copy: png encoding failed")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Stare Capture"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
            Diag.log("history save copy \(url.lastPathComponent)")
        } catch {
            Diag.log("history save copy failed: \(error)")
        }
    }
}

/// The panel's SwiftUI content: header with the title and the Clear button,
/// then the grid of thumbnails with one metadata line each, or the empty
/// state when the history holds nothing.
struct CaptureHistoryPanelContent: View {
    @ObservedObject var model: CaptureHistoryPanelModel

    /// One adaptive column spec built from the preference (B1): the cell
    /// width chosen in Settings, not a constant the panel decides on its own.
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: model.thumbnailSize), spacing: 10)]
    }

    /// S3/S10: the picker's binding IS the stored value — reading the model,
    /// writing the preference. A local `@State` here would let the two
    /// controls drift apart.
    private var dateStyleBinding: Binding<HistoryDateStyle> {
        Binding(get: { model.dateStyle }, set: { model.setDateStyle($0) })
    }

    // MARK: The scroll that keeps the focus on screen

    /// The grid's visible area: the selected cell's frame is read in it.
    private static let viewportSpace = "capture-history-viewport"
    /// The visible area's height.
    @State private var viewportHeight: CGFloat = 0
    /// The selected cell's frame in the visible area, with the index it
    /// belongs to; nil while the lazy grid has not laid that cell out.
    @State private var selectedFrame: CaptureHistorySelectedFrame?
    /// A move whose scroll is still to be decided: the index moved to and
    /// whether the move went down.
    @State private var pendingScroll: (index: Int, movingDown: Bool)?

    /// Scrolls the selection into view once its frame is known — or, when the
    /// lazy grid never lays it out, toward the move (`force`).
    private func settleScroll(_ proxy: ScrollViewProxy, force: Bool) {
        guard let pending = pendingScroll, model.entries.indices.contains(pending.index) else {
            pendingScroll = nil
            return
        }
        let frame = selectedFrame?.index == pending.index ? selectedFrame?.frame : nil
        guard frame != nil || force else { return }
        pendingScroll = nil
        guard let anchor = CaptureHistoryScrollRule.anchor(
            for: frame, viewportHeight: viewportHeight, movingDown: pending.movingDown)
        else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            proxy.scrollTo(model.entries[pending.index].id, anchor: anchor)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Capture History")
                    .font(.headline)
                // Which capture the keys are on, in words: the outline alone was
                // not readable as "the one in focus", and a position makes the
                // state legible even while the grid scrolls under it.
                if let position = model.selectionPosition {
                    Text(position)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                // S3/S10: the ONE date-style value, edited here and in
                // Settings. The switch writes the preference through the
                // model, so the two controls read the same stored value.
                Picker("Capture dates", selection: dateStyleBinding) {
                    Image(systemName: "calendar")
                        .accessibilityLabel("Grouped by day")
                        .tag(HistoryDateStyle.groupedByDay)
                    Image(systemName: "clock")
                        .accessibilityLabel("Relative time")
                        .tag(HistoryDateStyle.relative)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 78)
                .help("Grouped by day, or relative time")
                .disabled(model.isEmpty)
                // S5: two steps, and the armed label says what would go.
                Button(model.clearButtonTitle) { model.armOrConfirmClear() }
                    .foregroundStyle(model.armedForClear ? Color.red : Color.accentColor)
                    .disabled(model.isEmpty)
                    .help(model.armedForClear ? "Click again to delete every capture" : "Clear all captures")
            }
            .padding([.top, .horizontal], 16)

            if model.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No captures yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Captures you finish show up here, newest first.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        // S3: one grid per section, laid out newest first. The
                        // relative style draws a single untitled section, so
                        // both styles keep one path — and the column width is
                        // measured once, under them, because every section has
                        // the same width.
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(model.sections()) { section in
                                VStack(alignment: .leading, spacing: 8) {
                                    if let title = section.title {
                                        Text(title)
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(.secondary)
                                    }
                                    LazyVGrid(columns: columns, spacing: 10) {
                                        ForEach(section.items) { item in
                                            let isSelected = model.selectedEntry?.id == item.entry.id
                                            CaptureHistoryCell(
                                                model: model,
                                                index: item.index,
                                                entry: item.entry,
                                                isSelected: isSelected
                                            )
                                            // The selected cell reports where it
                                            // sits in the visible area, so the
                                            // scroll knows whether it is cut off.
                                            .background(
                                                GeometryReader { cell in
                                                    Color.clear.preference(
                                                        key: CaptureHistorySelectedFrameKey.self,
                                                        value: isSelected
                                                            ? CaptureHistorySelectedFrame(
                                                                index: item.index,
                                                                frame: cell.frame(in: .named(Self.viewportSpace)))
                                                            : nil)
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        // The re-read re-keys the GRID's own identity (editor
                        // -save-in-place, the open-sheet rule — the pixel
                        // half of the owner's first report): a value-equal
                        // cell input is a skipped re-render with the OLD
                        // pixels still on screen, and a LazyVGrid holds its
                        // cells across an identity change of the ForEach
                        // ALONE — which is why the thumbnail stayed the old
                        // capture while the entry still visibly took the
                        // front. editor-save-in-place-S1: THE IDENTITY
                        // SITS ON THE GRID CONTENT ITSELF, the placement the
                        // Settings history pane's Clear re-read already uses
                        // on its card, so every re-read rebuilds the cells
                        // and the thumbnails re-read the store. Since S3 that
                        // content is the section stack, and the identity sits
                        // on it rather than on one section's grid.
                        .id(model.revision)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                        .background(
                            GeometryReader { proxy in
                                Color.clear
                                    .onAppear { model.updateColumnCount(forGridWidth: proxy.size.width) }
                                    .onChange(of: proxy.size.width) { _, width in
                                        model.updateColumnCount(forGridWidth: width)
                                    }
                            }
                        )
                    }
                    .coordinateSpace(name: Self.viewportSpace)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
                    // Minimal scroll, not `anchor: .center`: centring on every
                    // move pins the selected cell to the middle of the panel, so
                    // the highlight stays put and the captures slide under it —
                    // the keys read as scrolling without moving the focus (B10).
                    // The scroll is decided from the selected cell's own frame,
                    // not left to `scrollTo` without an anchor: inside the
                    // per-section lazy grids that call sometimes did nothing, and
                    // a move onto a short row at a section's end left the focus
                    // below the edge (the owner: "no se puede estar bajando y que
                    // no se muestre el foco").
                    .onPreferenceChange(CaptureHistorySelectedFrameKey.self) { frame in
                        selectedFrame = frame
                        settleScroll(proxy, force: false)
                    }
                    .onChange(of: model.selectedIndex) { old, selected in
                        guard let selected, model.entries.indices.contains(selected) else { return }
                        pendingScroll = (selected, selected > (old ?? selected))
                        settleScroll(proxy, force: false)
                        // A cell the lazy grid has not laid out reports no
                        // frame: the scroll then goes toward the move anyway.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            settleScroll(proxy, force: true)
                        }
                    }
                }
            }
            // S1/S7: the sheet says what a click does and which keys work. The
            // hints read the pick's real destination, so the footer can never
            // describe a behaviour the panel does not have.
            if !model.isEmpty {
                HStack(spacing: 12) {
                    Text(model.pickTarget.clickHint)
                    Spacer(minLength: 8)
                    Text(model.pickTarget.keysHint)
                        .monospacedDigit()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The slab (B3/S1): frosted material with only the TOP corners
        // rounded; the window itself stays rectangular, and the radius is on
        // the sheet's material so it reads as a plate rising from the bottom
        // edge, not a floating card.
        .background(.regularMaterial, in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
    }
}

/// The two-step rule for the ONE control on each history surface that can empty
/// the whole history with its files (S5 for the ⌥⇧I panel; the Settings pane had
/// none and lost everything to a single click): the first tap arms, the second
/// acts, and the armed label names how many captures would go. One value type,
/// so the two surfaces cannot drift apart in wording or in steps.
struct HistoryClearConfirmation: Equatable {
    private(set) var isArmed = false

    /// The button's title. The singular reads "1 capture": the plural of one is
    /// not a plural.
    static func title(armed: Bool, count: Int) -> String {
        guard armed else { return "Clear" }
        return "Clear \(count) \(count == 1 ? "capture" : "captures")"
    }

    /// One tap: true when this tap is the confirming one and the caller must
    /// clear the history now, false when it only armed.
    mutating func tap(count: Int) -> Bool {
        guard isArmed else {
            isArmed = true
            return false
        }
        isArmed = false
        return true
    }

    /// A walk away — another section opened, the history re-read, the pane
    /// closed — drops the armed confirmation.
    mutating func disarm() {
        isArmed = false
    }
}

/// The history's date labels and sections (S3), as one set of rules: what a
/// section is called, what a cell's line says, and — because the header
/// switch, the Settings row and every cell must agree — the single place a
/// label is derived. Pure values, so the tests pin the same arithmetic the
/// sheet draws.
enum CaptureHistoryDateLabels {
    /// S3's grouped style: "Today", "Yesterday", then a short date for
    /// anything older. The short date is the user's own locale's order (the
    /// design's "Sat 28 Nov" is one locale's rendering of it, not a format
    /// the app should impose on every user).
    static func sectionTitle(
        for date: Date,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if Self.isYesterday(date, now: now, calendar: calendar) { return "Yesterday" }
        return date.formatted(
            Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated)
                .day()
                .month(.abbreviated)
        )
    }

    /// Whether `date` fell on the day before `now`. Computed from `now` rather
    /// than `Calendar.isDateInYesterday`, which reads the REAL today — a label
    /// derived from an injected reference date has to use that date.
    static func isYesterday(_ date: Date, now: Date, calendar: Calendar) -> Bool {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else {
            return false
        }
        return calendar.isDate(date, inSameDayAs: yesterday)
    }

    /// S3: what one cell's line says. Grouped shows only the time — the
    /// section header already says the day; relative says how long ago.
    static func cellLabel(
        for date: Date,
        style: HistoryDateStyle,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        switch style {
        case .groupedByDay:
            return date.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )
        case .relative:
            return relativeLabel(for: date, now: now, calendar: calendar)
        }
    }

    /// S3's relative wording: minutes inside the hour, hours inside the day,
    /// "Yesterday", then days. "Just now" covers the first minute, where
    /// "0 min ago" would read as a fault.
    static func relativeLabel(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if calendar.isDate(date, inSameDayAs: now) {
            if minutes < 1 { return "Just now" }
            if minutes < 60 { return "\(minutes) min ago" }
            return "\(minutes / 60) h ago"
        }
        if Self.isYesterday(date, now: now, calendar: calendar) { return "Yesterday" }
        let days = max(0, calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day ?? 0)
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }
}

/// One cell of one section: the entry and its index in the model's own list,
/// because the pick, the menu and the selection all address entries by index.
struct CaptureHistorySectionItem: Identifiable {
    let index: Int
    let entry: PersistedCaptureEntry
    var id: UUID { entry.id }
}

/// One section of the grid (S3). The relative style draws a single section with
/// no title — the same type with `title == nil`, so both styles render through
/// one path instead of two grids.
struct CaptureHistorySection: Identifiable {
    let title: String?
    let items: [CaptureHistorySectionItem]
    var id: String { items.first.map(\.entry.id.uuidString) ?? title ?? "history-section" }
}

/// S3: the sections the grid draws, newest first — grouped by day with a header
/// per day, or one untitled section when the labels are relative.
enum CaptureHistoryGrouping {
    static func sections(
        for entries: [PersistedCaptureEntry],
        style: HistoryDateStyle,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [CaptureHistorySection] {
        let items = entries.enumerated().map { CaptureHistorySectionItem(index: $0.offset, entry: $0.element) }
        guard style == .groupedByDay else {
            return items.isEmpty ? [] : [CaptureHistorySection(title: nil, items: items)]
        }
        var sections: [CaptureHistorySection] = []
        var currentTitle: String?
        var currentItems: [CaptureHistorySectionItem] = []
        for item in items {
            let title = CaptureHistoryDateLabels.sectionTitle(for: item.entry.date, now: now, calendar: calendar, locale: locale)
            if title != currentTitle {
                if let currentTitle, !currentItems.isEmpty {
                    sections.append(CaptureHistorySection(title: currentTitle, items: currentItems))
                }
                currentTitle = title
                currentItems = []
            }
            currentItems.append(item)
        }
        if let currentTitle, !currentItems.isEmpty {
            sections.append(CaptureHistorySection(title: currentTitle, items: currentItems))
        }
        return sections
    }
}

/// The selected cell's frame in the history's visible area, with the index
/// of the entry it shows.
struct CaptureHistorySelectedFrame: Equatable {
    let index: Int
    let frame: CGRect
}

/// Carries the selected cell's frame up to the scroll view.
struct CaptureHistorySelectedFrameKey: PreferenceKey {
    static let defaultValue: CaptureHistorySelectedFrame? = nil
    static func reduce(value: inout CaptureHistorySelectedFrame?, nextValue: () -> CaptureHistorySelectedFrame?) {
        value = value ?? nextValue()
    }
}

/// Whether the focus needs a scroll to be on screen, and which way. Pure, so
/// the rule is testable without a scroll view.
enum CaptureHistoryScrollRule {
    /// The anchor to scroll the selected cell to, or nil when it is already
    /// fully visible. Cut off at the bottom: its bottom edge goes to the
    /// bottom. Cut off at the top: its top edge to the top. With no frame yet
    /// (a cell the lazy grid has not laid out): toward the move.
    static func anchor(for frame: CGRect?, viewportHeight: CGFloat, movingDown: Bool) -> UnitPoint? {
        guard let frame else { return movingDown ? .bottom : .top }
        if frame.maxY > viewportHeight + 0.5 { return .bottom }
        if frame.minY < -0.5 { return .top }
        return nil
    }
}

/// The vertical arrows' walk through the grid as it is drawn: each section
/// lays its entries out in rows of `columns`, a new section starts a new row.
/// Pure, so the rule is testable without a grid or a window.
enum CaptureHistoryGridNavigation {
    /// The entry one row up (`rows` -1) or down (1) from `index`, keeping its
    /// column, clamped to the end of a shorter row. Past the top row it is the
    /// first entry, past the bottom row the last — the flat list's clamp.
    static func index(from index: Int, movingRows rows: Int, sectionSizes: [Int], columns: Int) -> Int {
        let columns = max(1, columns)
        // Every drawn row as (first entry, length), top to bottom.
        var rowsDrawn: [(start: Int, count: Int)] = []
        var start = 0
        for size in sectionSizes where size > 0 {
            var offset = 0
            while offset < size {
                rowsDrawn.append((start + offset, min(columns, size - offset)))
                offset += columns
            }
            start += size
        }
        let total = start
        guard total > 0 else { return index }
        guard let row = rowsDrawn.firstIndex(where: { index >= $0.start && index < $0.start + $0.count }) else {
            return min(max(index, 0), total - 1)
        }
        let target = row + rows
        if target < 0 { return 0 }
        if target >= rowsDrawn.count { return total - 1 }
        let column = index - rowsDrawn[row].start
        return rowsDrawn[target].start + min(column, rowsDrawn[target].count - 1)
    }
}

/// The history grid's one cell shape (B2/S1). The owner's words: "The
/// elements inside the history should have the same aspect-ratio not matter
/// the shape of the capture image" — so the box a cell reserves comes from the
/// column width the grid handed out and never from the pixels, and the picture
/// is letterboxed inside it. Letterbox, not cover: a history exists to be
/// re-read, and a crop would hide exactly the corner the user came back for.
/// A pure rule, so the shape the cells draw and the shape the tests assert are
/// one arithmetic instead of two opinions.
enum CaptureHistoryThumbnail {
    /// 4:3 — the shape a row of history cards reads as across the preference's
    /// 120–280 pt widths: wide enough that a desktop capture stays legible,
    /// tall enough that a vertical one is not a stripe.
    static let aspectRatio: CGFloat = 4.0 / 3.0

    /// The box for one column width: the width the adaptive grid handed out,
    /// and the height that width implies for every cell in the row.
    static func box(forWidth width: CGFloat) -> CGSize {
        CGSize(width: width, height: (width / aspectRatio).rounded())
    }

    /// Where the picture sits inside the box: aspect-fit and centred, so a
    /// 16:9 capture leaves bands above and below and a 9:16 one leaves bands
    /// left and right — both whole, both in the same box.
    static func imageRect(forImageSize imageSize: CGSize, inBox box: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, box.width > 0, box.height > 0 else {
            return CGRect(origin: .zero, size: box)
        }
        let scale = min(box.width / imageSize.width, box.height / imageSize.height)
        let size = CGSize(
            width: (imageSize.width * scale).rounded(),
            height: (imageSize.height * scale).rounded()
        )
        return CGRect(
            x: ((box.width - size.width) / 2).rounded(),
            y: ((box.height - size.height) / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }
}

/// R18: the one drag-off a history row answers — the card's own payload.
/// The owner: "arrastrar un imagen desde el history deberia hacer la accion
/// de copiar como en las card cuando capturas". The rows now drag through
/// the SAME payload the card does: the shared StareCore `CaptureFileDragSource`
/// builds the capture's PNG bytes and its real file and one writer encodes it —
/// a second drag implementation cannot exist. Because this view lives inside
/// the sheet's SwiftUI content, the presses of a cell are delivered here (see
/// the drag layer below) and the click's two halves decide what the press is,
/// exactly the way the card's press does since R19: the press arms the pick, a
/// drag disarms it and leaves as the payload, a plain press-and-release still
/// picks.
final class CaptureHistoryDragView: NSView, NSDraggingSource {
    /// The capture this row drags out. The cell re-renders with a rewritten
    /// file (editor-save-in-place); `updateNSView` keeps the payload on the
    /// stored pixels.
    private(set) var image: CGImage?

    /// The FULL capture, read only when a press becomes a drag or a pick.
    /// The cell paints a reduced thumbnail (S8), so asking the store for the
    /// whole image while the row draws decoded every capture at full size just
    /// to build this layer — that is why the panel's first open took seconds
    /// with a long history. The provider is called on demand, never at render.
    var fullImageProvider: (() -> CGImage?)?

    /// What a drag or a pick hands out: the full capture, from the provider
    /// when there is one (production) or the stored image (a test).
    var currentImage: CGImage? { fullImageProvider?() ?? image }
    /// What an undragged press does: the pick road (the same call the tap
    /// gesture answered before the drag came to live beside it).
    var onPick: () -> Void
    /// Whether this press is still armed as the click that picks.
    private var isPickPending = false

    // MARK: The cell's delete control (S2)

    /// The small × on the thumbnail's top-right corner. It lives HERE, in the
    /// drag layer, because this view is the one that owns the pointer: AppKit
    /// hands a press to the deepest view under it, so a SwiftUI control in the
    /// cell underneath would never see the click — the card's hover layer
    /// solves its own corner controls the same way.
    private let deleteButton = CaptureHistoryDeleteButton()
    /// The cell's hover, reported to the SwiftUI content: the plate, the scale
    /// and the metadata line all change on it, and this view is the one that
    /// knows the pointer is there.
    var onHoverChange: ((Bool) -> Void)?
    /// The × was clicked: the cell's owner runs the same two-click arming the
    /// context menu's Delete runs.
    var onDelete: (() -> Void)?
    /// Whether the entry is armed for the two-click delete. On, the × stays
    /// visible and reads as the confirmation the metadata line names.
    var isArmedForDelete = false {
        didSet {
            guard isArmedForDelete != oldValue else { return }
            refreshDeleteButton()
        }
    }
    /// T7/S10 (the verifier's first advisory): whether the row offers its ×
    /// at all. Off — a PINNED row — the × is never offered, not on hover and
    /// not armed: the control used to sit there doing nothing while the
    /// context menu named the reason; the two now agree by the × being
    /// absent, since every click at it was refused anyway.
    var offersDeleteControl = true {
        didSet {
            guard offersDeleteControl != oldValue else { return }
            refreshDeleteButton()
        }
    }
    private var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            onHoverChange?(isHovering)
            refreshDeleteButton()
        }
    }

    /// The road the row's drag takes — a real dragging session in production,
    /// a witness in the tests (a live session begun in xctest claims the
    /// general pasteboard and stalls every later read of it: the measured
    /// poison noted on the card's drag tests). Set after `super.init`, from
    /// nothing AppKit needs first.
    var dragSessionStarter: (_ item: NSDraggingItem, _ event: NSEvent) -> NSDraggingSession? = { _, _ in nil }
    /// Read by the tests (the card's `lastDragPayload` sibling): the payload
    /// the last drag item built, and the shared source it came from.
    private(set) var lastDragPayload: NSPasteboardItem?
    private(set) var lastDragSource: CaptureFileDragSource?

    /// The row's capture's durable identity (board persistence S5): the file
    /// name the entry's pixels are stored under, so a capture dragged off
    /// the row onto the board carries its identity into the page it lands
    /// on — the same name the card's drag carries, from the same shared
    /// payload writer. Unset, the payload writes no identity type.
    var historyFileName: String?

    init(image: CGImage?, onPick: @escaping () -> Void) {
        self.image = image
        self.onPick = onPick
        super.init(frame: .zero)
        dragSessionStarter = { [weak self] item, event in
            guard let self else { return nil }
            return self.beginDraggingSession(with: [item], event: event, source: self)
        }
        addSubview(deleteButton)
        deleteButton.target = self
        deleteButton.action = #selector(deleteControlClicked)
        deleteButton.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureHistoryDragView is created in code only")
    }

    /// The × keeps the thumbnail's top-right corner whatever the column width
    /// the grid handed out; the cell's own 6 pt padding puts it inside the
    /// picture.
    override func layout() {
        super.layout()
        let side = CaptureHistoryDeleteButton.side
        deleteButton.frame = NSRect(
            x: bounds.maxX - side - 6,
            y: bounds.maxY - side - 6,
            width: side,
            height: side
        )
    }

    /// `activeAlways` and `inVisibleRect`: the pointer can arrive while the
    /// panel is not key (it is a non-activating panel), and the area must
    /// follow the frame the grid gives the cell.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
    }

    @objc private func deleteControlClicked() {
        onDelete?()
    }

    /// S2: the × appears on hover and STAYS once the entry is armed — the
    /// second click has to be possible after the pointer drifted away.
    private func refreshDeleteButton() {
        deleteButton.isHidden = !isDeleteControlOffered
        deleteButton.isArmed = isArmedForDelete
    }

    /// Whether the × sits on the screen right now: offered only on a row
    /// that offers delete at all, and then only under the pointer or armed.
    /// T7/S10 (the verifier's first advisory): the offer gate came first —
    /// a pinned row has no × to reveal, whatever the pointer does.
    private var isDeleteControlOffered: Bool {
        offersDeleteControl && (isHovering || isArmedForDelete)
    }

    /// Read by the tests: the rule above as the screen shows it (the button
    /// itself stays private).
    var isDeleteControlOnScreen: Bool { !deleteButton.isHidden }

    /// Keeps the row's drag on the entry's current pixels (the re-read after
    /// an in-place save).
    func setImage(_ newImage: CGImage?) {
        image = newImage
    }

    /// The drag item the row drags out: the shared source's payload — the
    /// capture's PNG bytes and its real file — with the thumbnail as the drag's
    /// visual. Only a row named at construction with pixels calls it — the
    /// layer above a cell is built when the entry's image reads, so there is no
    /// empty row in production.
    func dragItem() -> NSDraggingItem {
        guard let image = currentImage else {
            preconditionFailure("a drag off a history row exists where the entry's image reads")
        }
        let source = CaptureFileDragSource(image: image, captureHistoryFileName: historyFileName)
        let payload = source.pasteboardItem(log: { Diag.log($0) })
        lastDragPayload = payload
        lastDragSource = source
        // A test-built view has no window frame yet; the drag's frame falls
        // back to the capture's own pixel box so the item always has a size.
        let itemFrame = bounds.width > 0 && bounds.height > 0
            ? bounds
            : CGRect(origin: .zero, size: NSSize(width: image.width, height: image.height))
        let visual = NSImage(cgImage: image, size: itemFrame.size)
        let item = NSDraggingItem(pasteboardWriter: payload)
        item.setDraggingFrame(itemFrame, contents: visual)
        return item
    }

    override func mouseDown(with event: NSEvent) {
        isPickPending = true
    }

    override func mouseDragged(with event: NSEvent) {
        // R18: the drag is the copy; it is the pick's opposite, so it
        // disarms the armed pick — the same shape R19 fixed on the card.
        guard currentImage != nil else { return }
        isPickPending = false
        _ = dragSessionStarter(dragItem(), event)
        Diag.log("history row dragged out as a PNG payload")
    }

    override func mouseUp(with event: NSEvent) {
        guard isPickPending else { return }
        isPickPending = false
        onPick()
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        dragMoved(to: screenPoint)
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        dragEnded()
    }

    /// The drag's pointer, in screen coordinates: once it leaves the sheet the
    /// sheet peeks, so the drop reaches what is behind it. Coming back over
    /// the peeked strip does not raise it — only the drag's end does.
    func dragMoved(to screenPoint: CGPoint) {
        guard let panel = window as? CaptureHistoryPanel, !panel.isPeekingForDrag else { return }
        guard !panel.frame.contains(screenPoint) else { return }
        panel.beginDragPeek()
    }

    /// The drop landed (or the drag was cancelled): the sheet rises back.
    func dragEnded() {
        (window as? CaptureHistoryPanel)?.endDragPeek()
    }
}

/// The card's corner-control idiom, one size smaller (S2): a template symbol
/// on a dark disc, so the × reads over any capture. The armed state takes the
/// red the armed cell already wears, so the control and the cell say the same
/// thing.
final class CaptureHistoryDeleteButton: NSButton {
    static let side: CGFloat = 18

    private static let restColor = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 0.72)
    private static let armedColor = NSColor(srgbRed: 0.86, green: 0.26, blue: 0.26, alpha: 0.95)

    /// Whether the cell is armed for the two-click delete. On, the disc turns
    /// red: the second click is the one that removes the capture.
    var isArmed = false {
        didSet { refreshDisc() }
    }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        wantsLayer = true
        layer?.cornerRadius = Self.side / 2
        contentTintColor = .white
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Delete this capture")
        toolTip = "Delete this capture"
        setAccessibilityLabel("Delete this capture")
        refreshDisc()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureHistoryDeleteButton is created in code only")
    }

    private func refreshDisc() {
        layer?.backgroundColor = (isArmed ? Self.armedColor : Self.restColor).cgColor
        toolTip = isArmed ? "Click again to delete" : "Delete this capture"
    }
}

/// What a click on a cell does (S1, S7). Only the overlay knows whether the
/// whiteboard is the pick's destination, so the panel asks instead of guessing
/// — the footer then names the behaviour the pick actually has, and the Return
/// key uses the same verb as the click.
enum CaptureHistoryPickTarget: Equatable {
    case clipboard
    case board

    /// S1: what the click does, in the sheet's own words.
    var clickHint: String {
        switch self {
        case .clipboard: return "Click to copy · drag to share · right-click for more"
        case .board: return "Click to paste on the board"
        }
    }

    /// S7: the key line, with the same verb the click uses.
    var keysHint: String {
        switch self {
        case .clipboard: return "←→↑↓ move · ↩ copy · esc close"
        case .board: return "←→↑↓ move · ↩ paste · esc close"
        }
    }
}

/// One cell's visual state as a value (S2, S4), so what the cell draws and
/// what a test asserts are one rule instead of two opinions.
///
/// The precedence is the design's: the armed delete reads over the selection,
/// and the selection over the hover — a cell is never two states at once.
/// (The plate's colours stay in the view; what is testable is which state a
/// cell is in and what that state shows, not a literal colour value.)
enum CaptureHistoryCellState: Equatable {
    case idle
    case hover
    case selected
    case armed

    /// S4: what an armed cell's metadata line says instead of the date. The
    /// capsule that used to cover the thumbnail is gone — the picture stays
    /// whole, and the confirmation lives in the line under it.
    static let confirmDeleteMessage = "Click Delete again to confirm"

    static func resolve(isSelected: Bool, isHovering: Bool, isArmed: Bool) -> CaptureHistoryCellState {
        if isArmed { return .armed }
        if isSelected { return .selected }
        if isHovering { return .hover }
        return .idle
    }

    /// S3: the pixel size shows on hover and stays on the selected cell; the
    /// resting cell keeps the quiet line S9 leaves alone. An armed cell
    /// replaces the whole line with the confirmation, so it shows none.
    var showsPixelSize: Bool {
        switch self {
        case .hover, .selected: return true
        case .idle, .armed: return false
        }
    }

    /// S4: the confirmation that replaces the metadata line.
    var confirmDeleteText: String? {
        self == .armed ? Self.confirmDeleteMessage : nil
    }

    /// S2's 1.02 hover scale, kept as a motion gesture: Reduce Motion draws
    /// the cell flat instead of animating a hover.
    func thumbnailScale(reduceMotion: Bool) -> CGFloat {
        self == .hover && !reduceMotion ? 1.02 : 1
    }
}

/// The row's drag layer: the AppKit drag view laid over a cell whose entry
/// has readable pixels, so the drag payload and the click live above the
/// SwiftUI content that draws the row. Invisible — the row draws itself;
/// this view only answers the pointer, plus the one control that has to own a
/// press of its own: the delete × (S2).
struct CaptureHistoryDragLayer: NSViewRepresentable {
    typealias NSViewType = CaptureHistoryDragView

    /// The full capture, read when a drag or a pick needs it — never while the
    /// row draws (S8: the row paints a reduced thumbnail, and asking for the
    /// whole image here decoded every capture at full size on first open).
    let fullImage: () -> CGImage?
    /// The durable identity the row's drag carries (board persistence S5).
    let historyFileName: String?
    let isArmedForDelete: Bool
    /// T7/S10 (the verifier's first advisory): a pinned row offers no × at
    /// all — its every click is refused, and the context menu is the door
    /// that names the reason.
    let offersDeleteControl: Bool
    let onHoverChange: (Bool) -> Void
    let onDelete: () -> Void
    let onPick: () -> Void

    func makeNSView(context: Context) -> CaptureHistoryDragView {
        let view = CaptureHistoryDragView(image: nil, onPick: onPick)
        view.fullImageProvider = fullImage
        view.historyFileName = historyFileName
        view.isArmedForDelete = isArmedForDelete
        view.offersDeleteControl = offersDeleteControl
        view.onHoverChange = onHoverChange
        view.onDelete = onDelete
        return view
    }

    func updateNSView(_ view: CaptureHistoryDragView, context: Context) {
        view.fullImageProvider = fullImage
        view.historyFileName = historyFileName
        view.onPick = onPick
        view.onHoverChange = onHoverChange
        view.onDelete = onDelete
        view.isArmedForDelete = isArmedForDelete
        view.offersDeleteControl = offersDeleteControl
    }
}

/// One grid cell: the thumbnail, its metadata line, the selection outline
/// and the click-to-pick gesture, plus the right-click context menu (S2):
/// the menu's own shape is the model's item list, so a cell's menu and its
/// actions cannot drift apart.
struct CaptureHistoryCell: View {
    /// OBSERVED, not a plain property: the cell reads the model's date style
    /// and its armed delete, and a plain `let` never re-renders when either
    /// changes — the owner saw exactly that: switching the date style dropped
    /// the section headers but left every label as it was, and an armed × only
    /// turned red after the pointer left the cell and came back (which is the
    /// cell's own hover state forcing the re-render). `isSelected` still
    /// arrives as a value; it was never the only reason the cell went stale.
    @ObservedObject var model: CaptureHistoryPanelModel
    let index: Int
    let entry: PersistedCaptureEntry
    /// The selection arrives as a VALUE, never read off `model` inside the cell:
    /// a cell whose stored properties are all unchanged (the same model
    /// instance, the same index, the same entry) is skipped by SwiftUI, so the
    /// outline stayed on the first cell while the header's counter updated —
    /// the arrows moved the model and nothing moved on screen.
    let isSelected: Bool

    /// The shared cell box (B2/S1): the model's own value, so the cell and the
    /// grid's column arithmetic cannot disagree about the width.
    private var box: CGSize { model.thumbnailBox }

    /// The pointer, reported by the drag layer — the view that actually owns
    /// the press (see `CaptureHistoryDragView`). A cell without readable pixels
    /// has no drag layer, so it keeps the resting chrome; its context menu
    /// still offers Delete.
    @State private var isHovering = false

    /// SwiftUI's own Reduce Motion read (S2): the hover SCALE is motion, the
    /// rest of the hover is not.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The one state the cell draws (S2, S4).
    private var state: CaptureHistoryCellState {
        CaptureHistoryCellState.resolve(
            isSelected: isSelected,
            isHovering: isHovering,
            isArmed: model.isArmedForDelete(entry)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // B2/S1: the box is reserved before the picture is known — that is
            // the point of the owner's report — so a vertical capture and a
            // panorama keep the row one height and the grid never reflows
            // around whichever shape arrived last. The quiet plate under the
            // letterboxed picture makes its bands read as the frame they are.
            // S8: the picture reads the store's REDUCED decode — one decode at
            // the width this cell paints, cached per entry and size — while
            // the full read below it (the drag layer, the pick, the context
            // menu) stays on `model.image(for:)`, the road that hands out the
            // real capture. The letterbox rect keys on the thumbnail's own
            // pixels, which ImageIO produced with the capture's ratio.
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(0.06))
                if let image = model.thumbnail(for: entry, boxWidth: box.width) {
                    let rect = CaptureHistoryThumbnail.imageRect(
                        forImageSize: CGSize(width: image.width, height: image.height),
                        inBox: box
                    )
                    Image(nsImage: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
                        .resizable()
                        .frame(width: rect.width, height: rect.height)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: box.width, height: box.height)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            // S2: the picture expands to 1.02 under the pointer, and stays
            // flat when the user asked for less motion.
            .scaleEffect(state.thumbnailScale(reduceMotion: reduceMotion))
            .animation(.easeOut(duration: 0.12), value: state)
            metadataLine
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(plate)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(plateBorder, lineWidth: 2)
        )
        // T13/R18: the drag-off lives above the row when its entry has
        // readable pixels — the card's own PNG payload (the shared
        // StareCore source), the copy action the owner asked for. The row
        // presses then belong to the drag view (CaptureHistoryDragView's
        // doc): its mouseUp picks, its mouseDragged copies — so the tap
        // gesture keeps only the rows without pixels (an unreadable entry
        // still picks, it just has nothing to drag), where it remains the
        // only click road.
        // The layer is always there and reads the full capture only when a
        // press turns into a drag or a pick: gating it on the image meant a
        // full-resolution decode per row before the panel could open.
        .overlay {
            CaptureHistoryDragLayer(
                fullImage: { model.image(for: entry) },
                historyFileName: entry.fileName,
                isArmedForDelete: model.isArmedForDelete(entry),
                // T7/S10 (the verifier's first advisory): a pinned row
                // offers NO × — the control's every click is refused, and
                // the context menu is the door that names the reason, so
                // the two agree by the × simply not being there.
                offersDeleteControl: !model.isPinned(entry),
                onHoverChange: { isHovering = $0 },
                // S2: the × runs the SAME two-click arming the menu's
                // Delete runs, and the sheet stays open over it.
                onDelete: { model.armOrConfirmCellDelete(at: index) },
                onPick: { model.pick(at: index) }
            )
        }
        // The right-click menu (S2): built from the model's item list — the
        // ONE shape the tests pin. It works on the clicked cell's own entry,
        // whether that cell is the selection or not.
        .contextMenu {
            ForEach(model.menuItems(for: index)) { item in
                Button(item.title) {
                    item.perform()
                }
                .disabled(!item.isEnabled)
            }
        }
    }

    /// S4: the armed cell replaces its whole metadata line with the
    /// confirmation — the capsule that used to cover the picture is gone, and
    /// the image stays whole.
    private var metadataLine: some View {
        HStack(spacing: 6) {
            if let confirmation = state.confirmDeleteText {
                Text(confirmation)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            } else {
                Text(dateLabel)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if state.showsPixelSize {
                    Spacer(minLength: 4)
                    Text(pixelSize)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .font(.caption2)
        .frame(width: box.width, alignment: .leading)
    }

    /// The cell's date read (S3): the time under a section header, or how long
    /// ago under the relative style.
    private var dateLabel: String {
        CaptureHistoryDateLabels.cellLabel(for: entry.date, style: model.dateStyle)
    }

    /// The capture's pixel size, shown only on hover or on the selected cell.
    private var pixelSize: String {
        "\(entry.pixelWidth)×\(entry.pixelHeight)"
    }

    /// The plate under the cell (S2, S4): a soft wash on hover, the accent on
    /// the selection, red on an armed delete.
    private var plate: Color {
        switch state {
        case .armed: return Color.red.opacity(0.14)
        case .selected: return Color.accentColor.opacity(0.18)
        case .hover: return Color.primary.opacity(0.06)
        case .idle: return .clear
        }
    }

    /// S4: the armed cell's 2 pt border, in the same red the plate wears.
    private var plateBorder: Color {
        switch state {
        case .armed: return .red
        case .selected: return .accentColor
        case .hover, .idle: return .clear
        }
    }
}

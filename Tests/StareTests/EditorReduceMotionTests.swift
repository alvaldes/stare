import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// T3/S3 (E9): Reduce Motion. With it on, the editor's zoom and pan jump to
/// the final state with nothing between, and the background panel — the ONE
/// panel presentation the editor drives itself — comes up in place instead
/// of sliding. Today nothing in the editor consults the OS setting: the
/// probe is the seam (its production default reads the live `NSWorkspace`
/// flag, the same direct read the capture card's hover fade makes), and the
/// panel's pop carries the decision on the NSPopover the content presents.
///
/// The tests read what the code actually publishes: the probe's fixed truth,
/// the decision the presentation maps onto `NSPopover.animates`, and the
/// presented popover on the real route (a live window over the state's ONE
/// truth R23 keeps). Zoom and pan are pinned to the state the canvas already
/// publishes — `viewportState`, the answer ⌘0 and the readout draw from.
@MainActor
final class EditorReduceMotionTests: XCTestCase {

    // MARK: - Fixtures

    private static func solidImage(width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// A real editor in a real window, on screen, so a popover can genuinely
    /// present inside it — the route the app takes, never a synthetic one.
    private func liveEditor() throws -> (CaptureEditorWindow, CaptureEditorContent) {
        let window = CaptureEditorWindow(
            image: Self.solidImage(width: 200, height: 140)!,
            capture: .standard,
            redactionStyle: .blur,
            onDeliver: nil) { _ in }
        window.confineToPrimaryScreen()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // One runloop turn: the order-in has to land before a popover's
        // show can anchor — same reason the existing window fixtures run
        // their turns before the next step.
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let content = try XCTUnwrap(
            window.contentView as? CaptureEditorContent,
            "the editor window hosts the content")
        return (window, content)
    }

    private func gKey(in window: NSWindow, characters: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 0))
    }

    /// A canvas over a plain window, the way the zoom tests scale their view:
    /// the bounds are set, no live window needed — the gestures run headless.
    private func headlessCanvas() throws -> CaptureEditorCanvas {
        let canvas = CaptureEditorCanvas(image: Self.solidImage(width: 400, height: 300)!)
        canvas.state = EditorState()
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return canvas
    }

    // MARK: - The probe (the ONE consul for the editor)

    /// S3: the probe's production default IS the OS's own flag, read live —
    /// and a test hands `fixed` truths that flip Reduce Motion on and off
    /// without a live OS setting.
    func testTheReduceMotionProbeReadsTheLiveOSSettingAndFlipsFixedForATest() {
        XCTAssertEqual(
            EditorAccessibility.ReduceMotion.system.isOn,
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            "the production default reads the real NSWorkspace flag")
        XCTAssertTrue(EditorAccessibility.ReduceMotion.fixed(true).isOn)
        XCTAssertFalse(EditorAccessibility.ReduceMotion.fixed(false).isOn)
        XCTAssertEqual(EditorAccessibility.ReduceMotion.fixed(true), .fixed(true))
    }

    /// S3: the panel's pop slides only when Reduce Motion is off. With it on
    /// the NSPopover's `animates` must go to false — the panel comes up in
    /// place — and the OFF pace keeps the system's animation untouched (S6).
    func testTheBackgroundPanelAnimatesOnlyWithoutReduceMotion() {
        XCTAssertFalse(
            EditorAccessibility.backgroundPanelAnimates(with: .fixed(true)),
            "Reduce Motion on: the panel comes up in place — no slide")
        XCTAssertTrue(
            EditorAccessibility.backgroundPanelAnimates(with: .fixed(false)),
            "Reduce Motion off: the system's own pop stays as it has always been (S6)")
    }

    // MARK: - The panel's pop on the real route

    /// S3: on the live route — a real editor window, the state ONE truth
    /// R23 keeps — Reduce Motion on presents the panel WITHOUT animation:
    /// the built popover, `animates == false`, in one place.
    func testThePanelPopsInPlaceUnderReduceMotion() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(true)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(
            content.backgroundPopover,
            "the opened state presents the panel's popover through the content")
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown, "the panel is UP on the presented popover")
        XCTAssertFalse(popover.animates, "Reduce Motion on: no slide")
        XCTAssertEqual(
            popover.contentSize.width, EditorBackgroundControl.panelWidth, accuracy: 2,
            "the panel's own width, ready at once")
        XCTAssertEqual(popover.behavior, .transient, "the dismissal style the chrome's binding gave the pop")
        // background-tool S7.1: opening the panel focuses nothing — no ring
        // on the Presets menu.
        let panelWindow = try XCTUnwrap(popover.contentViewController?.view.window)
        XCTAssertTrue(
            panelWindow.firstResponder === panelWindow || panelWindow.firstResponder == nil,
            "no control holds the focus when the panel opens (got \(String(describing: panelWindow.firstResponder)))")
    }

    /// background-tool S9: over the open panel the pointer is the plain
    /// arrow, never the armed tool's glyph — the canvas under the popover
    /// kept re-asserting the tool on every move.
    func testThePointerOverTheOpenPanelIsTheArrowNotTheTool() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.state.tool = .pen
        content.fixedReduceMotion = .fixed(true)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        let panelWindow = try XCTUnwrap(popover.contentViewController?.view.window)
        let canvasOnScreen = window.convertToScreen(
            content.canvas.convert(content.canvas.bounds, to: nil))
        let overlap = panelWindow.frame.intersection(canvasOnScreen)
        guard !overlap.isNull, overlap.width > 4, overlap.height > 4 else {
            throw XCTSkip("the panel does not cover the canvas on this screen")
        }
        let point = window.convertPoint(fromScreen: CGPoint(x: overlap.midX, y: overlap.midY))
        XCTAssertTrue(
            content.canvas.cursor(atWindowPoint: point) === NSCursor.arrow,
            "under the open panel the canvas answers the arrow")
        XCTAssertTrue(content.cursor(atWindowPoint: point) === NSCursor.arrow)
    }

    /// S3 + S6: without Reduce Motion the live pop keeps the system's
    /// animation — exactly the appearance the panel showed when the
    /// chrome's `.popover` carried it — and closing the state takes the pop
    /// down (R23's one state, two ways in).
    func testThePanelKeepsTheSystemPopWithoutReduceMotion() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(false)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        XCTAssertTrue(popover.animates, "S6: the OFF pace is the system's own animation, unchanged")
        content.state.showsBackgroundPanel = false
        // The OFF pop fades its way down (the system's animation, S6): give
        // the close a runloop turn before reading the state.
        for _ in 0..<20 where popover.isShown {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertFalse(popover.isShown, "the closed state takes the panel down")
        XCTAssertFalse(content.state.showsBackgroundPanel)
    }

    /// R23 on the route the panel now rides: G opens and closes — one key,
    /// one panel, one state.
    func testGOnTheLiveWindowOpensAndClosesThePanelThroughThePresentation() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(true)
        content.canvas.keyDown(with: try gKey(in: window, characters: "g"))
        XCTAssertTrue(content.state.showsBackgroundPanel, "R23: G opens the panel")
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown, "the state opened it on the presented popover")
        content.canvas.keyDown(with: try gKey(in: window, characters: "g"))
        XCTAssertFalse(content.state.showsBackgroundPanel, "R23: G again closes it")
        XCTAssertFalse(popover.isShown, "the closed state took the pop down")
    }

    /// The same ONE state, but through the programmatic close of a
    /// transient popover (an outside click closes NSPopovers on macOS): the
    /// dismissal reports back into the field, so the pill's marking, the
    /// G toggle and the pop never disagree.
    func testATransientDismissalReportsBackIntoTheSameState() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(true)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        popover.close()
        XCTAssertFalse(
            content.state.showsBackgroundPanel,
            "the pop's dismissal is the same panel state, so nothing proposes a second opening")
        XCTAssertNil(content.backgroundPopover, "the presenter forgets the closed popover")
    }

    /// The production consult on the REAL route: with no fixed truth — what
    /// production hands in — the panel's pop reads the live OS setting at
    /// the moment of presentation, and `animates` answers the inverse of
    /// it on the presented popover itself, not only on the probe's value.
    func testWithoutAFixedTruthThePresentedPopCarriesTheLiveOSSetting() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        XCTAssertNil(content.fixedReduceMotion, "production leaves the fixed truth unset")
        let live = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        XCTAssertEqual(
            content.reduceMotion.isOn, live,
            "the consult reads the live NSWorkspace flag, never a hardwired default")
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        XCTAssertEqual(
            popover.animates, !live,
            "the presented pop rides the live pace, not a hardwired one")
    }

    /// The presented pop anchors to the Background button's OWN cell (E11/S5)
    /// — a cell the toolbar measures from its own layout — never the
    /// whole chrome the binding used to hang from. The measured rect is the
    /// one the live popover presents from, strictly inside the chrome, and
    /// the panel keeps its own height from the first point (the S3 half).
    func testThePresentedPopAnchorsAtTheBackgroundCellAndCarriesThePanelsOwnHeight() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(true)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        let chromeBounds = content.chrome.bounds
        XCTAssertFalse(chromeBounds.isEmpty, "the chrome is laid out on screen")
        XCTAssertGreaterThan(
            chromeBounds.width, chromeBounds.height * 4,
            "the anchor test reads a one-row bar, not some other shape")
        let anchor = popover.positioningRect
        XCTAssertNotEqual(
            anchor, chromeBounds,
            "the pop anchors to the Background button's own cell — never the whole bar again")
        XCTAssertTrue(
            chromeBounds.minX < anchor.minX && anchor.maxX < chromeBounds.maxX
                && chromeBounds.minY < anchor.minY && anchor.maxY < chromeBounds.maxY,
            "the anchor is a cell strictly inside the chrome row: \(anchor)")
        XCTAssertLessThan(anchor.width, 40, "the anchor is one button cell, not a stretch of the bar")
        XCTAssertLessThan(anchor.height, 40, "the anchor is one button cell, not a stretch of the bar")
        // The reported cell is vertically centred in the one row (S4): a
        // .minY edge there is the anchor the user's eye is on — the button
        // itself — and a lost flip can never fake the double span the
        // conversion runs through.
        XCTAssertEqual(
            anchor.midY, chromeBounds.midY, accuracy: 2,
            "the cell rides the row it belongs to — the bar's one row")
        let panel = EditorBackgroundControl(state: content.state, capture: content.canvas.image)
        let controller = NSHostingController(rootView: panel)
        controller.sizingOptions = [.intrinsicContentSize]
        XCTAssertEqual(
            popover.contentSize.height, controller.view.fittingSize.height, accuracy: 1,
            "the pop's height is the panel's own folded height, ready at once")
    }

    /// The anchor is ONE measured cell that tracks its button (E11/S5): a
    /// resize crowds the bar (its fitting width is more than the window
    /// then gives it), the row re-lays and the cell moves — and a fresh
    /// presentation must read the live cell, never the pre-resize origin.
    func testTheAnchorFollowsTheBackgroundCellAcrossAResize() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(true)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        let chromeBounds = content.chrome.bounds
        let first = popover.positioningRect
        XCTAssertEqual(first.width, 26, accuracy: 1, "the anchor is one cell wide")
        XCTAssertEqual(first.height, 26, accuracy: 1, "the anchor is one cell tall")

        // Crowd the bar: the window hands the row less than its fitting
        // width, so the row re-lays and the cell moves with it.
        let tall = window.contentView?.bounds.height ?? 0
        window.setContentSize(CGSize(width: 900, height: tall))
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertGreaterThan(
            content.chrome.fittingSize.width, 900,
            "the bar really wanted more room than the crowded window gave it")
        XCTAssertEqual(content.chrome.bounds.width, 900, "the resize reached the row")
        XCTAssertEqual(
            content.chrome.bounds.midY, chromeBounds.midY, accuracy: 2,
            "the squeeze moved the width, not the row")

        // Re-present: the pop anchors from the LIVE cell again.
        content.state.showsBackgroundPanel = false
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        content.state.showsBackgroundPanel = true
        for _ in 0..<20 where !(content.backgroundPopover?.isShown ?? false) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let reappeared = try XCTUnwrap(
            content.backgroundPopover, "the re-presentation after the resize must show")
        XCTAssertTrue(reappeared.isShown)
        let second = reappeared.positioningRect
        XCTAssertNotEqual(
            second, first,
            "the resize moved the cell, and the new presentation moved with it")
        XCTAssertEqual(second.width, 26, accuracy: 1, "still one cell wide")
        XCTAssertEqual(second.height, 26, accuracy: 1, "still one cell tall")
        XCTAssertEqual(
            second.midY, content.chrome.bounds.midY, accuracy: 2,
            "the cell still rides the row")
        XCTAssertLessThan(
            second.minX, first.minX,
            "the anchor followed the live cell left, never the pre-resize origin")
    }

    /// The anchor holds WITHOUT a title bar: the same content in a
    /// borderless window — where the frame's height IS the content's —
    /// presents from the same cell in the same chrome-local place, so the
    /// conversion the titled window's anchor rides is not hiding behind a
    /// title bar offset.
    func testTheAnchorHoldsWithoutATitleBar() throws {
        let content = CaptureEditorContent(
            image: Self.solidImage(width: 200, height: 140)!,
            capture: .standard,
            redactionStyle: .blur)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: content.preferredSize),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = content
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        XCTAssertTrue(
            window.styleMask.contains(.borderless),
            "the fixture is the no-title-bar window the premise rests on")
        XCTAssertEqual(
            window.frame.height, window.contentLayoutRect.height, accuracy: 0.5,
            "borderless: the frame and the layout rect agree — no title strip")
        content.fixedReduceMotion = .fixed(true)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        let anchor = popover.positioningRect
        let chromeBounds = try XCTUnwrap(content.chrome).bounds
        XCTAssertEqual(anchor.width, 26, accuracy: 1, "one cell wide, with no title bar in the way")
        XCTAssertEqual(anchor.height, 26, accuracy: 1, "one cell tall, with no title bar in the way")
        XCTAssertTrue(
            chromeBounds.minX < anchor.minX && anchor.maxX < chromeBounds.maxX,
            "the anchor is a cell inside the chrome row, not its edge: \(anchor)")
        XCTAssertEqual(
            anchor.midY, chromeBounds.midY, accuracy: 2,
            "the cell rides the row's middle with no title to shift it")
    }

    /// The bug the late field write had: with the animated close still in
    /// flight, a G press read a still-true field, wrote it false, and the
    /// intended OPEN was swallowed. The field must flip when the close is
    /// REQUESTED, so G during the close settles the panel open.
    func testAGToggleDuringTheAnimatedCloseStillOpensThePanel() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        content.fixedReduceMotion = .fixed(false)
        content.state.showsBackgroundPanel = true
        let popover = try XCTUnwrap(content.backgroundPopover)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(popover.isShown)
        popover.close()
        // What an outside click does: a G press while the animated close is
        // still settling — the field reads still-shown, so the toggle means
        // OPEN.
        content.state.showsBackgroundPanel.toggle()
        // Bounded pump past the old close's animation: the reopened pop must
        // show. Same bounded-wait shape the panel tests above use.
        for _ in 0..<20 where !(content.backgroundPopover?.isShown ?? false) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(
            content.state.showsBackgroundPanel,
            "G during the animated close reopens the panel — the close already moved the field down when it was requested")
        let reopened = try XCTUnwrap(
            content.backgroundPopover, "the toggle's open must not be swallowed")
        XCTAssertTrue(reopened.isShown, "the panel is back up")
    }

    /// A windowless editor (the render checks, the detached fixtures) keeps
    /// the state honest with no pop to ride: the presentation stands down
    /// instead of presenting from nowhere.
    func testAWindowlessEditorKeepsTheStateWithoutPresentingAnything() {
        let content = CaptureEditorContent(
            image: Self.solidImage(width: 40, height: 20)!,
            capture: .standard,
            redactionStyle: .blur)
        content.state.showsBackgroundPanel = true
        XCTAssertTrue(content.state.showsBackgroundPanel, "the state moved as it always did (R23's truth is state, not the pop)")
        XCTAssertNil(content.backgroundPopover, "nothing presented from a windowless content")
        content.state.showsBackgroundPanel = false
        XCTAssertNil(content.backgroundPopover, "and the close of the state is quiet too")
    }

    // MARK: - S3's first clause: the viewport jumps

    /// S3: with Reduce Motion on, zoom lands on its final value in one
    /// step — the pace Reduce Motion keeps, which is the pace the editor's
    /// viewport has always moved at (S6: no animation to remove, none added).
    func testWithReduceMotionTheZoomLandsOnItsFinalStateInOneStep() throws {
        let canvas = try headlessCanvas()
        XCTAssertEqual(canvas.viewportState, .identity, "the fixture starts at the fit")
        canvas.applyZoom(EditorViewport.zoomStep, anchoredAt: CGPoint(x: 150, y: 100))
        XCTAssertEqual(
            canvas.viewportState.zoom,
            min(EditorViewport.minZoom * EditorViewport.zoomStep, EditorViewport.maxZoom),
            "one gesture, the final zoom, nothing in between")
        canvas.applyZoom(EditorViewport.zoomStep, anchoredAt: CGPoint(x: 150, y: 100))
        XCTAssertEqual(
            canvas.viewportState.zoom,
            min(EditorViewport.minZoom * EditorViewport.zoomStep * EditorViewport.zoomStep, EditorViewport.maxZoom),
            "and the next gesture lands on ITS final value the same way")
    }

    /// S3: pan lands where the gesture's delta says, in one step, and the
    /// ⌘0 reset jumps back to the fit in the same single move.
    func testWithReduceMotionThePanAndTheResetLandInOneStep() throws {
        let canvas = try headlessCanvas()
        canvas.applyZoom(EditorViewport.zoomStep, anchoredAt: CGPoint(x: 150, y: 100))
        let zoomed = canvas.viewportState
        canvas.pan(byPointerDelta: CGSize(width: 12, height: 7))
        let panned = canvas.viewportState
        XCTAssertEqual(panned.pan.width, zoomed.pan.width + 12, accuracy: 0.6, "pan: one step, the delta")
        XCTAssertEqual(panned.pan.height, zoomed.pan.height + 7, accuracy: 0.6)
        canvas.resetViewport()
        XCTAssertEqual(canvas.viewportState, .identity, "⌘0: one move back to the fit — the final state, no replay")
    }


}

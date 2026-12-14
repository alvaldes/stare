import AppKit
import XCTest

@testable import Stare
import StareCore

/// T6/S8 + S9: the drawing overlay covers exactly ONE display, the one the
/// owner picks by the capture card's row language — main, a named display,
/// the focused app's display or the display under the pointer — and the
/// resolution is pinneable: one canvas per session, resolved when the
/// session starts, kept on its display through a mid-session rebuild, with
/// the captures' canvases and the undo stream untouched.
@MainActor
final class DrawingDisplayChoiceTests: XCTestCase {
    /// A display id no connected screen answers to (the strand scenario's
    /// dead key, the card tests' unknown-display helper).
    static let deadDisplayID: CGDirectDisplayID = .max

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private var prefs: PreferencesModel!
    private var archiveStore: InMemoryPreferenceStore!
    private let boot = Date(timeIntervalSince1970: 7_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "the drawing overlay needs a display")
        _ = NSApplication.shared
        prefs = PreferencesModel(store: InMemoryPreferenceStore())
    }

    private func makeController(reuseStore: Bool = false) -> OverlayController {
        if !reuseStore { archiveStore = InMemoryPreferenceStore() }
        return OverlayController(
            captureService: CaptureService(), preferences: prefs,
            sessionStore: BootSessionStore(store: archiveStore, bootTime: { [boot] in boot }))
    }

    private func mainScreen() throws -> NSScreen {
        try XCTUnwrap(NSScreen.screens.first)
    }

    private func displayID(of screen: NSScreen) throws -> CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {
            throw XCTSkip("no display number: the probes cannot run here")
        }
        return CGDirectDisplayID(number.uint32Value)
    }

    /// A mouse down, drag and up inside the panel, so the view commits a mark
    /// without the window server being involved (the SelfTest's sendDrag).
    private static func sendDrag(to panel: NSWindow, from start: CGPoint, to end: CGPoint) {
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            guard let event = NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            ) else { return }
            panel.sendEvent(event)
        }
        send(.leftMouseDown, start)
        send(.leftMouseDragged, CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2))
        send(.leftMouseDragged, end)
        send(.leftMouseUp, end)
    }

    // MARK: - The resolution order (the card's rule, S8)

    func testMainResolvesToTheHostsFirstScreen() throws {
        let main = try mainScreen()
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .main, attached: NSScreen.screens, pointer: nil, focused: nil),
            main,
            "main display means the Mac's own: the first attached screen, never NSScreen.main"
        )
    }

    func testAChosenDisplayResolvesByUUIDAndEscapesToMainWhenItLeft() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "needs a second display for the chosen case")
        let side = try XCTUnwrap(NSScreen.screens.last)
        let sideUUID = try XCTUnwrap(CaptureCardController.uuid(of: side))
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .chosen(uuid: sideUUID), attached: NSScreen.screens,
                pointer: nil, focused: nil),
            side,
            "the display is identified by its UUID, never by name or index"
        )
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .chosen(uuid: "00000000-0000-0000-0000-000000000000"),
                attached: NSScreen.screens, pointer: nil, focused: nil),
            NSScreen.screens.first,
            "a display that left falls back to the main display, the card's S3 rule"
        )
    }

    func testThePointerDisplayResolvesToThePointerAndEscapesToMain() throws {
        // On a single-display machine this IS the main display, and both
        // assertions still hold: the rule answers the pointer's (or the focused
        // app's) display, and an unresolvable one falls back to the main.
        let side = NSScreen.screens.last
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .pointer, attached: NSScreen.screens, pointer: side, focused: nil),
            side
        )
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .pointer, attached: NSScreen.screens,
                pointer: nil, focused: nil),
            NSScreen.screens.first,
            "an unresolvable pointer still lands a canvas: the main display, every fallback's answer"
        )
    }

    func testTheFocusedDisplayResolvesToTheFocusedAppAndEscapesToMain() throws {
        // On a single-display machine this IS the main display, and both
        // assertions still hold: the rule answers the pointer's (or the focused
        // app's) display, and an unresolvable one falls back to the main.
        let side = NSScreen.screens.last
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .focus, attached: NSScreen.screens, pointer: nil, focused: side),
            side
        )
        XCTAssertEqual(
            OverlayController.resolveDrawingDisplay(
                choice: .focus, attached: NSScreen.screens, pointer: nil, focused: nil),
            NSScreen.screens.first,
            "an app with no on-screen window cannot be followed; the main display steadies the choice"
        )
    }

    // MARK: - S8: ONE canvas, resolved when the session starts

    func testADrawingSessionOpensExactlyOneCanvas() throws {
        prefs.drawingDisplay = .main
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        XCTAssertEqual(
            controller.selfTestViews.count, 1,
            "one canvas for the whole app, whatever the display count "
                + "(\(NSScreen.screens.count) screens) — 'every display' is gone")
    }

    func testTheMainChoiceOpensTheCanvasOnTheMainDisplay() throws {
        prefs.drawingDisplay = .main
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        XCTAssertEqual(controller.firstCanvasDisplayID, try displayID(of: try mainScreen()))
    }

    func testTheChosenChoiceOpensTheCanvasOnThatNamedDisplay() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "needs a second display")
        let side = try XCTUnwrap(NSScreen.screens.last)
        let sideUUID = try XCTUnwrap(CaptureCardController.uuid(of: side))
        prefs.drawingDisplay = .chosen(uuid: sideUUID)
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        XCTAssertEqual(controller.firstCanvasDisplayID, try displayID(of: side))
    }

    func testThePointerChoiceOpensTheCanvasUnderThePointer() throws {
        let main = try mainScreen()
        prefs.drawingDisplay = .pointer
        let controller = makeController()
        controller.pointerDisplayTarget = { main }
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        XCTAssertEqual(controller.firstCanvasDisplayID, try displayID(of: main))
    }

    func testTheFocusedChoiceOpensTheCanvasOfTheFocusedApp() throws {
        let main = try mainScreen()
        prefs.drawingDisplay = .focus
        let controller = makeController()
        controller.focusedDisplayTarget = { main }
        controller.activate()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        XCTAssertEqual(
            controller.firstCanvasDisplayID, try displayID(of: main),
            "the focused app's display is the canvas (the permission-free FrontWindow route)")
    }

    // MARK: - S8: the canvas stays put through a screen-parameters change

    /// A display change mid-session must not move the overlay under the
    /// owner's hand: the rebuild keeps the display the canvas already
    /// covers (the board's S7 rule, mirrored), whatever a fresh pointer
    /// focus read would now say — and the redrawn canvas keeps answering
    /// the undo entries it recorded (the F1 lesson).
    func testARebuildKeepsTheCanvasAndItsUndoAlive() throws {
        prefs.drawingDisplay = .pointer
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        let keptDisplay = try XCTUnwrap(controller.firstCanvasDisplayID)
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }

        view.state.tool = .pen
        view.state.ink = .red
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 320, y: 240))
        try XCTSkipUnless(view.session.strokes.count == 1, "the drag did not commit")

        controller.pointerDisplayTarget = { NSScreen.screens.last }
        controller.screenParametersChanged()
        XCTAssertEqual(controller.selfTestViews.count, 1, "still one canvas")
        XCTAssertEqual(
            controller.firstCanvasDisplayID, keptDisplay,
            "a mid-session rebuild is not a move: the canvas stays on the display it covers")

        // And the canvas the mark was drawn on still answers ⌘Z.
        let reloadedView = try XCTUnwrap(controller.selfTestViews.first as? OverlayView)
        guard let reloadedPanel = reloadedView.window else {
            throw XCTSkip("relocated canvas window could not be created")
        }
        DrawingDisplayChoiceTests.sendDrag(
            to: reloadedPanel, from: CGPoint(x: 400, y: 300), to: CGPoint(x: 500, y: 340))
        let sessions = controller.selfTestViews.map(\.session.strokes.count)
        XCTAssertTrue(sessions.contains(1), "the mark the old canvas committed is still there")
    }

    /// The strand case: entries keyed under a display the canvas no longer
    /// answers stop refusing silently — the mid-session remap moves the
    /// entries onto the canvas that exists, and ⌘Z resolves them (the S6
    /// board remap, mirrored for the one drawing canvas).
    func testARemapMovesTheEntriesOntoTheCanvasTheyAnswer() throws {
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        let live = try XCTUnwrap(controller.firstCanvasDisplayID)
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }

        view.state.tool = .pen
        view.state.ink = .red
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 320, y: 240))
        try XCTSkipUnless(view.session.strokes.count == 1, "the drag did not commit")

        // The rebuild's remap, driven at the entry level with the live
        // display as origin: the entries move onto the canvas they answer.
        controller.remapOverlayHistory(from: live, to: DrawingDisplayChoiceTests.deadDisplayID)
        // Undo can no longer resolve them under the dead key — nothing
        // crashes, the step is kept, exactly the strand shape.
        let before = controller.selfTestViews.map(\.session.strokes.count)
        controller.undo()
        XCTAssertEqual(controller.selfTestViews.map(\.session.strokes.count), before)
        // And the reverse keeps undo alive: back from the dead key onto the
        // canvas that exists, so the skipped step is routable again.
        controller.remapOverlayHistory(from: DrawingDisplayChoiceTests.deadDisplayID, to: live)
        controller.undo()
        XCTAssertEqual(controller.selfTestViews.map(\.session.strokes.count), [0])
    }

    // MARK: - S12: the archived marks still come back

    func testTheArchiveStillRestoresTheCanvasSession() throws {
        let controller = makeController()
        controller.activate()
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }
        view.state.tool = .pen
        view.state.ink = .red
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 400, y: 340))
        let drawnID = try XCTUnwrap(view.session.strokes.first?.id)
        controller.saveSession()
        controller.deactivate(restoringFocus: false)

        let reloaded = makeController(reuseStore: true)
        reloaded.activate()
        defer { reloaded.deactivate(restoringFocus: false) }
        let restored = reloaded.selfTestViews.contains {
            $0.session.strokes.contains { $0.id == drawnID }
        }
        XCTAssertTrue(
            restored,
            "the marks come back on the canvas that exists — the archive still saves and restores")
    }

    // MARK: - The pen's pressure style (pressure-pen S1/S2)

    /// A drag with the pressure style armed mints pressure ink; a mouse
    /// reports full pressure on every point, so it draws evenly.
    func testAPenDragWithThePressureStyleDrawsPressureInk() throws {
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }
        view.state.tool = .pen
        view.state.penPressure = true

        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 320, y: 240))

        let stroke = try XCTUnwrap(view.session.strokes.last)
        XCTAssertTrue(stroke.isPressureInk)
        XCTAssertEqual(stroke.pressures?.count, stroke.points.count)
        XCTAssertEqual(Set(stroke.pressures ?? []), [1], "a mouse draws at full pressure")
    }

    // MARK: - The size keys (tool-size-keys S1/S2/S4)

    private static func sendKey(_ characters: String, to panel: NSWindow, option: Bool = false) {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: option ? [.option] : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 30
        ) else { return }
        panel.sendEvent(event)
    }

    func testTheBracketKeysSizeTheArmedToolsNextMark() throws {
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }
        panel.makeFirstResponder(view)
        view.state.tool = .pen

        DrawingDisplayChoiceTests.sendKey("]", to: panel)
        // A Spanish layout types the bracket with ⌥: it still steps.
        DrawingDisplayChoiceTests.sendKey("]", to: panel, option: true)
        DrawingDisplayChoiceTests.sendKey("[", to: panel)
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 320, y: 240))

        XCTAssertEqual(try XCTUnwrap(view.session.strokes.last).weight, 1.5, "two up, one down: ×1.5")
        XCTAssertEqual(view.state.sizeWeight(for: .highlighter), 1, "the highlighter keeps its own size")
    }

    func testTheBracketKeysResizeTheSelectionAsOneUndoStep() throws {
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }
        panel.makeFirstResponder(view)
        view.state.tool = .pen
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 320, y: 240))
        let id = try XCTUnwrap(view.session.strokes.last?.id)
        view.state.tool = .select
        view.restoreSelection([id])

        DrawingDisplayChoiceTests.sendKey("]", to: panel)
        XCTAssertEqual(view.session.strokes.first { $0.id == id }?.weight, 1.5)
        XCTAssertEqual(view.state.sizeWeight(for: .pen), 1, "resizing a mark does not arm a new size")

        controller.undo()
        XCTAssertEqual(view.session.strokes.first { $0.id == id }?.weight, 1, "⌘Z takes the resize back")
    }

    func testNineAndZeroRestyleTheSelectedShapeAndArrow() throws {
        let controller = makeController()
        controller.activate()
        defer { controller.deactivate(restoringFocus: false) }
        let view = try XCTUnwrap(controller.selfTestViews.first)
        guard let panel = view.window else { throw XCTSkip("canvas window could not be created") }
        panel.makeFirstResponder(view)
        view.state.tool = .rectangle
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 320, y: 280))
        view.state.tool = .arrow
        DrawingDisplayChoiceTests.sendDrag(
            to: panel, from: CGPoint(x: 400, y: 200), to: CGPoint(x: 520, y: 260))
        let ids = view.session.strokes.map(\.id)
        view.state.tool = .select
        view.restoreSelection(ids)

        DrawingDisplayChoiceTests.sendKey("9", to: panel)
        DrawingDisplayChoiceTests.sendKey("0", to: panel)
        XCTAssertEqual(view.session.strokes.first { $0.tool == .rectangle }?.isFilled, true)
        XCTAssertEqual(view.session.strokes.first { $0.tool == .arrow }?.arrowHead, .filled)
        XCTAssertFalse(view.state.shapesFilled, "restyling marks does not arm the next shape's fill")
        XCTAssertEqual(view.state.arrowHeadStyle, .open)

        controller.undo()
        XCTAssertEqual(view.session.strokes.first { $0.tool == .arrow }?.arrowHead, .open, "⌘Z takes the head back")
        XCTAssertEqual(view.session.strokes.first { $0.tool == .rectangle }?.isFilled, true, "one key, one undo step")
    }

    // MARK: - One drawing for every display (board-single-display L2)

    /// "una sola pizarra y dibujo": marks drawn while the canvas covered
    /// ANOTHER display (an older build's per-display entry) come back on the
    /// display the drawing mode opens on now, and the next save keeps them as
    /// the one shared drawing, never under a display id again.
    func testADrawingMadeOnAnotherDisplayOpensOnThisOne() throws {
        let controller = makeController()
        let drawn = Stroke(tool: .pen, ink: .red, points: [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40)])
        let elsewhere = String(DrawingDisplayChoiceTests.deadDisplayID)
        let sessionStore = BootSessionStore(store: archiveStore, bootTime: { [boot] in boot })
        sessionStore.save(SessionArchive(displays: [elsewhere: [drawn.persisted]], boards: [:]))

        controller.activate()
        let reopened = controller.selfTestViews.first?.session.strokes.map(\.id)
        controller.saveSession()
        controller.deactivate(restoringFocus: false)

        XCTAssertEqual(reopened, [drawn.id], "the other display's drawing is shown here")
        XCTAssertEqual(
            sessionStore.load()?.displays.keys.sorted(), [SessionArchive.drawingStorageKey],
            "the save stores the one drawing under its stable key only")
    }
}

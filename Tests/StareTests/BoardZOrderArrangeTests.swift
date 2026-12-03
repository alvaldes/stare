import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T3/T4 (S1, S4, S5): the board's arrange surface and its undo. A right
/// click on the board opens a context menu with EXACTLY the four Excalidraw
/// order actions — Bring Forward ⌘], Send Backward ⌘[, Bring to Front
/// ⌥⌘], Send to Back ⌥⌘[ — disabled when there is no selection or when
/// the move is impossible (the menu appears and never lies), with the four
/// keys acting on the same selection, and every action one step of the
/// global undo stream the marks and the image edits already use.
@MainActor
final class BoardZOrderArrangeTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    // MARK: Helpers

    private func solid(_ width: Int, _ height: Int, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func buttonEvent(
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow, option: Bool = false
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: size.height - point.y),
            modifierFlags: option ? [.option] : [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )
    }

    private func click(_ view: WhiteboardView, window: NSWindow, at point: CGPoint) {
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: point, window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: point, window: window)!)
    }

    private func drag(
        _ view: WhiteboardView, window: NSWindow, from start: CGPoint, to end: CGPoint
    ) {
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: start, window: window)!)
        view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: end, window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: end, window: window)!)
    }

    /// A pen stroke drawn through the view, returned by id. The tool is
    /// switched only for the drag, so the caller's tool survives.
    private func strokeReal(
        _ view: WhiteboardView, window: NSWindow, from: CGPoint, to: CGPoint
    ) -> UUID {
        let previousTool = view.state.tool
        view.state.tool = .pen
        drag(view, window: window, from: from, to: to)
        view.state.tool = previousTool
        return view.board.currentPage.session.strokes.last!.id
    }

    /// An empty-canvas select click: gives the image selection and any mark
    /// selection up, so the arrange state is exactly what the test picks next.
    private func deselect(_ view: WhiteboardView, window: NSWindow) {
        view.state.tool = .select
        click(view, window: window, at: CGPoint(x: 50, y: 560))
        XCTAssertTrue(view.selectedMarkIDs.isEmpty)
        XCTAssertFalse(view.isBoardImageSelected)
    }

    private func selectMark(view: WhiteboardView, window: NSWindow, of id: UUID, at point: CGPoint) {
        view.state.tool = .select
        click(view, window: window, at: point)
        XCTAssertEqual(view.selectedMarkIDs, [id], "the click selects the stroke under it")
    }

    /// A keyboard event for the arrange keys: ⌘] ⌘[ ⌥⌘] ⌥⌘[ — and any
    /// other ⌘-combination the view should still answer. `characters` and
    /// `charactersIgnoringModifiers` carry the bare character, the way AppKit
    /// reports a Command chord.
    private func key(
        _ characters: String, command: Bool = false, option: Bool = false,
        keyCode: UInt16 = 0, shift: Bool = false
    ) -> NSEvent {
        var modifiers: NSEvent.ModifierFlags = []
        if command { modifiers.insert(.command) }
        if option { modifiers.insert(.option) }
        if shift { modifiers.insert(.shift) }
        return NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode
        )!
    }

    private func makeBoardView(tool: Tool = .select) throws
        -> (view: WhiteboardView, board: WhiteboardPages, window: NSWindow) {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed gesture paths cannot run")
        let state = EditorState()
        state.tool = tool
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(origin: .zero, size: size), state: state, board: board, onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (view, board, window)
    }

    // MARK: The menu (S1, S4, L9)

    /// Exactly the four actions, in the spec's order, with their keys — and
    /// nothing else: the board had no context menu before this one.
    func testTheContextMenuCarriesExactlyTheFourActionsWithTheirKeys() throws {
        let (view, _, window) = try makeBoardView()
        defer { window.orderOut(nil) }

        let menu = view.arrangeMenu()
        XCTAssertEqual(menu.numberOfItems, 4, "the four actions and nothing else")
        XCTAssertEqual(
            (0..<4).map { menu.item(at: $0)!.title },
            ["Bring Forward", "Send Backward", "Bring to Front", "Send to Back"]
        )
        XCTAssertEqual(
            (0..<4).map { menu.item(at: $0)!.keyEquivalent },
            ["]", "[", "]", "["]
        )
        XCTAssertEqual(
            (0..<4).map { menu.item(at: $0)!.keyEquivalentModifierMask },
            [NSEvent.ModifierFlags.command, .command, [.option, .command], [.option, .command]]
        )
    }

    /// The right-click menu IS the arrange menu: the same four items, read
    /// off the view the way AppKit asks for a context menu.
    func testARightClickPresentsTheArrangeMenu() throws {
        let (view, _, window) = try makeBoardView()
        defer { window.orderOut(nil) }

        let event = buttonEvent(.rightMouseDown, at: CGPoint(x: 450, y: 300), window: window)!
        let menu = try XCTUnwrap(view.menu(for: event), "the right click carries a menu")
        XCTAssertEqual(menu.numberOfItems, 4)
        XCTAssertEqual(menu.item(at: 0)?.title, "Bring Forward")
        XCTAssertEqual(menu.item(at: 3)?.title, "Send to Back")
    }

    /// No selection, no move: every item is disabled even though the page
    /// carries layers and marks (S4) — the menu always appears and never lies.
    func testWithoutASelectionEveryItemIsDisabled() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80, 1, 0, 0))
        _ = strokeReal(
            view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160)
        )
        XCTAssertEqual(board.zOrder.count, 2, "the page carries an image and a mark")

        deselect(view, window: window)
        let menu = view.arrangeMenu()
        for index in 0..<4 {
            XCTAssertFalse(menu.item(at: index)!.isEnabled, "no selection, no move")
        }
    }

    /// The top of the order cannot go forward: those two items are disabled
    /// and the two back moves stay enabled (S4, the refusal `reorder` runs).
    func testTheTopLayerCannotGoForwardButCanGoBack() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80, 1, 0, 0))
        let bottom = board.currentPage.images[0].id
        view.pasteImage(solid(60, 40, 0, 0, 1))
        let top = board.currentPage.images[1].id
        XCTAssertEqual(board.zOrder, [.image(bottom), .image(top)], "bottom first")
        XCTAssertTrue(view.isBoardImageSelected, "the paste selected the new top layer")

        let menu = view.arrangeMenu()
        XCTAssertFalse(menu.item(at: 0)!.isEnabled, "already at the top: no Bring Forward")
        XCTAssertTrue(menu.item(at: 1)!.isEnabled, "Send Backward exists there")
        XCTAssertFalse(menu.item(at: 2)!.isEnabled, "already at the top: no Bring to Front")
        XCTAssertTrue(menu.item(at: 3)!.isEnabled, "Send to Back exists there")
    }

    /// The bottom of the order cannot go back: those two items are disabled,
    /// the forward moves stay enabled. The selection sits on the BOTTOM image
    /// here — a select click on a point only that layer covers.
    func testTheBottomLayerCannotGoBackButCanGoForward() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80, 1, 0, 0))
        let bottom = board.currentPage.images[0].id
        view.pasteImage(solid(60, 40, 0, 0, 1))
        let top = board.currentPage.images[1].id
        // Move the top layer aside, then click the bottom one's body.
        XCTAssertTrue(board.movePageImage(onLayer: 1, by: CGSize(width: 300, height: 0), clampedTo: CGRect(x: -500, y: -500, width: 2000, height: 2000)))
        click(view, window: window, at: CGPoint(x: 450, y: 300))
        XCTAssertEqual(view.selectedImageIndex, 0, "the click selected the bottom layer")
        XCTAssertTrue(view.isBoardImageSelected)

        let menu = view.arrangeMenu()
        XCTAssertTrue(menu.item(at: 0)!.isEnabled, "Bring Forward exists beneath the top")
        XCTAssertFalse(menu.item(at: 1)!.isEnabled, "already at the bottom: no Send Backward")
        XCTAssertTrue(menu.item(at: 2)!.isEnabled, "Bring to Front exists there")
        XCTAssertFalse(menu.item(at: 3)!.isEnabled, "already at the bottom: no Send to Back")
        XCTAssertEqual(bottom, bottom)
        XCTAssertEqual(top, top)
    }

    /// A pile of one: there is no second place, so all four are disabled.
    func testAPileOfOneDisablesEverything() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80, 1, 0, 0))
        XCTAssertEqual(board.zOrder.count, 1)
        XCTAssertTrue(view.isBoardImageSelected)

        let menu = view.arrangeMenu()
        for index in 0..<4 {
            XCTAssertFalse(menu.item(at: index)!.isEnabled, "no second place to move to")
        }
    }

    /// A mark as the selection answers the same ends — and the middle of the
    /// order can move every way: with three marks, the middle one gets all
    /// four items, and the topmost gets none of the forward pair.
    func testMarksAtTheOrderEndsAnswerTheSameEnds() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(
            view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160)
        )
        let second = strokeReal(
            view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340)
        )
        let third = strokeReal(
            view, window: window, from: CGPoint(x: 500, y: 500), to: CGPoint(x: 540, y: 540)
        )
        XCTAssertEqual(board.zOrder, [.mark(first), .mark(second), .mark(third)])

        selectMark(view: view, window: window, of: second, at: CGPoint(x: 320, y: 320))
        var menu = view.arrangeMenu()
        for index in 0..<4 {
            XCTAssertTrue(menu.item(at: index)!.isEnabled, "the middle mark can move every way")
        }

        selectMark(view: view, window: window, of: third, at: CGPoint(x: 520, y: 520))
        menu = view.arrangeMenu()
        XCTAssertFalse(menu.item(at: 0)!.isEnabled, "topmost mark: no Bring Forward")
        XCTAssertTrue(menu.item(at: 1)!.isEnabled)
        XCTAssertFalse(menu.item(at: 2)!.isEnabled, "topmost mark: no Bring to Front")
        XCTAssertTrue(menu.item(at: 3)!.isEnabled)
    }

    // MARK: The menu acts on what is under the cursor (S4, T7)

    /// With NOTHING selected, a right click on the image selects it the way
    /// a left press would — one kind of selection at a time — and the four
    /// items answer from THAT selection and the order of the moment. The
    /// right click itself never reorders: the page order leaves it exactly
    /// as it was.
    func testARightClickOnAnImageSelectsItAndEnablesItsMoves() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80, 1, 0, 0))
        let bottom = board.currentPage.images[0].id
        view.pasteImage(solid(60, 40, 0, 0, 1))
        let top = board.currentPage.images[1].id
        XCTAssertTrue(board.movePageImage(onLayer: 1, by: CGSize(width: 300, height: 0), clampedTo: CGRect(x: -500, y: -500, width: 2000, height: 2000)))
        click(view, window: window, at: CGPoint(x: 700, y: 80))
        XCTAssertFalse(view.isBoardImageSelected, "the fixture starts with nothing selected")
        XCTAssertTrue(view.selectedMarkIDs.isEmpty)

        let event = buttonEvent(.rightMouseDown, at: CGPoint(x: 450, y: 300), window: window)!
        let menu = try XCTUnwrap(view.menu(for: event), "the right click opens the menu")

        XCTAssertTrue(view.isBoardImageSelected, "the right click selected the image under the cursor")
        XCTAssertEqual(view.selectedImageIndex, 0, "the BOTTOM image is the one the click points at")
        XCTAssertTrue(view.selectedMarkIDs.isEmpty, "one kind of selection at a time")
        XCTAssertTrue(menu.item(at: 0)!.isEnabled, "Bring Forward exists beneath the top")
        XCTAssertFalse(menu.item(at: 1)!.isEnabled, "already at the bottom: no Send Backward")
        XCTAssertTrue(menu.item(at: 2)!.isEnabled, "Bring to Front exists there")
        XCTAssertFalse(menu.item(at: 3)!.isEnabled, "already at the bottom: no Send to Back")
        XCTAssertEqual(
            board.zOrder, [.image(bottom), .image(top)],
            "the right click chose what to arrange, it never arranged"
        )
    }

    /// The same for a mark: the right click selects the mark under the
    /// cursor, and the items answer from that mark's place in the order.
    func testARightClickOnAMarkSelectsItAndEnablesItsMoves() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(
            view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160)
        )
        let second = strokeReal(
            view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340)
        )
        XCTAssertEqual(board.zOrder, [.mark(first), .mark(second)])
        XCTAssertNil(view.selectedMarkID, "nothing selected before the click")

        let event = buttonEvent(.rightMouseDown, at: CGPoint(x: 320, y: 320), window: window)!
        let menu = try XCTUnwrap(view.menu(for: event), "the right click opens the menu")

        XCTAssertEqual(
            view.selectedMarkIDs, [second],
            "the right click selected the mark under the cursor"
        )
        XCTAssertFalse(view.isBoardImageSelected, "one kind of selection at a time")
        XCTAssertFalse(menu.item(at: 0)!.isEnabled, "topmost mark: no Bring Forward")
        XCTAssertTrue(menu.item(at: 1)!.isEnabled, "Send Backward exists there")
        XCTAssertFalse(menu.item(at: 2)!.isEnabled, "topmost mark: no Bring to Front")
        XCTAssertTrue(menu.item(at: 3)!.isEnabled, "Send to Back exists there")
        XCTAssertEqual(
            board.zOrder, [.mark(first), .mark(second)],
            "the right click chose what to arrange, it never arranged"
        )
    }

    /// A right click on empty canvas keeps the selection as it is: with
    /// nothing under the cursor and nothing selected, the items disable
    /// what cannot move and nothing gets selected by accident (S4).
    func testARightClickOnEmptyCanvasSelectsNothingAndDisablesEverything() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80, 1, 0, 0))
        _ = strokeReal(
            view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160)
        )
        XCTAssertEqual(board.zOrder.count, 2)
        deselect(view, window: window)

        let event = buttonEvent(.rightMouseDown, at: CGPoint(x: 700, y: 80), window: window)!
        let menu = try XCTUnwrap(view.menu(for: event), "the right click still opens the menu")

        for index in 0..<4 {
            XCTAssertFalse(menu.item(at: index)!.isEnabled, "nothing under the cursor, no move")
        }
        XCTAssertTrue(view.selectedMarkIDs.isEmpty, "nothing was selected by the click")
        XCTAssertFalse(view.isBoardImageSelected)
        XCTAssertNil(view.selectedImageIndex)
        XCTAssertEqual(board.zOrder.count, 2, "and the page is untouched")
    }

    /// The item DOES its move: the Bring Forward item an enabled menu hands
    /// back performs exactly the reorder on the selection, the path a real
    /// click takes.
    func testTheMenuItemsPerformTheirMoves() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        _ = NSApplication.shared
        let image = solid(100, 80, 1, 0, 0)
        _ = strokeReal(
            view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160)
        )
        _ = strokeReal(
            view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340)
        )
        view.pasteImage(image)
        let pasted = board.currentPage.images[0].id
        XCTAssertEqual(board.zOrder, [.image(pasted), .mark(board.currentPage.session.strokes[0].id), .mark(board.currentPage.session.strokes[1].id)])
        XCTAssertTrue(view.isBoardImageSelected)

        let menu = view.arrangeMenu()
        let item = try XCTUnwrap(menu.item(at: 0))
        XCTAssertTrue(item.isEnabled)
        XCTAssertTrue((item.target as? NSObject) === view)
        XCTAssertTrue(NSApp.sendAction(item.action!, to: item.target, from: item), "the action runs")
        XCTAssertEqual(
            board.zOrder,
            [.mark(board.currentPage.session.strokes[0].id), .image(pasted), .mark(board.currentPage.session.strokes[1].id)],
            "Bring Forward moved the selected image one step"
        )
    }

    // MARK: The keys (S1)

    /// ⌘] — Bring Forward lifts the selected image exactly one step.
    func testCommandRightBracketBringsTheSelectedImageForward() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))
        view.pasteImage(solid(100, 80, 1, 0, 0))
        let image = board.currentPage.images[0].id
        XCTAssertEqual(board.zOrder, [.image(image), .mark(first), .mark(second)])
        XCTAssertTrue(view.isBoardImageSelected, "the paste took the selection")

        view.keyDown(with: key("]", command: true, keyCode: UInt16(30)))

        XCTAssertEqual(board.zOrder, [.mark(first), .image(image), .mark(second)])
    }

    /// ⌥⌘] — Bring to Front lifts the selected image above every mark.
    func testOptionCommandRightBracketBringsTheSelectedImageToFront() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))
        view.pasteImage(solid(100, 80, 1, 0, 0))
        let image = board.currentPage.images[0].id

        view.keyDown(with: key("]", command: true, option: true, keyCode: UInt16(30)))

        XCTAssertEqual(board.zOrder, [.mark(first), .mark(second), .image(image)])
    }

    /// ⌘[ — Send Backward lowers the selected mark exactly one step.
    func testCommandLeftBracketSendsTheSelectedMarkBackward() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))
        XCTAssertEqual(board.zOrder, [.mark(first), .mark(second)])

        selectMark(view: view, window: window, of: second, at: CGPoint(x: 320, y: 320))
        view.keyDown(with: key("[", command: true, keyCode: UInt16(33)))

        XCTAssertEqual(board.zOrder, [.mark(second), .mark(first)])
    }

    /// ⌥⌘[ — Send to Back drops the selected mark beneath every layer.
    func testOptionCommandLeftBracketSendsTheSelectedMarkToBack() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))

        selectMark(view: view, window: window, of: second, at: CGPoint(x: 320, y: 320))
        view.keyDown(with: key("[", command: true, option: true, keyCode: UInt16(33)))

        XCTAssertEqual(board.zOrder, [.mark(second), .mark(first)])
    }

    /// One layer is arranged at a time: with several marks selected, the key
    /// acts on the TOPMOST of them and leaves the rest exactly where they are.
    func testTheKeyActsOnTheTopmostOfASelectedStack() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))
        let third = strokeReal(view, window: window, from: CGPoint(x: 500, y: 500), to: CGPoint(x: 540, y: 540))
        XCTAssertEqual(board.zOrder, [.mark(first), .mark(second), .mark(third)])

        view.restoreSelection([first, second, third])
        view.keyDown(with: key("[", command: true, keyCode: UInt16(33)))

        XCTAssertEqual(
            board.zOrder, [.mark(first), .mark(third), .mark(second)],
            "only the topmost of the selection moved, one step back"
        )
    }

    // MARK: Undo (S5) — through the controller's real ⌘Z / ⇧⌘Z path

    private func makeControllerBoardView() throws -> (OverlayController, WhiteboardView) {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard controller.isBoardActive,
              let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first
        else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        return (controller, view)
    }

    /// An image arrange is ONE step of the same stream: ⌘Z puts the exact
    /// order back and ⇧⌘Z applies it again.
    func testCommandZAndRedoRestoreTheOrderForAnImage() throws {
        let (controller, view) = try makeControllerBoardView()
        defer { controller.toggleBoard() }
        let window = view.window!
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))
        view.pasteImage(solid(100, 80, 1, 0, 0))
        let image = view.board.currentPage.images[0].id
        let original = view.board.zOrder
        XCTAssertEqual(original.count, 3)

        view.keyDown(with: key("]", command: true, option: true, keyCode: UInt16(30)))
        let arranged = view.board.zOrder
        XCTAssertEqual(arranged, [.mark(first), .mark(second), .image(image)])
        XCTAssertEqual(controller.historyEntryCount, 4, "draw, draw, paste, arrange: one step each")

        controller.undo()
        XCTAssertEqual(view.board.zOrder, original, "⌘Z puts the exact order back")

        controller.redo()
        XCTAssertEqual(view.board.zOrder, arranged, "⇧⌘Z reapplies it")
    }

    /// The same for a mark selection.
    func testCommandZAndRedoRestoreTheOrderForAMark() throws {
        let (controller, view) = try makeControllerBoardView()
        defer { controller.toggleBoard() }
        let window = view.window!
        let first = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        let second = strokeReal(view, window: window, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 340))
        let original = view.board.zOrder
        XCTAssertEqual(original, [.mark(first), .mark(second)])

        selectMark(view: view, window: window, of: first, at: CGPoint(x: 140, y: 140))
        view.keyDown(with: key("]", command: true, keyCode: UInt16(30)))
        let arranged = view.board.zOrder
        XCTAssertEqual(arranged, [.mark(second), .mark(first)])
        XCTAssertEqual(controller.historyEntryCount, 3)

        controller.undo()
        XCTAssertEqual(view.board.zOrder, original, "⌘Z puts the exact order back")

        controller.redo()
        XCTAssertEqual(view.board.zOrder, arranged, "⇧⌘Z reapplies it")
    }

    /// An unrelated ⌘-combination the view already answered keeps answering
    /// the same way, selection present and all.
    func testUnrelatedCommandKeysAnswerTheSame() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        _ = strokeReal(view, window: window, from: CGPoint(x: 120, y: 120), to: CGPoint(x: 160, y: 160))
        view.pasteImage(solid(100, 80, 1, 0, 0))
        XCTAssertTrue(view.isBoardImageSelected, "the paste took the selection")

        view.applyZoom(1.6, anchoredAt: CGPoint(x: 450, y: 300))
        XCTAssertGreaterThan(board.currentPage.zoom, 1.5)

        view.keyDown(with: key("0", command: true, keyCode: UInt16(29)))
        XCTAssertEqual(board.currentPage.zoom, 1, "⌘0 still resets pan and zoom")

        view.keyDown(with: key("b", command: true, keyCode: UInt16(11)))
        XCTAssertEqual(board.currentPage.background, .black, "⌘B still flips the background")
        XCTAssertEqual(board.zOrder.count, 2, "and neither key reordered anything")
    }
}

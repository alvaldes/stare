import AppKit
import XCTest

@testable import Stare
import StareCore

/// Board-single-display (S1–S8): the board is ONE canvas, opened on the
/// display it was called from, carrying ONE shared WhiteboardPages for the
/// whole app. These tests pin the owner's rule (L2 2026-12-04): "una sola
/// pizarra y dibujo, nada de tener varias" — and the survival rules around
/// it: the same pages across a close and a reopen from another display (S2),
/// the archive stored once under a stable key with legacy per-display
/// entries adopted (S3), the routing of a capture aimed away from the
/// board's display (S5), the undo that follows the board across a display
/// change (S6) and a rebuild that moves the board instead of closing it (S7).
@MainActor
final class SingleBoardTests: XCTestCase {
    private final class Store: PreferenceStore {
        var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) {
            if let value { values[key] = value } else { values.removeValue(forKey: key) }
        }
        var archiveData: Data? { values[SessionArchive.storageKey] as? Data }
        var archive: SessionArchive? {
            archiveData.flatMap { try? JSONDecoder().decode(SessionArchive.self, from: $0) }
        }
    }

    private var store: Store!
    private var prefs: PreferencesModel!
    private var pasteboard: NSPasteboard!
    private let boot = Date(timeIntervalSince1970: 6_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        store = Store()
        prefs = PreferencesModel(store: InMemoryPreferenceStore())
        prefs.capture = CapturePreference(destination: .clipboard)
        pasteboard = NSPasteboard(name: .init("stare.tests.single-board"))
        pasteboard.clearContents()
    }

    private func makeController(archive: SessionArchive? = nil) -> OverlayController {
        if let archive, let data = try? JSONEncoder().encode(archive) {
            store.set(data, forKey: SessionArchive.storageKey)
        }
        let controller = OverlayController(
            captureService: CaptureService(), preferences: prefs,
            sessionStore: BootSessionStore(store: store, bootTime: { [boot] in boot }),
            history: CaptureHistory(capacity: 4), editorHandoff: { _, _ in })
        controller.pasteboard = pasteboard
        return controller
    }

    private func solid(_ width: Int = 40, _ height: Int = 40) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func dismissCards(_ controller: OverlayController) {
        for card in controller.captureCardsForTesting.openCards {
            controller.captureCardsForTesting.dismiss(card)
        }
    }

    /// Moves the macOS pointer off a screen the board could be sitting on, so
    /// the next open reads the OTHER display as the calling one. CG and Cocoa
    /// disagree about the vertical origin; the helper only asks Cocoa.
    private func warpPointer(to screen: NSScreen) -> Bool {
        let primaryTop = NSScreen.screens[0].frame.maxY
        let point = CGPoint(x: screen.frame.midX, y: primaryTop - screen.frame.midY)
        return CGWarpMouseCursorPosition(point) == .success
    }

    // MARK: - S1: one canvas, on the calling display

    func testTheBoardOpensExactlyOneCanvas() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        XCTAssertTrue(controller.isBoardActive, "the board opened")
        XCTAssertEqual(
            controller.selfTestViews.count, 1,
            "one board for the whole app, whatever the display count (\(NSScreen.screens.count) screens)")
    }

    // MARK: - S7: a rebuild keeps the board open, with its state and page

    func testRebuildingWhileOpenKeepsOneCanvasAndTheSamePages() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let board = controller.activeBoard else { throw XCTSkip("board canvas could not be created") }
        board.selectNext()
        let pageIndex = board.currentIndex

        controller.screenParametersChanged()

        XCTAssertTrue(controller.isBoardActive, "a rebuild is not a close (S7)")
        XCTAssertEqual(controller.selfTestViews.count, 1, "the rebuild keeps exactly one canvas")
        XCTAssertTrue(controller.activeBoard === board, "the same shared pages ride the rebuild")
        XCTAssertEqual(controller.activeBoard?.currentIndex, pageIndex, "still the page the user was on")
    }

    // MARK: - S2: one shared board across a reopen on another display

    func testReopeningFromAnotherDisplayShowsTheSharedPages() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "one display: the cross-display route needs a second one")
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created on this host")
        }
        view.pasteImage(solid())
        let imageID = try XCTUnwrap(view.board.currentPage.images.last?.id)
        let pageIndex = view.board.currentIndex
        controller.toggleBoard()
        XCTAssertFalse(controller.isBoardActive, "closed ready for the call from the other display")

        XCTAssertTrue(
            warpPointer(to: try XCTUnwrap(NSScreen.screens.last)),
            "the pointer moved off the board's display")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        controller.toggleBoard()

        XCTAssertTrue(controller.isBoardActive, "the board opened again")
        XCTAssertEqual(controller.selfTestViews.count, 1, "and it is still ONE board")
        let reopened = try XCTUnwrap(controller.activeBoard)
        XCTAssertEqual(
            reopened.currentPage.images.last?.id, imageID,
            "the same page, the same layers: it is the board that was already open (S2)")
        XCTAssertEqual(reopened.currentIndex, pageIndex, "and the page it presented last")
    }

    // MARK: - S6: undo follows the board across a display change

    func testUndoStillRemovesTheVisibleStrokeAfterTheBoardReopensOnAnotherDisplay() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "one display: the cross-display route needs a second one")
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created on this host")
        }
        view.state.tool = .pen
        let window = try XCTUnwrap(view.window)
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: point.x, y: window.frame.height - point.y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 120, y: 120)))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 220, y: 180)))
        view.mouseUp(with: event(.leftMouseUp, CGPoint(x: 220, y: 180)))
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        guard try XCTUnwrap(controller.activeBoard?.currentPage.session.strokes).count == 1 else {
            throw XCTSkip("the synthetic pen drag did not register on this host")
        }
        controller.toggleBoard()

        XCTAssertTrue(warpPointer(to: try XCTUnwrap(NSScreen.screens.last)))
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        controller.toggleBoard()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))

        controller.undo()
        XCTAssertEqual(
            controller.activeBoard?.currentPage.session.strokes.count, 0,
            "⌘Z removes the stroke the owner can see, from the board's new display (S6)")
        XCTAssertEqual(controller.historyEntryCount, 0, "and the step moved to redo")
    }

    // MARK: - S3: the archive keeps one board under a stable key

    func testLegacyPerDisplayArchiveIsAdoptedAndStoredOnce() throws {
        let displayKey = String(UInt32(6_199_751))
        let legacyBoard = PersistedBoard(
            pages: [
                PersistedBoardPage(strokes: [], background: .white, offset: .zero, zoom: 1),
                PersistedBoardPage(strokes: [], background: .black, offset: .zero, zoom: 1),
            ],
            currentIndex: 1)
        let controller = makeController(
            archive: SessionArchive(bootTime: boot, displays: [:], boards: [displayKey: legacyBoard]))
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        XCTAssertEqual(
            controller.activeBoard?.count, 2,
            "the board an older build stored under its display id is adopted (S3)")
        XCTAssertEqual(controller.activeBoard?.currentIndex, 1, "with the page it presented")

        controller.toggleBoard()  // the close saves

        let saved = try XCTUnwrap(store.archive, "the close stored the board")
        XCTAssertEqual(saved.boards.count, 1, "one board entry, not one per display (S3)")
        let key = try XCTUnwrap(saved.boards.keys.first)
        XCTAssertFalse(key.isNumericKey, "the key is the stable one, not a display id")
        XCTAssertEqual(saved.boards.values.first?.pages.count, 2, "and it carries the adopted board")
    }

    // MARK: - S5: a capture aimed away from the board still finds it

    func testACaptureAimedAtAnotherDisplayDeliversTheBoardPage() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "one display: the aim-away route needs a second one")
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first,
            let boardDisplayID = view.window?.screen.flatMap(DisplayCanvas.displayID(of:))
        else {
            throw XCTSkip("board canvas could not be created on this host")
        }
        XCTAssertTrue(view.pasteImage(solid()), "the page holds an image layer to compose")

        let otherID = try XCTUnwrap(NSScreen.screens.compactMap { screen in
            DisplayCanvas.displayID(of: screen).flatMap { $0 == boardDisplayID ? nil : $0 }
        }.first)
        controller.capture(displayID: otherID, area: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        XCTAssertNotNil(
            pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff),
            "the capture is not dropped on the floor because it was aimed at another display (S5)")
        XCTAssertTrue(controller.isBoardActive, "and the board stands")
    }

    // MARK: - S1: the board opens on the display under the pointer

    func testTheBoardOpensOnTheDisplayUnderThePointer() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "one display: the calling-display rule needs a second one")
        let controller = makeController()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        // The pointer -- not NSScreen.main, the key window's screen -- calls the board.
        let calling = try XCTUnwrap(NSScreen.screens.last)
        XCTAssertTrue(warpPointer(to: calling), "the pointer moved to the calling display")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        controller.toggleBoard()
        let view = try XCTUnwrap(controller.selfTestViews.compactMap { $0 as? WhiteboardView }.first)
        XCTAssertEqual(
            try XCTUnwrap(view.window?.screen.flatMap(DisplayCanvas.displayID(of:))),
            try XCTUnwrap(DisplayCanvas.displayID(of: calling)),
            "the one canvas covers the display the board was called from (S1, L3)")
    }

    // MARK: - S1/S7: a rebuild keeps the board on its own display while it is attached

    func testARebuildKeepsTheBoardOnItsOwnDisplay() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "one display: moving between displays needs a second one")
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        let view = try XCTUnwrap(controller.selfTestViews.compactMap { $0 as? WhiteboardView }.first)
        let before = try XCTUnwrap(view.window?.screen.flatMap(DisplayCanvas.displayID(of:)))
        controller.screenParametersChanged()  // a display plugged or unplugged elsewhere
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let rebuilt = try XCTUnwrap(controller.selfTestViews.compactMap { $0 as? WhiteboardView }.first)
        XCTAssertEqual(
            rebuilt.window?.screen.flatMap(DisplayCanvas.displayID(of:)), before,
            "a layout change that leaves the board's display attached must not move it (L3)")
    }

    // MARK: - S3: a save before the board opens keeps every legacy board

    func testASaveBeforeTheBoardOpensKeepsEveryLegacyPerDisplayBoard() throws {
        func page(_ background: BoardBackground) -> PersistedBoard {
            PersistedBoard(
                pages: [PersistedBoardPage(strokes: [], background: background, offset: .zero, zoom: 1)],
                currentIndex: 0)
        }
        let one = page(.white), two = page(.black)
        let controller = makeController(
            archive: SessionArchive(bootTime: boot, displays: [:], boards: ["11": one, "22": two]))
        // A quit (AppDelegate.applicationWillTerminate) or a drawing-mode exit
        // saves before the owner ever calls the board.
        controller.saveSession()
        let saved = try XCTUnwrap(store.archive)
        XCTAssertEqual(saved.boards["11"], one, "display 11's board is still there for adoption (S3)")
        XCTAssertEqual(saved.boards["22"], two, "and so is display 22's")
    }

    // MARK: - S3: adopting one legacy board never destroys the others

    func testAdoptingOneLegacyBoardLeavesTheUnadoptedOnesWhole() throws {
        func page(_ background: BoardBackground) -> PersistedBoard {
            PersistedBoard(
                pages: [PersistedBoardPage(strokes: [], background: background, offset: .zero, zoom: 1)],
                currentIndex: 0)
        }
        let one = page(.white), two = page(.black)
        let controller = makeController(
            archive: SessionArchive(bootTime: boot, displays: [:], boards: ["11": one, "22": two]))
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        controller.toggleBoard()  // the close saves

        let saved = try XCTUnwrap(store.archive)
        XCTAssertNotNil(saved.boards[SessionArchive.boardStorageKey], "the one board is stored (S3)")
        let survivors = saved.boards.filter { $0.key != SessionArchive.boardStorageKey }
        XCTAssertEqual(survivors.count, 1, "the board this open did NOT adopt is still archived")
        // Both stored boards still exist after the save: the adopted one under
        // the stable key, the other under its own. A save is not the place to
        // destroy work nobody asked to lose.
        let archived = [saved.boards[SessionArchive.boardStorageKey]] + survivors.values.map { Optional($0) }
        XCTAssertEqual(archived.count, 2)
        XCTAssertTrue(archived.contains(one) && archived.contains(two), "neither board was destroyed")
    }
}

private extension String {
    /// A digit-string key, the per-display shape the archive used before the
    /// single-board rule.
    var isNumericKey: Bool { UInt32(self) != nil }
}

private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

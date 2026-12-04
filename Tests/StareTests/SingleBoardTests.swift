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
        var boardData: Data? { values[BoardDurableStore.storageKey] as? Data }
        var durableBoard: PersistedBoard? {
            boardData.flatMap { try? JSONDecoder().decode(PersistedBoard.self, from: $0) }
        }
    }

    private var store: Store!
    private var prefs: PreferencesModel!
    private var pasteboard: NSPasteboard!
    private var captureStore: CaptureHistoryStore!
    private var captureStoreDirectories: [URL] = []
    private let boot = Date(timeIntervalSince1970: 6_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        store = Store()
        prefs = PreferencesModel(store: InMemoryPreferenceStore())
        prefs.capture = CapturePreference(destination: .clipboard)
        // A throwaway capture history store for every controller: the pin
        // reconcile (T7/S10) runs off it, and it must never reach the shared
        // real store (or anybody's real captures).
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-single-board-captures-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        captureStoreDirectories.append(directory)
        captureStore = CaptureHistoryStore(directory: directory)
        pasteboard = NSPasteboard(name: .init("stare.tests.single-board"))
        pasteboard.clearContents()
    }

    override func tearDownWithError() throws {
        for directory in captureStoreDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        captureStoreDirectories = []
        try super.tearDownWithError()
    }

    private func makeController(archive: SessionArchive? = nil, bootTime: Date? = nil) -> OverlayController {
        if let archive, let data = try? JSONEncoder().encode(archive) {
            store.set(data, forKey: SessionArchive.storageKey)
        }
        let boot = bootTime ?? self.boot
        let controller = OverlayController(
            captureService: CaptureService(), preferences: prefs,
            sessionStore: BootSessionStore(store: store, bootTime: { [boot] in boot }),
            captureHistoryStore: captureStore,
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

    // MARK: - S3/S10: the first read adopts the legacy board ONCE, into the durable home

    func testLegacyPerDisplayArchiveIsAdoptedIntoTheDurableBoardOnce() throws {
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
            "the board an older build stored under its display id is adopted (S3, T7/S10)")
        XCTAssertEqual(controller.activeBoard?.currentIndex, 1, "with the page it presented")
        // The adoption is committed to the durable home NOW — not waiting for
        // a save: a quit right after the open cannot re-run it.
        let adopted = try XCTUnwrap(store.durableBoard, "the open wrote the adopted board to the durable key")
        XCTAssertEqual(adopted.pages.count, 2)
        XCTAssertEqual(adopted.currentIndex, 1)

        controller.toggleBoard()  // the close saves

        // And the archive STOPS carrying the board: nothing is left in the
        // map but what was never adopted (here: nothing).
        let saved = try XCTUnwrap(store.archive, "the close stored the archive")
        XCTAssertTrue(saved.boards.isEmpty, "the archive no longer carries the board (T7/S10)")
        XCTAssertEqual(store.durableBoard?.pages.count, 2, "the durable home is where the board lives")
    }

    /// T7/S10 THE reboot: the durable board comes back after a restart while
    /// the boot archive — discarded by the boot gate — is gone for good.
    func testTheDurableBoardSurvivesAMachineRestart() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created")
        }
        // The layer carries its durable identity (a capture-history pick),
        // which is what a stored record keeps — a clipboard paste is still the
        // session-only S6 layer and comes back of nothing.
        let entry = captureStore.add(solid(20, 12))
        controller.deliverHistoryPick(solid(20, 12), source: .captureHistory(fileName: entry.fileName))
        let layerID = try XCTUnwrap(view.board.currentPage.images.last?.id)
        controller.toggleBoard()  // the close saves to the durable key
        let stored = try XCTUnwrap(store.durableBoard, "the close wrote the durable board")
        XCTAssertEqual(stored.pages[0].images?.count, 1, "the layer rode the durable board")

        let restarted = makeController(
            archive: SessionArchive(bootTime: boot, displays: [:], boards: [:]),
            bootTime: Date(timeIntervalSince1970: 90_000))
        restarted.toggleBoard()
        addTeardownBlock {
            self.dismissCards(restarted)
            if restarted.isBoardActive { restarted.toggleBoard() }
        }
        let reopened = try XCTUnwrap(restarted.activeBoard)
        XCTAssertEqual(reopened.currentPage.images.map(\.id), [layerID], "the layer came back with its id")
        XCTAssertEqual(reopened.currentPage.images.count, 1, "and nothing else was invented")
    }

    /// T7/S10 (the verifier's P16, the FIX pass): EVERY path that puts a
    /// capture-sourced layer on a page pins the history entry its layer
    /// names — not only the history pick and the post-capture paths. The
    /// paste and the drop doors (`WhiteboardView.pasteFrom`, ⌘V and a drag's
    /// `performDragOperation` alike) had exactly this hole: with the history
    /// at its cap the pasted entry sat UNPINNED, the next capture evicted it,
    /// deleted its file, and the next restart opened the page with zero
    /// images. The pasteboard through this test carries the card's drag
    /// payload shape (PNG bytes beside the history identity type).
    func testADragOrPasteOnTheBoardPinsTheHistoryEntryItsLayerNames() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created")
        }
        XCTAssertEqual(CaptureHistoryStore.maxEntries, 50, "the test fills to the store's real cap")

        var entries: [PersistedCaptureEntry] = []
        for index in 0..<CaptureHistoryStore.maxEntries {
            entries.append(captureStore.add(
                solid(10 + index), date: Date(timeIntervalSince1970: TimeInterval(index + 1))))
        }
        let oldest = entries[0]
        let capturesDirectory = captureStoreDirectories[0].appendingPathComponent("captures", isDirectory: true)

        // The payload a card/row drag writes: the capture's PNG bytes beside
        // the history identity type, the shape `pasteFrom` reads a file name
        // from for a drop and for ⌘V alike.
        pasteboard.clearContents()
        pasteboard.setData(
            try XCTUnwrap(NSBitmapImageRep(cgImage: solid(30, 20)).representation(using: .png, properties: [:])),
            forType: .png)
        pasteboard.setString(oldest.fileName, forType: CaptureFileDragSource.captureHistorySourceType)

        XCTAssertTrue(view.pasteFrom(pasteboard), "the drop/paste landed on the current page")
        XCTAssertTrue(captureStore.isPinned(oldest),
                      "the layer's file name is pinned the moment it lands, not at the next save or capture")

        // Two more captures: the second one pushes the list's tail past the
        // pinned one, so an eviction is real — an unpinned entry gives way and
        // the pinned one does not (the cap rules the unpinned; the pinned
        // entry rides past it, per the store's own test).
        _ = captureStore.add(solid(8, 8), date: Date(timeIntervalSince1970: 999))
        _ = captureStore.add(solid(8, 9), date: Date(timeIntervalSince1970: 1000))
        XCTAssertFalse(captureStore.entries.contains { $0.id == entries[1].id },
                       "the cap stayed the cap: an UNPINNED tail entry gave way")
        XCTAssertEqual(captureStore.entries.count, CaptureHistoryStore.maxEntries + 1,
                       "the cap rules the unpinned; the pinned entry rides past it")
        XCTAssertTrue(captureStore.entries.contains { $0.id == oldest.id },
                      "the pinned entry kept its row over the eviction")
        XCTAssertTrue(FileManager.default.fileExists(atPath: capturesDirectory.appendingPathComponent(oldest.fileName).path),
                      "the pinned file survived the eviction")

        // And the proof the whole chain protects: a controller with a LATER
        // boot stamp — the restart — opens the page with its image.
        controller.toggleBoard()  // the close saves to the durable key
        XCTAssertTrue(
            store.durableBoard?.captureHistoryFileNames.contains(oldest.fileName) ?? false,
            "the durable board carries the layer's history name")
        let restarted = makeController(
            archive: SessionArchive(bootTime: boot, displays: [:], boards: [:]),
            bootTime: Date(timeIntervalSince1970: 900_000))
        restarted.toggleBoard()
        addTeardownBlock {
            self.dismissCards(restarted)
            if restarted.isBoardActive { restarted.toggleBoard() }
        }
        let reopened = try XCTUnwrap(restarted.activeBoard)
        let layer = try XCTUnwrap(reopened.currentPage.images.first,
                                  "the pasted layer survived the eviction and the restart")
        XCTAssertEqual(layer.source, .captureHistory(fileName: oldest.fileName),
                       "still the same capture, by its durable name")
        XCTAssertNotNil(layer.image, "and it still carries the pixels — the file was never deleted")
    }

    /// A fresh install holds no durable board and no archive: the board opens
    /// exactly as today — one fresh page set, nothing adopted.
    func testAFreshInstallOpensExactlyAsBefore() throws {
        let controller = makeController()
        XCTAssertNil(store.durableBoard, "nothing written before the board ever opens")
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        XCTAssertEqual(controller.activeBoard?.count, 1, "a fresh board, as a fresh install always had")

        controller.toggleBoard()

        // The close stores the board it presents — the same thing the boot
        // archive always did at a close. What a fresh install must NOT do is
        // ADOPT anything, so the archive stays board-less and the durable
        // copy is the present board alone.
        let saved = try XCTUnwrap(store.archive, "the close wrote the archive")
        XCTAssertNil(saved.boards[SessionArchive.boardStorageKey],
                    "the archive never carries a board once the durable home owns one")
        XCTAssertEqual(store.durableBoard?.pages.count, 1, "the close stored the fresh board in ITS home")
    }

    /// T7/S10 (the verifier's second advisory): the durable write has NO
    /// failure signal, so retiring the archive's board copy is CONDITIONAL on
    /// the write being verified — read back what was just stored and compare.
    /// A store that swallows the durable key keeps BOTH copies standing
    /// (the archive's row and whatever of the durable attempt happened)
    /// instead of leaving the board with no stored form at all.
    /// The row is seeded WHILE the board is open with an empty archive
    /// behind it (no adoption this run — `adoptedBoardKey` stays nil), so the
    /// save-time retirement is exactly the code under change.
    func testADurableWriteThatCannotBeVerifiedKeepsTheArchiveBoardRowStanding() throws {
        final class SwallowsTheBoardKey: PreferenceStore {
            var values: [String: Any] = [:]
            func object(forKey key: String) -> Any? { values[key] }
            func set(_ value: Any?, forKey key: String) {
                guard key != BoardDurableStore.storageKey else { return }  // the failed write
                if let value { values[key] = value } else { values.removeValue(forKey: key) }
            }
        }
        let flaky = SwallowsTheBoardKey()
        let bootStamper = self.boot
        let controller = OverlayController(
            captureService: CaptureService(), preferences: prefs,
            sessionStore: BootSessionStore(store: flaky, bootTime: { [bootStamper] in bootStamper }),
            captureHistoryStore: captureStore,
            history: CaptureHistory(capacity: 4), editorHandoff: { _, _ in })
        controller.pasteboard = pasteboard

        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }

        // The legacy row the save WILL meet in the archive it reads (an old
        // build's copy arriving mid-session — no adoption has run here).
        let board = PersistedBoard(
            pages: [PersistedBoardPage(strokes: [], background: .white, offset: .zero, zoom: 1)],
            currentIndex: 0)
        flaky.set(try JSONEncoder().encode(
            SessionArchive(bootTime: boot, displays: [:],
                           boards: [SessionArchive.boardStorageKey: board])),
            forKey: SessionArchive.storageKey)

        controller.toggleBoard()  // the close saves — and fails on the durable key

        XCTAssertNil(flaky.object(forKey: BoardDurableStore.storageKey),
                     "precondition: the durable write really failed")
        let saved = try XCTUnwrap(
            (flaky.object(forKey: SessionArchive.storageKey) as? Data).flatMap {
                try? JSONDecoder().decode(SessionArchive.self, from: $0)
            })
        XCTAssertNotNil(
            saved.boards[SessionArchive.boardStorageKey],
            "a durable write that could not be verified does NOT retire the archive's copy — both copies stand")
    }

    /// The control half of the advisory: the SAME row, the SAME save, a store
    /// whose durable write verified — the archive sets the copy down, because
    /// the durable home really owns the board now.
    func testAVerifiedDurableWriteRetiresTheArchiveBoardCopy() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        let board = PersistedBoard(
            pages: [PersistedBoardPage(strokes: [], background: .white, offset: .zero, zoom: 1)],
            currentIndex: 0)
        store.set(try JSONEncoder().encode(
            SessionArchive(bootTime: boot, displays: [:],
                           boards: [SessionArchive.boardStorageKey: board])),
            forKey: SessionArchive.storageKey)

        controller.toggleBoard()  // the close saves — and the write verifies

        let saved = try XCTUnwrap(store.archive, "the close stored the archive")
        XCTAssertNil(saved.boards[SessionArchive.boardStorageKey],
                     "a verified durable write retires the archive's copy")
        XCTAssertNotNil(store.durableBoard, "the durable home owns the board")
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
        XCTAssertNil(store.durableBoard, "a save never adopts: the first board open does (T7/S10)")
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
        // The adopted board moved to the DURABLE home (T7/S10): its archive
        // row is set down, not rewritten. The colour of the adopted board is
        // readable in the durable copy.
        XCTAssertNil(saved.boards["11"], "the adopted entry's archive row goes down once its durable copy exists")
        let survivors = saved.boards.filter { $0.key != SessionArchive.boardStorageKey }
        XCTAssertEqual(survivors.count, 1, "the board this open did NOT adopt is still archived")
        XCTAssertTrue(survivors.values.contains(two), "the unadopted board is untouched")
        XCTAssertEqual(store.durableBoard?.pages.first?.background, one.pages.first?.background,
                       "the adopted board lives in the durable home now")
        // Both boards still exist after the save: the adopted one durable, the
        // other under its own archive row. A save is not the place to destroy
        // work nobody asked to lose.
        XCTAssertTrue(store.durableBoard != nil)
    }

    // MARK: - T7/S10: the board's layers PIN their captures

    /// A layer pasted from the history pins its capture's file the moment it
    /// lands, and the pin holds through waves of new captures — the old limit
    /// (50 captures erase a board layer's pixels) is closed at the paste.
    func testAPastedCaptureIsPinnedAndSurvivesTheCapOf50() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created")
        }
        let pinned = captureStore.add(solid(20, 12))
        controller.deliverHistoryPick(solid(20, 12), source: .captureHistory(fileName: pinned.fileName))

        XCTAssertTrue(
            captureStore.isPinned(try XCTUnwrap(captureStore.entries.first { $0.id == pinned.id })),
            "the layer names the capture; the store must not evict it (T7/S10)")

        // 50 further captures: the cap evicts the history's tail, steps over
        // the pinned one.
        for index in 0..<50 {
            _ = captureStore.add(solid(10 + index % 7, 10))
        }
        XCTAssertNotNil(captureStore.image(forFileName: pinned.fileName), "the layer's pixels are still there")
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: captureStore.directory.appendingPathComponent("captures").appendingPathComponent(pinned.fileName).path),
            "and the file stands")

        // The close keeps the layer, so the pin holds through the save too.
        let entry = try XCTUnwrap(captureStore.entries.first { $0.id == pinned.id })
        controller.toggleBoard()
        XCTAssertTrue(captureStore.isPinned(entry), "the durable board still names the layer after the save")
    }

    /// The layer going away — the board's own reconciliation at the next
    /// save — unpins: the entry goes back to the normal rule.
    func testARemovedLayerUnpinsItsCaptureAtTheNextSave() throws {
        let controller = makeController()
        controller.toggleBoard()
        addTeardownBlock {
            self.dismissCards(controller)
            if controller.isBoardActive { controller.toggleBoard() }
        }
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created")
        }
        let entry = captureStore.add(solid(16, 10))
        controller.deliverHistoryPick(solid(16, 10), source: .captureHistory(fileName: entry.fileName))
        let listed = try XCTUnwrap(captureStore.entries.first { $0.id == entry.id })
        XCTAssertTrue(captureStore.isPinned(listed))

        view.board.removePageImage()  // the layer goes
        controller.toggleBoard()      // its exit saves — and reconciles

        XCTAssertFalse(
            captureStore.isPinned(listed),
            "the board no longer names the layer; the capture is history again")
    }

    /// A restore that SKIPS a layer whose pixels Another run lost must not
    /// pin it forever: the pins come back from the RESOLVED board, not from
    /// the stored records.
    func testARestoreThatSkippedALayerDoesNotRepinIt() throws {
        let first = makeController()
        first.toggleBoard()
        guard let view = first.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created")
        }
        let survivor = captureStore.add(solid(20, 14))
        let gone = captureStore.add(solid(20, 14))
        first.deliverHistoryPick(solid(20, 14), source: .captureHistory(fileName: survivor.fileName))
        first.deliverHistoryPick(solid(20, 14), source: .captureHistory(fileName: gone.fileName))
        first.toggleBoard()  // the save pins both, and stores the durable board
        let listed = try XCTUnwrap(captureStore.entries.first { $0.id == survivor.id })
        XCTAssertTrue(captureStore.isPinned(listed))
        addTeardownBlock {
            self.dismissCards(first)
            if first.isBoardActive { first.toggleBoard() }
        }

        // The layer's file is gone off the disk by the next session.
        try FileManager.default.removeItem(
            at: captureStore.directory.appendingPathComponent("captures").appendingPathComponent(gone.fileName))
        let freshStore = CaptureHistoryStore(directory: captureStore.directory)
        captureStore = freshStore

        let second = makeController()
        second.toggleBoard()
        addTeardownBlock {
            self.dismissCards(second)
            if second.isBoardActive { second.toggleBoard() }
        }
        XCTAssertEqual(
            second.activeBoard?.currentPage.images.count, 1,
            "the dead layer was skipped at restore (S4)")
        XCTAssertTrue(captureStore.isPinned(listed), "the layer that came back keeps its pin")
        XCTAssertFalse(
            captureStore.isPinned(gone),
            "a skipped layer's name is not pinned forever — nothing even pins it twice")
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

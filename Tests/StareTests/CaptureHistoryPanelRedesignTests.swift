import AppKit
import StareCore
import SwiftUI
import XCTest

@testable import Stare

/// The history panel redesign (odd/tasks/history-panel-redesign.md): the cell's
/// hover and armed states (S2, S4), Clear's two steps (S5), the footer's hints
/// (S1, S7), the two metadata styles and their one persisted preference (S3,
/// S10), and the reduced thumbnails (S8).
@MainActor
final class CaptureHistoryPanelRedesignTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    // MARK: Helpers

    private func makeStoreDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-history-redesign-tests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makeImage(width: Int = 8, height: Int = 6, red: CGFloat = 0, blue: CGFloat = 1) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: red, green: 0, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func makeStore(entries: Int = 0, date: Date = Date(timeIntervalSince1970: 1000)) -> CaptureHistoryStore {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        for index in 0..<entries {
            _ = store.add(makeImage(width: 10 + index, height: 8), date: date.addingTimeInterval(TimeInterval(index)))
        }
        return store
    }

    private func makeModel(_ store: CaptureHistoryStore, onClose: @escaping () -> Void = {}) -> CaptureHistoryPanelModel {
        let model = CaptureHistoryPanelModel(store: store, onPick: { _ in }, onClose: onClose)
        model.refresh()
        return model
    }

    /// S5: Clear takes the same two clicks Delete takes. Today one click deletes
    /// every stored capture, files included — the one control on the sheet that
    /// can lose the whole history at once.
    func testClearArmsOnTheFirstClickAndEmptiesOnTheSecond() {
        let store = makeStore(entries: 3)
        let model = makeModel(store)

        XCTAssertFalse(model.armOrConfirmClear(), "the first click only arms")
        XCTAssertTrue(model.armedForClear)
        XCTAssertEqual(store.entries.count, 3)

        XCTAssertTrue(model.armOrConfirmClear(), "the second click empties")
        XCTAssertFalse(model.armedForClear)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(model.isEmpty)
    }

    /// S5: the armed button names what it is about to remove.
    func testTheArmedClearNamesHowManyCapturesItWouldRemove() {
        let model = makeModel(makeStore(entries: 3))
        XCTAssertEqual(model.clearButtonTitle, "Clear")

        model.armOrConfirmClear()
        XCTAssertEqual(model.clearButtonTitle, "Clear 3 captures")

        let single = makeModel(makeStore(entries: 1))
        single.armOrConfirmClear()
        XCTAssertEqual(single.clearButtonTitle, "Clear 1 capture")
    }

    /// S5: an arrow, a selection and a pick are all a walk away, and a walk away
    /// drops the armed confirmation.
    func testAWalkAwayDisarmsTheArmedClear() {
        let store = makeStore(entries: 3)
        let model = makeModel(store)

        model.armOrConfirmClear()
        model.moveSelection(1)
        XCTAssertFalse(model.armedForClear, "an arrow disarms")

        model.armOrConfirmClear()
        model.select(at: 2)
        XCTAssertFalse(model.armedForClear, "a selection disarms")

        model.armOrConfirmClear()
        model.pick(at: 0)
        XCTAssertFalse(model.armedForClear, "a pick disarms")
        XCTAssertEqual(store.entries.count, 3, "none of those clicks deleted anything")
    }

    /// S7: Esc backs out of an armed confirmation first; only a second Esc
    /// closes the sheet. A user who armed a destructive click has to be able
    /// to change their mind without losing the panel.
    func testEscDisarmsTheArmedConfirmationBeforeItClosesTheSheet() {
        let store = makeStore(entries: 2)
        let panel = CaptureHistoryPanel(store: store, onPick: { _ in })
        panel.showPanel()
        panel.model.armOrConfirmClear()
        XCTAssertTrue(panel.model.hasArmedConfirmation)

        XCTAssertTrue(panel.handleKey(Self.escapeEvent(for: panel)))
        XCTAssertTrue(panel.isVisible, "the first Esc only disarms")
        XCTAssertFalse(panel.model.hasArmedConfirmation)
        XCTAssertEqual(store.entries.count, 2)

        XCTAssertTrue(panel.handleKey(Self.escapeEvent(for: panel)))
        XCTAssertFalse(panel.isVisible, "the second Esc closes")
    }

    /// S7: the same for a cell's armed Delete.
    func testEscDisarmsAnArmedCellDeleteBeforeItClosesTheSheet() {
        let store = makeStore(entries: 2)
        let panel = CaptureHistoryPanel(store: store, onPick: { _ in })
        panel.showPanel()
        panel.model.armOrConfirmCellDelete(at: 0)
        XCTAssertTrue(panel.model.isArmedForDelete(panel.model.entries[0]))

        XCTAssertTrue(panel.handleKey(Self.escapeEvent(for: panel)))
        XCTAssertTrue(panel.isVisible)
        XCTAssertNil(panel.model.armedForDelete)
        XCTAssertEqual(store.entries.count, 2)
    }

    private static func escapeEvent(for panel: CaptureHistoryPanel) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false,
            keyCode: 53
        )!
    }

    // MARK: T3 — the footer and the menu's name (S1, S6, S7)

    /// S1: the sheet says what a click does, instead of teaching it by
    /// accident. S7 adds the keys the panel answers.
    func testTheFooterNamesTheClickAndTheKeysForTheClipboard() {
        XCTAssertEqual(
            CaptureHistoryPickTarget.clipboard.clickHint,
            "Click to copy · drag to share · right-click for more"
        )
        XCTAssertEqual(
            CaptureHistoryPickTarget.clipboard.keysHint,
            "←→↑↓ move · ↩ copy · esc close"
        )
    }

    /// S1/S7: with the board open the pick pastes, and the footer says so —
    /// the same verb for the click and for Return, because they are one action.
    func testTheFooterNamesTheBoardAsThePicksDestination() {
        XCTAssertEqual(CaptureHistoryPickTarget.board.clickHint, "Click to paste on the board")
        XCTAssertEqual(CaptureHistoryPickTarget.board.keysHint, "←→↑↓ move · ↩ paste · esc close")
    }

    /// S1: the panel's hint comes from its owner, the only place that knows
    /// whether the board is the destination. Without an owner the panel keeps
    /// the clipboard wording, never an invented one.
    func testTheModelReadsItsPickTargetFromItsOwner() {
        let defaulted = CaptureHistoryPanelModel(store: makeStore(entries: 1), onPick: { _ in }, onClose: {})
        XCTAssertEqual(defaulted.pickTarget, .clipboard)

        let told = CaptureHistoryPanelModel(
            store: makeStore(entries: 1),
            pickTarget: { .board },
            onPick: { _ in },
            onClose: {}
        )
        XCTAssertEqual(told.pickTarget, .board)
    }

    /// S6: the menu's "Float" is the card's "Pin to screen" — the same action,
    /// the same name everywhere in the app.
    func testTheContextMenuCallsTheFloatingActionPinToScreen() throws {
        let model = CaptureHistoryPanelModel(
            store: makeStore(entries: 1),
            onPick: { _ in },
            onClose: {},
            onFloat: { _ in }
        )
        model.refresh()

        let item = try XCTUnwrap(model.menuItems(for: 0).first { $0.action == .float })

        XCTAssertEqual(item.title, "Pin to screen")
        XCTAssertTrue(item.isEnabled)
    }

    /// S1/S7: the overlay's own decision feeds the footer — the board branch and
    /// the clipboard branch both, read through the panel's model.
    func testThePanelsFooterFollowsTheOverlaysPickTarget() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        XCTAssertEqual(controller.historyPickTarget, .clipboard)
        XCTAssertEqual(controller.captureHistoryPanel.model.pickTarget, .clipboard)

        controller.toggleBoard()
        defer { controller.toggleBoard() }
        try XCTSkipUnless(controller.isBoardActive, "board canvas could not be created")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))

        XCTAssertEqual(controller.historyPickTarget, .board)
        XCTAssertEqual(controller.captureHistoryPanel.model.pickTarget, .board)
    }

    // MARK: T1 — the cell's own states (S2, S4)

    /// S2: the armed delete reads over the selection and the selection over the
    /// hover — one precedence the cell and the tests share, so a cell can never
    /// draw two states at once.
    func testTheCellStateReadsArmedOverSelectedOverHover() {
        XCTAssertEqual(
            CaptureHistoryCellState.resolve(isSelected: true, isHovering: true, isArmed: true), .armed
        )
        XCTAssertEqual(
            CaptureHistoryCellState.resolve(isSelected: true, isHovering: true, isArmed: false), .selected
        )
        XCTAssertEqual(
            CaptureHistoryCellState.resolve(isSelected: false, isHovering: true, isArmed: false), .hover
        )
        XCTAssertEqual(
            CaptureHistoryCellState.resolve(isSelected: false, isHovering: false, isArmed: false), .idle
        )
    }

    /// S2: the pixel size appears on hover and stays on the selected cell; the
    /// resting cell keeps the quiet line S9 leaves alone.
    func testTheCellShowsThePixelSizeOnlyOnHoverOrSelection() {
        XCTAssertFalse(CaptureHistoryCellState.idle.showsPixelSize)
        XCTAssertTrue(CaptureHistoryCellState.hover.showsPixelSize)
        XCTAssertTrue(CaptureHistoryCellState.selected.showsPixelSize)
        XCTAssertFalse(CaptureHistoryCellState.armed.showsPixelSize, "the armed line is the confirmation, not the date")
    }

    /// S2: the thumbnail's 1.02 scale is a motion gesture, so Reduce Motion
    /// draws the cell flat instead of animating a hover.
    func testTheThumbnailScalesOnHoverOnlyWithoutReduceMotion() {
        XCTAssertEqual(CaptureHistoryCellState.hover.thumbnailScale(reduceMotion: false), 1.02, accuracy: 0.0001)
        XCTAssertEqual(CaptureHistoryCellState.hover.thumbnailScale(reduceMotion: true), 1, accuracy: 0.0001)
        XCTAssertEqual(CaptureHistoryCellState.idle.thumbnailScale(reduceMotion: false), 1, accuracy: 0.0001)
    }

    /// S4: the armed cell says what the second click does, in the metadata line
    /// — the capsule that covered the picture is gone.
    func testTheArmedCellReplacesItsMetadataLineWithTheConfirmation() {
        XCTAssertEqual(CaptureHistoryCellState.armed.confirmDeleteText, "Click Delete again to confirm")
        XCTAssertNil(CaptureHistoryCellState.idle.confirmDeleteText)
        XCTAssertNil(CaptureHistoryCellState.selected.confirmDeleteText)
    }

    /// S2: the cell's × is the SAME arming the context menu's Delete uses — the
    /// first click arms, the second removes, and the sheet stays open (the user
    /// is working in the grid).
    func testTheCellsDeleteArmsOnTheFirstClickAndRemovesOnTheSecond() {
        let store = makeStore(entries: 2)
        var closes = 0
        let model = makeModel(store, onClose: { closes += 1 })
        let kept = model.entries[0]
        let target = model.entries[1]

        XCTAssertFalse(model.armOrConfirmCellDelete(at: 1), "the first click only arms")
        XCTAssertTrue(model.isArmedForDelete(target))
        XCTAssertEqual(store.entries.count, 2)

        XCTAssertTrue(model.armOrConfirmCellDelete(at: 1), "the second click removes")
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(model.entries.map(\.id), [kept.id], "the other capture stays")
        XCTAssertEqual(closes, 0, "the cell's delete never closes the sheet")
    }

    /// S2: one armed value for both roads — arming through the menu and then
    /// confirming on the cell removes the entry, and the other way round.
    func testTheCellAndTheMenuShareTheArmedValue() {
        let store = makeStore(entries: 1)
        let model = makeModel(store)

        model.perform(.delete, at: 0)
        XCTAssertTrue(model.isArmedForDelete(model.entries[0]), "the menu's first Delete arms")
        XCTAssertEqual(store.entries.count, 1)

        XCTAssertTrue(model.armOrConfirmCellDelete(at: 0), "the cell's × confirms the armed delete")
        XCTAssertEqual(store.entries.count, 0)
    }

    /// S2: arming is per entry, so a walk to another cell never confirms a
    /// deletion the user armed somewhere else.
    func testArmingOneCellNeverDeletesAnother() {
        let store = makeStore(entries: 3)
        let model = makeModel(store)

        _ = model.armOrConfirmCellDelete(at: 1)
        let armed = model.entries[1]

        XCTAssertFalse(model.armOrConfirmCellDelete(at: 2), "a first click on another cell only arms it")
        XCTAssertFalse(model.isArmedForDelete(armed))
        XCTAssertEqual(store.entries.count, 3)
    }
}

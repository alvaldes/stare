import AppKit
import Combine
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
        // A test that shows the sheet without hiding it would leave the
        // screen-wide strip up for every test after it.
        for panel in NSApp.windows.compactMap({ $0 as? CaptureHistoryPanel }) where panel.isVisible {
            panel.hide()
        }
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

    // MARK: T5 — the reduced, cached thumbnails (S8)

    /// Pixel sampler the T5 tests read decoded thumbnails through: one colour
    /// at a point, in device RGB — the same road the full-read rewrite test
    /// compares pixels through.
    private func samplePixel(of image: CGImage, at point: CGPoint) throws -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let rep = try XCTUnwrap(NSBitmapImageRep(cgImage: image))
        let x = min(image.width - 1, max(0, Int(point.x)))
        let y = min(image.height - 1, max(0, Int(point.y)))
        let colour = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    /// S8: a grid cell paints a small box, so the read behind the box decodes
    /// a reduced image at the requested pixel size — never the file's full
    /// resolution just to draw small.
    func testTheStoreThumbnailDecodesSmallNotTheWholeFile() throws {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let entry = store.add(makeImage(width: 2000, height: 1200))

        let thumbnail = try XCTUnwrap(store.thumbnail(for: entry, maxPixelSize: 320))

        XCTAssertLessThanOrEqual(thumbnail.width, 320, "the longest edge is the requested size at most")
        XCTAssertGreaterThan(thumbnail.width, 0)
        XCTAssertNotEqual(thumbnail.width, 2000, "the thumbnail is not the file's full width")
    }

    /// S8, decode once: the second read of the same entry at the same size is
    /// the SAME instance the store handed out the first time — a cache hit,
    /// not a second decode of the file.
    func testTheStoreServesTheSameThumbnailForTheSameEntryAndSize() throws {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let entry = store.add(makeImage(width: 2000, height: 1200))

        let first = try XCTUnwrap(store.thumbnail(for: entry, maxPixelSize: 320))
        let second = try XCTUnwrap(store.thumbnail(for: entry, maxPixelSize: 320))

        XCTAssertTrue(first === second, "the second read is the cached thumbnail, not a re-decode")
    }

    /// S8: the cache is keyed by entry AND size, so two widths never fight
    /// over one slot.
    func testTheStoreKeepsOneThumbnailPerPixelSize() throws {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let entry = store.add(makeImage(width: 2000, height: 1200))

        let small = try XCTUnwrap(store.thumbnail(for: entry, maxPixelSize: 320))
        let large = try XCTUnwrap(store.thumbnail(for: entry, maxPixelSize: 640))
        let smallAgain = try XCTUnwrap(store.thumbnail(for: entry, maxPixelSize: 320))

        XCTAssertLessThan(small.width, large.width, "a different size decodes its own thumbnail")
        XCTAssertTrue(small === smallAgain, "the first size's slot survived the second size's read")
    }

    /// editor-save-in-place, the thumbnails half (S8): the rewrite that evicts
    /// the full image cache evicts the entry's thumbnails too, so an open
    /// sheet never keeps showing the old pixels after a save lands. Proven by
    /// comparing decoded pixels before and after, the same road the full-read
    /// rewrite test drives — not by trusting that a cache was cleared.
    func testARewriteServesTheSavedPixelsThroughTheCellsThumbnail() throws {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let entry = store.add(makeImage(width: 8, height: 6, red: 0, blue: 1))
        let model = CaptureHistoryPanelModel(store: store, onPick: { _ in }, onClose: {})
        model.refresh()
        let modelEntry = try XCTUnwrap(model.entries.first { $0.id == entry.id })
        let before = try XCTUnwrap(model.thumbnail(for: modelEntry, boxWidth: 200))
        let beforePixel = try samplePixel(of: before, at: CGPoint(x: 0, y: 0))
        XCTAssertEqual(beforePixel.blue, 1, accuracy: 0.05, "the capture before the edit is what the store stored")

        XCTAssertTrue(store.rewrite(entryID: entry.id, with: makeImage(width: 8, height: 6, red: 1, blue: 0)))
        model.refresh() // the open sheet's own re-read, the seam the overlay runs

        let after = try XCTUnwrap(model.thumbnail(for: modelEntry, boxWidth: 200))
        let afterPixel = try samplePixel(of: after, at: CGPoint(x: 0, y: 0))
        XCTAssertEqual(afterPixel.red, 1, accuracy: 0.05, "the cell's thumbnail read answers the saved pixels")
        XCTAssertEqual(afterPixel.blue, 0, accuracy: 0.05, "the old pixels never survived the rewrite")
    }

    /// S8: the thumbnail cache leaves with the entry it belongs to — a
    /// removed entry reads nothing, and a fresh store on the same directory
    /// re-decodes what survived while finding nothing for what was removed.
    func testRemoveDropsTheCachedThumbnailAndAFreshStoreReDecodesWhatSurvived() throws {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let first = store.add(makeImage(width: 2000, height: 1200))
        let second = store.add(makeImage(width: 2000, height: 1200))
        _ = store.thumbnail(for: first, maxPixelSize: 320)
        _ = store.thumbnail(for: second, maxPixelSize: 320)

        XCTAssertTrue(store.remove(first), "the removal runs")
        XCTAssertNil(store.thumbnail(for: first, maxPixelSize: 320), "a removed entry reads nothing")

        let fresh = CaptureHistoryStore(directory: directory)
        XCTAssertTrue(fresh.entries.allSatisfy { $0.id != first.id }, "the removal reached the persisted index")
        let freshSecond = try XCTUnwrap(fresh.entries.first { $0.id == second.id })
        XCTAssertLessThanOrEqual(
            try XCTUnwrap(fresh.thumbnail(for: freshSecond, maxPixelSize: 320)).width, 320,
            "a fresh store on the same directory re-decodes the capture that survived")
        XCTAssertNil(fresh.thumbnail(for: first, maxPixelSize: 320), "a removed entry is nowhere, cached or decoded")
    }

    /// S8: clear empties everything the entry's small read could come from —
    /// the entries, the files, the session image cache AND the thumbnail
    /// cache — so nothing stale can be served, in this store or a fresh one.
    func testClearDropsTheCachedThumbnailFromEveryWhereItCouldBeServed() throws {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let doomed = store.add(makeImage(width: 2000, height: 1200))
        _ = store.thumbnail(for: doomed, maxPixelSize: 320)

        store.clear()

        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertNil(store.thumbnail(for: doomed, maxPixelSize: 320), "a cleared entry reads nothing")
        XCTAssertTrue(CaptureHistoryStore(directory: directory).entries.isEmpty,
            "the files went with the clear, so a fresh store has nothing to serve")
    }

    /// S8: the cell draws the reduced read, but the roads that hand out the
    /// real capture — the pick and the drag — keep the full image. The model
    /// exposes both, and one must never become the other.
    func testTheCellsThumbnailIsSmallWhileThePickRoadKeepsTheFullCapture() throws {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let entry = store.add(makeImage(width: 2000, height: 1200))
        let model = CaptureHistoryPanelModel(store: store, onPick: { _ in }, onClose: {})
        model.refresh()
        let modelEntry = try XCTUnwrap(model.entries.first { $0.id == entry.id })

        let full = try XCTUnwrap(model.image(for: modelEntry), "the pick and the drag read the file's pixels")
        let thumbnail = try XCTUnwrap(model.thumbnail(for: modelEntry, boxWidth: 200))

        XCTAssertEqual(full.width, 2000, "the pick's read is the capture itself")
        XCTAssertLessThanOrEqual(
            thumbnail.width, Int(200 * (NSScreen.main?.backingScaleFactor ?? 2)),
            "the cell's read is the box width times the backing scale at most")
        XCTAssertLessThan(thumbnail.width, full.width)
    }

    /// S8: the pixel size the model asks of the store is clamped on both
    /// ends — never 0, and never larger than the capture itself (upscaling a
    /// small capture would ask ImageIO to invent pixels).
    func testTheCellsThumbnailPixelSizeIsClampedToTheCaptureItself() throws {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let smallEntry = store.add(makeImage(width: 8, height: 6))
        let model = CaptureHistoryPanelModel(store: store, onPick: { _ in }, onClose: {})
        model.refresh()
        let modelEntry = try XCTUnwrap(model.entries.first { $0.id == smallEntry.id })

        let clamped = try XCTUnwrap(model.thumbnail(for: modelEntry, boxWidth: 10_000))
        XCTAssertEqual(clamped.width, 8, "never larger than the capture itself")

        let degenerate = try XCTUnwrap(model.thumbnail(for: modelEntry, boxWidth: 0), "a degenerate box still reads")
        XCTAssertGreaterThanOrEqual(degenerate.width, 1, "the pixel size is never 0")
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

    // MARK: The drag peek

    /// The peek leaves a thin strip of the sheet on screen, flush to the
    /// bottom it was anchored to, so the drop can land on what sits behind.
    func testPeekFrameLeavesOnlyTheStripAboveTheAnchoredBottom() {
        let anchored = CGRect(x: 0, y: 40, width: 1200, height: 400)
        let peek = CaptureHistoryPanel.peekFrame(from: anchored)
        XCTAssertEqual(peek.size, anchored.size)
        XCTAssertEqual(peek.minX, anchored.minX)
        XCTAssertEqual(peek.maxY, anchored.minY + CaptureHistoryPanel.peekVisibleHeight)
    }

    /// A drag that leaves the sheet sinks it to the peek; the drag's end
    /// raises it back to the frame it had, still open.
    func testADragLeavingTheSheetPeeksAndItsEndRestoresTheSheet() {
        let panel = CaptureHistoryPanel(store: makeStore(entries: 1), onPick: { _ in })
        panel.showPanel()
        let anchored = panel.frame
        let row = CaptureHistoryDragView(image: makeImage(), onPick: {})
        panel.contentView?.addSubview(row)

        row.dragMoved(to: CGPoint(x: anchored.midX, y: anchored.midY))
        XCTAssertEqual(panel.frame, anchored, "a drag still over the sheet does not peek")

        row.dragMoved(to: CGPoint(x: anchored.midX, y: anchored.maxY + 50))
        XCTAssertEqual(panel.frame, CaptureHistoryPanel.peekFrame(from: anchored))
        XCTAssertTrue(panel.isPeekingForDrag)
        XCTAssertTrue(panel.isVisible, "the peek hides the sheet only partly")

        row.dragEnded()
        XCTAssertEqual(panel.frame, anchored)
        XCTAssertFalse(panel.isPeekingForDrag)
        XCTAssertTrue(panel.isVisible)
    }

    /// A sheet closed while it peeked stays closed when the drag ends.
    func testADragEndAfterTheSheetClosedDoesNotReopenIt() {
        let panel = CaptureHistoryPanel(store: makeStore(entries: 1), onPick: { _ in })
        panel.showPanel()
        panel.beginDragPeek()
        panel.hide()
        panel.endDragPeek()
        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(panel.isPeekingForDrag)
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

    // MARK: T4 — the two date styles and their one value (S3, S10)

    /// A fixed calendar so a label test cannot depend on the machine's locale
    /// or time zone.
    private var labelsCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func labelsDate(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        labelsCalendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    /// S3 grouped style: the section says the day, so the cell says only the
    /// time.
    func testTheGroupedStyleNamesTodayYesterdayAndTheShortDate() {
        let now = labelsDate(28, 15)
        func title(_ date: Date) -> String {
            CaptureHistoryDateLabels.sectionTitle(
                for: date, now: now, calendar: labelsCalendar, locale: Locale(identifier: "en_US")
            )
        }
        XCTAssertEqual(title(labelsDate(28, 9)), "Today")
        XCTAssertEqual(title(labelsDate(27, 20)), "Yesterday")
        let older = title(labelsDate(25, 12))
        XCTAssertTrue(older.contains("25") && older.contains("Nov"), "a short date names the day and the month, got \(older)")
        XCTAssertFalse(older.contains("2026"), "the short date does not repeat the year, got \(older)")
    }

    /// S3 grouped style: the time is all a cell adds.
    func testTheGroupedStyleLabelsACellWithItsTime() {
        let label = CaptureHistoryDateLabels.cellLabel(
            for: labelsDate(28, 14, 48),
            style: .groupedByDay,
            now: labelsDate(28, 15),
            calendar: labelsCalendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertTrue(label.contains("2:48"), "the cell reads the capture's own time, got \(label)")
        XCTAssertFalse(label.contains("Nov"), "the section already says the day, got \(label)")
    }

    /// S3 relative style: the four wordings the design names, plus the first
    /// minute, which reads "Just now" instead of "0 min ago".
    func testTheRelativeStyleSaysMinutesHoursYesterdayAndDays() {
        let now = labelsDate(28, 15)
        func label(_ date: Date) -> String {
            CaptureHistoryDateLabels.cellLabel(for: date, style: .relative, now: now, calendar: labelsCalendar)
        }
        XCTAssertEqual(label(now.addingTimeInterval(-20)), "Just now")
        XCTAssertEqual(label(labelsDate(28, 14, 48)), "12 min ago")
        XCTAssertEqual(label(labelsDate(28, 12)), "3 h ago")
        XCTAssertEqual(label(labelsDate(27, 20)), "Yesterday")
        XCTAssertEqual(label(labelsDate(25, 12)), "3 days ago")
    }

    /// S3: grouped draws one section per day, newest first, keeping each
    /// entry's index — the index is what the pick, the menu and the selection
    /// address.
    func testTheGroupedStyleSectionsKeepEveryEntryAndItsIndex() {
        let entries = [
            PersistedCaptureEntry(id: UUID(), date: labelsDate(28, 14, 48), pixelWidth: 10, pixelHeight: 8, fileName: "a.png"),
            PersistedCaptureEntry(id: UUID(), date: labelsDate(28, 9), pixelWidth: 10, pixelHeight: 8, fileName: "b.png"),
            PersistedCaptureEntry(id: UUID(), date: labelsDate(27, 20), pixelWidth: 10, pixelHeight: 8, fileName: "c.png"),
            PersistedCaptureEntry(id: UUID(), date: labelsDate(25, 12), pixelWidth: 10, pixelHeight: 8, fileName: "d.png"),
        ]

        let sections = CaptureHistoryGrouping.sections(
            for: entries,
            style: .groupedByDay,
            now: labelsDate(28, 15),
            calendar: labelsCalendar,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections[0].title, "Today")
        XCTAssertEqual(sections[0].items.map(\.index), [0, 1])
        XCTAssertEqual(sections[1].title, "Yesterday")
        XCTAssertEqual(sections[1].items.map(\.index), [2])
        XCTAssertEqual(sections[2].items.map(\.index), [3])
        XCTAssertEqual(sections.flatMap { $0.items.map(\.entry.id) }, entries.map(\.id), "no capture is lost or reordered")
    }

    /// S3: the relative style draws no sections at all — one untitled block.
    func testTheRelativeStyleDrawsOneUntitledSection() {
        let store = makeStore(entries: 3)
        let sections = CaptureHistoryGrouping.sections(
            for: store.entries, style: .relative, now: labelsDate(28, 15), calendar: labelsCalendar
        )
        XCTAssertEqual(sections.count, 1)
        XCTAssertNil(sections[0].title)
        XCTAssertEqual(sections[0].items.map(\.index), [0, 1, 2])
    }

    /// S10: the stored document is lenient — a history settings blob written
    /// before this feature, or one carrying a style this build does not know,
    /// reads as grouped by day and nothing else in the document fails.
    func testAStoredHistoryWithoutAKnownDateStyleReadsAsGroupedByDay() throws {
        let legacy = Data(#"{"thumbnailSize":200}"#.utf8)
        let decoded = try JSONDecoder().decode(HistoryPreference.self, from: legacy)
        XCTAssertEqual(decoded.thumbnailSize, 200)
        XCTAssertEqual(decoded.dateStyle, .groupedByDay)

        let foreign = Data(#"{"thumbnailSize":200,"dateStyle":"calendar-grid"}"#.utf8)
        let lenient = try JSONDecoder().decode(HistoryPreference.self, from: foreign)
        XCTAssertEqual(lenient.dateStyle, .groupedByDay)
        XCTAssertEqual(lenient.thumbnailSize, 200, "an unknown style never costs the rest of the document")
    }

    /// S10: the value survives a round trip through the stored blob.
    func testTheDateStyleRoundTripsThroughTheDocument() throws {
        let data = try JSONEncoder().encode(HistoryPreference(thumbnailSize: 200, dateStyle: .relative))
        let decoded = try JSONDecoder().decode(HistoryPreference.self, from: data)
        XCTAssertEqual(decoded.dateStyle, .relative)
        XCTAssertEqual(decoded.thumbnailSize, 200)
    }

    /// S10 both ways: the panel's switch writes the preference, and a change
    /// made in Settings reaches the sheet while it stands open.
    func testThePanelReadsWritesAndFollowsTheOneDateStyleValue() {
        var stored: HistoryDateStyle = .groupedByDay
        let changes = PassthroughSubject<HistoryDateStyle, Never>()
        let model = CaptureHistoryPanelModel(
            store: makeStore(entries: 1),
            dateStyle: { stored },
            setDateStyle: { stored = $0 },
            dateStyleChanges: { changes.eraseToAnyPublisher() },
            onPick: { _ in },
            onClose: {}
        )
        model.refresh()
        XCTAssertEqual(model.dateStyle, .groupedByDay)

        model.setDateStyle(.relative)
        XCTAssertEqual(stored, .relative, "the header switch writes the preference, not a local state")
        XCTAssertEqual(model.dateStyle, .relative)

        model.beginObservingDateStyle()
        changes.send(.groupedByDay)
        XCTAssertEqual(model.dateStyle, .groupedByDay, "a change made in Settings reaches the open sheet")

        model.endObservingDateStyle()
        changes.send(.relative)
        XCTAssertEqual(model.dateStyle, .groupedByDay, "a closed sheet hears nothing")
    }

    /// S10: the Settings row owns the same persisted value, so the choice made
    /// there is the one the next panel opens with.
    func testTheSettingsModelPersistsTheDateStyleForTheNextOpen() {
        let store = InMemoryHistoryPreferenceStore()
        let model = PreferencesModel(store: store)
        XCTAssertEqual(model.history.dateStyle, .groupedByDay)

        model.history.dateStyle = .relative

        XCTAssertEqual(PreferencesModel(store: store).history.dateStyle, .relative)
    }

    /// S5 (found by the independent verifier): the menu's first Delete click is
    /// a click on a cell like any other, so it disarms the header's armed Clear
    /// instead of leaving two confirmations waiting at once.
    func testTheMenusFirstDeleteClickDisarmsTheArmedClearToo() {
        let store = makeStore(entries: 2)
        let model = makeModel(store)
        model.armOrConfirmClear()
        XCTAssertTrue(model.armedForClear)

        model.perform(.delete, at: 1)

        XCTAssertFalse(model.armedForClear, "a click on a cell disarms Clear")
        XCTAssertEqual(store.entries.count, 2, "the menu's first Delete only arms")
    }

    /// S5 (found by the independent verifier): the armed label names what the
    /// confirming click WOULD remove — a capture that arrives while the button
    /// is armed (a global hotkey does not wait for the sheet) is counted, not
    /// deleted behind a label that never mentioned it.
    func testTheArmedLabelCountsACaptureThatArrivesWhileArmed() {
        let store = makeStore(entries: 2)
        let model = makeModel(store)
        model.armOrConfirmClear()
        XCTAssertEqual(model.clearButtonTitle, "Clear 2 captures")

        _ = store.add(makeImage(width: 99))

        XCTAssertEqual(model.clearButtonTitle, "Clear 3 captures", "the label names what would go")
        XCTAssertTrue(model.armOrConfirmClear())
        XCTAssertEqual(store.entries.count, 0)
    }

    // MARK: Settings' Clear takes the same two steps (S5; the owner: "si pasa a 2 pasos")

    /// The Settings pane's Clear used to empty the history — every stored
    /// capture, files included — with one click. It runs the shared rule now:
    /// one tap arms, the second acts.
    func testTheSharedClearConfirmationTakesTwoTaps() {
        var confirmation = HistoryClearConfirmation()
        XCTAssertEqual(HistoryClearConfirmation.title(armed: confirmation.isArmed, count: 3), "Clear")

        XCTAssertFalse(confirmation.tap(count: 3), "the first tap only arms")
        XCTAssertTrue(confirmation.isArmed)
        XCTAssertEqual(
            HistoryClearConfirmation.title(armed: confirmation.isArmed, count: 3),
            "Clear 3 captures"
        )

        XCTAssertTrue(confirmation.tap(count: 3), "the second tap is the confirming one")
        XCTAssertFalse(confirmation.isArmed)
    }

    /// A walk away drops the armed confirmation, and the next tap starts over
    /// instead of deleting.
    func testDisarmingDropsTheArmedClear() {
        var confirmation = HistoryClearConfirmation()
        _ = confirmation.tap(count: 2)

        confirmation.disarm()

        XCTAssertFalse(confirmation.isArmed)
        XCTAssertFalse(confirmation.tap(count: 2), "after a disarm the next tap only arms again")
    }

    /// The singular reads "1 capture" on either surface.
    func testTheArmedClearReadsTheSingularForOneCapture() {
        XCTAssertEqual(HistoryClearConfirmation.title(armed: true, count: 1), "Clear 1 capture")
    }

    /// One rule, one wording: the panel's label IS the shared rule's output, so
    /// the two surfaces cannot drift apart.
    func testThePanelAndSettingsShareTheClearWording() {
        let model = makeModel(makeStore(entries: 2))
        XCTAssertEqual(model.clearButtonTitle, HistoryClearConfirmation.title(armed: false, count: 2))

        model.armOrConfirmClear()

        XCTAssertEqual(model.clearButtonTitle, HistoryClearConfirmation.title(armed: true, count: 2))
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


    /// The owner's report: the panel took seconds to open the first time. The
    /// row paints a reduced thumbnail, but its drag layer used to ask the store
    /// for the FULL capture while drawing — one full-resolution decode per row.
    /// The provider is read only when a drag or a pick needs the pixels.
    func testTheRowReadsTheFullCaptureOnlyWhenADragOrPickNeedsIt() {
        var reads = 0
        let view = CaptureHistoryDragView(image: nil, onPick: {})
        view.fullImageProvider = {
            reads += 1
            return self.makeImage()
        }

        XCTAssertEqual(reads, 0, "drawing a row decodes no full capture")

        _ = view.currentImage
        XCTAssertEqual(reads, 1, "a drag or a pick reads it on demand")
    }
}
private final class InMemoryHistoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

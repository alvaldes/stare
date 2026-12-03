import AppKit
import StareCore
import XCTest

@testable import Stare

/// Board images surviving the quit (board-image-persistence S1–S4): the
/// archive carries each layer's placement and its durable source — never
/// pixels (S2) — and the restore resolves the pixels from the persisted
/// history store (or a file path) (S3), skipping a layer whose pixels are
/// gone without costing its neighbours or the page (S4).
@MainActor
final class BoardImagePersistenceTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-board-persist-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makeImage(
        width: Int = 16, height: Int = 12,
        red: CGFloat = 1, green: CGFloat = 0, blue: CGFloat = 0
    ) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    // MARK: - S1/S2/S3: the archive shape and the restore

    /// The archive records where each layer was — id, rect, rotation, order —
    /// and where its pixels live (the history's file name, or a file's path).
    /// The restore resolves through the same routes production uses and puts
    /// every layer back exactly where it was, stacking order included.
    func testARestoredBoardPutsItsImageLayersBackWhereTheyWere() throws {
        let pixels = makeImage()
        let captureLayer = BoardImage(
            image: pixels,
            rect: CGRect(x: 12, y: 34, width: 120, height: 80),
            rotation: 0.25,
            source: .captureHistory(fileName: "capture-one.png"))
        let fileLayer = BoardImage(
            image: makeImage(red: 0, green: 1, blue: 0),
            rect: CGRect(x: 2, y: 3, width: 40, height: 30),
            source: .file(path: "/Users/one/pasted.png"))
        let page = BoardPage(
            session: .restored(strokes: []),
            background: .black,
            offset: CGSize(width: 4, height: 5),
            zoom: 2,
            images: [captureLayer, fileLayer])
        let stored = PersistedBoard(pages: [page.persisted], currentIndex: 0)

        // The archive is one JSON blob: a round trip through JSON must not
        // lose or scramble the records.
        let json = try JSONEncoder().encode(stored)
        let reloaded = try JSONDecoder().decode(PersistedBoard.self, from: json)

        var resolved: [BoardImageSource] = []
        let restored = WhiteboardPages(restoring: reloaded, fallbackBackground: .white) { source in
            resolved.append(source)
            switch source {
            case .captureHistory(let fileName):
                return fileName == "capture-one.png" ? pixels : nil
            case .file(let path):
                return path == "/Users/one/pasted.png" ? pixels : nil
            }
        }

        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.currentPage.background, .black)
        XCTAssertEqual(restored.currentPage.offset, CGSize(width: 4, height: 5))
        XCTAssertEqual(restored.currentPage.zoom, 2)
        XCTAssertEqual(
            resolved, [.captureHistory(fileName: "capture-one.png"), .file(path: "/Users/one/pasted.png")],
            "both layers ask the resolver for their pixels, in the archive's own order")

        let restoredLayers = restored.currentPage.images
        XCTAssertEqual(restoredLayers.count, 2)
        XCTAssertEqual(restoredLayers.map(\.id), [captureLayer.id, fileLayer.id], "the layers keep their ids (S1/S2)")
        XCTAssertEqual(restoredLayers.map(\.rect), [captureLayer.rect, fileLayer.rect])
        XCTAssertEqual(restoredLayers.map(\.rotation), [captureLayer.rotation, fileLayer.rotation])
        XCTAssertEqual(restoredLayers.map(\.source), [captureLayer.source, fileLayer.source])
        XCTAssertEqual(restoredLayers[0].image, pixels, "the layer holds the pixels the history store resolved")
        XCTAssertEqual(
            restored.currentPage.zOrder, [.image(captureLayer.id), .image(fileLayer.id)],
            "the stacking order comes back bottom first (S1)")

        // Saving the restored board repeats the same archive: a reopen after
        // a restore loses nothing, ids included.
        XCTAssertEqual(restored.persistedBoard(), stored, "the restore and re-save round-trips the archive")
    }

    /// S4: a capture the history no longer holds costs ITS layer only — the
    /// neighbours restore, whatever their own source is.
    func testALayerWhosePixelsAreGoneIsSkippedWhileItsNeighboursRestore() throws {
        let store = CaptureHistoryStore(directory: temporaryDirectory())
        let kept = store.add(makeImage(width: 24, height: 18))
        let gone = store.add(makeImage(width: 8, height: 8, red: 0, green: 0, blue: 1))
        // The pixel file of `gone` is off the disk the store decodes from —
        // an eviction, a history clear, a manual deletion (S4). The restore
        // models the NEXT session: a fresh store on the same directory, whose
        // cache is empty and whose loaded index has dropped the entry whose
        // file went missing, exactly the state a quit leaves behind.
        try FileManager.default.removeItem(
            at: store.directory.appendingPathComponent("captures").appendingPathComponent(gone.fileName))
        let freshStore = CaptureHistoryStore(directory: store.directory)

        // A dropped file stays reachable on a real path the restore reads.
        let fileURL = temporaryDirectory().appendingPathComponent("dropped.png")
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 30, height: 20)).representation(using: .png, properties: [:]))
        try png.write(to: fileURL)

        let missingLayer = BoardImage(
            image: makeImage(), rect: CGRect(x: 0, y: 0, width: 10, height: 10),
            source: .captureHistory(fileName: gone.fileName))
        let keptLayer = BoardImage(
            image: makeImage(), rect: CGRect(x: 4, y: 5, width: 20, height: 15),
            source: .captureHistory(fileName: kept.fileName))
        let fileLayer = BoardImage(
            image: makeImage(), rect: CGRect(x: 9, y: 8, width: 12, height: 11),
            source: .file(path: fileURL.path))
        let stored = PersistedBoard(
            pages: [PersistedBoardPage(
                strokes: [], background: .white, offset: .zero, zoom: 1,
                images: [missingLayer.persistedRecord(order: 0), keptLayer.persistedRecord(order: 1), fileLayer.persistedRecord(order: 2)])],
            currentIndex: 0)

        let restored = WhiteboardPages(restoring: stored, fallbackBackground: .white) { source in
            switch source {
            case .captureHistory(let fileName):
                return freshStore.image(forFileName: fileName)
            case .file(let path):
                return NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
        }

        XCTAssertEqual(
            restored.currentPage.images.map(\.id), [keptLayer.id, fileLayer.id],
            "only the layer whose pixels are gone is skipped; its neighbours restore in place")
        XCTAssertFalse(restored.currentPage.images.contains { $0.source == missingLayer.source },
                       "no half-built layer, no empty placeholder took the missing capture's place")
        XCTAssertEqual(
            restored.currentPage.zOrder,
            [.image(keptLayer.id), .image(fileLayer.id)],
            "the surviving layers keep their stacking order")
    }

    /// S6 out loud at the record level: a layer without a durable source is a
    /// layer that cannot survive, so the archive holds nothing for it.
    func testALayerWithoutASourceLeavesNothingInTheArchive() {
        let page = BoardPage(images: [
            BoardImage(image: makeImage(), rect: CGRect(x: 1, y: 2, width: 3, height: 4)),
        ])
        let stored = page.persisted
        XCTAssertTrue((stored.images ?? []).isEmpty, "no source, no record: the archive lacks its pixels twice over")
    }

    // MARK: - S3: the store's own file-name route

    /// The persisted store resolves a file name it holds to the stored PNG's
    /// pixels, and answers nil for a name it does not hold, a name that
    /// would leave the captures folder, and a file that is gone (S4).
    func testTheStoreResolvesAFileNameAndAnswersNilBeyondItsReach() throws {
        let store = CaptureHistoryStore(directory: temporaryDirectory())
        let entry = store.add(makeImage(width: 24, height: 18))

        XCTAssertEqual(store.image(forFileName: entry.fileName)?.width, 24, "the stored PNG's pixels")

        XCTAssertNil(store.image(forFileName: "\(UUID().uuidString).png"), "a name the store never held")
        XCTAssertNil(store.image(forFileName: "../escape.png"), "a name that would leave the captures folder")
        XCTAssertNil(store.image(forFileName: ""), "an empty name")

        try FileManager.default.removeItem(
            at: store.directory.appendingPathComponent("captures").appendingPathComponent(entry.fileName))
        // A later session's store — fresh load, empty cache: the name answers
        // nil, and the layer asking is skipped (S4). The CURRENT session's
        // cache keeps the pixels by the store's own contract (a failed write
        // must still hand out its capture), so the nil is asserted on the
        // fresh read, not on the store that added the file.
        let freshStore = CaptureHistoryStore(directory: store.directory)
        XCTAssertNil(freshStore.image(forFileName: entry.fileName), "the file is gone: nil, the skip (S4)")
    }

    /// PRESERVE: a page an older build stored carries no `images` key at all:
    /// it decodes as nil and re-saves as nil, so a legacy archive round-trips
    /// value-equal through saves that never had image layers in it. The
    /// first writer of the records briefly wrote `[]` instead of nil, and
    /// that shape change alone destroyed a legacy board on adoption
    /// (SingleBoardTests caught it; this pins the rule).
    func testALegacyPageWithoutImageRecordsRoundTripsValueEqual() throws {
        let legacy = """
        {"strokes":[],"background":"white","offset":[0,0],"zoom":1}
        """
        let page = try JSONDecoder().decode(PersistedBoardPage.self, from: Data(legacy.utf8))
        XCTAssertNil(page.images, "no key: no records")
        let restored = WhiteboardPages(
            restoring: PersistedBoard(pages: [page], currentIndex: 0),
            fallbackBackground: .white,
            resolvingImage: { _ in nil })
        XCTAssertEqual(
            restored.persistedBoard().pages.first, page,
            "the re-save is the same value an old build would have written")
    }

    // MARK: - S1: the stack the owner arranged comes back, not just the paste order

    /// The interleaving rides the archive as tokens, so a stack rearranged
    /// after the paste comes back rearranged: the images keep their ids, their
    /// array order stays paste order, and the draw order is the one that was
    /// left. A document from before this field existed carries none and draws
    /// what an unarranged page draws (pinned by the legacy round-trip test).
    func testAnArrangedStackComesBackInTheOrderItWasLeft() throws {
        let pixels = makeImage()
        let first = BoardImage(
            image: pixels, rect: CGRect(x: 0, y: 0, width: 20, height: 20),
            source: .captureHistory(fileName: "one.png"))
        let second = BoardImage(
            image: makeImage(red: 0, green: 1, blue: 0), rect: CGRect(x: 30, y: 0, width: 20, height: 20),
            source: .captureHistory(fileName: "two.png"))
        let page = BoardPage(
            session: .restored(strokes: []),
            background: .white,
            images: [first, second],
            layerOrder: [.image(second.id), .image(first.id)])
        let stored = PersistedBoard(pages: [page.persisted], currentIndex: 0)

        XCTAssertEqual(
            stored.pages[0].layerOrder,
            ["image:\(second.id.uuidString)", "image:\(first.id.uuidString)"],
            "the arranged order is what the archive carries (S1)")

        let json = try JSONEncoder().encode(stored)
        let reloaded = try JSONDecoder().decode(PersistedBoard.self, from: json)
        let restored = WhiteboardPages(restoring: reloaded, fallbackBackground: .white) { _ in pixels }

        XCTAssertEqual(
            restored.currentPage.images.map(\.id), [first.id, second.id],
            "the array keeps paste order; the stack order lives in the order field")
        XCTAssertEqual(
            restored.currentPage.zOrder, [.image(second.id), .image(first.id)],
            "the layer the owner put at the bottom is still at the bottom (S1)")
        XCTAssertEqual(restored.persistedBoard(), stored, "and a re-save round-trips it")
    }

    // MARK: - S2: a damaged record costs its field, never the page

    /// The archive must survive a field the writer never produced — a hand
    /// edit, a truncated write. The image records drop themselves, and the
    /// page keeps the marks, colour, pan and zoom it had; the alternative is
    /// the whole SessionArchive failing to decode, which turns every display's
    /// marks and every board page into a fresh whiteboard.
    func testADamagedImageRecordDoesNotCostThePageItsMarks() throws {
        let layer = BoardImage(
            image: makeImage(), rect: CGRect(x: 1, y: 2, width: 3, height: 4),
            source: .captureHistory(fileName: "a.png"))
        let page = BoardPage(
            session: .restored(strokes: []), background: .black, zoom: 2,
            images: [layer], layerOrder: [.image(layer.id)])
        let data = try JSONEncoder().encode(page.persisted)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["images"] = [["id": "not-a-uuid"]]  // a record the writer never produced
        let damaged = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(PersistedBoardPage.self, from: damaged)
        XCTAssertNil(decoded.images, "the damaged records drop themselves (S2)")
        XCTAssertEqual(decoded.background, .black, "and the page keeps what it had")
        XCTAssertEqual(decoded.zoom, 2)
    }

}

extension BoardImage {
    /// The test-side record of a layer, as `persisted` builds it — kept here
    /// so the two tests above can name records by their layer.
    func persistedRecord(order: Int) -> PersistedBoardImage {
        PersistedBoardImage(
            id: id, rect: rect, rotation: rotation, order: order,
            source: source ?? .captureHistory(fileName: "unused.png"))
    }
}

import AppKit
import StareCore
import XCTest

@testable import Stare
@testable import StareCore

/// The capture's durable identity reaching the board (board-image-persistence
/// S5): a history pick carries the entry's file name through the pick seam,
/// the card's drag payload carries the same name in its own pasteboard type,
/// and the board derives the durable source from what the pasteboard carries.
/// A clipboard image from nowhere derives no source (S6).
@MainActor
final class BoardCaptureIdentityTests: XCTestCase {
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
            .appendingPathComponent("stare-board-identity-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makeImage(width: Int = 20, height: Int = 14) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.1, green: 0.6, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    // MARK: - S5: the history pick's identity

    func testAHistoryPickCarriesTheEntryFileNameToTheBoard() throws {
        let store = CaptureHistoryStore(directory: temporaryDirectory())
        let entry = store.add(makeImage(width: 20, height: 14))
        var picks: [(CGImage, BoardImageSource)] = []
        var plainPicks = 0

        let model = CaptureHistoryPanelModel(
            store: store,
            onPick: { _ in plainPicks += 1 },
            onClose: {})
        model.onPickWithSource = { image, source in picks.append((image, source)) }
        model.refresh()
        model.pick(at: 0)

        XCTAssertEqual(picks.count, 1, "a pick hands the board the capture's identity")
        XCTAssertEqual(picks.first?.1, .captureHistory(fileName: entry.fileName), "the entry's file name is the identity")
        XCTAssertEqual(picks.first?.0.width, 20, "and the image rides as it always did")
        XCTAssertEqual(plainPicks, 0, "the pick routes once: through the seam the identity rides, not both")
    }

    /// PRESERVE: a pick without the identity seam wired keeps the plain
    /// single-image road it has always taken.
    func testAnUnwiredPickStillRoutesThroughThePlainImageSeam() throws {
        let store = CaptureHistoryStore(directory: temporaryDirectory())
        _ = store.add(makeImage())
        var plainPicks: [CGImage] = []

        let model = CaptureHistoryPanelModel(
            store: store,
            onPick: { plainPicks.append($0) },
            onClose: {})
        model.refresh()
        model.pick(at: 0)

        XCTAssertEqual(plainPicks.count, 1, "the plain seam answers when the identity seam is unwired")
    }

    // MARK: - S5: the card drag's identity

    func testTheCardDragCarriesTheHistoryFileNameInItsPayload() throws {
        let folder = temporaryDirectory()
        let name = "stare-history-\(UUID().uuidString).png"

        let source = CaptureFileDragSource(image: makeImage(), captureHistoryFileName: name)
        let item = source.pasteboardItem(folder: folder, log: { _ in })
        XCTAssertEqual(
            item.string(forType: CaptureFileDragSource.captureHistorySourceType), name,
            "the identity rides the drag in the type the board reads")
        XCTAssertNotNil(item.data(forType: .png), "the pixels still ride the drag")

        let anonymous = CaptureFileDragSource(image: makeImage())
        let bare = anonymous.pasteboardItem(folder: folder, log: { _ in })
        XCTAssertNil(bare.string(forType: CaptureFileDragSource.captureHistorySourceType),
                     "a payload without an identity writes no identity type")
    }

    func testTheCardsDragSourceTakesTheIdentityItsCaptureWasDeliveredWith() {
        let name = "delivered-\(UUID().uuidString).png"
        let card = CaptureCardView(image: makeImage(), onOpen: {}, onClose: {}, historyFileName: name)
        XCTAssertEqual(card.dragSource.captureHistoryFileName, name,
                       "the card's shared drag source carries the capture's durable identity (S5)")
    }

    // MARK: - S5/S6: the board reads the durable source off the pasteboard

    func testTheBoardDerivesTheDurableSourceFromWhatTheDragCarries() throws {
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage()).representation(using: .png, properties: [:]))

        // A capture dragged off a card: the identity type decides, BEFORE the
        // drag's own temporary file URL — that file dies within the hour, so
        // its path is never a layer's source.
        let history = NSPasteboard(name: .init("stare.tests.capture-identity.history"))
        history.clearContents()
        history.setData(png, forType: .png)
        history.setString("card-entry.png", forType: CaptureFileDragSource.captureHistorySourceType)
        XCTAssertEqual(
            WhiteboardView.captureSource(from: history), .captureHistory(fileName: "card-entry.png"),
            "the identity wins over the temporary drop file")

        // A drop from Finder: a real file, kept by its path (S3).
        let url = temporaryDirectory().appendingPathComponent("real.png")
        try png.write(to: url)
        let finder = NSPasteboard(name: .init("stare.tests.capture-identity.finder"))
        finder.clearContents()
        finder.writeObjects([url as NSURL])
        XCTAssertEqual(WhiteboardView.captureSource(from: finder), .file(path: url.path))

        // Pixels alone, no file, no history name: no durable identity.
        let clipboard = NSPasteboard(name: .init("stare.tests.capture-identity.clipboard"))
        clipboard.clearContents()
        clipboard.setData(png, forType: .png)
        XCTAssertNil(WhiteboardView.captureSource(from: clipboard),
                     "a clipboard image from nowhere pastes for the session only (S6)")
    }
}

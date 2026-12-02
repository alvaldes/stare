import AppKit
import StareCore
import XCTest

@testable import Stare

/// Putting a capture ON the board from outside it: the clipboard (⌘V) and a
/// drop. The owner's report: "no puedo poner ninguna captura en el board, ni
/// pegando ni desde el historial (arrastrando)" — the board had no paste road
/// and was not a drag destination at all.
@MainActor
final class BoardPasteboardTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        // The tests drive the general pasteboard, so they put it back the way
        // they found it (the provider's R3-004: a sibling test reading a
        // pasteboard this file left populated is order-dependent).
        NSPasteboard.general.clearContents()
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    private func makeImage(width: Int = 12, height: Int = 8) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-board-paste-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    /// The clipboard's own shape: an image, as PNG data.
    func testAPasteboardWithPNGDataCarriesItsImage() throws {
        // The repo's own idiom: the general pasteboard, cleared first. A
        // unique-named one crashed XCTest's memory checker at scope exit.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 12, height: 8)).representation(using: .png, properties: [:]))
        pasteboard.setData(png, forType: .png)

        let image = try XCTUnwrap(WhiteboardView.image(from: pasteboard))

        XCTAssertEqual(image.width, 12)
        XCTAssertEqual(image.height, 8)
    }

    /// A Finder drag carries a file and no pixels.
    func testAPasteboardWithAFileURLCarriesTheFilesImage() throws {
        let url = temporaryDirectory().appendingPathComponent("dropped.png")
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 20, height: 10)).representation(using: .png, properties: [:]))
        try png.write(to: url)
        // The repo's own idiom: the general pasteboard, cleared first. A
        // unique-named one crashed XCTest's memory checker at scope exit.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])

        let image = try XCTUnwrap(WhiteboardView.image(from: pasteboard))

        XCTAssertEqual(image.width, 20)
        XCTAssertEqual(image.height, 10)
    }

    /// A clipboard with nothing to paste pastes nothing.
    func testAPasteboardWithNoImageCarriesNothing() {
        // The repo's own idiom: the general pasteboard, cleared first. A
        // unique-named one crashed XCTest's memory checker at scope exit.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("just text", forType: .string)

        XCTAssertNil(WhiteboardView.image(from: pasteboard))
    }

    /// The drop and ⌘V roads end where a history pick ends: the current page's
    /// image layer.
    func testPastingFromAPasteboardPutsTheImageOnThePage() throws {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed board paths cannot run")
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(x: 0, y: 0, width: 320, height: 240),
            state: EditorState(),
            board: board,
            onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 240),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertTrue(board.currentPage.images.isEmpty, "precondition: a fresh page has no image layers")

        // The repo's own idiom: the general pasteboard, cleared first. A
        // unique-named one crashed XCTest's memory checker at scope exit.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 12, height: 8)).representation(using: .png, properties: [:]))
        pasteboard.setData(png, forType: .png)

        XCTAssertTrue(view.pasteFrom(pasteboard), "the paste landed")
        XCTAssertEqual(board.currentPage.images.count, 1, "the page holds the capture as a layer of its stack")
    }

    /// Nothing to paste, nothing changes: no layer, and the board does not
    /// claim the paste.
    func testAnEmptyPasteboardLeavesThePageAlone() throws {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed board paths cannot run")
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(x: 0, y: 0, width: 320, height: 240),
            state: EditorState(),
            board: board,
            onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 240),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        // The repo's own idiom: the general pasteboard, cleared first. A
        // unique-named one crashed XCTest's memory checker at scope exit.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        XCTAssertFalse(view.pasteFrom(pasteboard))
        XCTAssertTrue(board.currentPage.images.isEmpty)
    }

    /// The drag's feedback promises only what the drop can deliver: pixels on
    /// the pasteboard, or a file that IS an image. A text file is refused
    /// before the user commits to the drop.
    func testTheDragGateAcceptsImagesAndRefusesOtherFiles() throws {
        let png = NSPasteboard.general
        png.clearContents()
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage()).representation(using: .png, properties: [:]))
        png.setData(data, forType: .png)
        XCTAssertTrue(WhiteboardView.acceptsDrag(png), "pixels on the pasteboard are an image")

        let imageFile = NSPasteboard.general
        imageFile.clearContents()
        let url = temporaryDirectory().appendingPathComponent("shot.png")
        try data.write(to: url)
        imageFile.writeObjects([url as NSURL])
        XCTAssertTrue(WhiteboardView.acceptsDrag(imageFile), "a PNG file is an image")

        let textFile = NSPasteboard.general
        textFile.clearContents()
        let note = temporaryDirectory().appendingPathComponent("notes.txt")
        try "hola".write(to: note, atomically: true, encoding: .utf8)
        textFile.writeObjects([note as NSURL])
        XCTAssertFalse(WhiteboardView.acceptsDrag(textFile), "a text file is not")

        let empty = NSPasteboard.general
        empty.clearContents()
        XCTAssertFalse(WhiteboardView.acceptsDrag(empty), "an empty pasteboard carries nothing to drop")
    }

    /// The owner's report: "la imagen nunca pierde el borde azul de edicion
    /// aunque no este el foco en esa marca". The border marks what the next
    /// gesture acts on, so a press that does not take the layer drops it — and
    /// the press that does take it keeps it.
    func testAPressAwayFromTheImageDropsItsSelectionBorder() throws {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed board paths cannot run")
        let board = WhiteboardPages()
        let state = EditorState()
        state.tool = .pen
        let view = WhiteboardView(
            frame: CGRect(x: 0, y: 0, width: 320, height: 240),
            state: state,
            board: board,
            onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 240),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 12, height: 8)).representation(using: .png, properties: [:]))
        pasteboard.setData(png, forType: .png)
        XCTAssertTrue(view.pasteFrom(pasteboard))
        XCTAssertTrue(view.isBoardImageSelected, "a fresh paste takes the focus")

        // A press near the corner: with the image centred in a 320x240 view it
        // cannot be there, so the press belongs to the page, not to the layer.
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: 4, y: 236),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        view.mouseDown(with: event)

        XCTAssertFalse(view.isBoardImageSelected, "the press moved the focus off the image")
    }

    /// The owner's report: copying a PNG in Finder pasted the generic PNG icon.
    /// Finder puts the file's ICON on the clipboard next to the file URL, so the
    /// file has to win over the pixels — and a file that is not an image pastes
    /// nothing rather than its icon.
    func testAFileOnThePasteboardWinsOverItsIcon() throws {
        let directory = temporaryDirectory()
        let url = directory.appendingPathComponent("real.png")
        let real = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 24, height: 16)).representation(using: .png, properties: [:]))
        try real.write(to: url)
        // The decoy the clipboard actually carries: the file's icon, a PNG of a
        // different size.
        let icon = try XCTUnwrap(NSBitmapImageRep(cgImage: makeImage(width: 4, height: 4)).representation(using: .png, properties: [:]))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        pasteboard.setData(icon, forType: .png)

        let image = try XCTUnwrap(WhiteboardView.image(from: pasteboard))
        XCTAssertEqual(image.width, 24, "the file's pixels, not the icon's")
        XCTAssertEqual(image.height, 16)

        // A file that is not an image pastes nothing, never its document icon.
        let note = directory.appendingPathComponent("notes.txt")
        try "hola".write(to: note, atomically: true, encoding: .utf8)
        let textPasteboard = NSPasteboard.general
        textPasteboard.clearContents()
        textPasteboard.writeObjects([note as NSURL])
        textPasteboard.setData(icon, forType: .png)
        XCTAssertNil(WhiteboardView.image(from: textPasteboard))
    }
}

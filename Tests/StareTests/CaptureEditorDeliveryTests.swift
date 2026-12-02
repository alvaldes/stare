import AppKit
import XCTest

@testable import Stare
import StareCore

/// L7: an edited variant the user copies or saves out of the editor is a
/// capture like any other, so it reaches the history instead of vanishing with
/// the window. The seam is the editor content's `onDeliver`: one call site for
/// both paths, so neither can be forgotten.
@MainActor
final class CaptureEditorDeliveryTests: XCTestCase {
    private func solid(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func makeContent() -> CaptureEditorContent {
        CaptureEditorContent(
            image: solid(40, 20),
            capture: .standard,
            redactionStyle: .blur
        )
    }

    func testAProducedVariantIsDeliveredWithItsComposedImage() throws {
        let content = makeContent()
        var delivered: [CGImage] = []
        content.onDeliver = { delivered.append($0) }

        content.deliverComposed()

        let handed = try XCTUnwrap(delivered.first, "the editor must hand its composed image over")
        XCTAssertEqual(delivered.count, 1, "one production, one delivery")
        XCTAssertEqual(handed.width, 40)
        XCTAssertEqual(handed.height, 20)
    }

    func testAnUnwiredEditorDeliversNothingAndDoesNotCrash() {
        // A detached editor (a harness, or the window before the overlay wires
        // it) has no hook: producing a variant must be inert, not fatal.
        let content = makeContent()
        XCTAssertNil(content.onDeliver)
        content.deliverComposed()
    }

    func testTheEditorControllerCarriesTheHookToEachWindowItOpens() {
        try? XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a window cannot be ordered on screen")
        let controller = CaptureEditorController()
        var delivered = 0
        controller.onDeliver = { _ in delivered += 1 }
        controller.open(image: solid(20, 10))

        // The window the controller opened holds the same hook, so a copy or a
        // completed save inside it reports through the controller.
        let content = controller.windowsForTesting
            .compactMap { $0.contentView as? CaptureEditorContent }
            .first
        XCTAssertNotNil(content)
        content?.deliverComposed()
        XCTAssertEqual(delivered, 1)

        // The window goes away with the test: leaving it on screen is state the
        // rest of the suite inherits, and a later test that resolves "the window
        // under the pointer" pays for it.
        for window in controller.windowsForTesting {
            window.orderOut(nil)
            window.close()
        }
    }
}

/// B9/S2: the two "after capture" preferences ride the REAL delivery funnel —
/// an `OverlayController` driven through the same fake `ScreenCapturing` +
/// in-memory-preferences seam the full-display capture tests use, so the
/// assertions observe what `deliver` itself does, never the new helper in
/// isolation. The `saveAfterCapture` fallback folder is always a temp
/// directory created by the test (the `saveAfterCaptureFallbackFolder` seam),
/// so no test can ever write into the user's real `~/Downloads`, and the
/// temp-path assertions are exactly what would fail if the seam were ignored.
@MainActor
final class AfterCapturePreferenceCaptureEditorDeliveryTests: XCTestCase {
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        private(set) var captureCount = 0
        var image: CGImage?
        func requestPermission() {}
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            captureCount += 1
            guard hasPermission, let image else { throw CaptureError.permissionDenied }
            return image
        }
    }

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private func solid(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// Exactly one deliberately-red pixel of the solid fixture, compared on
    /// both sides of the copy, so the assertion reads the image's own pixels
    /// rather than its container.
    private func rgbaBytes(_ image: CGImage) -> [UInt8] {
        let bytesPerRow = image.width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * image.height)
        let context = CGContext(
            data: bytes.withUnsafeMutableBytes { $0.baseAddress },
            width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private var controller: OverlayController!
    private var fake: FakeCapture!
    private var history: CaptureHistory!
    private var board: NSPasteboard!
    private var fallbackFolder: URL!
    private var destinationFolders: [URL] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(40, 20)
        history = CaptureHistory(capacity: 4)
        fallbackFolder = Self.makeTempFolder()
        // The fallback seam is ALWAYS the test's own temp folder in this suite:
        // the assertions below pin file counts inside this path, which is what
        // fails loudly if the seam were ignored and the real Downloads used.
        board = NSPasteboard(name: .init("stare.tests.after-capture-\(UUID().uuidString)"))
    }

    override func tearDown() {
        if let controller = controller {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
        }
        for folder in destinationFolders + (fallbackFolder.map { [$0] } ?? []) {
            try? FileManager.default.removeItem(at: folder)
        }
        destinationFolders = []
        controller = nil
        fake = nil
        history = nil
        board = nil
        fallbackFolder = nil
        super.tearDown()
    }

    private static func makeTempFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-after-capture-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A fresh temp folder for the folder-destination cases, cleaned up in
    /// teardown with only the paths this class created.
    private func destinationFolder() -> URL {
        let folder = Self.makeTempFolder()
        destinationFolders.append(folder)
        return folder
    }

    /// Drives one REAL full-display delivery at the given preference and
    /// answers the image the funnel delivered — the one both freedoms (the
    /// pasteboard write and the file write) must have received.
    private func deliver(
        _ destination: CaptureDestination,
        copyAfterCapture: Bool = false,
        saveAfterCapture: Bool = false,
        downscale: Bool = false
    ) throws -> CGImage {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        var preference = CapturePreference(
            destination: destination,
            copyAfterCapture: copyAfterCapture,
            saveAfterCapture: saveAfterCapture
        )
        if downscale {
            // Only the file write may feel this (S3): a downscaled SAVE must
            // never reach the pasteboard in its place.
            preference.downscaleMode = .maxWidth
            preference.maxSaveWidth = 10
        }
        model.capture = preference
        controller = OverlayController(
            captureService: fake,
            preferences: model,
            history: history,
            editorHandoff: { _, _ in }
        )
        controller.saveAfterCaptureFallbackFolder = fallbackFolder.path
        controller.pasteboard = board
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let displayID = CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
        controller.captureFullDisplay(displayID: displayID)
        return try XCTUnwrap(history.entries.first?.image, "the delivery must have run")
    }

    private func files(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    }

    private func assertNoCaptureOnThePasteboard(
        _ board: NSPasteboard, file: StaticString = #filePath, line: UInt = #line
    ) {
        let png = board.data(forType: .png)
        let tiff = board.data(forType: .tiff)
        XCTAssertNil(png, "the pasteboard must stay untouched", file: file, line: line)
        XCTAssertNil(tiff, "the pasteboard must stay untouched", file: file, line: line)
    }

    private func assertPasteboardCarries(
        _ image: CGImage, on board: NSPasteboard, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let png = try XCTUnwrap(
            board.data(forType: .png), "the option copies the delivered image", file: file, line: line)
        XCTAssertNotNil(
            board.data(forType: .tiff), "the copy rides the delivery's both-format rule",
            file: file, line: line)
        let pasted = try XCTUnwrap(
            NSImage(data: png)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
            file: file, line: line)
        XCTAssertEqual(pasted.width, image.width, "the COMPLETE image, not a save rendition", file: file, line: line)
        XCTAssertEqual(pasted.height, image.height, file: file, line: line)
        XCTAssertEqual(rgbaBytes(pasted), rgbaBytes(image), "the delivered image's own pixels", file: file, line: line)
    }

    // MARK: (1) copy ON + a folder destination (S2/S3)

    /// A folder delivery writes its file and copies NOTHING — so the option's
    /// one job is the pasteboard. The pasteboard must carry the FULL delivered
    /// pixels even when the save is downscaled: the saved file here is 10 px
    /// wide, and it must not be the rendition the pasteboard holds.
    func testCopyAfterFolderDeliveryPutsTheCompleteImageOnThePasteboard() throws {
        let folder = destinationFolder()
        let delivered = try deliver(
            .folder(path: folder.path), copyAfterCapture: true, downscale: true)

        try assertPasteboardCarries(delivered, on: board)
        let saved = try files(in: folder)
        XCTAssertEqual(saved.count, 1, "the folder delivery itself still writes exactly one file")
        let onDisk = try XCTUnwrap(
            NSImage(data: try Data(contentsOf: saved[0]))?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(onDisk.width, 10, "the save is downscaled as configured")
        XCTAssertTrue(onDisk.width < delivered.width, "the copy on the pasteboard is not this rendition")
    }

    // MARK: (2) save ON + the clipboard destination (S2)

    /// Nothing in a clipboard delivery writes a file — the option's one job.
    /// The file must land in the seam's temp folder (never the real
    /// `~/Downloads`) and carry the delivered pixels.
    func testSaveAfterClipboardDeliveryWritesOneFileIntoTheFallbackFolder() throws {
        let delivered = try deliver(.clipboard, saveAfterCapture: true)

        XCTAssertEqual(try files(in: fallbackFolder).count, 1, "exactly one fallback file")
        try assertPasteboardCarries(delivered, on: board)
        let file = try XCTUnwrap(try files(in: fallbackFolder).first, "the fallback file")
        // /var and /private/var name one folder through tmp's symlink;
        // resolve both, so the assertion compares folders, not spellings.
        XCTAssertTrue(
            file.resolvingSymlinksInPath().path.hasPrefix(fallbackFolder.resolvingSymlinksInPath().path),
            "the file named the seam's folder, not the real Downloads")
        let onDisk = try XCTUnwrap(
            NSImage(data: try Data(contentsOf: file))?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(onDisk.width, delivered.width, "the file carries the delivered image's own pixels")
        XCTAssertEqual(onDisk.height, delivered.height)
        XCTAssertEqual(rgbaBytes(onDisk), rgbaBytes(delivered))
    }

    // MARK: (3) save ON + a folder destination (S2)

    /// The delivery already wrote into the folder; the option must write
    /// nothing again — exactly ONE file, and the fallback folder stays empty.
    func testSaveAfterFolderDeliveryNeverWritesTwice() throws {
        let folder = destinationFolder()
        _ = try deliver(.folder(path: folder.path), saveAfterCapture: true)

        XCTAssertEqual(try files(in: folder).count, 1, "exactly ONE file — never two")
        XCTAssertEqual(
            try files(in: fallbackFolder).count, 0,
            "the fallback folder is not written when the destination is a folder")
        assertNoCaptureOnThePasteboard(board)
    }

    // MARK: (4) both OFF (S3) — today's behaviour, byte for byte

    func testBothOffWithAFolderDestinationBehavesExactlyAsToday() throws {
        let folder = destinationFolder()
        _ = try deliver(.folder(path: folder.path))

        XCTAssertEqual(try files(in: folder).count, 1, "the folder delivery writes one file, as today")
        XCTAssertEqual(try files(in: fallbackFolder).count, 0, "no after-capture file")
        assertNoCaptureOnThePasteboard(board)
    }

    func testBothOffWithAClipboardDestinationBehavesExactlyAsToday() throws {
        let delivered = try deliver(.clipboard)
        try assertPasteboardCarries(delivered, on: board)
        XCTAssertEqual(try files(in: fallbackFolder).count, 0, "nothing written anywhere")
    }

    // MARK: - What the card offers after the delivery (card redesign S3)

    /// The card the delivery just showed, and the way to take it down again.
    private func deliveredCard() throws -> (view: CaptureCardView, close: () -> Void) {
        let cards = controller.captureCardsForTesting
        let card = try XCTUnwrap(cards.openCards.last, "the delivery shows a card")
        let view = try XCTUnwrap(card.contentView as? CaptureCardView)
        return (view, { cards.dismiss(card) })
    }

    private func button(_ identifier: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.identifier?.rawValue == identifier { return button }
        for child in view.subviews {
            if let found = button(identifier, in: child) { return found }
        }
        return nil
    }

    private func sameFile(_ a: URL?, _ b: URL?) -> Bool {
        a?.resolvingSymlinksInPath().path == b?.resolvingSymlinksInPath().path
    }

    /// Already on the clipboard, nowhere on disk: the card offers the save.
    func testAClipboardDeliveryOffersSaveAndCopyAgain() throws {
        _ = try deliver(.clipboard)
        let card = try deliveredCard()
        defer { card.close() }
        XCTAssertEqual(card.view.primaryAction, .save)
        XCTAssertEqual(card.view.secondaryAction, .copyAgain)
        XCTAssertNil(card.view.savedFile, "nothing was written, so there is no file to show")
    }

    /// Written to the folder, not copied: the card offers the copy, and the
    /// file it wrote is the one Show in Finder reveals.
    func testAFolderDeliveryOffersCopyAndShowInFinderForTheFileItWrote() throws {
        let folder = destinationFolder()
        _ = try deliver(.folder(path: folder.path))
        let card = try deliveredCard()
        defer { card.close() }
        XCTAssertEqual(card.view.primaryAction, .copy)
        XCTAssertEqual(card.view.secondaryAction, .showInFinder)
        let written = try XCTUnwrap(try files(in: folder).first)
        XCTAssertTrue(sameFile(card.view.savedFile, written), "the card knows the file the delivery wrote")
    }

    /// Written AND copied (the after-capture copy): neither is left to do, so
    /// the file leads and the copy stays one corner away.
    func testAFolderDeliveryThatAlsoCopiedOffersShowInFinderAndCopyAgain() throws {
        let folder = destinationFolder()
        _ = try deliver(.folder(path: folder.path), copyAfterCapture: true)
        let card = try deliveredCard()
        defer { card.close() }
        XCTAssertEqual(card.view.primaryAction, .showInFinder)
        XCTAssertEqual(card.view.secondaryAction, .copyAgain)
    }

    /// Copied, and saved by the after-capture save into the fallback folder:
    /// the card points at that file.
    func testAClipboardDeliveryThatAlsoSavedShowsTheAfterCaptureFile() throws {
        _ = try deliver(.clipboard, saveAfterCapture: true)
        let card = try deliveredCard()
        defer { card.close() }
        XCTAssertEqual(card.view.primaryAction, .showInFinder)
        XCTAssertEqual(card.view.secondaryAction, .copyAgain)
        let written = try XCTUnwrap(try files(in: fallbackFolder).first)
        XCTAssertTrue(sameFile(card.view.savedFile, written), "the card knows the after-capture file")
    }

    /// Show in Finder reveals exactly the file the delivery wrote, through the
    /// road the overlay installs.
    func testShowInFinderRevealsTheSavedFile() throws {
        let folder = destinationFolder()
        _ = try deliver(.folder(path: folder.path))
        let cards = controller.captureCardsForTesting
        XCTAssertNotNil(cards.onShowInFinder, "the overlay installs the reveal road")
        var revealed: [URL] = []
        cards.onShowInFinder = { revealed.append($0) }
        let card = try deliveredCard()
        defer { card.close() }

        let secondary = try XCTUnwrap(button(CaptureCardView.secondaryButtonIdentifier, in: card.view))
        XCTAssertEqual(secondary.accessibilityLabel(), "Show the saved capture in Finder")
        secondary.performClick(nil)

        let written = try XCTUnwrap(try files(in: folder).first)
        XCTAssertEqual(revealed.count, 1, "one press, one reveal")
        XCTAssertTrue(sameFile(revealed.first, written), "the reveal names the written file")
        assertNoCaptureOnThePasteboard(board)
    }
}

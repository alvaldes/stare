import AppKit
import XCTest

@testable import Stare
import StareCore

/// S4 (Settings IA v2 / T1): the delivery funnel — `OverlayController.deliver`
/// and the post-delivery rule — must produce the same pasteboard writes and
/// files on the v3 fields as the v2 shape did, for EACH of the 8 v2
/// combinations. The preference under test is a REAL v2 blob decoded by the
/// v3 decoder, so the test observes migration and delivery together, through
/// the same fake `ScreenCapturing` + in-memory-preferences seam the other
/// delivery suites use. The one folder whose path equals the fresh-install
/// default is redirected to a temp directory through the controller's seam,
/// so no combination ever writes into the user's real `~/Downloads`.
@MainActor
final class CaptureDeliveryV3CombinationTests: XCTestCase {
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
    private var seamFolder: URL!
    private var destinationFolders: [URL] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(40, 20)
        history = CaptureHistory(capacity: 4)
        seamFolder = Self.makeTempFolder()
        board = NSPasteboard(name: .init("stare.tests.v3-combos-\(UUID().uuidString)"))
    }

    override func tearDown() {
        if let controller = controller {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
        }
        for folder in destinationFolders + [seamFolder as URL] {
            try? FileManager.default.removeItem(at: folder)
        }
        destinationFolders = []
        controller = nil
        fake = nil
        history = nil
        board = nil
        seamFolder = nil
        super.tearDown()
    }

    private static func makeTempFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-v3-combo-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func destinationFolder() -> URL {
        let folder = Self.makeTempFolder()
        destinationFolders.append(folder)
        return folder
    }

    // MARK: The 8 combinations, driven as real v2 blobs

    enum DestinationShape { case clipboard, folder(URL) }

    /// Drives one REAL full-display delivery of one v2 combination, decoded
    /// through the v3 decoder. Copy/save flags here are the v2
    /// after-capture options the blob carries.
    private func deliver(
        _ destination: DestinationShape,
        copyAfterCapture: Bool,
        saveAfterCapture: Bool,
        widthDownscaled: Bool = false,
        backdropPadding: Int? = nil
    ) throws -> CGImage {
        var object: [String: Any] = [
            "version": 2,
            "format": "png",
            "fileNamePrefix": "Stare",
            "fileNameTemplate": CapturePreference.defaultFileNameTemplate,
        ]
        switch destination {
        case .clipboard: object["destination"] = ["clipboard": true]
        case .folder(let url): object["destination"] = ["folder": url.path]
        }
        object["copyAfterCapture"] = copyAfterCapture
        object["saveAfterCapture"] = saveAfterCapture
        if let backdropPadding { object["backdropPadding"] = backdropPadding }
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        let preference = try JSONDecoder().decode(
            CapturePreference.self, from: try JSONSerialization.data(withJSONObject: object))
        model.capture = preference
        if widthDownscaled {
            // Only the file write may feel this: a downscaled SAVE must
            // never reach the pasteboard in its place.
            var scaled = preference
            scaled.downscaleMode = .maxWidth
            scaled.maxSaveWidth = 10
            model.capture = scaled
        }
        controller = OverlayController(
            captureService: fake,
            preferences: model,
            history: history,
            editorHandoff: { _, _ in }
        )
        controller.saveAfterCaptureFallbackFolder = seamFolder.path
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

    private func assertPasteboardCarries(
        _ image: CGImage, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let png = try XCTUnwrap(board.data(forType: .png), "the pasteboard carries the capture", file: file, line: line)
        XCTAssertNotNil(board.data(forType: .tiff), "both formats, like every copy", file: file, line: line)
        let pasted = try XCTUnwrap(
            NSImage(data: png)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
            file: file, line: line)
        XCTAssertEqual(pasted.width, image.width, "the COMPLETE image, never a rendition", file: file, line: line)
        XCTAssertEqual(pasted.height, image.height, file: file, line: line)
        XCTAssertEqual(rgbaBytes(pasted), rgbaBytes(image), "the delivered image's own pixels", file: file, line: line)
    }

    private func assertPasteboardUntouched(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(board.data(forType: .png), "the pasteboard stays untouched", file: file, line: line)
        XCTAssertNil(board.data(forType: .tiff), file: file, line: line)
    }

    private func onDisk(_ url: URL) throws -> CGImage {
        try XCTUnwrap(NSImage(data: try Data(contentsOf: url))?.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    // The clipboard-based combinations (1-4)

    func testClipboardNeitherFlagCopiesOnly() throws {
        let delivered = try deliver(.clipboard, copyAfterCapture: false, saveAfterCapture: false)
        try assertPasteboardCarries(delivered)
        XCTAssertEqual(try files(in: seamFolder).count, 0)
    }

    func testClipboardCopyFlagStillCopiesOnly() throws {
        let delivered = try deliver(.clipboard, copyAfterCapture: true, saveAfterCapture: false)
        try assertPasteboardCarries(delivered)
        XCTAssertEqual(try files(in: seamFolder).count, 0)
    }

    func testClipboardSaveFlagCopiesAndWritesIntoTheFreshInstallFolder() throws {
        let delivered = try deliver(.clipboard, copyAfterCapture: false, saveAfterCapture: true)
        try assertPasteboardCarries(delivered)
        let files = try files(in: seamFolder)
        XCTAssertEqual(files.count, 1, "exactly one file through the seam, never the real Downloads")
        let onDisk = try onDisk(files[0])
        XCTAssertEqual(onDisk.width, delivered.width, "the file carries the full delivered pixels")
        XCTAssertEqual(rgbaBytes(onDisk), rgbaBytes(delivered))
    }

    func testClipboardBothFlagsCopyAndWriteOnceIntoTheFreshInstallFolder() throws {
        let delivered = try deliver(.clipboard, copyAfterCapture: true, saveAfterCapture: true)
        try assertPasteboardCarries(delivered)
        XCTAssertEqual(try files(in: seamFolder).count, 1, "one file, not two")
    }

    // The folder-based combinations (5-8)

    func testFolderNeitherFlagWritesOnly() throws {
        let folder = destinationFolder()
        let delivered = try deliver(.folder(folder), copyAfterCapture: false, saveAfterCapture: false)
        assertPasteboardUntouched()
        XCTAssertEqual(try files(in: folder).count, 1)
        XCTAssertEqual(try files(in: seamFolder).count, 0)
        XCTAssertEqual(try onDisk(try files(in: folder)[0]).width, delivered.width)
    }

    func testFolderCopyFlagAddsTheFullImageOnThePasteboard() throws {
        let folder = destinationFolder()
        let delivered = try deliver(
            .folder(folder), copyAfterCapture: true, saveAfterCapture: false, widthDownscaled: true)
        try assertPasteboardCarries(delivered)
        let file = try files(in: folder)[0]
        XCTAssertEqual(try files(in: folder).count, 1, "exactly one file")
        XCTAssertEqual(try onDisk(file).width, 10, "the save is downscaled as configured")
        XCTAssertTrue(try onDisk(file).width < delivered.width, "the pasteboard is not this rendition")
        XCTAssertEqual(try files(in: seamFolder).count, 0)
    }

    func testFolderSaveFlagWritesTheFolderOnly() throws {
        let folder = destinationFolder()
        _ = try deliver(.folder(folder), copyAfterCapture: false, saveAfterCapture: true)
        assertPasteboardUntouched()
        XCTAssertEqual(try files(in: folder).count, 1, "one file — the save flag never writes twice")
        XCTAssertEqual(try files(in: seamFolder).count, 0)
    }

    func testFolderBothFlagsWriteTheFolderAndCopyTheFullBackdropFreeImage() throws {
        let folder = destinationFolder()
        let delivered = try deliver(
            .folder(folder), copyAfterCapture: true, saveAfterCapture: true, backdropPadding: 8)
        try assertPasteboardCarries(delivered)
        let savedOnFolder = try files(in: folder)
        XCTAssertEqual(savedOnFolder.count, 1)
        let written = try onDisk(savedOnFolder[0])
        XCTAssertTrue(
            written.width > delivered.width, "the saved file carries the backdrop, the pasteboard copy is the plain capture")
        XCTAssertEqual(try files(in: seamFolder).count, 0)
    }
}

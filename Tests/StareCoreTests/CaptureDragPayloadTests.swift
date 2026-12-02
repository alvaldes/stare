import AppKit
import XCTest

@testable import StareCore

/// The capture's drag is a REAL file (see `CaptureFileDragSource`), so its name
/// and its scratch folder are the app's responsibility: two drags must never
/// share a path — a web upload field reads the dropped file at submit, not at
/// drop — the folder must not keep a capture nobody can drop any more, and a
/// payload that loses its file must say why.
///
/// Every test runs in a folder of its own, so a run never depends on what
/// another run left behind and never sweeps another process's files.
final class CaptureDragPayloadTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-drag-payload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
        try super.tearDownWithError()
    }

    private func image(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0.9, green: 0.2, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func at(_ hour: Int, _ minute: Int, _ second: Int) -> Date {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: minute, second: second)
        )!
    }

    private func item(_ source: CaptureFileDragSource, at date: Date, log: @escaping (String) -> Void = { _ in })
        -> NSPasteboardItem
    {
        source.pasteboardItem(now: date, folder: folder, log: log)
    }

    /// The file the payload names. AppKit stores `public.file-url` as a URL
    /// string, so that is the one shape read here.
    private func fileURL(of item: NSPasteboardItem) throws -> URL {
        try XCTUnwrap(
            item.string(forType: .fileURL).flatMap(URL.init(string:)),
            "the drag carries a real file URL"
        )
    }

    /// The dragged file names itself the way a saved capture does — date AND
    /// time — so two drags in one afternoon cannot share a path.
    func testTwoDragsInOneAfternoonKeepTheirOwnFile() throws {
        let first = try fileURL(of: item(CaptureFileDragSource(image: image(40, 30)), at: at(18, 0, 0)))
        let second = try fileURL(of: item(CaptureFileDragSource(image: image(50, 35)), at: at(18, 30, 15)))

        XCTAssertEqual(
            first.lastPathComponent,
            "Stare-2026-12-01-at-18-00-00.png",
            "the dragged file carries the capture idiom's date and time"
        )
        XCTAssertEqual(second.lastPathComponent, "Stare-2026-12-01-at-18-30-15.png")
        XCTAssertNotEqual(
            first,
            second,
            "a later drag must not overwrite the file an earlier drop may still read"
        )
        XCTAssertNotEqual(
            try Data(contentsOf: first),
            try Data(contentsOf: second),
            "each drag's file holds its own capture"
        )
    }

    /// Two drags inside the same second still take separate files: the name has
    /// second resolution, and a receiver may be reading the first one.
    func testTwoDragsInTheSameSecondDoNotShareAPath() throws {
        let now = at(9, 15, 42)
        let first = try fileURL(of: item(CaptureFileDragSource(image: image(40, 30)), at: now))
        let second = try fileURL(of: item(CaptureFileDragSource(image: image(50, 35)), at: now))

        XCTAssertNotEqual(first, second, "a same-second drag gets a path of its own")
        XCTAssertEqual(second.lastPathComponent, "Stare-2026-12-01-at-09-15-42-2.png")
        XCTAssertNotEqual(try Data(contentsOf: first), try Data(contentsOf: second))
    }

    /// A file already sitting on the drag's path belongs to an earlier drag: the
    /// new one takes the next free path and never touches it.
    func testAnOccupiedPathIsNeverOverwritten() throws {
        let now = at(14, 5, 9)
        let occupied = folder.appendingPathComponent(CaptureFileDragSource.dragFileName(at: now))
        try Data([0xAA]).write(to: occupied)

        let dragged = try fileURL(of: item(CaptureFileDragSource(image: image(40, 30)), at: now))

        XCTAssertNotEqual(dragged, occupied, "the drag does not reuse a path an earlier drop may still read")
        XCTAssertEqual(try Data(contentsOf: occupied), Data([0xAA]), "the earlier file keeps its bytes")
        XCTAssertNotEqual(try Data(contentsOf: dragged), Data([0xAA]))
    }

    /// The whole tail of names can be taken. Then the payload keeps its bytes,
    /// loses its file, leaves every earlier file untouched and says so — the
    /// last candidate is checked too, so nothing is written over a drop's file.
    func testAFullTailOfNamesDegradesToBytesAndSaysWhy() throws {
        let now = at(11, 11, 11)
        let name = CaptureFileDragSource.dragFileName(at: now)
        let stem = (name as NSString).deletingPathExtension
        for attempt in 1...CaptureFileDragSource.dragFileAttempts {
            let candidate = attempt == 1 ? name : "\(stem)-\(attempt).png"
            try Data([UInt8(attempt % 251)]).write(to: folder.appendingPathComponent(candidate))
        }

        var logged: [String] = []
        let payload = item(CaptureFileDragSource(image: image(40, 30)), at: now, log: { logged.append($0) })

        XCTAssertNil(payload.string(forType: .fileURL), "no free name: the payload carries no file")
        XCTAssertNotNil(payload.data(forType: .png), "the bytes still ride the drag")
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), Data([1]),
                       "the first drag's file keeps its bytes")
        XCTAssertTrue(
            logged.contains { $0.contains("names for this second are taken") },
            "a payload that loses its file says why: \(logged)"
        )
    }

    /// The last name in the tail is still a candidate: ninety-eight taken, the
    /// drag writes the ninety-ninth instead of giving up a name early.
    func testNinetyEightTakenPicksTheLastCandidate() throws {
        let now = at(8, 0, 0)
        let name = CaptureFileDragSource.dragFileName(at: now)
        let stem = (name as NSString).deletingPathExtension
        for attempt in 1...98 {
            let candidate = attempt == 1 ? name : "\(stem)-\(attempt).png"
            try Data([UInt8(attempt % 251)]).write(to: folder.appendingPathComponent(candidate))
        }

        let url = try XCTUnwrap(CaptureFileDragSource.dragFile(Data([9]), now: now, folder: folder))

        XCTAssertEqual(url.lastPathComponent, "\(stem)-99.png", "the last free name is used")
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), Data([1]))
    }

    /// A write the file system refuses is reported through the injected log
    /// instead of vanishing into a nil.
    func testARefusedWriteIsLogged() throws {
        let readOnly = folder.appendingPathComponent("read-only", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnly, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnly.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnly.path) }

        var logged: [String] = []
        let written = CaptureFileDragSource.dragFile(
            Data([1]),
            now: Date(),
            folder: readOnly,
            log: { logged.append($0) }
        )

        XCTAssertNil(written, "a write the folder refuses leaves no file")
        XCTAssertTrue(
            logged.contains { $0.contains("could not be written") },
            "the refusal is logged: \(logged)"
        )
    }

    /// A PNG encoder that returns nothing still leaves a drop an image receiver
    /// takes: the item carries TIFF, and says why it has no file.
    func testAPNGEncodeFailureStillCarriesTIFF() throws {
        var logged: [String] = []
        let payload = CaptureFileDragSource(image: image(40, 30)).pasteboardItem(
            now: Date(),
            folder: folder,
            encoding: { _ in nil },
            log: { logged.append($0) }
        )

        XCTAssertNotNil(payload.data(forType: .tiff), "the fallback carries the capture as TIFF")
        XCTAssertNil(payload.data(forType: .png))
        XCTAssertNil(payload.string(forType: .fileURL), "no PNG means no file: the file is a PNG")
        XCTAssertTrue(
            logged.contains { $0.contains("PNG encode failed") },
            "the fallback says why it happened: \(logged)"
        )
    }

    /// Quitting keeps a drop made moments ago readable for its receiver and
    /// sweeps only what no drop can still be holding.
    func testTheQuitSweepKeepsADropYoungerThanTheGrace() throws {
        let manager = FileManager.default
        let young = folder.appendingPathComponent("Stare-probe-young.png")
        let old = folder.appendingPathComponent("Stare-probe-quit-old.png")
        try Data([1]).write(to: young)
        try Data([2]).write(to: old)
        try manager.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-2 * CaptureFileDragSource.quitGrace)],
            ofItemAtPath: old.path
        )

        CaptureFileDragSource.removeAllDragFiles(folder: folder)

        XCTAssertTrue(manager.fileExists(atPath: young.path), "a drop from a moment ago survives the quit")
        XCTAssertFalse(manager.fileExists(atPath: old.path), "a file no drop is holding goes with the app")
    }

    /// The scratch folder keeps what a drop may still read and drops only what
    /// is older than the lifetime.
    func testOnlyFilesOlderThanTheLifetimeArePruned() throws {
        let manager = FileManager.default
        let old = folder.appendingPathComponent("Stare-probe-old.png")
        let recent = folder.appendingPathComponent("Stare-probe-recent.png")
        try Data([1]).write(to: old)
        try Data([2]).write(to: recent)
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: old.path)
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: recent.path)

        let fresh = try XCTUnwrap(CaptureFileDragSource.dragFile(Data([9]), now: Date(), folder: folder))

        XCTAssertFalse(manager.fileExists(atPath: old.path), "an hour-old drag file is gone")
        XCTAssertTrue(manager.fileExists(atPath: recent.path), "a drop that may still be read keeps its file")
        XCTAssertTrue(manager.fileExists(atPath: fresh.path))
    }

    /// A payload with nothing to write says why: every nil from `dragFile` is
    /// logged, including the capture that carries no bytes at all.
    func testNoBytesToWriteIsLogged() {
        var logged: [String] = []
        let written = CaptureFileDragSource.dragFile(
            nil,
            now: Date(),
            folder: folder,
            log: { logged.append($0) }
        )

        XCTAssertNil(written)
        XCTAssertTrue(
            logged.contains { $0.contains("no PNG bytes to write") },
            "the empty payload says why: \(logged)"
        )
    }

    /// The quit sweep's boundary: a drop from the last few minutes survives, an
    /// older one goes with the app.
    func testTheQuitSweepBoundary() throws {
        let manager = FileManager.default
        func make(_ name: String, age: TimeInterval) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data([1]).write(to: url)
            try manager.setAttributes(
                [.modificationDate: Date().addingTimeInterval(-age)],
                ofItemAtPath: url.path
            )
            return url
        }
        let four = try make("Stare-probe-four.png", age: 240)
        let six = try make("Stare-probe-six.png", age: 360)
        let ten = try make("Stare-probe-ten.png", age: 600)

        CaptureFileDragSource.removeAllDragFiles(folder: folder)

        XCTAssertTrue(manager.fileExists(atPath: four.path), "a drop a form may still submit keeps its file")
        XCTAssertFalse(manager.fileExists(atPath: six.path), "past the grace, the quit takes it")
        XCTAssertFalse(manager.fileExists(atPath: ten.path))
    }

    /// The launch sweep applies the hour-long rule, not the quit's short grace:
    /// what a quit kept minutes ago is still inside the hour and stays.
    func testTheLaunchSweepUsesTheHourNotTheQuitGrace() throws {
        let manager = FileManager.default
        let old = folder.appendingPathComponent("Stare-probe-launch-old.png")
        let graceKept = folder.appendingPathComponent("Stare-probe-launch-ten.png")
        let recent = folder.appendingPathComponent("Stare-probe-launch-recent.png")
        try Data([1]).write(to: old)
        try Data([2]).write(to: graceKept)
        try Data([3]).write(to: recent)
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: old.path)
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: graceKept.path)

        CaptureFileDragSource.pruneDragFiles(folder: folder)

        XCTAssertFalse(manager.fileExists(atPath: old.path), "two hours is past the hour")
        XCTAssertTrue(
            manager.fileExists(atPath: graceKept.path),
            "ten minutes is inside the hour, so the launch sweep keeps what a quit kept"
        )
        XCTAssertTrue(manager.fileExists(atPath: recent.path))
    }

    /// What a receiver gets from one item: a file it can open and an image it can
    /// read, both the same capture the `.png` entry carries.
    func testThePayloadReadsBackAsAFileAndAnImage() throws {
        let source = CaptureFileDragSource(image: image(64, 48))
        let payload = item(source, at: Date())
        let url = try fileURL(of: payload)

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("stare-drag-payload-round-trip"))
        pasteboard.releaseGlobally()
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([payload]), "the item writes onto a pasteboard")

        let urls = try XCTUnwrap(pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])
        XCTAssertEqual(urls.first, url, "a receiver reading file URLs gets the dragged file")
        let images = try XCTUnwrap(pasteboard.readObjects(forClasses: [NSImage.self]) as? [NSImage])
        XCTAssertEqual(images.count, 1, "a receiver reading images gets the capture")
        let expected = try XCTUnwrap(CaptureFile.data(for: source.image, format: .png))
        XCTAssertEqual(pasteboard.data(forType: .png), expected, "the bytes are the capture's own encode")
        XCTAssertEqual(try Data(contentsOf: url), expected, "and so is the file beside them")
    }
}

import AppKit
import XCTest

@testable import StareCore

/// The owner's drag report made the capture's drag a REAL file, so its name is no longer the
/// receiver's business: the app names it, and two drags must never share a
/// path — a web upload field reads the dropped file at submit, not at drop, so
/// a second drag overwriting the first drag's file would upload the wrong
/// picture. These tests pin the name (the app's own capture idiom, time
/// included) and the scratch folder's pruning.
final class CaptureDragPayloadTests: XCTestCase {
    private var written: [URL] = []

    override func tearDown() {
        for url in written { try? FileManager.default.removeItem(at: url) }
        written = []
        super.tearDown()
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

    private func fileURL(of item: NSPasteboardItem) throws -> URL {
        try XCTUnwrap(URL(string: try XCTUnwrap(item.string(forType: .fileURL))))
    }

    /// The dragged file names itself the way a saved capture does — date AND
    /// time — so two drags in one afternoon cannot share a path.
    func testTwoDragsInOneAfternoonKeepTheirOwnFile() throws {
        let first = try fileURL(of: CaptureFileDragSource(image: image(40, 30)).pasteboardItem(now: at(18, 0, 0)))
        let second = try fileURL(of: CaptureFileDragSource(image: image(50, 35)).pasteboardItem(now: at(18, 30, 15)))
        written += [first, second]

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
        let first = try fileURL(of: CaptureFileDragSource(image: image(40, 30)).pasteboardItem(now: now))
        let second = try fileURL(of: CaptureFileDragSource(image: image(50, 35)).pasteboardItem(now: now))
        written += [first, second]

        XCTAssertNotEqual(first, second, "a same-second drag gets a path of its own")
        XCTAssertTrue(
            first.lastPathComponent.hasPrefix("Stare-2026-12-01-at-09-15-42"),
            "the second drag keeps the idiom and only differentiates the tail"
        )
        XCTAssertNotEqual(try Data(contentsOf: first), try Data(contentsOf: second))
    }

    /// The scratch folder keeps what a drop may still read and drops only what
    /// is older than the lifetime.
    func testOnlyFilesOlderThanTheLifetimeArePruned() throws {        let folder = CaptureFileDragSource.dragFolder
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = folder.appendingPathComponent("Stare-probe-old.png")
        let recent = folder.appendingPathComponent("Stare-probe-recent.png")
        try Data([1]).write(to: old)
        try Data([2]).write(to: recent)
        written += [old, recent]
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: old.path)
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: recent.path)

        let fresh = try XCTUnwrap(CaptureFileDragSource.dragFile(Data([9]), now: Date()))
        written.append(fresh)

        XCTAssertFalse(manager.fileExists(atPath: old.path), "an hour-old drag file is gone")
        XCTAssertTrue(manager.fileExists(atPath: recent.path), "a drop that may still be read keeps its file")
        XCTAssertTrue(manager.fileExists(atPath: fresh.path))
    }

    /// A file already sitting on the drag's path belongs to an earlier drag: the
    /// new one takes the next free path and never touches it.
    func testAnOccupiedPathIsNeverOverwritten() throws {
        let now = at(14, 5, 9)
        let occupied = CaptureFileDragSource.dragFolder.appendingPathComponent(
            CaptureFileDragSource.dragFileName(at: now)
        )
        try FileManager.default.createDirectory(
            at: CaptureFileDragSource.dragFolder,
            withIntermediateDirectories: true
        )
        try Data([0xAA]).write(to: occupied)
        written.append(occupied)

        let dragged = try fileURL(of: CaptureFileDragSource(image: image(40, 30)).pasteboardItem(now: now))
        written.append(dragged)

        XCTAssertNotEqual(dragged, occupied, "the drag does not reuse a path an earlier drop may still read")
        XCTAssertEqual(try Data(contentsOf: occupied), Data([0xAA]), "the earlier file keeps its bytes")
        XCTAssertNotEqual(try Data(contentsOf: dragged), Data([0xAA]))
    }

    /// What a receiver gets from one item: a file it can open and an image it can
    /// read, both the same capture the `.png` entry carries.
    func testThePayloadReadsBackAsAFileAndAnImage() throws {
        let source = CaptureFileDragSource(image: image(64, 48))
        let item = source.pasteboardItem()
        let url = try fileURL(of: item)
        written.append(url)

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("stare-drag-payload-round-trip"))
        pasteboard.releaseGlobally()
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([item]), "the item writes onto a pasteboard")

        let urls = try XCTUnwrap(pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])
        XCTAssertEqual(urls.first, url, "a receiver reading file URLs gets the dragged file")
        let images = try XCTUnwrap(pasteboard.readObjects(forClasses: [NSImage.self]) as? [NSImage])
        XCTAssertEqual(images.count, 1, "a receiver reading images gets the capture")
        let expected = try XCTUnwrap(CaptureFile.data(for: source.image, format: .png))
        XCTAssertEqual(pasteboard.data(forType: .png), expected, "the bytes are the capture's own encode")
        XCTAssertEqual(try Data(contentsOf: url), expected, "and so is the file beside them")
    }
}

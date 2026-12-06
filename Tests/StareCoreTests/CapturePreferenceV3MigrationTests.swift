import Foundation
import XCTest

@testable import StareCore

/// S4 (Settings IA v2 / T1): `CapturePreference` v3 replaces the v2 shape —
/// `destination` (`.clipboard` | `.folder(path)`) plus `copyAfterCapture` and
/// `saveAfterCapture` — with `copyToClipboard`, `saveToFile` and ONE
/// remembered `folder`, where at least one of copy/save is always on.
///
/// The v2 → v3 migration must preserve today's behaviour exactly:
/// - `copyToClipboard = (destination == .clipboard) || copyAfterCapture`
/// - `saveToFile = (destination == .folder) || saveAfterCapture`
/// - `folder = the destination's path`, else `defaultDestinationFolder`
///
/// Every one of the 8 v2 field combinations is encoded as the blob a v2
/// build actually wrote and decoded by THIS build's decoder.
private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func decode(_ data: Data) throws -> CapturePreference {
    try JSONDecoder().decode(CapturePreference.self, from: data)
}

final class CapturePreferenceV3MigrationTests: XCTestCase {
    // MARK: The 8 v2 combinations

    /// The document shape v2 stamped on every capture blob it wrote: the
    /// version, the destination (encoded value with its path), and the two
    /// after-capture flags. Only the fields the migration reads are needed —
    /// the decoder is lenient about everything else.
    private func v2Blob(
        destination: String, // "clipboard", "folder" or "absent"
        copyAfterCapture: Bool? = nil,
        saveAfterCapture: Bool? = nil,
        version: Int? = 2
    ) throws -> Data {
        var object: [String: Any] = ["format": "png", "fileNamePrefix": "Shots"]
        if let version { object["version"] = version }
        switch destination {
        case "clipboard": object["destination"] = ["clipboard": true]
        case "folder": object["destination"] = ["folder": migrationFolder]
        case "absent": break
        default: XCTFail("unknown destination spelling \(destination)")
        }
        if let copyAfterCapture { object["copyAfterCapture"] = copyAfterCapture }
        if let saveAfterCapture { object["saveAfterCapture"] = saveAfterCapture }
        return try JSONSerialization.data(withJSONObject: object)
    }

    /// A temp folder each decode round names, the way a v2 build stored its
    /// destination's real path. Fixed for one test instance so the blob and
    /// the expectation name the same path.
    private lazy var migrationFolder: String = {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-v3-migration-\(UUID().uuidString)")
            .path
    }()

    /// The migration formula, straight from S4.
    private func expected(
        destination: CaptureDestination,
        copyAfterCapture: Bool,
        saveAfterCapture: Bool
    ) -> CapturePreference {
        // Build field by field so the assertion is not one equality against a
        // construction that shares the formula's own code path.
        var expected: CapturePreference
        if case .clipboard = destination {
            expected = CapturePreference(
                copyToClipboard: true, saveToFile: saveAfterCapture,
                folder: CapturePreference.defaultDestinationFolder)
        } else if case .folder(let path) = destination {
            expected = CapturePreference(
                copyToClipboard: copyAfterCapture, saveToFile: true, folder: path)
        } else {
            XCTFail("unknown destination shape")
            expected = CapturePreference()
        }
        expected.fileNamePrefix = "Shots"
        expected.fileNameTemplate = "" // the v2 stamped blob carries no template key
        return expected.withShippedShadowGeometry
    }

    func testAllEightV2CombinationsMigrateEquallyThroughDecodeAndInit() throws {
        let destinations: [(String, CaptureDestination)] = [
            ("clipboard", .clipboard), ("folder", .folder(path: migrationFolder)),
        ]
        for (spelling, destination) in destinations {
            for copyAfterCapture in [false, true] {
                for saveAfterCapture in [false, true] {
                    let decoded = try decode(try v2Blob(
                        destination: spelling,
                        copyAfterCapture: copyAfterCapture,
                        saveAfterCapture: saveAfterCapture
                    ))
                    XCTAssertEqual(
                        decoded,
                        expected(
                            destination: destination,
                            copyAfterCapture: copyAfterCapture,
                            saveAfterCapture: saveAfterCapture
                        ),
                        "destination=\(spelling) copyAfter=\(copyAfterCapture) saveAfter=\(saveAfterCapture)"
                    )
                    // And the two formula lines, read directly, so a broken
                    // equality (a field nobody set) still shows its cause.
                    let wantsCopy = (spelling == "clipboard") || copyAfterCapture
                    let wantsSave = (spelling == "folder") || saveAfterCapture
                    XCTAssertEqual(decoded.copyToClipboard, wantsCopy)
                    XCTAssertEqual(decoded.saveToFile, wantsSave)
                    if case .folder(let path) = destination {
                        XCTAssertEqual(decoded.folder, path)
                    } else {
                        XCTAssertEqual(
                            decoded.folder, CapturePreference.defaultDestinationFolder,
                            "a clipboard destination remembers the fresh-install folder")
                    }
                    // Rest of the document survives untouched.
                    XCTAssertEqual(decoded.format, .png)
                    XCTAssertEqual(decoded.fileNamePrefix, "Shots")
                }
            }
        }
    }

    /// An after-capture flag absent from the blob is OFF — a preference that
    /// never existed is never read as on, whichever destination it carries.
    func testAV2BlobWithoutTheFlagsMigratesWithBothFlagsOff() throws {
        let clipboard = try decode(try v2Blob(destination: "clipboard"))
        XCTAssertTrue(clipboard.copyToClipboard, "a clipboard destination copies today; the migration keeps it")
        XCTAssertFalse(clipboard.saveToFile)
        let folder = try decode(try v2Blob(destination: "folder"))
        XCTAssertFalse(folder.copyToClipboard)
        XCTAssertTrue(folder.saveToFile, "a folder destination saves today; the migration keeps it")

        // A document with NO destination key at all decodes to `.clipboard`
        // (the stored default), which the formula turns into copy-on.
        let absent = try decode(try v2Blob(destination: "absent"))
        XCTAssertTrue(absent.copyToClipboard)
        XCTAssertFalse(absent.saveToFile)
        XCTAssertEqual(absent.folder, CapturePreference.defaultDestinationFolder)
    }

    /// Garbage flag values never read as ON: the lenient idiom defaults them
    /// off before the formula runs.
    func testGarbageFlagValuesInAV2BlobDefaultOff() throws {
        var object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try v2Blob(destination: "clipboard")) as? [String: Any])
        object["copyAfterCapture"] = "yes"
        object["saveAfterCapture"] = 1
        let decoded = try decode(try JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(decoded.copyToClipboard, "the clipboard destination alone forces the copy on")
        XCTAssertFalse(decoded.saveToFile)
    }

    /// A v2 blob carrying an explicitly cleared template keeps the cleared
    /// choice — the template migration never moves a version-stamped
    /// document — while the delivery fields migrate anyway.
    func testAV2StampedBlobMigratesDeliveryButNeverTheClearedTemplate() throws {
        var object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try v2Blob(destination: "clipboard")) as? [String: Any])
        object["fileNameTemplate"] = ""
        let decoded = try decode(try JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.fileNameTemplate, "", "a stamped cleared template is a choice, kept")
        XCTAssertTrue(decoded.copyToClipboard)
        XCTAssertFalse(decoded.saveToFile)
    }

    // MARK: The v3 shape on disk

    /// Whatever this build writes is stamped v3 and carries no v2 keys: a
    /// later build must not see a `destination` this build never chose.
    func testThisBuildStampsVersion3AndWritesNoV2Keys() throws {
        var preference = CapturePreference(copyToClipboard: true, saveToFile: true, folder: "/tmp/shots")
        preference.fileNamePrefix = "Shots"
        let data = try JSONEncoder().encode(preference)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 3, "the v3 shape is stamped")
        XCTAssertNil(object["destination"], "the v2 destination key is gone")
        XCTAssertNil(object["copyAfterCapture"])
        XCTAssertNil(object["saveAfterCapture"])
        XCTAssertEqual(object["copyToClipboard"] as? Bool, true)
        XCTAssertEqual(object["saveToFile"] as? Bool, true)
        XCTAssertEqual(object["folder"] as? String, "/tmp/shots")
        // A v3 blob loads identical — the round trip is exact.
        XCTAssertEqual(try decode(data), preference)
        // And the name still follows the prefix: the template is cleared here
        // so the prefix branch (not the shipped template's literal 'Stare-')
        // names the file.
        preference.fileNameTemplate = ""
        XCTAssertEqual(
            preference.fileName(at: calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!, calendar: calendar)
                .hasPrefix("Shots-"), true)
    }

    /// A v3 blob without some of its own keys (a hand edit) falls back
    /// leniently: delivery defaults land on the fresh-install shape, never
    /// on a capture with nowhere to go.
    func testAV3BlobWithMissingDeliveryFieldsStillHasSomewhereToGo() throws {
        let decoded = try decode(Data(#"{"version":3,"fileNamePrefix":"Shots"}"#.utf8))
        XCTAssertFalse(decoded.copyToClipboard)
        XCTAssertTrue(decoded.saveToFile)
        XCTAssertEqual(decoded.folder, CapturePreference.defaultDestinationFolder)
    }

    // MARK: At least one is always on

    /// S4: a capture always has somewhere to go. Every path that could turn
    /// both off keeps one on — assignment, decode and the fresh default.
    func testAtLeastOneDeliveryIsAlwaysOn() {
        XCTAssertTrue(CapturePreference().copyToClipboard || CapturePreference().saveToFile)

        var preference = CapturePreference(copyToClipboard: true, saveToFile: true)
        preference.copyToClipboard = false
        XCTAssertFalse(preference.copyToClipboard, "the save carries the delivery when the copy goes")
        XCTAssertTrue(preference.saveToFile)

        preference.copyToClipboard = true
        preference.saveToFile = false
        XCTAssertTrue(preference.copyToClipboard, "turning the last one off re-arms the copy")
        XCTAssertFalse(preference.saveToFile)
    }

    // MARK: The fresh install

    /// v3's fresh default is the v2 fresh default's delivery byte for byte:
    /// PNG saved into `~/Downloads` (`destination = .folder(Downloads)`,
    /// both after-capture options off), no copy on the pasteboard.
    func testFreshDefaultSavesIntoDownloadsAndCopiesNothing() {
        let fresh = CapturePreference()
        XCTAssertFalse(fresh.copyToClipboard)
        XCTAssertTrue(fresh.saveToFile)
        XCTAssertEqual(fresh.folder, CapturePreference.defaultDestinationFolder)
        XCTAssertEqual(fresh, CapturePreference.standard)
        XCTAssertEqual(CapturePreference.defaultDestinationFolder, "~/Downloads")
        XCTAssertEqual(
            (fresh.folder as NSString).expandingTildeInPath,
            (NSHomeDirectory() as NSString).appendingPathComponent("Downloads"))
    }

    /// S4: the invariant holds on the CONSTRUCTOR too, not only on decode and
    /// on the panes. Two `false`s used to build a preference that delivered
    /// nothing — no pasteboard write, no file — silently.
    func testInitNeverStoresBothDeliveryFlagsOff() {
        let bothOff = CapturePreference(copyToClipboard: false, saveToFile: false)
        XCTAssertTrue(
            bothOff.copyToClipboard || bothOff.saveToFile,
            "S4: a constructed preference must have somewhere to go")
    }


    /// S4/L5: the owner-approved derived path. A v2 clipboard destination with
    /// save-after migrates to `saveToFile` on the remembered folder, so the
    /// card's Save and the editor's ⌘S write a file there instead of copying or
    /// opening a panel. Pinned because it IS a behaviour change, deliberately
    /// accepted, not a drift.
    func testAMigratedClipboardSaveAfterPreferenceSavesIntoTheRememberedFolder() throws {
        let decoded = try JSONDecoder().decode(
            CapturePreference.self,
            from: Data(#"""
            {"version":2,"format":"png","destination":{"clipboard":true},"copyAfterCapture":false,"saveAfterCapture":true}
            """#.utf8))
        XCTAssertTrue(decoded.saveToFile)
        XCTAssertTrue(decoded.isUsableFolder)
        XCTAssertEqual(
            URL(fileURLWithPath: decoded.folder).path,
            (NSHomeDirectory() as NSString).appendingPathComponent("Downloads"),
            "the write target the card's Save and the editor's save-in-place resolve")
    }

}

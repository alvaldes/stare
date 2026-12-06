import Foundation
import XCTest

@testable import StareCore

/// Tests for the persisted capture preferences (T3/S6): today's capture is a
/// PNG written to the clipboard with the suggested name "Stare.png", so the
/// defaults must reproduce exactly that, and every unsafe value the blob or a
/// setter can produce must fall back instead of reaching the filesystem.

/// Gregorian UTC calendar and fixed dates, so time-dependent code has nothing
/// to inject from the environment.
private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
}

private func decode(_ json: String) throws -> CapturePreference {
    try JSONDecoder().decode(CapturePreference.self, from: Data(json.utf8))
}

final class CapturePreferenceTests: XCTestCase {
    // MARK: Formats

    func testFormatsArePngAndJpegWithTitlesAndExtensions() {
        XCTAssertEqual(CaptureFormat.allCases, [.png, .jpeg])
        XCTAssertEqual(CaptureFormat.png.title, "PNG")
        XCTAssertEqual(CaptureFormat.png.fileExtension, "png")
        XCTAssertEqual(CaptureFormat.jpeg.title, "JPEG")
        XCTAssertEqual(CaptureFormat.jpeg.fileExtension, "jpg")
    }

    // MARK: Defaults reproduce today's behaviour (S6/S7)

    /// S6 canary — re-derived once in S6 (L4) and again by S4/IA (T1): the
    /// fresh install's capture delivery is a file written into the Downloads
    /// folder, with NO pasteboard copy — the v2 fresh default's delivery
    /// byte for byte. The rest of the fresh document is unchanged.
    func testStandardIsPngToTheFreshInstallFolderWithStarePrefix() {
        XCTAssertEqual(CapturePreference.standard.format, .png)
        XCTAssertFalse(CapturePreference.standard.copyToClipboard, "the fresh default copies nothing")
        XCTAssertTrue(CapturePreference.standard.saveToFile, "the fresh default saves")
        XCTAssertEqual(CapturePreference.defaultDestinationFolder, "~/Downloads")
        XCTAssertEqual(CapturePreference.standard.fileNamePrefix, "Stare")
        XCTAssertEqual(CapturePreference.standard, CapturePreference())
    }

    /// "A fresh CapturePreference resolves to ~/Downloads": the stored tilde
    /// path is what `CaptureFile.write` expands before it writes, so the
    /// resolution must name the home Downloads folder.
    func testTheFreshDestinationResolvesToTheHomeDownloadsFolder() {
        let resolved = (CapturePreference.defaultDestinationFolder as NSString).expandingTildeInPath
        XCTAssertEqual(
            resolved,
            (NSHomeDirectory() as NSString).appendingPathComponent("Downloads"))
    }

    func testFreshInstallTemplateIsTheDocumentedTemplate() {
        // The shipped default is the explicit template that says what it does: it
        // renders, byte for byte, the name the empty template's legacy branch
        // produced — so the field's own example row and the save paths agree.
        XCTAssertEqual(CapturePreference.defaultFileNameTemplate, "Stare-{date}-at-{time}")
        XCTAssertEqual(CapturePreference().fileNameTemplate, "Stare-{date}-at-{time}")
        XCTAssertEqual(CapturePreference.standard.fileNameTemplate, "Stare-{date}-at-{time}")
    }

    // MARK: File name shape

    func testFileNameHasPinnedShapeAndExtensionPerFormat() {
        let at = date(2026, 11, 21, 14, 5, 33)
        XCTAssertEqual(CapturePreference.standard.fileName(at: at, calendar: calendar), "Stare-2026-11-21-at-14-05-33.png")

        var jpeg = CapturePreference.standard
        jpeg.format = .jpeg
        XCTAssertEqual(jpeg.fileName(at: at, calendar: calendar), "Stare-2026-11-21-at-14-05-33.jpg")
    }

    func testFileNameGroupNameStaysStableWithCustomPrefix() {
        var prefs = CapturePreference.standard
        prefs.fileNamePrefix = "Shots"
        // The prefix drives the name only when no template is set — the
        // stored-empty case (S4): a stored preference with `""` keeps the
        // user's prefix, byte for byte. A fresh install carries the explicit
        // default template instead, pinned where the default is tested.
        prefs.fileNameTemplate = ""
        XCTAssertEqual(prefs.fileName(at: date(2026, 1, 2, 3, 4, 5), calendar: calendar), "Shots-2026-01-02-at-03-04-05.png")
    }

    func testFileNameIsNeverDefeatedByUnsafeValues() {
        // Whatever garbage produced the preference, the produced name carries
        // only the escaped-safe character set: prefix alphanumerics, "-", "_",
        // "." and the date's digits, so no character ever needs quoting.
        let at = date(2026, 11, 21, 14, 5, 33)
        var prefs = CapturePreference(format: .png, destination: .clipboard, fileNamePrefix: "a/b c\u{301}")
        let name = prefs.fileName(at: at, calendar: calendar)
        XCTAssertEqual(name, "Stare-2026-11-21-at-14-05-33.png")
        XCTAssertEqual(name, name.filter { $0.isASCII })
    }

    // MARK: Prefix sanitisation

    func testPrefixSanitisationFallsBackToStareOnUnsafeValues() {
        func prefix(_ raw: String) -> String {
            CapturePreference(format: .png, destination: .clipboard, fileNamePrefix: raw).fileNamePrefix
        }
        XCTAssertEqual(prefix(""), "Stare")
        XCTAssertEqual(prefix("   "), "Stare")
        XCTAssertEqual(prefix("My Shots"), "Stare") // space needs quoting
        XCTAssertEqual(prefix("a/b"), "Stare") // path separator
        XCTAssertEqual(prefix("a:b"), "Stare") // classic macOS separator
        XCTAssertEqual(prefix("main.swift"), "main.swift")
        XCTAssertEqual(prefix("Shots-2026"), "Shots-2026")
        XCTAssertEqual(prefix("fotos_é"), "Stare") // non-ASCII needs escaping
    }

    func testAssignedPrefixIsSanitisedToo() {
        var prefs = CapturePreference.standard
        prefs.fileNamePrefix = "a/b"
        XCTAssertEqual(prefs.fileNamePrefix, "Stare")
        prefs.fileNamePrefix = "Boards"
        XCTAssertEqual(prefs.fileNamePrefix, "Boards")
    }

    // MARK: The remembered folder (v3 S4/IA)

    func testUsableFolderPathsSurvive() {
        XCTAssertEqual(
            CapturePreference(format: .png, destination: .folder(path: "~/Pictures/Screenshots"), fileNamePrefix: "Stare").folder,
            "~/Pictures/Screenshots"
        )
        XCTAssertEqual(
            CapturePreference(format: .png, destination: .folder(path: "/tmp/shots"), fileNamePrefix: "Stare").folder,
            "/tmp/shots"
        )
        XCTAssertTrue(
            CapturePreference(format: .png, destination: .folder(path: "~/Pictures/Screenshots")).isUsableFolder)
    }

    /// The v2 init degraded an unusable folder destination to the
    /// clipboard; the legacy parameter keeps that exactly — the copy stays
    /// on, the save goes off, and the fresh-install folder is the one
    /// remembered.
    func testUnusableDestinationFallsBackToClipboard() {
        func delivery(_ path: String) -> CapturePreference {
            CapturePreference(format: .png, destination: .folder(path: path), fileNamePrefix: "Stare")
        }
        for unusable in ["", "   ", "relative/shots", "Downloads"] {
            let preference = delivery(unusable)
            XCTAssertTrue(preference.copyToClipboard, "\(unusable) must copy today; v2 degraded to the clipboard")
            XCTAssertFalse(preference.saveToFile, "\(unusable) must not save today; v2 degraded to the clipboard")
            XCTAssertEqual(
                preference.folder, CapturePreference.defaultDestinationFolder,
                "a degraded destination remembers the fresh-install folder")
        }
    }

    // MARK: Lenient decoding

    func testUnknownFormatFallsBackToPngAndKeepsTheRestOfTheDocument() throws {
        let decoded = try decode(
            #"{"format":"heic","destination":{"folder":"/tmp/shots"},"fileNamePrefix":"Shots"}"#
        )
        XCTAssertEqual(decoded.format, .png)
        XCTAssertTrue(decoded.saveToFile, "the stored folder destination still saves")
        XCTAssertEqual(decoded.folder, "/tmp/shots")
        XCTAssertEqual(decoded.fileNamePrefix, "Shots")
    }

    func testUnusableDestinationInBlobFallsBackToClipboardAndKeepsTheRest() throws {
        let decoded = try decode(
            #"{"format":"jpeg","destination":{"folder":"   "},"fileNamePrefix":"Shots"}"#
        )
        XCTAssertEqual(decoded.format, .jpeg)
        XCTAssertTrue(decoded.copyToClipboard, "a degraded v2 destination is the clipboard, which copies")
        XCTAssertFalse(decoded.saveToFile)
        XCTAssertEqual(decoded.folder, CapturePreference.defaultDestinationFolder)
        XCTAssertEqual(decoded.fileNamePrefix, "Shots")
    }

    func testUnsafePrefixInBlobFallsBackToStareAndKeepsTheRest() throws {
        let decoded = try decode(
            #"{"format":"jpeg","destination":{"clipboard":true},"fileNamePrefix":"a/b"}"#
        )
        XCTAssertEqual(decoded.format, .jpeg)
        XCTAssertTrue(decoded.copyToClipboard, "the stored clipboard destination copies")
        XCTAssertFalse(decoded.saveToFile)
        XCTAssertEqual(decoded.fileNamePrefix, "Stare")
    }

    func testMissingFieldsTakeStandard() throws {
        // S8 canary — re-aimed once in S4 (L6), again in S8, now in S6 (L4):
        // without a `version` key the document predates version stamping, so
        // `{}` is a pre-change document whose missing template field is the
        // old shipped default `""`. The migration moves it to the shipped
        // template. And the S6 no-migration rule holds through the v3 shape
        // too: the missing `destination` key keeps the era's clipboard
        // default, migrated — copy on, save off, the fresh-install folder
        // remembered — so the decode differs from the fresh standard
        // document, whose save is on.
        let stored = CapturePreference(format: .png, destination: .clipboard, fileNamePrefix: "Stare")
            .withShippedShadowGeometry
        XCTAssertEqual(try decode(#"{}"#), stored)
        XCTAssertNotEqual(
            try decode(#"{}"#), CapturePreference.standard,
            "a stored document without a destination is not migrated to the fresh default")
        XCTAssertEqual(try decode(#"{"version":2}"#).fileNameTemplate, "")
        XCTAssertTrue(try decode(#"{"version":2}"#).copyToClipboard)
        XCTAssertFalse(try decode(#"{"version":2}"#).saveToFile)
        XCTAssertEqual(try decode(#"{"version":2}"#).folder, CapturePreference.defaultDestinationFolder)
    }

    // MARK: Stored destinations are never migrated (S6, through the v3 shape)

    /// Stored preferences keep whatever folder they hold: a stored folder
    /// path decodes untouched into the ONE remembered folder, and a stored
    /// clipboard choice stays copy-only — the fresh-install default never reaches back into them.
    func testAStoredDestinationIsKeptExactlyAsItHolds() throws {
        let stored = try decode(
            #"{"format":"png","destination":{"folder":"/Users/al/Pictures/Stare"},"fileNamePrefix":"Stare"}"#)
        XCTAssertEqual(stored.folder, "/Users/al/Pictures/Stare")
        XCTAssertTrue(stored.saveToFile)
        XCTAssertFalse(stored.copyToClipboard)
        XCTAssertEqual(try decode(Self.oldStoredCapture).copyToClipboard, true)
        XCTAssertFalse(try decode(Self.oldStoredCapture).saveToFile)
        XCTAssertEqual(
            try decode(#"{"format":"png","destination":{"folder":"~/Pictures/Stare"},"fileNamePrefix":"Stare"}"#)
                .folder,
            "~/Pictures/Stare",
            "even a home-anchored path identical in meaning is kept as stored, never rewritten")
    }

    // MARK: The default reaches a preference stored before it (S8)

    /// The capture document the template-era builds stored: every field this
    /// build writes, carrying the old shipped default `""` — and no `version`
    /// key, because version stamping begins with this change. The owner's
    /// stored blob is this document byte for byte.
    private static let oldStoredCapture = #"{"format":"png","destination":{"clipboard":true},"fileNamePrefix":"Stare","downscaleMode":"off","maxSaveWidth":1600,"fileNameTemplate":"","backdropPadding":0,"backdropCornerRadius":0,"backdropShadow":false}"#

    /// The old stored default migrates once to the shipped template: the
    /// document carries no `version` key (it predates stamping), its stored
    /// template is exactly `""` — the old default — and decoding answers the
    /// template this build ships, so `Stare-{date}-at-{time}` finally reaches
    /// the install that stored `""` before it existed. The rendered name is
    /// unchanged: the template and the legacy branch produce the same name.
    func testStoredOldBlobWithTheOldDefaultMigratesToTheShippedDefault() throws {
        let decoded = try decode(Self.oldStoredCapture)
        XCTAssertEqual(decoded.fileNameTemplate, CapturePreference.defaultFileNameTemplate)
        XCTAssertEqual(
            decoded.fileName(at: date(2026, 11, 21, 14, 5, 33), calendar: calendar),
            "Stare-2026-11-21-at-14-05-33.png",
            "the migration changes what the field says, never the name it renders"
        )
        // The same pre-change generation when a readable older version is
        // present: nothing wrote one yet, but the rule is the shape's.
        XCTAssertEqual(try decode(#"{"version":1,"fileNameTemplate":""}"#).fileNameTemplate, CapturePreference.defaultFileNameTemplate)
    }

    /// A stored template that is anything else is a user's choice, and the
    /// migration never touches it — at any version, including the unstamped
    /// generation.
    func testStoredBlobWithACustomTemplateKeepsItByteForByte() throws {
        let custom = "boards-{date}"
        for (label, json) in [
            ("unstamped", #"{"fileNameTemplate":"boards-{date}"}"#),
            ("version 1", #"{"version":1,"fileNameTemplate":"boards-{date}"}"#),
            ("version 2", #"{"version":2,"fileNameTemplate":"boards-{date}"}"#),
        ] {
            XCTAssertEqual(try decode(json).fileNameTemplate, custom, "a \(label) document keeps a chosen template")
        }
    }

    /// A document at the current version carries a choice: an explicitly
    /// cleared template stays empty, and the legacy branch keeps answering —
    /// this is the state a user reaches by clearing the field after upgrading.
    func testStoredBlobAtTheCurrentVersionWithAnEmptyTemplateStaysEmpty() throws {
        for (label, json) in [
            ("current", #"{"version":2,"fileNamePrefix":"Shots","fileNameTemplate":""}"#),
            ("beyond", #"{"version":3,"fileNamePrefix":"Shots","fileNameTemplate":""}"#),
        ] {
            let decoded = try decode(json)
            XCTAssertEqual(decoded.fileNameTemplate, "", "a \(label) version keeps the cleared template")
            XCTAssertEqual(
                decoded.fileName(at: date(2026, 11, 21, 14, 5, 33), calendar: calendar),
                "Shots-2026-11-21-at-14-05-33.png",
                "a \(label) version keeps the prefix naming the files"
            )
        }
    }

    /// The toolbar's hard-won rule (9efcbbd), kept here: a version this build
    /// cannot read is a document this build does not understand — it counts as
    /// current, and the migration never runs on it.
    func testAGarbledVersionNeverMigratesTheTemplate() throws {
        for garbled in ["\"abc\"", "true", "2.5", "null", "\"2\"", "[]"] {
            let json = "{\"version\":" + garbled + ",\"fileNamePrefix\":\"Stare\",\"fileNameTemplate\":\"\"}"
            XCTAssertEqual(
                try decode(json).fileNameTemplate,
                "",
                "a document whose version is \(garbled) must be left exactly as stored"
            )
        }
    }

    /// The upgrade may move the template and nothing else: every other field
    /// of the stored capture document survives a decode that migrates it.
    func testTheMigrationTouchesNothingElseInTheStoredCaptureDocument() throws {
        let decoded = try decode(
            #"{"format":"jpeg","destination":{"folder":"/Users/al/Pictures/Stare"},"fileNamePrefix":"Shots","downscaleMode":"maxWidth","maxSaveWidth":900,"fileNameTemplate":"","backdropPadding":40,"backdropCornerRadius":12,"backdropShadow":true}"#
        )
        var expected = CapturePreference(
            format: .jpeg,
            destination: .folder(path: "/Users/al/Pictures/Stare"),
            fileNamePrefix: "Shots"
        )
        expected.downscaleMode = .maxWidth
        expected.maxSaveWidth = 900
        expected.backdropPadding = 40
        expected.backdropCornerRadius = 12
        expected.backdropShadow = true
        XCTAssertEqual(decoded, expected.withShippedShadowGeometry)
    }

    /// Whatever this build itself saved is never migrated again: the document
    /// it writes carries the current version, so a template the user cleared
    /// afterwards reloads as the cleared choice — the after-upgrade empty.
    func testADeliberatelyClearedTemplateSurvivesThisBuildsOwnSave() throws {
        var cleared = CapturePreference.standard
        cleared.fileNamePrefix = "Shots"
        cleared.fileNameTemplate = ""
        let data = try JSONEncoder().encode(cleared)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, CapturePreference.currentVersion, "this build stamps every capture document it writes")
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: data), cleared)
    }

    // MARK: Round trip

    func testRoundTripsThroughJSON() throws {
        let saved = CapturePreference(
            format: .jpeg,
            destination: .folder(path: "/Users/al/Pictures/Stare"),
            fileNamePrefix: "Shots"
        )
        let data = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: data), saved)
    }

    func testStandardRoundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(CapturePreference.standard)
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: data), CapturePreference.standard)
    }

    // MARK: Downscaling on save (T7/S14) — off by default

    func testStandardSavesExactlyAsCaptured() {
        // Off by default: every capture is saved exactly as today.
        XCTAssertEqual(CapturePreference.standard.downscaleMode, .off)
        XCTAssertEqual(CapturePreference.standard.maxSaveWidth, CapturePreference.defaultMaxSaveWidth)
    }

    func testMaxSaveWidthNeverDegradesToNothing() {
        var preference = CapturePreference.standard
        preference.maxSaveWidth = 800
        XCTAssertEqual(preference.maxSaveWidth, 800)
        preference.maxSaveWidth = 0
        XCTAssertEqual(preference.maxSaveWidth, 1)
        preference.maxSaveWidth = -50
        XCTAssertEqual(preference.maxSaveWidth, 1)
    }

    func testDownscaleSettingsRoundTripThroughJSON() throws {
        var saved = CapturePreference.standard
        saved.downscaleMode = .maxWidth
        saved.maxSaveWidth = 1200
        let data = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: data), saved)

        saved.downscaleMode = .oneX
        saved.maxSaveWidth = CapturePreference.defaultMaxSaveWidth
        let oneXData = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: oneXData), saved)
    }

    func testBlobWithoutDownscaleFieldsKeepsSavingExactlyAsToday() throws {
        // A document written before downscaling existed decodes with the
        // switch off and the default width, and every other field intact.
        let decoded = try decode(
            #"{"format":"jpeg","destination":{"folder":"/tmp/shots"},"fileNamePrefix":"Shots"}"#
        )
        XCTAssertEqual(decoded.format, .jpeg)
        XCTAssertTrue(decoded.saveToFile)
        XCTAssertEqual(decoded.folder, "/tmp/shots")
        XCTAssertEqual(decoded.fileNamePrefix, "Shots")
        XCTAssertEqual(decoded.downscaleMode, .off)
        XCTAssertEqual(decoded.maxSaveWidth, CapturePreference.defaultMaxSaveWidth)
    }

    func testUnknownDownscaleModeInBlobFallsBackToOffAndKeepsTheRest() throws {
        let decoded = try decode(
            #"{"format":"png","destination":{"clipboard":true},"fileNamePrefix":"Shots","downscaleMode":"squish"}"#
        )
        XCTAssertEqual(decoded.downscaleMode, .off)
        XCTAssertEqual(decoded.fileNamePrefix, "Shots")
    }

    func testGarbageMaxSaveWidthInBlobNeverStoresAZero() throws {
        let decoded = try decode(
            #"{"format":"png","destination":{"clipboard":true},"fileNamePrefix":"Shots","maxSaveWidth":0}"#
        )
        XCTAssertEqual(decoded.maxSaveWidth, 1)
        let wrongType = try decode(
            #"{"format":"png","destination":{"clipboard":true},"fileNamePrefix":"Shots","maxSaveWidth":"wide"}"#
        )
        XCTAssertEqual(wrongType.maxSaveWidth, CapturePreference.defaultMaxSaveWidth)
        XCTAssertEqual(wrongType.downscaleMode, .off)
    }

    // MARK: Area drag chrome (S1/S2) — loupe and guides, on by default

    /// Both pieces of chrome ship ON (S2): a user who dislikes them turns them
    /// off; nobody has to discover them to get the good default.
    func testAreaChromeDefaultsOnForAFreshInstall() {
        XCTAssertEqual(CapturePreference.standard.showAreaLoupe, true)
        XCTAssertEqual(CapturePreference.standard.showAreaGuides, true)
        XCTAssertEqual(CapturePreference().showAreaLoupe, true)
        XCTAssertEqual(CapturePreference().showAreaGuides, true)
    }

    /// The append-only discipline is a promise about the DISK, not just the
    /// protocol. S4/IA performed this round's one allowed bump, because the
    /// delivery shape changed and a migration must run: the version is 3,
    /// the chrome switches still sit after the backdrop fields, and the v2
    /// delivery keys are never written again.
    func testAreaChromeIsAppendedWithoutLosingItsDiscipline() throws {
        XCTAssertEqual(CapturePreference.currentVersion, 3, "the v3 delivery shape is the stamped version")
        // The blob carries the switches; the decode-both-ON test above is the
        // user-facing half of the append-only discipline (a blob written
        // before the fields existed still decodes whole).
        var off = CapturePreference.standard
        off.showAreaLoupe = false
        let object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try JSONEncoder().encode(off)) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 3)
        XCTAssertEqual(object["showAreaLoupe"] as? Bool, false)
        XCTAssertEqual(object["showAreaGuides"] as? Bool, true)
        XCTAssertNil(object["destination"], "the v2 destination key is gone")
        XCTAssertNil(object["copyAfterCapture"])
        XCTAssertNil(object["saveAfterCapture"])
    }

    /// Both switches round-trip through JSON.
    func testAreaChromeRoundTripsThroughJSON() throws {
        var saved = CapturePreference.standard
        saved.showAreaLoupe = false
        let data = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: data), saved)
        var bothOff = CapturePreference.standard
        bothOff.showAreaLoupe = false
        bothOff.showAreaGuides = false
        let bothData = try JSONEncoder().encode(bothOff)
        XCTAssertEqual(try JSONDecoder().decode(CapturePreference.self, from: bothData), bothOff)
    }

    /// A stored blob written before the chrome switches existed decodes with
    /// BOTH ON — the S2 default — and keeps every other field the blob had.
    func testAStoredBlobWithoutTheChromeFieldsDecodesBothOn() throws {
        let decoded = try decode(
            #"{"format":"png","destination":{"clipboard":true},"fileNamePrefix":"Stare","downscaleMode":"off","maxSaveWidth":1600,"fileNameTemplate":"","backdropPadding":0,"backdropCornerRadius":0,"backdropShadow":false}"#
        )
        XCTAssertEqual(decoded.showAreaLoupe, true, "the S2 default reaches the stored blob: the loupe is on")
        XCTAssertEqual(decoded.showAreaGuides, true, "the S2 default reaches the stored blob: the guides are on")
        XCTAssertEqual(decoded.downscaleMode, .off)
        XCTAssertEqual(decoded.maxSaveWidth, 1600)
        XCTAssertEqual(decoded.backdropShadow, false)
    }

    /// A blob with garbage chrome values falls back to ON, keeping the rest.
    func testGarbageChromeValuesInBlobFallBackToOn() throws {
        let decoded = try decode(
            #"{"format":"png","destination":{"clipboard":true},"fileNamePrefix":"Shots","showAreaLoupe":"yes","showAreaGuides":1}"#
        )
        XCTAssertEqual(decoded.showAreaLoupe, true)
        XCTAssertEqual(decoded.showAreaGuides, true)
    }

    // MARK: The v3 delivery decision (S4/IA) — every document has somewhere to go

    /// The fresh default copies nothing and saves: the v2 fresh delivery
    /// (destination = .folder(Downloads), both after-capture options off).
    func testFreshPreferenceCopiesNothingAndSavesIntoDownloads() {
        XCTAssertEqual(CapturePreference().copyToClipboard, false)
        XCTAssertEqual(CapturePreference().saveToFile, true)
        XCTAssertEqual(CapturePreference().folder, CapturePreference.defaultDestinationFolder)
        XCTAssertEqual(CapturePreference.standard.copyToClipboard, false)
        XCTAssertEqual(CapturePreference.standard.saveToFile, true)
    }

    /// A stored v2 blob written before the delivery flags existed migrates
    /// with both flags OFF — a preference that did not exist is never read
    /// as on by accident — while the destination keeps its own delivery:
    /// the clipboard blob saves nothing and the folder blob copies nothing.
    func testAStoredBlobWithoutTheAfterCaptureFieldsMigratesWithBothFlagsOff() throws {
        for (name, destination) in [("clipboard", "{\"clipboard\":true}"), ("folder", "{\"folder\":\"/Users/al/Pictures/Stare\"}")] {
            let decoded = try decode(
                "{\"format\":\"png\",\"destination\":\(destination),\"fileNamePrefix\":\"Stare\"," +
                "\"downscaleMode\":\"off\",\"maxSaveWidth\":1600,\"fileNameTemplate\":\"\"," +
                "\"backdropPadding\":0,\"backdropCornerRadius\":0,\"backdropShadow\":false," +
                "\"showAreaLoupe\":true,\"showAreaGuides\":true}"
            )
            XCTAssertEqual(decoded.copyToClipboard, name == "clipboard", "\(name) blob must keep its destination's own copy")
            XCTAssertEqual(decoded.saveToFile, name == "folder", "\(name) blob must keep its destination's own save")
        }
        // Garbage values for the v2 flags are not inherited truths either:
        // the lenient idiom never reads them as ON before the formula runs.
        let garbage = try decode(
            #"{"format":"png","destination":{"clipboard":true},"copyAfterCapture":"yes","saveAfterCapture":1}"#
        )
        XCTAssertTrue(garbage.copyToClipboard, "the clipboard destination alone forces the copy on")
        XCTAssertFalse(garbage.saveToFile)
    }

    /// A deliberate v3 choice survives a save cycle, each delivery alone.
    func testDeliveryChoicesRoundTripThroughJSON() throws {
        var copied = CapturePreference.standard
        copied.copyToClipboard = true
        let copiedData = try JSONEncoder().encode(copied)
        let copiedBack = try JSONDecoder().decode(CapturePreference.self, from: copiedData)
        XCTAssertEqual(copiedBack.copyToClipboard, true)
        XCTAssertEqual(copiedBack.saveToFile, true, "the fresh save choice is untouched")

        var savedOnly = CapturePreference.standard
        savedOnly.copyToClipboard = true
        savedOnly.saveToFile = false
        let savedData = try JSONEncoder().encode(savedOnly)
        let savedBack = try JSONDecoder().decode(CapturePreference.self, from: savedData)
        XCTAssertEqual(savedBack.copyToClipboard, true, "the invariant: the copy still carries the delivery")
        XCTAssertEqual(savedBack.saveToFile, false, "the deliberate save choice is kept")
    }
}

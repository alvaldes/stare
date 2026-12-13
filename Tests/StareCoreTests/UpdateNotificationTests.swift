import XCTest
@testable import StareCore

/// An automatic update check that finds a newer Stare posts one system
/// notification per version, with what the release brings; clicking it opens
/// the release page. A relaunch, or the next check, never announces the same
/// version again.
final class UpdateNotificationTests: XCTestCase {
    private let page = URL(string: "https://github.com/alvaldes/stare/releases/tag/v1.1.0")!

    private func status(_ release: UpdateRelease?) -> UpdateStatus {
        UpdateStatus(available: release, lastCheck: Date(timeIntervalSince1970: 0), lastCheckFailed: false)
    }

    private func release(_ version: String, highlights: [String] = []) -> UpdateRelease {
        UpdateRelease(version: SemanticVersion(string: version)!, pageURL: page, highlights: highlights)
    }

    func testANewVersionNotAnnouncedYetNotifiesWithItsHighlights() throws {
        let notification = try XCTUnwrap(UpdateNotification.toPost(
            after: status(release("1.1.0", highlights: ["Pin captures", "Faster blur"])),
            lastNotified: nil
        ))
        XCTAssertEqual(notification.title, "Stare 1.1.0 is available")
        XCTAssertEqual(notification.body, "• Pin captures\n• Faster blur")
        XCTAssertEqual(notification.identifier, "update-available")
        XCTAssertEqual(notification.url, page)
        XCTAssertEqual(notification.version, SemanticVersion(string: "1.1.0"))
    }

    func testAReleaseWithoutHighlightsPointsToTheReleasePage() throws {
        let notification = try XCTUnwrap(UpdateNotification.toPost(after: status(release("1.1.0")), lastNotified: nil))
        XCTAssertEqual(notification.body, "Click to see what's new and download it.")
    }

    func testAVersionAlreadyAnnouncedDoesNotNotifyAgain() {
        XCTAssertNil(UpdateNotification.toPost(
            after: status(release("1.1.0")),
            lastNotified: SemanticVersion(string: "1.1.0")
        ))
    }

    func testAVersionNewerThanTheLastAnnouncedNotifies() {
        XCTAssertNotNil(UpdateNotification.toPost(
            after: status(release("1.2.0")),
            lastNotified: SemanticVersion(string: "1.1.0")
        ))
    }

    func testNoAvailableReleaseDoesNotNotify() {
        XCTAssertNil(UpdateNotification.toPost(after: status(nil), lastNotified: nil))
    }

    func testAFailedCheckDoesNotNotify() {
        var failed = status(release("1.1.0"))
        failed.lastCheckFailed = true
        XCTAssertNil(UpdateNotification.toPost(after: failed, lastNotified: nil))
    }

    // MARK: The persisted announced version

    func testTheAnnouncedVersionRoundTripsThroughThePreferencesBlob() throws {
        let stored = UpdateSchedulePreference(
            schedule: .daily,
            lastCheck: Date(timeIntervalSince1970: 100),
            lastNotifiedVersion: SemanticVersion(string: "1.1.0")
        )
        let decoded = try JSONDecoder().decode(UpdateSchedulePreference.self, from: JSONEncoder().encode(stored))
        XCTAssertEqual(decoded, stored)
    }

    /// A blob saved before this field existed still decodes, schedule and
    /// last check intact, with nothing announced yet.
    func testABlobFromBeforeTheFieldDecodesWithNothingAnnounced() throws {
        let legacy = Data(#"{"schedule":"daily","lastCheck":100}"#.utf8)
        let decoded = try JSONDecoder().decode(UpdateSchedulePreference.self, from: legacy)
        XCTAssertEqual(decoded.schedule, .daily)
        XCTAssertEqual(decoded.lastCheck, Date(timeIntervalSinceReferenceDate: 100))
        XCTAssertNil(decoded.lastNotifiedVersion)
    }
}

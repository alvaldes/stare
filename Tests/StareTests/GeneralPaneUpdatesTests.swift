import XCTest
@testable import Stare
import StareCore

/// Settings → General opens with how Stare starts, then what it needs from
/// macOS, then how it keeps itself current. When a newer version is out, the
/// Updates card links to what the release brings.
@MainActor
final class GeneralPaneUpdatesTests: XCTestCase {
    func testStartupComesFirstThenPermissionsThenUpdates() {
        XCTAssertEqual(GeneralPane.cardOrder, [.startup, .permissions, .updates])
    }

    /// The card's one status line: the release when one is out, else the
    /// checker's own message, each with the symbol it is drawn with.
    func testTheStatusLineFollowsTheCheck() {
        let page = URL(string: "https://github.com/alvaldes/stare/releases/tag/v1.0.0")!
        let available = UpdateStatus(
            available: UpdateRelease(version: SemanticVersion(string: "1.0.0")!, pageURL: page, highlights: []),
            lastCheck: Date(timeIntervalSince1970: 0), lastCheckFailed: false
        )
        XCTAssertEqual(GeneralPane.updateStatusLine(for: available).tone, .available)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: available).text, "Stare 1.0.0 is available")

        let upToDate = UpdateStatus(available: nil, lastCheck: Date(timeIntervalSince1970: 0), lastCheckFailed: false)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: upToDate).tone, .upToDate)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: upToDate).text, "Stare is up to date")

        let failed = UpdateStatus(available: nil, lastCheck: nil, lastCheckFailed: true)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: failed).tone, .failed)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: failed).text, "Couldn't reach GitHub")

        let unchecked = UpdateStatus(available: nil, lastCheck: nil, lastCheckFailed: false)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: unchecked).tone, .unchecked)
        XCTAssertEqual(GeneralPane.updateStatusLine(for: unchecked).text, "Not checked yet")
    }

    func testANewVersionLinksToWhatsNewOnTheReleasePage() throws {
        let page = URL(string: "https://github.com/alvaldes/stare/releases/tag/v1.1.0")!
        let status = UpdateStatus(
            available: UpdateRelease(version: SemanticVersion(string: "1.1.0")!, pageURL: page, highlights: []),
            lastCheck: Date(timeIntervalSince1970: 0),
            lastCheckFailed: false
        )
        let link = try XCTUnwrap(GeneralPane.whatsNewLink(for: status))
        XCTAssertEqual(link.title, "What's new")
        XCTAssertEqual(link.url, page)
        XCTAssertEqual(link.url, SettingsView.whatsNewURL(for: status), "the card and the sidebar name one page for one release")
    }

    func testNoNewVersionShowsNoWhatsNewLink() {
        let upToDate = UpdateStatus(available: nil, lastCheck: Date(timeIntervalSince1970: 0), lastCheckFailed: false)
        XCTAssertNil(GeneralPane.whatsNewLink(for: upToDate))
        XCTAssertNil(GeneralPane.whatsNewLink(for: UpdateStatus(available: nil, lastCheck: nil, lastCheckFailed: false)))
    }
}

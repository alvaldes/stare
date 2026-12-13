import XCTest
import StareCore
@testable import Stare

/// When a newer Stare is out, the menu bar menu names it in its first row,
/// above a separator, and the row opens the release page. Without one the
/// menu is exactly what it was.
final class StatusBarUpdateRowTests: XCTestCase {
    private let release = UpdateRelease(
        version: SemanticVersion(string: "1.0.0")!,
        pageURL: URL(string: "https://github.com/alvaldes/stare/releases/tag/v1.0.0")!,
        highlights: []
    )

    func testANewVersionTopsTheMenuAboveASeparator() throws {
        let rows = StatusBarMenuSpec.rows(availableUpdate: release)
        guard case .item(let first) = try XCTUnwrap(rows.first) else { return XCTFail("the first row is not an item") }
        XCTAssertEqual(first.command, .update)
        XCTAssertEqual(first.title, "Stare 1.0.0 Is Available…")
        XCTAssertEqual(first.keyEquivalent, "")
        XCTAssertEqual(rows.dropFirst().first, .separator)
    }

    func testTheRestOfTheMenuIsUnchangedBelowTheUpdateRow() {
        XCTAssertEqual(Array(StatusBarMenuSpec.rows(availableUpdate: release).dropFirst(2)), StatusBarMenuSpec.rows())
    }

    func testWithoutANewVersionTheMenuHasNoUpdateRow() {
        let rows = StatusBarMenuSpec.rows(availableUpdate: nil)
        XCTAssertEqual(rows, StatusBarMenuSpec.rows())
        XCTAssertFalse(rows.contains { if case .item(let item) = $0 { return item.command == .update } else { return false } })
    }
}

import XCTest
@testable import Stare

/// The sidebar's contract (T2/S2): eight panes — General above the three
/// groups, then CAPTURE, DRAW and KEYBOARD — one object per pane, every
/// grouped pane in exactly one group, and the groups in the order the window
/// shows them. A pane that loses its group disappears from the sidebar
/// without any other test noticing.
///
/// The old History pane deliberately leaves the Settings sidebar with the IA
/// (S5: the capture list lives in the ⌥⇧I history panel, which keeps it); the
/// About and Permissions panes fold into General (S3).
final class SettingsAreaTests: XCTestCase {

    func testTheSidebarCarriesExactlyTheEightPanesOfTheIA() {
        XCTAssertEqual(
            SettingsArea.allCases.map(\.title),
            ["General", "Capture", "Backdrop", "Drawing", "Toolbar",
             "Pointer Highlight", "Whiteboard", "Shortcuts"],
            "the sidebar is the IA's eight panes, in the owner-approved order"
        )
    }

    /// S2: Settings opens on General, and General sits above the groups —
    /// not inside one.
    func testGeneralIsTheFirstPaneAndBelongsToNoGroup() {
        XCTAssertEqual(SettingsArea.allCases.first, .general, "the sidebar's first row is General")
        XCTAssertNil(SettingsArea.general.group, "General is not a member of any group heading")
    }

    func testEveryGroupedPaneBelongsToExactlyOneGroup() {
        let grouped = SettingsGroup.allCases.flatMap(\.areas)

        XCTAssertEqual(
            grouped.count,
            SettingsArea.allCases.count - 1,
            "one pane is listed twice or missing from every group (General is the one pane outside them)"
        )
        XCTAssertEqual(Set(grouped).count, grouped.count, "a pane is listed twice")
        XCTAssertTrue(
            Set(grouped).isDisjoint(with: [.general]),
            "General must leave the old System group — it is the pane the groups sit under"
        )
    }

    func testGroupsKeepTheSidebarOrderAndSize() {
        // The published map: Capture carries Capture and Backdrop; Draw
        // carries the drawing surfaces and the keyboard's Shortcuts closes
        // the list.
        XCTAssertEqual(SettingsGroup.allCases.map(\.title), ["Capture", "Draw", "Keyboard"])
        XCTAssertEqual(SettingsGroup.allCases.map { $0.areas.count }, [2, 4, 1])
        XCTAssertEqual(SettingsGroup.capture.areas, [.capture, .backdrop])
        XCTAssertEqual(SettingsGroup.draw.areas, [.drawing, .toolbar, .marker, .whiteboard])
        XCTAssertEqual(SettingsGroup.keyboard.areas, [.shortcuts])
        XCTAssertEqual(
            [.general] + SettingsGroup.allCases.flatMap(\.areas),
            SettingsArea.allCases,
            "the sidebar order must follow the enum, so the switch and the list never disagree — General above the groups"
        )
    }

    func testTitlesAndSymbolsAreUnique() {
        let titles = SettingsArea.allCases.map(\.title)
        let symbols = SettingsArea.allCases.map(\.symbol)

        XCTAssertEqual(Set(titles).count, titles.count, "two panes share a title")
        XCTAssertEqual(Set(symbols).count, symbols.count, "two panes share an icon")
    }
}

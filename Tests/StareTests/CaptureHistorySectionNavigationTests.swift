import CoreGraphics
import SwiftUI
import XCTest

@testable import Stare

/// The history's vertical arrows walk the grid as it is drawn: grouped by
/// day, every section starts a new row, so the cell above or below is found
/// row by row through the sections — never by stepping the flat list by the
/// column count.
@MainActor
final class CaptureHistorySectionNavigationTests: XCTestCase {
    private func move(_ index: Int, rows: Int, sections: [Int], columns: Int) -> Int {
        CaptureHistoryGridNavigation.index(from: index, movingRows: rows, sectionSizes: sections, columns: columns)
    }

    func testDownFromAOneItemSectionLandsOnTheNextSectionsFirstRow() {
        // Today: 1 capture. Yesterday: 7. Ten columns.
        XCTAssertEqual(move(0, rows: 1, sections: [1, 7], columns: 10), 1)
    }

    func testDownKeepsTheColumnWhenTheNextRowIsLongEnough() {
        // Today: 3 (indices 0-2). Yesterday: 7 (indices 3-9). Column 2.
        XCTAssertEqual(move(2, rows: 1, sections: [3, 7], columns: 10), 5)
    }

    func testDownClampsToTheEndOfAShorterRow() {
        // Today: 5 (0-4). Yesterday: 2 (5-6). From column 4, the last of Yesterday.
        XCTAssertEqual(move(4, rows: 1, sections: [5, 2], columns: 10), 6)
    }

    func testUpFromASectionsFirstRowLandsOnThePreviousSectionsLastRow() {
        // Today: 12 in rows of 10 (0-9, 10-11). Yesterday: 4 (12-15). From 13 (column 1).
        XCTAssertEqual(move(13, rows: -1, sections: [12, 4], columns: 10), 11)
    }

    func testUpWithinASectionMovesOneRow() {
        XCTAssertEqual(move(11, rows: -1, sections: [12, 4], columns: 10), 1)
    }

    func testTheEndsClampToTheFirstAndLastEntry() {
        XCTAssertEqual(move(3, rows: -1, sections: [5, 2], columns: 10), 0, "up from the top row: the first entry")
        XCTAssertEqual(move(5, rows: 1, sections: [5, 2], columns: 10), 6, "down from the bottom row: the last entry")
    }

    /// The ungrouped grid is one section: the walk is exactly the flat
    /// list's ±columns, clamped, as it always was.
    func testOneSectionKeepsTheFlatRule() {
        for index in 0..<23 {
            XCTAssertEqual(move(index, rows: 1, sections: [23], columns: 5), min(index + 5, 22))
            XCTAssertEqual(move(index, rows: -1, sections: [23], columns: 5), max(index - 5, 0))
        }
    }

    /// Through the model, grouped by day: one capture today and seven
    /// yesterday in a ten-column grid. ↓ from today's one capture is
    /// yesterday's first, and ↑ brings it back — never index 10.
    func testTheModelWalksTheGroupedGridByRow() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CaptureHistoryStore(directory: directory)
        let context = CGContext(
            data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 40,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = context.makeImage()!
        let now = Date()
        // Noon yesterday: the minutes taken off below never cross into the day
        // before, whatever the clock says when the test runs.
        let yesterday = Calendar.current.startOfDay(for: now).addingTimeInterval(-12 * 60 * 60)
        for minute in 0..<7 {
            _ = store.add(image, date: yesterday.addingTimeInterval(TimeInterval(-60 * minute)))
        }
        _ = store.add(image, date: now)
        let model = CaptureHistoryPanelModel(
            store: store, dateStyle: { .groupedByDay }, onPick: { _ in }, onClose: {})
        model.refresh()
        let minimum = CGFloat(model.thumbnailSize)
        model.updateColumnCount(forGridWidth: 10 * minimum + 9 * 10)
        XCTAssertEqual(model.columnCount, 10)
        XCTAssertEqual(model.sections().map(\.items.count), [1, 7])

        model.select(at: 0)
        model.moveSelection(rows: 1)
        XCTAssertEqual(model.selectedIndex, 1, "down: yesterday's first capture")
        model.moveSelection(rows: -1)
        XCTAssertEqual(model.selectedIndex, 0, "up: today's capture")
    }

    // MARK: The scroll that keeps the focus on screen

    /// A cell cut off at the bottom scrolls up to show its whole row; one cut
    /// off at the top scrolls down; a fully visible one does not move (B10:
    /// minimal scroll, never centring).
    func testTheFocusScrollsOnlyWhenItIsNotFullyVisible() {
        let rule = CaptureHistoryScrollRule.self
        XCTAssertEqual(rule.anchor(for: CGRect(x: 0, y: 380, width: 100, height: 120), viewportHeight: 450, movingDown: true), .bottom)
        XCTAssertEqual(rule.anchor(for: CGRect(x: 0, y: -20, width: 100, height: 120), viewportHeight: 450, movingDown: false), .top)
        XCTAssertNil(rule.anchor(for: CGRect(x: 0, y: 100, width: 100, height: 120), viewportHeight: 450, movingDown: true))
    }

    /// A cell the lazy grid has not laid out yet has no frame: the scroll
    /// still happens, toward the direction of the move.
    func testAFocusWithNoFrameYetStillScrollsTowardTheMove() {
        let rule = CaptureHistoryScrollRule.self
        XCTAssertEqual(rule.anchor(for: nil, viewportHeight: 450, movingDown: true), .bottom)
        XCTAssertEqual(rule.anchor(for: nil, viewportHeight: 450, movingDown: false), .top)
    }
}

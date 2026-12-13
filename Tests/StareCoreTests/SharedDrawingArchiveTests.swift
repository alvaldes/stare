import CoreGraphics
import Foundation
import XCTest

@testable import StareCore

/// The owner's rule (board-single-display L2, 2026-12-04): "una sola pizarra y
/// dibujo" — ONE drawing, whatever display the drawing mode opens on. The
/// archive stores it under a stable key, never under a display id, and the
/// per-display entries older builds wrote are adopted once.
final class SharedDrawingArchiveTests: XCTestCase {
    private func stroke(_ x: CGFloat) -> PersistedStroke {
        Stroke(tool: .pen, ink: .red, points: [CGPoint(x: x, y: 1), CGPoint(x: x + 4, y: 5)]).persisted
    }

    func testTheSharedDrawingIsReadTheSameFromEveryDisplay() {
        var archive = SessionArchive(displays: [:], boards: [:])
        let drawn = [stroke(1)]
        archive.storeSharedDrawing(drawn)

        XCTAssertEqual(archive.sharedDrawing(preferring: "111"), drawn)
        XCTAssertEqual(archive.sharedDrawing(preferring: "222"), drawn, "another display shows the same drawing")
        XCTAssertEqual(archive.sharedDrawing(preferring: nil), drawn)
    }

    func testStoringTheSharedDrawingRetiresTheLegacyPerDisplayEntries() {
        var archive = SessionArchive(displays: ["111": [stroke(1)], "222": [stroke(2)]], boards: [:])
        let drawn = [stroke(3)]
        archive.storeSharedDrawing(drawn)

        XCTAssertEqual(archive.displays, [SessionArchive.drawingStorageKey: drawn],
                       "only the one drawing is left in the archive")
    }

    func testAClearedSharedDrawingStaysClearedOnEveryDisplay() {
        var archive = SessionArchive(displays: ["111": [stroke(1)]], boards: [:])
        archive.storeSharedDrawing([])

        XCTAssertEqual(archive.sharedDrawing(preferring: "111"), [],
                       "an emptied drawing does not bring back an old per-display one")
    }

    func testALegacyArchivePrefersTheOpeningDisplaysOwnEntry() {
        let own = [stroke(2)]
        let archive = SessionArchive(displays: ["111": [stroke(1)], "222": own], boards: [:])

        XCTAssertEqual(archive.sharedDrawing(preferring: "222"), own)
    }

    func testALegacyArchiveWithoutTheOpeningDisplayAdoptsAnotherDisplaysDrawing() {
        let other = [stroke(2)]
        let archive = SessionArchive(displays: ["111": [], "222": other], boards: [:])

        XCTAssertEqual(archive.sharedDrawing(preferring: "333"), other,
                       "a drawing made on another display is shown here too")
    }

    func testAnArchiveWithoutDrawingAnswersNil() {
        let archive = SessionArchive(displays: [:], boards: [:])

        XCTAssertNil(archive.sharedDrawing(preferring: "111"))
    }
}

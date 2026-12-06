import CoreGraphics
import XCTest
@testable import StareCore

/// crop-redesign S4/A4: "Snap to edges" snaps the crop frame's edges to the
/// picture's edges and to the thirds of the picture while the checkbox is on
/// or ⌘ is held. The rule is a pure value here; the editor's canvas only
/// decides when it applies and with which threshold.
final class EditorCropSnapTests: XCTestCase {
    private let picture = CGRect(x: 0, y: 0, width: 90, height: 60)

    func testThePictureSnapLinesAreItsEdgesAndThirds() {
        XCTAssertEqual(EditorCropSnap.lines(from: 0, length: 90), [0, 30, 60, 90])
        XCTAssertEqual(EditorCropSnap.lines(from: 10, length: 60), [10, 30, 50, 70])
    }

    func testAValueSnapsToTheNearestLineWithinTheThresholdOnly() {
        let lines: [CGFloat] = [0, 30, 60, 90]
        XCTAssertEqual(EditorCropSnap.snapped(27, to: lines, threshold: 4), 30)
        XCTAssertEqual(EditorCropSnap.snapped(33.5, to: lines, threshold: 4), 30)
        XCTAssertEqual(EditorCropSnap.snapped(25, to: lines, threshold: 4), 25, "too far: unchanged")
        XCTAssertEqual(EditorCropSnap.snapped(88, to: lines, threshold: 4), 90)
    }

    func testAMovedEdgeSnapsToAThirdAndTheOthersStayPut() {
        let region = CGRect(x: 5, y: 5, width: 57, height: 40) // maxX 62, near the 60 third
        let snapped = EditorCropSnap.snapped(region, edges: [.maxX], in: picture, threshold: 4, minimumSide: 8)
        XCTAssertEqual(snapped, CGRect(x: 5, y: 5, width: 55, height: 40))
    }

    func testMovedEdgesSnapOnBothAxesToThePicturesEdges() {
        let region = CGRect(x: 2, y: 3, width: 50, height: 54) // minX 2 → 0, maxY 57 → 60
        let snapped = EditorCropSnap.snapped(region, edges: [.minX, .maxY], in: picture, threshold: 4, minimumSide: 8)
        XCTAssertEqual(snapped, CGRect(x: 0, y: 3, width: 52, height: 57))
    }

    func testASnapNeverSqueezesTheRegionBelowTheSmallestSide() {
        let region = CGRect(x: 26, y: 0, width: 9, height: 60) // minX 26 would snap to 30: 5 px wide
        let snapped = EditorCropSnap.snapped(region, edges: [.minX], in: picture, threshold: 4, minimumSide: 8)
        XCTAssertEqual(snapped, region, "the snap is refused rather than leaving an untakeable region")
    }

    func testAMovedRegionSnapsItsNearerEdgeAndKeepsItsSize() {
        // minX 28 is 2 from the 30 third; maxX 58 is 2 from 60 — a tie the
        // leading edge wins. The size never changes.
        let region = CGRect(x: 28, y: 13, width: 30, height: 20) // minY 13 → 20 is 7 away: no snap
        let moved = EditorCropSnap.snappedMove(region, in: picture, threshold: 4)
        XCTAssertEqual(moved, CGRect(x: 30, y: 13, width: 30, height: 20))
        let nearBottom = CGRect(x: 10, y: 37, width: 30, height: 21) // maxY 58 → 60
        XCTAssertEqual(EditorCropSnap.snappedMove(nearBottom, in: picture, threshold: 4),
                       CGRect(x: 10, y: 39, width: 30, height: 21))
    }
}

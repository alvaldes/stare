import XCTest
@testable import Stare
import StareCore

/// The band a drag repaints around its last segment has to cover the whole
/// width of the ink. A fixed band clipped the highlighter at its two largest
/// sizes (36 pt and 54 pt wide) into squares until mouse up repainted it whole.
final class LiveInkDirtyPaddingTests: XCTestCase {
    private func stroke(_ tool: Tool, step: Int, pressure: Bool = false) -> Stroke {
        var stroke = Stroke(tool: tool, ink: .yellow, points: [.zero])
        stroke.weight = MarkSize.weights[step]
        if pressure { stroke.pressures = [1] }
        return stroke
    }

    func testTheBandCoversHalfTheInkAtEverySize() {
        for tool in [Tool.highlighter, .pen, .laser] {
            for step in MarkSize.weights.indices {
                let mark = stroke(tool, step: step)
                let padding = OverlayView.liveDirtyPadding(for: mark, zoom: 1)
                XCTAssertGreaterThan(padding, mark.lineWidth / 2, "\(tool) at step \(step + 1)")
            }
        }
    }

    func testPressureInkAtItsLargestSizeIsCovered() {
        let mark = stroke(.pen, step: MarkSize.weights.count - 1, pressure: true)
        XCTAssertGreaterThan(OverlayView.liveDirtyPadding(for: mark, zoom: 1), mark.lineWidth / 2)
    }

    func testTheBandGrowsWithTheZoom() {
        let mark = stroke(.highlighter, step: MarkSize.weights.count - 1)
        XCTAssertGreaterThan(OverlayView.liveDirtyPadding(for: mark, zoom: 2), mark.lineWidth)
    }

    /// The sizes that already looked right keep the band they had.
    func testTheSmallSizesKeepTheirBand() {
        XCTAssertEqual(OverlayView.liveDirtyPadding(for: stroke(.highlighter, step: 2), zoom: 1), 14)
        XCTAssertEqual(OverlayView.liveDirtyPadding(for: stroke(.pen, step: 2), zoom: 1), 6)
    }
}

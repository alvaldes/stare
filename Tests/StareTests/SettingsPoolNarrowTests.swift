import XCTest

@testable import Stare
@testable import StareCore

/// S2 (T2): the pool card and the preview at the window's REAL minimum pane
/// width. `SettingsWindowController` holds the window at 860 pt wide, the
/// sidebar takes 214, and the pane pads its cards 22 pt on each side — so the
/// cards' width never falls below 860 − 214 − 44 = 601. The older preview
/// pins sat at 625 and 766, 24 pt and more above that floor, which is how the
/// pool's squeeze slipped through: at 601 the pool row could not fit and
/// every chip drew a two- and three-line label instead of yielding its width.
@MainActor
final class SettingsPoolNarrowTests: XCTestCase {

    /// The cards' width at the window's minimum size (the derivation above).
    static let realMinimumCardsWidth: CGFloat = 601

    // MARK: - The pool at the real minimum width (S2)

    /// S2: at the real minimum width no label in the window wraps. The pool
    /// chips are drag sources and drop targets whose whole face is their
    /// label, so a chip squeezed onto two or three lines reads nothing and
    /// offers nothing to drag. The fix shape is the pool wrapping into rows —
    /// the chips keep their measured single-line width and the row yields.
    /// The scan reads every dark text band on the pane: a chip label broken
    /// into lines is one contiguous dark band multiple lines tall, while
    /// separate lines of body text sit far enough apart to scan as separate
    /// single-line bands.
    func testNoLabelWrapsIntoSeveralLinesAtTheRealMinimumWidth() throws {
        try Self.assertEveryTextBandIsSingleLine(cardsWidth: Self.realMinimumCardsWidth)
    }

    /// The same rule wide, so the narrow failure is the width's and not the
    /// scan's: the bands read single-line at 1400 whatever the pool does.
    func testNoLabelWrapsIntoSeveralLinesWhenWide() throws {
        try Self.assertEveryTextBandIsSingleLine(cardsWidth: 1400)
    }

    /// S2: at the real minimum width the bar's preview stays wholly inside
    /// the stage — stage content begins one pane padding (22) plus one stage
    /// padding (12) inside the pane, and ends the same distance before the
    /// other edge. The 0.5 pt slack is antialiasing on the ink's own edge.
    func testTheBarPreviewStaysInsideTheStageAtTheRealMinimumWidth() throws {
        let render = try SettingsBarPreviewTests.renderPane(
            cardsWidth: Self.realMinimumCardsWidth,
            orientation: .horizontal
        )
        let bands = SettingsBarPreviewTests.saturatedBands(in: render)
        let barBand = try XCTUnwrap(
            bands.max { $0.saturatedPixels < $1.saturatedPixels },
            "the bar's coloured band must be visible to pin the fit at the real minimum width"
        )
        let scale = render.scan.scale
        let paneWidth = CGFloat(render.scan.width) / scale
        let leftEdge = SettingsMetrics.panePadding + SettingsMetrics.stagePadding
        let rightEdge = paneWidth - leftEdge
        let left = CGFloat(barBand.runs.map(\.start).min() ?? 0) / scale
        let right = CGFloat(barBand.runs.map(\.end).max() ?? 0) / scale
        XCTAssertGreaterThanOrEqual(
            left, leftEdge - 0.5,
            "S2: the bar's leftmost ink starts at \(left) pt, the stage's content at \(leftEdge) — the preview drew past the stage"
        )
        XCTAssertLessThanOrEqual(
            right, rightEdge + 0.5,
            "S2: the bar's rightmost ink ends at \(right) pt, the stage's content at \(rightEdge) — the preview drew past the stage"
        )
    }

    /// S2: the fit factor at the real minimum width fills the stage exactly
    /// — the pure rule behind the render above, pinned the same way the 766
    /// pins pin it, so a stage-chrome constant that drifts away from the
    /// stage's real chrome (pane padding + stage padding) fails here first.
    func testTheFitFactorFillsTheStageExactlyAtTheRealMinimumWidth() {
        let natural = CGSize(width: 750, height: 42)
        let scale = ToolbarPane.previewScale(
            naturalSize: natural,
            cardsWidth: Self.realMinimumCardsWidth
        )
        XCTAssertEqual(
            natural.width * scale,
            Self.realMinimumCardsWidth - SettingsMetrics.stageChrome,
            accuracy: 0.5,
            "S2: at the real minimum width the scaled bar fills the stage's width — a bar wider than the stage is drawn past it"
        )
        XCTAssertLessThan(scale, 1, "S2: a 750 pt bar cannot fit unscaled at 601 cards — the fit has to shrink it")
        // And the stage's chrome is the stage's real chrome: the stage is
        // NOT inside a card — it fills the cards' width — so the only chrome
        // between a card's width and the stage's content is the stage's own
        // padding on each side. (The pane padding lives outside a card's
        // width, which is a pane measurement, not a card one.)
        XCTAssertEqual(
            SettingsMetrics.stageChrome,
            2 * SettingsMetrics.stagePadding,
            "S2: stageChrome must equal the real chrome the stage takes from a card's width"
        )
    }

    // MARK: - The scan (S2)

    /// Fails when any dark band on the pane is several lines tall — a chip
    /// label wrapped or squeezed by a row that would not fit. Horizontal
    /// clipping (a chip pushed past the card's edge) always shows up here
    /// too: a chip whose width the row still denies wraps its text, since a
    /// chip's face is its label.
    private static func assertEveryTextBandIsSingleLine(cardsWidth: CGFloat) throws {
        let render = try SettingsBarPreviewTests.renderPane(
            cardsWidth: cardsWidth,
            orientation: .horizontal
        )
        let scan = render.scan
        let scale = scan.scale
        for band in darkTextBands(in: scan) {
            let height = CGFloat(band.bottom - band.top + 1) / scale
            XCTAssertLessThanOrEqual(
                height, 20,
                "S2: a text band spans \(band.top)...\(band.bottom) px (\(height) pt) — a label wrapped outside the card's width instead of the pool wrapping into rows"
            )
        }
    }

    /// Contiguous dark-ink rows of a scan, grouped where the vertical gap
    /// between dark rows is at most 2 px (a line's own leading), each with its
    /// x extent: whatever a label wraps into draws as one such band.
    @MainActor
    private static func darkTextBands(in scan: PixelScan) -> [(top: Int, bottom: Int, minX: Int, maxX: Int)] {
        struct Band {
            var top = 0
            var bottom = 0
            var minX = Int.max
            var maxX = -1

            var tuple: (top: Int, bottom: Int, minX: Int, maxX: Int) {
                (top, bottom, minX, maxX)
            }
        }
        var bands: [Band] = []
        var rowMinX = Int.max
        var rowMaxX = -1
        var flushed: Bool
        for y in 0..<scan.height {
            flushed = true
            var x = 0
            while x < scan.width {
                let rgb = scan.rgb(x: x, y: y)
                let brightest = max(rgb.r, rgb.g, rgb.b)
                if rgb.a > 128, Int(brightest) < 120 {
                    rowMinX = min(rowMinX, x)
                    rowMaxX = max(rowMaxX, x)
                    flushed = false
                }
                x += 1
            }
            if !flushed {
                if var last = bands.last, !bands.isEmpty, y - last.bottom <= 2 {
                    last.bottom = y
                    last.minX = min(last.minX, rowMinX)
                    last.maxX = max(last.maxX, rowMaxX)
                    bands[bands.count - 1] = last
                } else {
                    bands.append(Band(top: y, bottom: y, minX: rowMinX, maxX: rowMaxX))
                }
            } else {
                rowMinX = Int.max
                rowMaxX = -1
            }
        }
        return bands.filter { $0.maxX >= $0.minX }.map { $0.tuple }
    }
}

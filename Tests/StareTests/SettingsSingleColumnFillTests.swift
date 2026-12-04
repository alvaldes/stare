import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// T3/S4 (the owner's third defect): every single-column pane's cards take the
/// WHOLE width the pane gives them, the way the Bar pane's cards already do.
/// The owner's words: "asi se debe ver cuando sobra espacio" (the Bar pane,
/// correct) against "asi esta mal" (the Tools pane, whose cards stopped at the
/// 700-pt cap hugging the pane's left edge with the right side empty) and the
/// rule "si no se va a extender a lo ancho de la ventana por lo menos que este
/// centrado" — full width is the preferred answer.
///
/// The assertions render the REAL panes — through
/// `SettingsView.pane(for:width:model:permission:)`, the same entry the bar
/// preview tests and the selftest use — into a hosting view in a real
/// borderless window, then scan the pixels. The scan is deliberately not the
/// bar's saturated-ink one: the discriminator here is "is there card here at
/// all", and in the dark appearance the card's `.ultraThinMaterial` is clearly
/// lighter than the pane's own flat background, so a per-column luminance
/// fraction over a band of card rows finds every column the cards cover.
@MainActor
final class SettingsSingleColumnFillTests: XCTestCase {

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private struct StubScreenRecordingClient: ScreenRecordingClient {
        func preflight() -> Bool { true }
        func request() -> Bool { true }
        func canCapture() -> Bool { true }
        func openPrivacySettings() {}
    }

    /// S4: the width the defect lives at — well past the 700-pt cap that
    /// stopped the single-column panes' cards, and the width the owner's
    /// screenshots show.
    static let wideCardsWidth: CGFloat = 1400
    /// S4: a pane narrower than the cap must keep filling the pane exactly as
    /// it does today — the pin cannot be satisfied by a wide-window special
    /// case. 520 is below the two-column fold.
    static let narrowCardsWidth: CGFloat = 520

    // MARK: - The wide single-column pane fills (T3/S4)

    /// S4: a wide Tools pane's cards reach the pane's content right edge —
    /// the render is a pane wide (`cardsWidth` plus one `panePadding` on each
    /// side), so the content edge sits one pane padding in from the render's
    /// right side. Pre-fix the cap held the cards at `panePadding + 700`, a
    /// ~670 pt gap of bare background to the right.
    func testAWideDrawingPaneCardsReachThePanesContentRightEdge() throws {
        let cardsWidth = Self.wideCardsWidth
        let render = try Self.renderPane(area: .drawing, cardsWidth: cardsWidth)
        let expected = cardsWidth + SettingsMetrics.panePadding
        let rightmost = try Self.firstCardProfile(in: render).rightmostCardPoint
        XCTAssertEqual(
            rightmost, expected, accuracy: 1.5,
            "S4: the Tools pane's cards stop at \(rightmost), the pane's content right edge is \(expected) — the column does not take the width the pane gives it"
        )
    }

    /// S4: the same rule on a second single-column pane that runs no stage —
    /// General — so the fix is the shared single-column shape, not a Tools
    /// pane special case.
    func testAWideGeneralPaneCardsReachThePanesContentRightEdge() throws {
        let cardsWidth = Self.wideCardsWidth
        let render = try Self.renderPane(area: .general, cardsWidth: cardsWidth)
        let expected = cardsWidth + SettingsMetrics.panePadding
        let rightmost = try Self.firstCardProfile(in: render).rightmostCardPoint
        XCTAssertEqual(
            rightmost, expected, accuracy: 1.5,
            "S4: the General pane's cards stop at \(rightmost), the pane's content right edge is \(expected) — the column does not take the width the pane gives it"
        )
    }

    // MARK: - The narrow pane keeps filling (the pin's guard)

    /// S4: below the cap the pane already filled — the rule is the pane's
    /// width, not a fixed layout: a narrow Tools pane's cards reach its
    /// content right edge too, so a fix that special-cased the wide window
    /// fails here.
    func testANarrowDrawingPaneStillFillsTheWidthThePaneGivesIt() throws {
        let cardsWidth = Self.narrowCardsWidth
        let render = try Self.renderPane(area: .drawing, cardsWidth: cardsWidth)
        let expected = cardsWidth + SettingsMetrics.panePadding
        let rightmost = try Self.firstCardProfile(in: render).rightmostCardPoint
        XCTAssertEqual(
            rightmost, expected, accuracy: 1.5,
            "S4: the narrow Tools pane's cards stop at \(rightmost), the pane's content right edge is \(expected)"
        )
    }

    // MARK: - The two-column pane is untouched (S4's second half)

    /// S4: the two-column layout (Pointer Highlight) keeps ending where its
    /// own columns end. At a wide width the Grid lays two fixed columns with
    /// one card gap between them, and the right column reaches the pane's
    /// content right edge as it always did — what must NOT change is the
    /// seam: the gap between the columns stays bare, so the cards still read
    /// as two columns, not one full-width stretch.
    func testTheTwoColumnPaneStillEndsWhereItsOwnColumnsEnd() throws {
        let cardsWidth = Self.wideCardsWidth
        let render = try Self.renderPane(area: .marker, cardsWidth: cardsWidth)
        let profile = try Self.lastCardProfile(in: render)
        let gap = SettingsMetrics.cardSpacing
        let columnWidth = (cardsWidth - gap) / 2
        let gapLeft = SettingsMetrics.panePadding + columnWidth
        let gapRight = gapLeft + gap
        let spans = profile.cardSpans
        guard spans.count == 2, let left = spans.first, let right = spans.last else {
            XCTFail(
                "S4: the wide pointer pane's card row spans \(spans) — it must lay two columns, not one full-width stretch"
            )
            return
        }
        XCTAssertEqual(
            left.start, SettingsMetrics.panePadding, accuracy: 1.5,
            "S4: the left column starts at \(left.start), the pane's content left edge"
        )
        XCTAssertEqual(
            left.end, gapLeft, accuracy: 1.5,
            "S4: the left column ends at \(left.end), its own column edge \(gapLeft)"
        )
        XCTAssertEqual(
            right.end, cardsWidth + SettingsMetrics.panePadding, accuracy: 1.5,
            "S4: the right column ends at \(right.end), the pane's content right edge"
        )
        // The seam: no card material where the two columns' gap runs.
        XCTAssertFalse(
            spans.contains { $0.start < gapRight - 0.5 && $0.end > gapLeft + 0.5 },
            "S4: no card may cover the columns' gap \(gapLeft)...\(gapRight) pt — the two-column pane keeps its seam"
        )
    }

    // MARK: - The render and the scan (S4)

    /// One rendered pane: the pane's pixel buffer and the scale it was drawn
    /// at, so geometry reads back in points.
    struct RenderedPane {
        let scan: PixelScan
    }

    /// A pane, rendered through the real pane factory in the dark appearance:
    /// a hosting view at the pane's natural surface size (cards width plus the
    /// pane's own horizontal padding) inside a real on-screen borderless
    /// window, then `cacheDisplay`.
    static func renderPane(area: SettingsArea, cardsWidth: CGFloat) throws -> RenderedPane {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.toolbarTools = ToolbarToolLayout.standard
        if area == .general {
            // The Updates card starts a due-check the moment it appears; a
            // probe render must neither hold on to network work nor race it.
            model.updateSchedule = .never
        }
        let permission = PermissionProbe(
            permission: ScreenRecordingPermission(client: StubScreenRecordingClient())
        )
        let pane = SettingsView.pane(
            for: area,
            width: cardsWidth,
            model: model,
            permission: permission
        )
        let dark = NSAppearance(named: .darkAqua)
        let hosting = NSHostingView(rootView: pane)
        hosting.appearance = dark
        let size = CGSize(width: cardsWidth + 2 * SettingsMetrics.panePadding, height: 900)
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()

        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = hosting
        window.appearance = dark
        // Never order a test window front on whatever display holds
        // the pointer: park it on the primary screen first.
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        // The panes settle their sizes and material appearance on this
        // run-loop hop, the settle time the other render tests use.
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        let representation = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: representation)
        window.orderOut(nil)
        return RenderedPane(scan: try Self.scan(representation: representation, size: size))
    }

    /// The card profile of a band of card rows: the pane's flat background
    /// measured from its own left gutter, then the per-column luminance
    /// fraction over the band's interior — a column "carries card" when it is
    /// lighter than the background on most of the band's rows, which is the
    /// card's `.ultraThinMaterial`, its text and its controls, and never the
    /// pane's own background.
    struct CardProfile {
        /// The x ranges, in points, of contiguous card columns.
        let cardSpans: [(start: CGFloat, end: CGFloat)]

        var rightmostCardPoint: CGFloat { cardSpans.last!.end }
        var leftmostCardPoint: CGFloat { cardSpans.first!.start }
    }

    /// The profile on the FIRST card band: for a single-column pane that is
    /// its first card (the header above and the gaps between cards carry no
    /// card material).
    static func firstCardProfile(in render: RenderedPane) throws -> CardProfile {
        let bands = cardBands(in: render)
        guard let first = bands.first else {
            XCTFail("no card band is visible on the pane — the scan found no card material at all")
            return CardProfile(cardSpans: [])
        }
        return try profile(in: render, band: first)
    }

    /// The profile on the LAST card band: for the Pointer Highlight pane the
    /// stage's rounded shape is a full-width band of its own, so the cards'
    /// own bands are the ones after it.
    static func lastCardProfile(in render: RenderedPane) throws -> CardProfile {
        let bands = cardBands(in: render)
        guard let last = bands.last else {
            XCTFail("no card band is visible on the pane — the scan found no card material at all")
            return CardProfile(cardSpans: [])
        }
        return try profile(in: render, band: last)
    }

    /// Contiguous rows of card material, read from the pane's left strip
    /// (the horizontal reach of a card just inside the pane's padding): rows
    /// where the strip is card-lit on nearly every column. A card's divider
    /// or a dark ink swatch inside the strip breaks single rows, so a band
    /// tolerates short runs of unlit rows; the gaps BETWEEN cards (and
    /// between the header, the stage and the cards) are far wider and split
    /// the groups apart.
    static func cardBands(in render: RenderedPane) -> [(top: Int, bottom: Int)] {
        let scan = render.scan
        let scale = scan.scale
        let threshold = backgroundThreshold(of: render)
        let stripStart = max(0, Int((SettingsMetrics.panePadding + 2) * scale))
        let stripEnd = min(scan.width, Int((SettingsMetrics.panePadding + 62) * scale))
        func stripIsCardLit(_ y: Int) -> Bool {
            var above = 0
            for x in stripStart..<stripEnd {
                let rgb = scan.rgb(x: x, y: y)
                if rgb.a > 128, Double(max(rgb.r, rgb.g, rgb.b)) > threshold { above += 1 }
            }
            return Double(above) / Double(stripEnd - stripStart) >= 0.9
        }

        var bands: [(top: Int, bottom: Int)] = []
        var group: (top: Int, last: Int)?
        for y in 0..<scan.height where stripIsCardLit(y) {
            if let current = group, y - current.last <= 12 {
                group = (current.top, y)
            } else {
                if let current = group, current.last - current.top >= Int(50 * scale) {
                    bands.append((current.top, current.last))
                }
                group = (y, y)
            }
        }
        if let current = group, current.last - current.top >= Int(50 * scale) {
            bands.append((current.top, current.last))
        }
        return bands
    }

    /// The profile over ONE band of card rows, corner-safe: the band's first
    /// and last rows sit inside the card's rounded corners, so the scan
    /// samples past them and asks "is there card here at all" per column —
    /// most of the band's interior above the background threshold. Text and
    /// ink count either way: they only ever draw ON a card.
    ///
    /// The band's own height is asserted here so a scan that grabbed a
    /// sliver fails loudly instead of pinning a phantom edge.
    private static func profile(
        in render: RenderedPane,
        band: (top: Int, bottom: Int)
    ) throws -> CardProfile {
        XCTAssertGreaterThanOrEqual(
            CGFloat(band.bottom - band.top) / render.scan.scale, 50,
            "the scanned card band spans only \(band.top)...\(band.bottom) px — not a card"
        )
        let scan = render.scan
        let scale = scan.scale
        let threshold = backgroundThreshold(of: render)
        let cornerInset = Int((13 + 5) * scale) // a card's corner radius, plus antialiasing slack
        let top = band.top + cornerInset
        let bottom = band.bottom - cornerInset
        guard bottom > top else {
            XCTFail("the scanned card band spans only \(band.top)...\(band.bottom) px — nothing survives the corner inset")
            return CardProfile(cardSpans: [])
        }
        var card: [Bool] = []
        for x in 0..<scan.width {
            var above = 0
            for y in stride(from: top, through: bottom, by: 2) {
                let rgb = scan.rgb(x: x, y: y)
                if rgb.a > 128, Double(max(rgb.r, rgb.g, rgb.b)) > threshold { above += 1 }
            }
            card.append(Double(above) / Double((bottom - top) / 2 + 1) >= 0.7)
        }
        var spans: [(start: CGFloat, end: CGFloat)] = []
        var current: (start: Int, last: Int)?
        for x in 0..<scan.width where card[x] {
            if let existing = current, x - existing.last <= 3 {
                current = (existing.start, x)
            } else {
                if let existing = current {
                    spans.append(
                        (start: CGFloat(existing.start) / scale,
                         end: (CGFloat(existing.last) + 1) / scale)
                    )
                }
                current = (x, x)
            }
        }
        if let existing = current {
            spans.append(
                (start: CGFloat(existing.start) / scale,
                 end: (CGFloat(existing.last) + 1) / scale)
            )
        }
        // The spans above are already in points (each edge divided by the
        // scan's scale as it was appended); dividing again would halve every
        // reading and turn a real 543-pt card edge into 271.5.
        let runs = spans
        // Single-pixel noise bands carry nothing; a card's run always does.
        return CardProfile(cardSpans: runs.filter { $0.end - $0.start >= 10 })
    }

    /// The luminance above which a pixel reads as card and not as the pane's
    /// own background: the background's brightest column, plus a margin the
    /// dark material clears with room to spare (the card's material is
    /// clearly lighter than the flat window background behind it).
    static func backgroundThreshold(of render: RenderedPane) -> Double {
        let scan = render.scan
        // The left gutter: inside the window's edge, inside the pane's
        // padding — nothing but background and its own border pixels live
        // there, on every pane.
        var samples: [Double] = []
        for x in Int(2 * scan.scale)..<Int((SettingsMetrics.panePadding - 4) * scan.scale) {
            var column: [Double] = []
            for y in stride(from: 0, to: scan.height, by: 4) {
                let rgb = scan.rgb(x: x, y: y)
                if rgb.a > 128 { column.append(Double(max(rgb.r, rgb.g, rgb.b))) }
            }
            column.sort()
            if !column.isEmpty {
                samples.append(column[column.count / 2])
            }
        }
        samples.sort()
        let background = samples.isEmpty ? 0 : samples[samples.count / 2]
        return background + 12
    }

    /// The pane's pixels as a `PixelScan`: the render redrawn into an sRGB
    /// RGBA8 buffer with the render's scale, so reads do not depend on the
    /// bitmap rep's own colour space. (The `PixelScan` the bar preview tests
    /// use, kept local so this file reads on its own.)
    private static func scan(representation: NSBitmapImageRep, size: CGSize) throws -> PixelScan {
        let image = try XCTUnwrap(representation.cgImage)
        let width = image.width, height = image.height
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let buffer = try XCTUnwrap(context.data)
        let pointer = buffer.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let data = Array(UnsafeBufferPointer(start: pointer, count: width * height * 4))
        return PixelScan(
            scale: CGFloat(width) / size.width, width: width, height: height, data: data
        )
    }
}

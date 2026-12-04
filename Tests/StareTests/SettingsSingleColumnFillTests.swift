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

    // MARK: - S12 (round two): a row's text uses the row's width

    /// File card geometry at a two-column cards width: the interior width a
    /// column's card content lays out at — the row's width.
    static func rowInteriorWidth(_ cardsWidth: CGFloat) -> CGFloat {
        (cardsWidth - SettingsMetrics.cardSpacing) / 2 - 2 * SettingsMetrics.cardInset
    }

    /// One row's bright-ink measurement against the control's left edge, in
    /// points: the contract's "dark-text x-extent against the empty band
    /// before the control" (dark appearance: the text is the brighter ink).
    struct RowInkMeasure {
        /// The rightmost inked pixel column scanned left of the control.
        let extent: CGFloat
        /// The count of distinct ink-row runs in the band (a run per text
        /// line; the title and the detail's first line share a baseline, so
        /// they read as one run).
        let lineRuns: Int
    }

    /// The pre-fix row (owner pass round two, S12's defect), kept VERBATIM as
    /// the legacy reference the fixed assertions tower: the text `VStack` and
    /// a `Spacer(minLength: 8)` were both flexible at the same priority, so
    /// the row's slack was split between them — the detail wrapped inside a
    /// narrow column and an empty band sat before the control.
    private struct LegacySettingRow<Control: View>: View {
        let title: String
        var detail: String?
        let content: Control

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                content
            }
        }
    }

    /// One row rendered in the dark appearance at `rowWidth` (the width a
    /// row's card gives it), through `Row` — the real `SettingRow` or the
    /// legacy reference above — with the control the row carries. The
    /// isolated band carries nothing but the row, so its ink reads
    /// unambiguously. The render is anchored to a real on-screen window (the
    /// same settle `renderPane` uses; a detached hosting view answers the
    /// proposal that fits instead of the row's own measure).
    static func renderRow<Row: View>(
        _ row: Row, controlWidth: CGFloat, rowWidth: CGFloat
    ) throws -> (PixelScan, CGSize) {
        let hosting = NSHostingView(rootView: AnyView(
            row.padding(.horizontal, SettingsMetrics.cardInset)
                .padding(.vertical, 10)
        ))
        hosting.appearance = NSAppearance(named: .darkAqua)
        let size = CGSize(width: rowWidth, height: 320)
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.confineToPrimaryScreen()
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        let representation = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: representation)
        window.orderOut(nil)
        return (try Self.scan(representation: representation, size: size), size)
    }

    /// The ink measurement over the whole isolated band: the x-extent
    /// (points) and the count of ink-row runs, scanned LEFT of `controlLeft`
    /// (so the control's own pixels never join the text's measure — the
    /// empty band before the control is the threshold's own branch).
    static func inkMeasure(scan: PixelScan, size: CGSize, controlLeft: CGFloat) -> RowInkMeasure {
        let scale = scan.scale
        var rightmost = -1
        var lineRuns = 0
        var gap = 0
        for y in 0..<scan.height {
            var inked = false
            for x in 0..<Int(size.width * scale) {
                if CGFloat(x) >= controlLeft * scale { break }
                let rgb = scan.rgb(x: x, y: y)
                if rgb.a > 128, Double(max(rgb.r, rgb.g, rgb.b)) > 115 {
                    inked = true
                    if x > rightmost { rightmost = x }
                }
            }
            if inked {
                if gap > 3 { lineRuns += 1 }
                gap = 0
                if lineRuns == 0 { lineRuns = 1 }
            } else {
                gap += 1
            }
        }
        return RowInkMeasure(
            extent: rightmost >= 0 ? CGFloat(rightmost + 1) / scale : 0,
            lineRuns: lineRuns)
    }

    // (S12 assertions live above the harness's own members; see the tests.)

    /// The row the defect lived on, at the exact width the owner's worst
    /// screenshot showed: the File card's Name template row in a two-column
    /// cards pane at 1400 (row interior 665, the 160-pt template field at its
    /// trailing edge). Measured boundary: the legacy row's detail wrapped at
    /// 461 pt while the control sat at 477 — the empty band the shared slack
    /// split left before the control — and the FIXED row's text wraps at the
    /// width the row offers: 477 − 16 (the row's own spacing) less the last
    /// word-break's slack, measured 458–461. The legacy reference in this
    /// test is the pre-fix row VERBATIM, so the two numbers read in the same
    /// harness.
    func testTheNameTemplateDetailUsesTheWidthTheRowGivesIt() throws {
        let rowWidth = Self.rowInteriorWidth(1400)
        let fieldName = Binding(get: { "Stare-{date}" }, set: { _ in })
        func field() -> some View {
            TextField("", text: fieldName).frame(width: 160)
        }
        let legacyControlLeft = rowWidth - 2 * SettingsMetrics.cardInset - 160
        let fixedRow = SettingRow(
            title: "Name template",
            detail: CapturePane.templateRowDetail,
            content: field())
        let legacyRow = LegacySettingRow(
            title: "Name template",
            detail: CapturePane.templateRowDetail,
            content: field())
        let (fixedScan, fixedSize) = try Self.renderRow(
            fixedRow, controlWidth: 160, rowWidth: rowWidth)
        let (legacyScan, legacySize) = try Self.renderRow(
            legacyRow, controlWidth: 160, rowWidth: rowWidth)
        let fixed = Self.inkMeasure(
            scan: fixedScan, size: fixedSize, controlLeft: legacyControlLeft)
        let legacy = Self.inkMeasure(
            scan: legacyScan, size: legacySize, controlLeft: legacyControlLeft)

        // The measured numbers, before and after — reported on failure.
        let message = "S12 measured: legacy wrap edge \(legacy.extent) pt "
            + "(\(legacy.lineRuns) lines), fixed wrap edge \(fixed.extent) pt "
            + "(\(fixed.lineRuns) lines), control at \(legacyControlLeft), row \(rowWidth)"

        // The fixed row's empty band before the control stays the row's own
        // 16-pt spacing plus the last word-break's slack — never wider.
        XCTAssertLessThanOrEqual(
            legacyControlLeft - fixed.extent, 16 + 14,
            "S12: the fixed row must wrap at the width the control leaves — "
                + "legacy measured \(legacyControlLeft - legacy.extent) pt of dead band\n" + message)
        // The wrap edge may only be 2 pt from the spacing line (a word
        // break gave back exactly that in the measured render).
        XCTAssertGreaterThanOrEqual(
            legacyControlLeft - fixed.extent, 16,
            "S12: the text must not run INTO the control's own ink either\n" + message)
        // The tokens stay listed: the copy keeps both sentences it pins
        // (the shorter copy pass's rule), measured by the fixed row's real
        // content, not by the scan's threshold branch.
        XCTAssertEqual(
            fixed.lineRuns, 3,
            "S12: the tokens row's title, first and second detail lines stay" + message)
    }

    /// The standing example: a control that declares no width — the Pointer
    /// pane's segmented Colour picker — keeps its own compact width beside
    /// the text. Same harness, the Picker control; the CONTROL's ink is
    /// measured right of the text's extent: the fixed row leaves the
    /// segmented picker its ideal (about 150–170 pt), the legacy row split
    /// the slack and squeezed it to a sliver. Measured with the row's OWN
    /// ink threshold on the CONTROL side of the text column.
    func testAControlWithNoFrameKeepsItsOwnCompactWidth() throws {
        // The Colour card's row content width in a two-column cards pane at
        // 1400 (the standing example at the width the owner's screenshots
        // show): the detail copy fits one line there, so the row's slack is
        // what the text column should own.
        let rowWidth = Self.rowInteriorWidth(1400)
        let selection = Binding(get: { true }, set: { _ in })
        func picker() -> some View {
            Picker("", selection: selection) {
                Text("Follow ink").tag(true)
                Text("Fixed").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        let fixedRow = SettingRow(
            title: "Colour",
            detail: "Either the ink active while drawing, or the highlight's own fixed one.",
            content: picker())
        let legacyRow = LegacySettingRow(
            title: "Colour",
            detail: "Either the ink active while drawing, or the highlight's own fixed one.",
            content: picker())
        let (fixedScan, fixedSize) = try Self.renderRow(
            fixedRow, controlWidth: 170, rowWidth: rowWidth)
        let (legacyScan, legacySize) = try Self.renderRow(
            legacyRow, controlWidth: 170, rowWidth: rowWidth)
        // The control's own pixels: scanned from the control's trailing
        // anchOR back to just left of it (the box is trailing-anchored, the
        // text never reaches that far right in the fixed row).
        func controlExtent(scan: PixelScan, size: CGSize) -> CGFloat {
            let scale = scan.scale
            var leftmost = Int.max, rightmost = -1
            for y in 0..<scan.height {
                for x in Int(size.width * scale / 2)..<Int((size.width - SettingsMetrics.cardInset) * scale) {
                    let rgb = scan.rgb(x: x, y: y)
                    if rgb.a > 128, Double(max(rgb.r, rgb.g, rgb.b)) > 115 {
                        leftmost = min(leftmost, x); rightmost = max(rightmost, x)
                    }
                }
            }
            return rightmost >= 0 ? CGFloat(rightmost + 1 - leftmost) / scale : 0
        }
        let fixedBox = controlExtent(scan: fixedScan, size: fixedSize)
        let legacyBox = controlExtent(scan: legacyScan, size: legacySize)
        XCTAssertLessThanOrEqual(
            fixedBox, legacyBox + 1,
            "S12: the frameless picker keeps its own COMPACT width — the legacy row let it "
                + "GROW into the slack (measured legacy box \(legacyBox) pt, fixed \(fixedBox) pt, row \(rowWidth))")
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

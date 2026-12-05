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

    /// The colour mode's test double: the real `ColourMode` is private to the
    /// pane, and the pixel measure needs only the two tags the picker shows.
    private enum PointerColorSourceModeTestDouble {
        case followInk
        case fixed
    }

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

    // MARK: - S18 (round three): no dead band, no clipped caption

    /// The two-column cards width the owner's DEFAULT Settings window lays
    /// the Capture pane at: the 1000-pt content frame, less the sidebar, the
    /// divider and the two pane paddings. The owner's screenshot is the File
    /// card at exactly this width.
    static let ownerCardsWidth: CGFloat = 741

    /// A File-card row's S18 measurements: the text's real ink width against
    /// the width the control leaves, the count of wrapped lines, and the
    /// dead band the owner's screenshot shows — the bare span between the
    /// rightmost text ink and the control's own box.
    struct RowMeasure {
        /// The rightmost text ink, in points, left of the control.
        let textExtent: CGFloat
        /// The count of ink-line runs the text side drew (title and wrapped
        /// detail lines merged by 4-pt gaps, so a rough read at best).
        let lineRuns: Int
        /// The control's own box: the first ink to its right (the popup's
        /// face).
        let boxLeft: CGFloat
        let rowWidth: CGFloat

        /// The band the owner sees as dead space between text and control.
        var deadBand: CGFloat { boxLeft - textExtent }
        var offered: CGFloat { rowWidth - 2 * SettingsMetrics.cardInset }
    }

    /// Renders one row exactly as a pane builds it — the real `SettingRow`
    /// with the row's real control — into an isolated dark band and measures
    /// it. The scan's control-side boundary (`controlLeft`) is set left of
    /// the control's actual box for every measured row, so the controls
    /// never join the text's ink; the box itself is read from the full ink
    /// runs right of that boundary.
    static func measureRow(
        _ row: some View,
        control: CGFloat,
        rowWidth: CGFloat
    ) throws -> RowMeasure {
        let (scan, size) = try renderRow(row, controlWidth: control, rowWidth: rowWidth)
        let boundary = rowWidth - 2 * SettingsMetrics.cardInset - control
        let text = inkMeasure(scan: scan, size: size, controlLeft: boundary)
        let runs = inkRuns(scan: scan, from: boundary - 1)
        let boxLeft = runs.first(where: { $0.start >= boundary - 1 })?.start ?? boundary
        return RowMeasure(
            textExtent: text.extent, lineRuns: text.lineRuns,
            boxLeft: boxLeft, rowWidth: rowWidth
        )
    }

    /// The contiguous ink runs (points) from a given x onward — the box's
    /// own left edge is the first of them right of the text's boundary.
    static func inkRuns(scan: PixelScan, from startX: CGFloat) -> [(start: CGFloat, end: CGFloat)] {
        let scale = scan.scale
        var runs: [(start: CGFloat, end: CGFloat)] = []
        var current: (start: Int, last: Int)?
        for x in Int(max(0, startX) * scale)..<scan.width {
            var inked = false
            for y in 0..<scan.height {
                let rgb = scan.rgb(x: x, y: y)
                if rgb.a > 128, Double(max(rgb.r, rgb.g, rgb.b)) > 115 { inked = true; break }
            }
            if inked {
                if let existing = current, x - existing.last <= 4 {
                    current = (existing.start, x)
                } else {
                    if let existing = current {
                        runs.append(
                            (start: CGFloat(existing.start) / scale,
                             end: (CGFloat(existing.last) + 1) / scale)
                        )
                    }
                    current = (x, x)
                }
            }
        }
        if let existing = current {
            runs.append((start: CGFloat(existing.start) / scale, end: (CGFloat(existing.last) + 1) / scale))
        }
        return runs
    }

    /// The File card's Format row the owner screenshotted: its detail
    /// wrapped into a narrow column with an empty band before the picker.
    /// BEFORE the fix the S12 row gave the text every point left of a
    /// 140-pt DECLARED picker frame — but macOS menu pickers never fill a
    /// wider frame (the picker's box hugs its items, an ~81-pt ideal), so the
    /// frame's slack sat in the row as the dead band, and the detail wrapped
    /// 4 lines at ~155 pt inside the offered 179.5. The fix gives the picker
    /// its compact width — the box's own — and the detail wraps at the
    /// ~238 pt the compact control leaves.
    func testTheFormatRowTextUsesTheWidthTheCompacControlLeaves() throws {
        let rowWidth = Self.rowInteriorWidth(Self.ownerCardsWidth)
        let selection = Binding(get: { CaptureFormat.png }, set: { _ in })
        @ViewBuilder
        func formatControl(compact: Bool) -> some View {
            let picker = Picker("", selection: selection) {
                ForEach(CaptureFormat.allCases, id: \.self) { format in
                    Text(format.title).tag(format)
                }
            }
            if compact {
                picker.labelsHidden().pickerCompactWidth()
            } else {
                picker.labelsHidden().frame(width: 140, alignment: .trailing)
            }
        }
        func formatRow(compact: Bool) -> some View {
            SettingRow(
                title: "Format",
                detail: "PNG is lossless, JPEG is smaller. The clipboard always carries PNG and TIFF.",
                content: formatControl(compact: compact)
            )
        }
        let fixed = try Self.measureRow(formatRow(compact: true), control: 81, rowWidth: rowWidth)
        let legacy = try Self.measureRow(formatRow(compact: false), control: 140, rowWidth: rowWidth)

        let message = "S18 Format row measured: legacy text \(legacy.textExtent) pt at "
            + "\(legacy.lineRuns) line runs with a \(legacy.deadBand) pt dead band; "
            + "fixed text \(fixed.textExtent) pt at \(fixed.lineRuns) runs with "
            + "\(fixed.deadBand) pt band, box at \(fixed.boxLeft), row \(rowWidth)"

        // The compact control's box sits at the row's trailing edge: its ink
        // comes close to the content's right edge (the popup's own insets
        // keep the last few points off it).
        XCTAssertGreaterThan(
            rowWidth - SettingsMetrics.cardInset - legacy.boxLeft, 0,
            "fixture sanity: the box was read on the render\n" + message)
        // The fix's sharp claim: the text wraps WIDER once the picker stops
        // declaring 140 pt it never draws (legacy ~155 pt rag in a narrow
        // column; fixed measured ~191 pt against the ~238 offered).
        XCTAssertGreaterThan(
            fixed.textExtent, legacy.textExtent + 25,
            "S18: the Format detail must use the width the compact picker leaves — the legacy 140-pt frame's slack was a dead band\n" + message)
        // The dead band the owner screenshotted: after the fix what remains
        // is the row's 16-pt spacing plus the last word-break's rag.
        XCTAssertLessThanOrEqual(
            fixed.deadBand, 80,
            "S18: no visible blank band between the text and the picker box (legacy measured \(legacy.deadBand))\n" + message)
    }

    /// The File card's Size row, the second dead-band row of the same card:
    /// same declared-140 frame, same hug, same fix.
    func testTheSizeRowTextAlsoUsesTheWidthItsControlLeaves() throws {
        let rowWidth = Self.rowInteriorWidth(Self.ownerCardsWidth)
        let mode = CaptureDownscale.Mode.off
        @ViewBuilder
        func sizeControl(compact: Bool) -> some View {
            let picker = Picker("", selection: Binding(get: { mode }, set: { _ in })) {
                ForEach(CaptureDownscale.Mode.allCases, id: \.self) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            if compact {
                picker.labelsHidden().pickerCompactWidth()
            } else {
                picker.labelsHidden().frame(width: 140, alignment: .trailing)
            }
        }
        func sizeRow(compact: Bool) -> some View {
            SettingRow(
                title: "Size",
                detail: "Shrinks a Retina capture when written — logical size or a width limit; never upscales.",
                content: sizeControl(compact: compact)
            )
        }
        let fixed = try Self.measureRow(sizeRow(compact: true), control: 100, rowWidth: rowWidth)
        let legacy = try Self.measureRow(sizeRow(compact: false), control: 140, rowWidth: rowWidth)
        let message = "S18 Size row measured: legacy \(legacy.textExtent) pt / band \(legacy.deadBand) pt; "
            + "fixed \(fixed.textExtent) pt / band \(fixed.deadBand) pt"
        XCTAssertGreaterThan(
            fixed.textExtent, legacy.textExtent + 14,
            "S18: the Size detail must use the width the compact picker leaves\n" + message)
        XCTAssertLessThanOrEqual(
            fixed.deadBand, 64,
            "S18: no visible blank band before the Size picker (legacy measured \(legacy.deadBand))\n" + message)
    }

    /// The File card's own caption, "Templates apply to folder saves…", the
    /// clipped half-sentence of the owner's screenshot: one line forced by
    /// `lineLimit(1)` + a 0.8 scale factor that still does not fit, ending
    /// in "…". It wraps now, at the card's content width, keeping every
    /// fact; the copy is untouched.
    func testTheTemplateRuleCaptionWrapsInsteadOfEliding() throws {
        let cardInterior = Self.rowInteriorWidth(Self.ownerCardsWidth)
        let caption = Text(CapturePane.templateRuleCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        let before = Text(CapturePane.templateRuleCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        let (wrapScan, wrapSize) = try Self.renderRow(caption, controlWidth: 0, rowWidth: cardInterior)
        let (elidedScan, elidedSize) = try Self.renderRow(before, controlWidth: 0, rowWidth: cardInterior)
        let wrapped = Self.inkMeasure(
            scan: wrapScan, size: wrapSize, controlLeft: cardInterior - SettingsMetrics.cardInset)
        let elided = Self.inkMeasure(
            scan: elidedScan, size: elidedSize, controlLeft: cardInterior - SettingsMetrics.cardInset)
        // The eliding render is ONE line by construction; it must stay one
        // line here, and it gets cut by its own lineLimit (its ink reaches
        // the content edge because the scale factor cannot shrink a line
        // of the caption's length into the interior).
        XCTAssertEqual(elided.lineRuns, 1, "fixture: the old caption render was forced to one line")
        XCTAssertGreaterThanOrEqual(
            wrapped.lineRuns, 2,
            "S18: the template rule caption wraps to two lines at the File card's interior — it never ends in an ellipsis mid-sentence again")
        XCTAssertLessThanOrEqual(
            wrapped.extent,
            CGFloat(cardInterior - SettingsMetrics.cardInset) + 2,
            "the wrapped caption stays inside the card's content edge")
    }

    /// The Drawing pane's Starting-ink caption had the same clipped
    /// one-line template. It wraps now, the same rule.
    func testTheStartingInkCaptionWrapsInsteadOfEliding() throws {
        let cardInterior = Self.rowInteriorWidth(Self.ownerCardsWidth)
        let caption = Text(DrawingPane.startingInkCardCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        let before = Text(DrawingPane.startingInkCardCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        let (wrapScan, wrapSize) = try Self.renderRow(caption, controlWidth: 0, rowWidth: cardInterior)
        let (elidedScan, elidedSize) = try Self.renderRow(before, controlWidth: 0, rowWidth: cardInterior)
        let wrapped = Self.inkMeasure(
            scan: wrapScan, size: wrapSize, controlLeft: cardInterior - SettingsMetrics.cardInset)
        let elided = Self.inkMeasure(
            scan: elidedScan, size: elidedSize, controlLeft: cardInterior - SettingsMetrics.cardInset)
        XCTAssertEqual(elided.lineRuns, 1, "fixture: the old caption render was forced to one line")
        XCTAssertGreaterThanOrEqual(
            wrapped.lineRuns, 2,
            "S18: the starting-ink caption wraps at the two-column card's interior")
        XCTAssertLessThanOrEqual(
            wrapped.extent,
            CGFloat(cardInterior - SettingsMetrics.cardInset) + 2,
            "the wrapped caption stays inside the card's content edge")
    }

    /// The compact picker keeps the trailing anchor the S12 idiom promised:
    /// its box still ends at the row's content edge, like the toggles, the
    /// sliders and the text fields — never floating short of the column.
    func testTheCompactPickerBoxStaysAnchoredAtTheRowsTrailingEdge() throws {
        let rowWidth = Self.rowInteriorWidth(Self.ownerCardsWidth)
        let selection = Binding(get: { CaptureFormat.png }, set: { _ in })
        let row = SettingRow(
            title: "Format",
            detail: "PNG is lossless, JPEG is smaller. The clipboard always carries PNG and TIFF.",
            content: Picker("", selection: selection) {
                ForEach(CaptureFormat.allCases, id: \.self) { format in
                    Text(format.title).tag(format)
                }
            }
            .labelsHidden()
            .pickerCompactWidth()
        )
        let (scan, size) = try Self.renderRow(row, controlWidth: 81, rowWidth: rowWidth)
        let runs = Self.inkRuns(scan: scan, from: CGFloat(rowWidth - 2 * SettingsMetrics.cardInset - 81))
        let contentRight = CGFloat(rowWidth - SettingsMetrics.cardInset)
        let lastEnd = runs.last?.end ?? 0
        XCTAssertGreaterThan(
            lastEnd, contentRight - 14,
            "S18: the compact picker's box ends at the row's content edge (\(lastEnd) of \(contentRight)) — the control keeps the trailing anchor")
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

    // MARK: - S19 (round four): a row whose control is wide puts the control BELOW

    /// One vertical ink run of a scan: the rows' y span and its x extent, in
    /// points. A stacked row renders its text as the first run group and its
    /// full-width control band as the group(s) below it.
    struct VerticalInkRun {
        let top: CGFloat
        let bottom: CGFloat
        let left: CGFloat
        let right: CGFloat
    }

    /// The scan's ink exactly as it stacks vertically: rows of ink merged
    /// across small gaps (a line's own pitch), separated at larger gaps —
    /// a separate text line's ink band, one run per line. In points.
    static func verticalInkRuns(scan: PixelScan, size: CGSize) -> [VerticalInkRun] {
        let scale = scan.scale
        var runs: [VerticalInkRun] = []
        var current: (top: Int, bottom: Int, lo: Int, hi: Int)?
        for y in 0..<scan.height {
            var lo = Int.max, hi = -1
            for x in 0..<scan.width {
                let rgb = scan.rgb(x: x, y: y)
                if rgb.a > 128, Double(max(rgb.r, rgb.g, rgb.b)) > 115 {
                    lo = min(lo, x); hi = max(hi, x)
                }
            }
            if hi >= 0 {
                if let existing = current, y - existing.bottom <= 7 {
                    current = (existing.top, y, min(existing.lo, lo), max(existing.hi, hi))
                } else {
                    if let existing = current {
                        runs.append(VerticalInkRun(
                            top: CGFloat(existing.top) / scale,
                            bottom: CGFloat(existing.bottom + 1) / scale,
                            left: CGFloat(existing.lo) / scale,
                            right: CGFloat(existing.hi + 1) / scale
                        ))
                    }
                    current = (y, y, lo, hi)
                }
            }
        }
        if let existing = current {
            runs.append(VerticalInkRun(
                top: CGFloat(existing.top) / scale,
                bottom: CGFloat(existing.bottom + 1) / scale,
                left: CGFloat(existing.lo) / scale,
                right: CGFloat(existing.hi + 1) / scale
            ))
        }
        return runs
    }

    /// The stacked row's S19 measure: the TEXT block's widest line, verified
    /// as a prefix against the same text laid out alone (so the control's
    /// own ink never joins the text's measure — the control band's runs are
    /// the ones AFTER the text block's runs), and the control band's runs
    /// (their right edge is the value label's far right on a slider row).
    struct StackedRowMeasure {
        let textRuns: [VerticalInkRun]
        let controlRuns: [VerticalInkRun]
        let rowWidth: CGFloat

        /// The widest line the text drew: S19's "the text owns the card".
        var textExtent: CGFloat { textRuns.map(\.right).max() ?? 0 }
        /// The control band visually UNDERS the text: its first run's top
        /// clears the text block's bottom by the row's spacing.
        var controlClearsText: Bool { (controlRuns.first?.top ?? textRuns.last!.bottom) >= textRuns.last!.bottom + 7 }
        var controlRight: CGFloat { controlRuns.map(\.right).max() ?? 0 }
        var contentRight: CGFloat { rowWidth - CGFloat(SettingsMetrics.cardInset) }
    }

    /// Renders a stacked row (the real `SettingStackedRow` in the dark
    /// isolation the row harness uses) and measures it against the SAME row
    /// laid out with a 2-pt invisible control: identical structure lets the
    /// control stay absent — the two text prefixes line up in the
    /// unmatched run counts the way a plain block (no component) cannot.
    /// The measurement never renders the text block shape twice.
    static func measureStackedRow<Control: View>(
        title: String, detail: String?, control: Control, rowWidth: CGFloat
    ) throws -> StackedRowMeasure {
        let (scan, size) = try renderRow(
            SettingStackedRow(title: title, detail: detail, content: control),
            controlWidth: 0, rowWidth: rowWidth
        )
        let (emptyScan, emptySize) = try renderRow(
            SettingStackedRow(title: title, detail: detail, content: invisibleSpacer()),
            controlWidth: 0, rowWidth: rowWidth
        )
        let runs = verticalInkRuns(scan: scan, size: size)
        let emptyProfile = verticalInkRuns(scan: emptyScan, size: emptySize)
        guard runs.count >= emptyProfile.count else {
            XCTFail(
                "S19: the stacked row drew \(runs.count) ink runs but the same text above a 2-pt spacer renders \(emptyProfile.count) — the measure's shape pair is inconsistent (row width \(rowWidth))"
            )
            return StackedRowMeasure(textRuns: runs, controlRuns: [], rowWidth: rowWidth)
        }
        for (index, profileRun) in emptyProfile.enumerated() {
            let run = runs[index]
            XCTAssertEqual(
                run.top, profileRun.top, accuracy: 2,
                "S19 run \(index): the full row's ink does not begin with the same text the spacer render lays — the prefix match the measure relies on fails (row width \(rowWidth))"
            )
            XCTAssertEqual(
                run.left, profileRun.left, accuracy: 2,
                "S19 run \(index): the full row's ink does not begin with the same text the spacer render lays (left edge differs)"
            )
            XCTAssertEqual(
                run.right, profileRun.right, accuracy: 2,
                "S19 run \(index): the full row's text run is a different width than the spacer render — the control's ink intruded into the text band"
            )
        }
        return StackedRowMeasure(
            textRuns: Array(runs.prefix(emptyProfile.count)),
            controlRuns: Array(runs.dropFirst(emptyProfile.count)),
            rowWidth: rowWidth
        )
    }

    /// The invisible control the measure's second render takes: the same
    /// row structure with no control ink.
    private static func invisibleSpacer() -> some View {
        Color.clear.frame(height: 2)
    }

    /// The row width the whole S19 section measures at: a two-column column's
    /// card interior at `ownerCardsWidth` (the owner's screenshots' window).
    static var s19RowWidth: CGFloat { rowInteriorWidth(ownerCardsWidth) }

    /// S19's shared assertions over one converted row's measure, with the
    /// measured before-numbers in the message so a failure carries the
    /// regression and the fix's two sides of the math.
    static func assertS19Converted(
        _ measure: StackedRowMeasure,
        label: String,
        before: String,
        textFloor: CGFloat,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let after = "\(label): stacked text \(measure.textExtent) pt (widest line) at "
            + "\(measure.textRuns.count) lines, control band \(measure.controlRuns.count) ink runs, "
            + "row interior \(measure.rowWidth - 2 * SettingsMetrics.cardInset) pt"
        XCTAssertGreaterThanOrEqual(
            measure.textExtent, textFloor,
            "S19 \(after): the text must own the card's width once the control moved below (before: \(before))",
            file: file, line: line
        )
        XCTAssertFalse(
            measure.controlRuns.isEmpty,
            "S19 \(after): the control must draw at all", file: file, line: line
        )
        XCTAssertTrue(
            measure.controlClearsText,
            "S19 \(after): the control band must sit BELOW the text block", file: file, line: line
        )
    }

    /// S19: the File card's four rows — the owner's marked screenshot. Each
    /// control (the compact PNG/JPEG picker, the 160-pt template field, the
    /// size picker, the 140-pt max-width field) moves BELOW its title and
    /// detail; the text reads on the full row instead of wrapping in the
    /// last fraction of a narrow column (before: Format text 190.7 pt at
    /// 3 lines with a ~64 pt empty band, Name template 135.8, Size 187.7,
    /// Max width 147.8 — all inside a 307.5 pt row interior).
    func testTheFileCardsRowsPutTheControlBelowTheTextOnTheFullWidth() throws {
        let rowWidth = Self.s19RowWidth
        let formatSelection = Binding(get: { CaptureFormat.png }, set: { _ in })
        let format = try Self.measureStackedRow(
            title: "Format",
            detail: "PNG is lossless, JPEG is smaller. The clipboard always carries PNG and TIFF.",
            control: Picker("", selection: formatSelection) {
                ForEach(CaptureFormat.allCases, id: \.self) { format in
                    Text(format.title).tag(format)
                }
            }
            .labelsHidden()
            .pickerCompactWidth(),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            format, label: "File / Format",
            before: "inline: text 190.7 pt in a wrap column, popup at the trailing edge",
            textFloor: rowWidth - 2 * SettingsMetrics.cardInset - 60
        )
        let template = Binding(get: { "Stare-{date}" }, set: { _ in })
        let nameTemplate = try Self.measureStackedRow(
            title: "Name template",
            detail: CapturePane.templateRowDetail,
            control: TextField("", text: template),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            nameTemplate, label: "File / Name template",
            before: "inline: text 135.8 pt beside the 160-pt field",
            textFloor: rowWidth - 2 * SettingsMetrics.cardInset - 60
        )
        XCTAssertGreaterThanOrEqual(
            nameTemplate.textExtent, rowWidth - 2 * SettingsMetrics.cardInset - 30,
            "S19: the token list's widest line reaches the full row (before: 135.8 pt in a narrow column) — measured "
                + "\(nameTemplate.textExtent) pt"
        )
        let modeSelection = Binding(get: { CaptureDownscale.Mode.off }, set: { _ in })
        let size = try Self.measureStackedRow(
            title: "Size",
            detail: "Shrinks a Retina capture when written — logical size or a width limit; never upscales.",
            control: Picker("", selection: modeSelection) {
                ForEach(CaptureDownscale.Mode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .pickerCompactWidth(),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            size, label: "File / Size",
            before: "inline: text 187.7 pt beside the sized picker",
            textFloor: rowWidth - 2 * SettingsMetrics.cardInset - 60
        )
        let maxWidth = Binding(get: { 2016.0 }, set: { _ in })
        let maxField = try Self.measureStackedRow(
            title: "Max width",
            detail: "Wider captures are scaled down to this many pixels; narrower ones are left alone.",
            control: TextField("", value: maxWidth, format: .number),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            maxField, label: "File / Max width",
            before: "inline: text 147.8 pt beside the 140-pt field",
            textFloor: rowWidth - 2 * SettingsMetrics.cardInset - 60
        )
    }

    /// S19: the Backdrop Frame card's sliders — the row the diagnosis named
    /// with its OWN numbers (130 pt slider + 54 pt value = 192 pt of a
    /// ~335 pt interior, text left ~90 pt). Stacked, the text's full width
    /// and the slider fills the card with the value riding the FAR RIGHT.
    func testTheFrameCardSlidersFillTheCardWithTheValueAtTheFarRight() throws {
        let rowWidth = Self.s19RowWidth
        func pxControl(_ valueText: String, width: CGFloat = 54) -> some View {
            HStack(spacing: 8) {
                Slider(value: .constant(0.3), in: 0...1)
                Text(valueText)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: width, alignment: .trailing)
            }
        }
        let padding = try Self.measureStackedRow(
            title: "Padding",
            detail: "A margin around the capture, in pixels. 0 keeps the capture as is.",
            control: pxControl("14 px"),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            padding, label: "Frame / Padding",
            before: "inline: 130+54 = 192 pt of control in a 307.5 pt interior, text 113.8 pt",
            textFloor: 250
        )
        // The measure rule's own boundary leg: the slider FILLS — its value
        // label rides at the row's content right edge, where the old
        // 130-pt frame left a bare span.
        XCTAssertGreaterThanOrEqual(
            padding.controlRight, padding.contentRight - 2,
            "S11/Diag: Frame / Padding: the value label must sit at the far right; measured control right \(padding.controlRight) of content edge \(padding.contentRight)"
        )
        let shadow = try Self.measureStackedRow(
            title: "Shadow",
            detail: "Draws a soft shadow behind the capture. 0 turns it off; 100% is the strength the look always drew.",
            control: pxControl("40 %"),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            shadow, label: "Frame / Shadow",
            before: "inline: 192 pt of control, text 112.8 pt",
            textFloor: 250
        )
        XCTAssertGreaterThanOrEqual(
            shadow.controlRight, shadow.contentRight - 2,
            "Frame / Shadow: the value label must sit at the far right"
        )
    }

    /// S19: the remaining converted rows across the panes, one representative
    /// each of the shapes the wider canvases carry: Drawing's "Draw on"
    /// (the display picker capped at 220), "Start drawing with" (the 209-pt
    /// swatch row), and Pointer Highlight's "Size" slider and "Colour"
    /// segmented control —-inline LEFT ~90/114 pt of column. The measured
    /// before-numbers live in each label's failure message.
    func testTheDrawingAndMarkerRowsPutTheirWideControlsBelowTheText() throws {
        let rowWidth = Self.s19RowWidth
        let pointerSelection = Binding(get: { OverlayDisplay.main }, set: { _ in })
        let drawOn = try Self.measureStackedRow(
            title: "Draw on",
            detail: DrawingPane.drawOnRowDetail,
            control: Picker("", selection: pointerSelection) {
                Text(DrawingPane.drawOnMainChoiceLabel).tag(OverlayDisplay.main)
                Text(DrawingPane.drawOnFocusChoiceLabel).tag(OverlayDisplay.focus)
                Text(DrawingPane.drawOnPointerChoiceLabel).tag(OverlayDisplay.pointer)
            }
            .labelsHidden()
            .pickerCompactWidth(cap: 220),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            drawOn, label: "Drawing / Draw on",
            before: "inline: text 87.9 pt with a ~47 pt empty band before the capped picker",
            textFloor: 250
        )
        let ink = try Self.measureStackedRow(
            title: "Start drawing with",
            detail: DrawingPane.startingInkRowDetail,
            control: HStack(spacing: 7) {
                ForEach(Ink.allCases) { value in
                    Circle()
                        .fill(Color(cgColor: value.cgColor()))
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor)))
                }
            },
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            ink, label: "Drawing / Start drawing with (the swatches)",
            before: "inline: text 93.9 pt beside the 209-pt swatch row",
            textFloor: 250
        )
        let sizeControl = HStack(spacing: 8) {
            Slider(value: .constant(0.3), in: 0...1)
            Text("64 pt")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        let markerSize = try Self.measureStackedRow(
            title: "Size",
            detail: nil,
            control: sizeControl,
            rowWidth: rowWidth
        )
        XCTAssertFalse(
            markerSize.controlRuns.isEmpty,
            "S19: the marker Size row's slider must draw below its title"
        )
        XCTAssertTrue(
            markerSize.controlClearsText,
            "S19: the marker Size row's slider band must sit below the text"
        )
        XCTAssertGreaterThanOrEqual(
            markerSize.controlRight, markerSize.contentRight - 2,
            "S19: the marker Size slider's value label rides the far right"
        )
        let colourSelection = Binding(get: { PointerColorSourceModeTestDouble.followInk }, set: { _ in })
        let colour = try Self.measureStackedRow(
            title: "Colour",
            detail: "Either the ink active while drawing, or the highlight's own fixed one.",
            control: Picker("", selection: colourSelection) {
                Text("Follow ink").tag(PointerColorSourceModeTestDouble.followInk)
                Text("Fixed").tag(PointerColorSourceModeTestDouble.fixed)
            }
            .pickerStyle(.segmented),
            rowWidth: rowWidth
        )
        Self.assertS19Converted(
            colour, label: "Pointer Highlight / Colour (segmented)",
            before: "inline: text 111.8 pt beside a ~155 pt segmented control",
            textFloor: 250
        )
    }

    /// S19 pins each conversion at its source site, so a later edit cannot
    /// quietly move a row back to the inline shape the owner screenshotted —
    /// and nothing else drifts into a stacked row that should stay beside
    /// the text. The same reading the File card's disabled state pins (the
    /// source-scan seam there).
    func testTheConvertedRowsAreStackedAtTheSourceAndTheNarrowOnesAreNot() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/Stare/SettingsView.swift"), encoding: .utf8)
        func matches(view: String, title: String) throws -> Int {
            let regex = try NSRegularExpression(pattern: "\(view)\\(\\n\\s*title: \(title)")
            return regex.numberOfMatches(in: source, range: NSRange(source.startIndex..., in: source))
        }
        // Title argument as the pane writes it — a literal, or the pane's
        // pinned `Self.` constant (the Drawing pane's seam).
        let stacked = [
            ("\"Padding\"", 1), ("\"Corner radius\"", 1), ("\"Inset\"", 1), ("\"Shadow\"", 1),
            ("\"Format\"", 1), ("\"Name template\"", 1), ("\"Size\"", 2), ("\"Max width\"", 1),
            ("\"Thumbnail size\"", 1),
            ("Self.drawOnRowTitle", 1), ("Self.startingInkRowTitle", 1),
            ("\"Band width\"", 1), ("\"Opacity\"", 1), ("\"Glow\"", 1), ("\"Fade amount\"", 1),
            ("\"Click animation\"", 1), ("\"Colour\"", 1), ("\"Fixed colour\"", 1),
        ]
        for (titleArgument, expected) in stacked {
            let count = try matches(view: "SettingStackedRow", title: titleArgument)
            XCTAssertEqual(
                count, expected,
                "S19: \(titleArgument) should be a `SettingStackedRow` \(expected == 1 ? "once" : "twice — File and Marker"), found \(count)"
            )
        }
        let inline = ["\"Preset\"", "\"Border style\"", "Self.redactionRowTitle", "Self.laserRowTitle"]
        for titleArgument in inline {
            let count = try matches(view: "SettingRow", title: titleArgument)
            XCTAssertEqual(
                count, 1,
                "S19: \(titleArgument) keeps its inline `SettingRow` (its control measures within the ~110 pt a short picker takes), found \(count)"
            )
        }
        // The stacked rows' controls own the full width: the fixed control
        // frames S19 retired are gone — no slider pinned to 130, no field
        // pinned to 160/140.
        XCTAssertFalse(
            source.contains(".frame(width: 130)"),
            "S19: no slider may sit in a fixed 130-pt frame — stacked sliders fill the card, value at the far right"
        )
        XCTAssertFalse(
            source.contains("frame(width: 160)"),
            "S19: the name-template field fills the card once stacked, no fixed 160-pt frame"
        )
        XCTAssertFalse(
            source.contains("frame(width: 140)"),
            "S19: the max-width field fills the card once stacked, no fixed 140-pt frame"
        )
    }
}

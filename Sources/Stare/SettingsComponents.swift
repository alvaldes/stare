import AppKit
import SwiftUI
import StareCore

// The SwiftUI primitives the Settings sidebar and panes are built from. Kept
// deliberately small: no theme system, no design tokens — just the card, row,
// pane and stage shapes every pane shares, styled with the app's existing
// materials.

/// The measurements the settings shell and its panes share, so the sidebar,
/// the pane padding and the column break stay one decision instead of three.
enum SettingsMetrics {
    /// The sidebar's fixed width; the pane area takes everything else. Wide
    /// enough for the longest row title in SEMIBOLD — the weight the selected
    /// row uses — because a row that fits regular and wraps when selected
    /// jumps the whole list. `SettingsSidebarWidthTests` measures it.
    static let sidebarWidth: CGFloat = 214
    /// The pane area's horizontal padding, per side.
    static let panePadding: CGFloat = 22
    /// Below this card width a pane shows one column instead of two: a
    /// three-way segmented control and its label stop fitting side by side.
    static let twoColumnMinimum: CGFloat = 660
    /// The sidebar's own inset, around the whole column.
    static let sidebarPadding: CGFloat = 10
    /// A sidebar row: its inner horizontal padding, the symbol column and the
    /// gap between the symbol and the title. Shared with the guard that proves
    /// a title never wraps, so the measurement cannot drift from the row it
    /// measures (review R2-002/R3-003).
    static let sidebarRowPadding: CGFloat = 10
    static let sidebarRowSymbolWidth: CGFloat = 18
    static let sidebarRowSpacing: CGFloat = 10
    /// Between two cards, and between the cards and the stage.
    static let cardSpacing: CGFloat = 14
    /// Between the stage's label and its note, on the top row above the
    /// preview.
    static let stageLabelSpacing: CGFloat = 4
    /// Between the stage's label row and the preview beneath it.
    static let stageHeaderSpacing: CGFloat = 8
    /// The stage's padding around its content, on every side.
    static let stagePadding: CGFloat = 12
    /// A card's padding around its content, on every side (S2): the pool's
    /// fit tests read the cards' real content width, so the card's chrome is
    /// a named metric instead of a body literal.
    static let cardInset: CGFloat = 14
    /// What the stage's own chrome takes from a pane's width, so a stage
    /// that scales its content down to fit knows the width it really has.
    /// The label row stands above the preview (S4), so the only horizontal
    /// chrome is the stage's padding — nothing stands to the left of the
    /// bar any more.
    /// The tallest the previewed bar may be drawn inside the stage: a vertical
    /// column is 700+ pt tall at full size and would push the pane apart.
    static let stageMaxPreviewHeight: CGFloat = 360

    static var stageChrome: CGFloat {
        stagePadding * 2
    }
}

/// One pane's card shell; the header can carry a chip row under it (S5's
/// header shortcuts, drawn by the Capture and Drawing panes): the chips sit
/// between the header and the scroll, and a pane without them renders exactly
/// as before.
struct SettingsPane<Cards: View>: View {
    let title: String
    let subtitle: String
    var chips: AnyView?
    @ViewBuilder let cards: Cards

    init(
        title: String,
        subtitle: String,
        chips: AnyView? = nil,
        @ViewBuilder cards: () -> Cards
    ) {
        self.title = title
        self.subtitle = subtitle
        self.chips = chips
        self.cards = cards()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                PaneHeader(title: title, subtitle: subtitle)
                chips
            }
            .padding(.horizontal, SettingsMetrics.panePadding)
            .padding(.top, 18)
            .padding(.bottom, 14)

            ScrollView {
                cards
                    .toggleStyle(.switch)
                    .padding(.horizontal, SettingsMetrics.panePadding)
                    .padding(.bottom, 22)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A pane with a live stage: the header and the stage never scroll, so what
/// the user is changing stays in view while the cards below move. This is the
/// shape the previews take — never a card at the end of a long pane. The
/// header can carry a chip row under it (T6/S10: Pointer Highlight's live
/// shortcut keycap); a pane without chips renders exactly as before.
struct StageSettingsPane<Stage: View, Cards: View>: View {
    let title: String
    let subtitle: String
    var chips: AnyView?
    @ViewBuilder let stage: Stage
    @ViewBuilder let cards: Cards

    init(
        title: String,
        subtitle: String,
        chips: AnyView? = nil,
        @ViewBuilder stage: () -> Stage,
        @ViewBuilder cards: () -> Cards
    ) {
        self.title = title
        self.subtitle = subtitle
        self.chips = chips
        self.stage = stage()
        self.cards = cards()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                PaneHeader(title: title, subtitle: subtitle)
                chips
            }
            .padding(.horizontal, SettingsMetrics.panePadding)
            .padding(.top, 18)
            .padding(.bottom, 14)

            stage
                .padding(.horizontal, SettingsMetrics.panePadding)
                .padding(.bottom, 16)

            ScrollView {
                cards
                    .toggleStyle(.switch)
                    .padding(.horizontal, SettingsMetrics.panePadding)
                    .padding(.bottom, 22)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The pinned region a preview lives in: a label that says what the stage is
/// showing, and the live view beneath it. The label and the note stand on a
/// top row of their own (S4), so the preview gets the pane's whole width
/// underneath instead of the width a lead column left it.
struct SettingsStage<Content: View>: View {
    let label: String
    let note: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.stageHeaderSpacing) {
            VStack(alignment: .leading, spacing: SettingsMetrics.stageLabelSpacing) {
                Text(label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(SettingsMetrics.stagePadding)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.8))
        )
    }
}

/// One or two columns of cards, laid out as ROWS: every row holds one card
/// from each column, and the row is as tall as the taller of the two, so both
/// cards in a row end on the same line (B8, the owner's own first clause: "en
/// una fila ambas card tengan la misma altura").
///
/// Rows, not columns, because a `Grid` equalises a row natively — its height is
/// the tallest cell's, and both cells fill it — while equalising two COLUMNS
/// needs them measured and re-laid out, which inside the pane's `ScrollView`
/// feeds the previous stretch straight back into the measurement (L24: the
/// shorter column reported the whole viewport as its ideal). Nothing is measured
/// here that the layout system does not already measure for its own purposes.
///
/// A column with fewer cards simply has no cell in the later rows, and the card
/// beside it keeps its own side by holding the slot with a clear filler.
///
/// The width of a column is fixed from the width the shell hands down, so the
/// two columns are always the same width regardless of what the cards contain.
///
/// Only Pointer Highlight uses this today (a genuine two-vs-two: Shape/Stroke
/// beside Motion/Colour). Overlay, Capture and Whiteboard pass their cards as a
/// plain `VStack` with `.settingsSingleColumn()` because their cards pair
/// unevenly — a lone card beside a pair, or a short card beside one carrying a
/// paragraph — and a row that equalises those leaves the short one mostly
/// empty. Two columns are a pairing decision, not a default.
struct SettingsColumns: View {
    let width: CGFloat
    let left: [AnyView]
    let right: [AnyView]

    init(width: CGFloat, left: [AnyView], right: [AnyView]) {
        self.width = width
        self.left = left
        self.right = right
    }

    /// One row per card of the longer column.
    var rows: Int { max(left.count, right.count) }

    private var gap: CGFloat { SettingsMetrics.cardSpacing }

    private var columnWidth: CGFloat {
        max(0, (width - gap) / 2)
    }

    var body: some View {
        if width >= SettingsMetrics.twoColumnMinimum {
            Grid(alignment: .topLeading, horizontalSpacing: gap, verticalSpacing: gap) {
                ForEach(0..<rows, id: \.self) { row in
                    GridRow {
                        cell(left, row)
                        cell(right, row)
                    }
                }
            }
        } else {
            VStack(spacing: gap) {
                ForEach(Array((left + right).enumerated()), id: \.offset) { _, card in
                    card
                }
            }
            .settingsSingleColumn()
        }
    }

    /// One card in its column. Both cells of a row are the same width and both
    /// fill the row's height, which is what makes a short card match the tall
    /// one beside it. A row on the shorter side holds its place with a clear
    /// filler, so the other card never slides into the wrong column.
    private func cell(_ cards: [AnyView], _ row: Int) -> some View {
        Group {
            if row < cards.count {
                cards[row]
            } else {
                Color.clear
            }
        }
        .frame(width: columnWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}

extension View {
    /// A pane's cards: one column that takes the WHOLE width the pane gives it
    /// (T3/S4).
    ///
    /// This used to cap the column at 700 pt so a wide window did not stretch
    /// every row into a label on the far left and its control on the far right.
    /// The owner's call overrides that trade: with the cap the cards hugged the
    /// pane's left edge and left the right side bare, while the Bar pane — which
    /// never took the cap — read as the whole pane, and that is the look he
    /// asked for ("asi se debe ver cuando sobra espacio" against "asi esta
    /// mal"). Full width is also what keeps every pane on one rule: the Bar
    /// pane's cards, the two-column `SettingsColumns` Grid and these columns all
    /// end at the same edge at every window size. `SettingsSingleColumnFillTests`
    /// renders the real panes and pins the edge.
    func settingsSingleColumn() -> some View {
        frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A titled card with a divider and the content stacked beneath: the one
/// container a pane uses, with the same `.ultraThinMaterial` and rounded
/// corners as the toolbar's cards.
struct SettingsCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    init(title: String, symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
        // S6 (round three): a symbol the system does not answer renders as
        // nothing at all, and the card's header shows a blank tile with no
        // way to tell a deliberate blank from a broken one. Every card is
        // built once per body evaluation in the Settings window only, so
        // the resolution probe is cheap, and in tests it fails loudly the
        // moment a card is built with a symbol that does not resolve. The
        // shipping builds compile this out; `SettingsAboutSymbolTests` pins
        // every card symbol this way statically.
        assert(
            NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil,
            "SettingsCard '\(title)' is built with symbol \(symbol), which no SF Symbol answers — its header would draw a blank tile"
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(Color(nsColor: .separatorColor))
                    )
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            Divider()
            content
        }
        .padding(SettingsMetrics.cardInset)
        // The card FILLS the space it is given, not just its content: the two
        // columns are rows of a `Grid`, and a row is as tall as its taller card
        // — so the shorter card has to grow into the row for the two to end on
        // the same line. In a single column nothing offers extra height, so the
        // card stays exactly as tall as its content.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(Color(nsColor: .separatorColor))
        )
    }
}

/// One setting: title and optional detail on the left, the control on the
/// right, on a single line.
///
/// The control owns the row's trailing edge, and a fixed-width control inside
/// `content` anchors there with `alignment: .trailing`: a menu picker draws its
/// own box inside the width it is given, so a centred frame leaves that box
/// short of the column the toggles, the segmented controls and the slider
/// values already share.
///
/// S12 (owner pass round two): the TEXT side must take the width the row has.
/// Both the text `VStack` and the old `Spacer(minLength: 8)` were flexible at
/// the same priority, so the row's slack was SPLIT between them — a long
/// detail wrapped inside a narrow column while an empty band sat before the
/// control, and a control with no width of its own (a picker without a
/// `.frame`) was squeezed to a sliver. The fix makes the text column the one
/// flexible side with an explicit `frame(maxWidth: .infinity, alignment:
/// .leading)`: it absorbs ALL the slack up to the control's own compact width,
/// and the control keeps exactly the width it declares. That idiom — no
/// `layoutPriority` (which did not exist anywhere in the app before this)
/// — is the single one every row inherits.
struct SettingRow<Control: View>: View {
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
            .frame(maxWidth: .infinity, alignment: .leading)
            content
        }
    }
}

/// One setting whose control is too wide to sit BESIDE its text (S19, owner
/// pass round four): the title and detail keep their own line — now the
/// card's FULL width — and the control moves below them, also on the full
/// width. `SettingRow` keeps every row whose control is narrow.
///
/// The width rule, with the numbers the owner's screenshots counted at his
/// default two-column window (cards width 741 → columns 363.5 → card
/// interior ≈ 335 pt): the Backdrop Frame's `pxSlider` carried 130 pt of
/// slider + 54 pt of value = 192 pt inside that ~335, leaving the copy only
/// ~90 pt beside an empty band; the ink-swatch row is 209 pt, "Draw on" is
/// capped at 220, the template and max-width fields are fixed at 160/140,
/// and the 130-pt segmented controls do the same. A control beyond the
/// ~110 pt a switch, a short picker or a keycap takes therefore moves
/// BELOW: the text then owns the whole interior (`textWidth >= cardWidth`
/// — the row's own S12 idiom giving the text column the width) instead of
/// the `cardWidth − inlineControlWidth − 16` an inline row leaves. Never
/// shrink the copy to fit a narrow column — move the control instead. The
/// control band itself is `frame(maxWidth: .infinity, alignment: .leading)`,
/// so a slider, a text field or a segmented control FILLS the card's width
/// (a slider's value label rides the far right) while a compact picker
/// keeps hugging inside the band.
struct SettingStackedRow<Control: View>: View {
    let title: String
    var detail: String?
    let content: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A row's menu picker that keeps the COMPACT width its own items describe:
/// the width the picker's own box naturally takes (its ideal), never a wider
/// declared frame.
///
/// S18 (owner pass round three): the row fix of S12 gave the text side the
/// row's width and kept the control's declared one — but a macOS menu picker
/// never fills a wider frame (measured: a PNG/JPEG picker's ideal is ~81 pt;
/// `frame(width: 140)` proposed at it still rendered a ~81 pt box), so every
/// declared width beyond the ideal sat in the row as a dead band between the
/// text and the picker's box. This layout gives the picker its ideal width —
/// the box's own, stable across selections because a popup hugs its widest
/// item — up to an optional cap for pickers whose item names are data
/// (the display pickers: a wildly long monitor name squeezes to the cap
/// instead of blowing the row out).
///
/// One idiom, used by every menu picker in the panes, so the measured control
/// width and the declared one cannot drift apart again.
private struct PickerCompactWidth<Content: View>: View {
    /// The width beyond which the picker squeezes (truncating the selected
    /// item's face inside the box) instead of taking more of the row. Nil for
    /// pickers whose items are compile-time strings that cannot blow out.
    var cap: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        PickerCompactWidthLayout(cap: cap) {
            content
        }
    }
}

/// The measuring layout under `PickerCompactWidth`: one subview, sized by
/// its own ideal up to the cap.
private struct PickerCompactWidthLayout: Layout {
    var cap: CGFloat?

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let ideal = subview.sizeThatFits(.unspecified)
        let width = cap.map { min(ideal.width, $0) } ?? ideal.width
        return CGSize(width: width, height: ideal.height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

extension View {
    /// One row's menu picker keeps the compact width its items describe
    /// (S18), up to an optional cap for pickers with data-driven item names.
    /// Never wraps in a wider declared frame — that is the row's dead band.
    func pickerCompactWidth(cap: CGFloat? = nil) -> some View {
        PickerCompactWidth(cap: cap) { self }
    }
}

/// The title every pane opens with.
struct PaneHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small status dot colouring the Screen Recording permission state: green
/// when capturing works, amber when a decision is still pending.
struct StatusDot: View {
    let state: ScreenRecordingAccess

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 9, height: 9)
    }

    private var color: Color {
        switch state {
        case .granted: .green
        case .denied, .grantedPendingRestart: .orange
        }
    }
}

/// The app icon, at the size the caller wants (the About pane shows it at 56
/// points).
struct AppMark: View {
    var size: CGFloat = 36

    var body: some View {
        Image(nsImage: AppIconArtwork.main)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The app's icon in full colour, resolved in ONE place: the real artwork from
/// `Resources/AppIcon.icns` first — `NSApp.applicationIconImage` returns a
/// desaturated variant on macOS 26 — falling back to `applicationIconImage`
/// when the resource is absent (for example under `swift run`, which ships no
/// bundle resources). `AppMark` and the setup guide share this single source
/// so a third variant cannot drift in (T2/S2 of batch A).
///
/// Everything that resolves is also held FLAT (T6/S6): the icns artwork
/// carries a macOS-style drop shadow baked into its own pixels — the SVG's
/// `feDropShadow` (`filter id="shadow"`, dx 0 dy 8, σ 10, opacity .3),
/// rasterised in by `Scripts/icons.sh`; there is no shadow-free PNG behind it
/// and no SwiftUI modifier draws one (nothing in the app uses `.shadow()`).
/// Measured in the decoded icns: a 512 pt canvas whose opaque 412 pt square
/// sits inside it with ~50 pt of padding per side, and the padding around the
/// square is soft-alpha shadow ink (hundreds of thousands of pixels at the
/// 2× probe render, capped at the flood opacity's 30 %). So the resolved
/// image is cropped to the opaque shape's own bounds by alpha: every shadow
/// pixel lives outside that square. And because an opaque BOUNDING BOX is
/// exactly where a rounded square hides what sits behind it (T9/S9), the box
/// is then cut to the shape: the card's corner radius is measured from the
/// alpha map itself — the offset of the opaque span on the box's edge rows
/// and columns, in the resolved image's own pixel space — and the artwork is
/// clipped to that rounded rectangle, so the soft pixels between the arc and
/// the box are fully transparent. A shape that cannot be measured (offsets
/// that disagree, sharp corners) keeps the plain box trim; an image that is
/// already tight or fully opaque comes back unchanged, so the fallback
/// path's identity and degenerate inputs stay safe. The cost of the crop,
/// stated: the mark now draws the tile edge to edge of its `size` frame, so
/// the visible square is ~24 % larger in side than the padding-padded canvas
/// made it (512/412) — the identity behaviour (colour, no tint, not a
/// template, `accessibilityHidden`, both call sites, the `size` parameter)
/// is untouched.
enum AppIconArtwork {
    /// The cached result for the real bundle, so neither caller re-decodes
    /// the 612 KB icon file on every render tick.
    static var main: NSImage { Cached.main }

    /// The named resolution: `AppIcon.icns` from the given bundle first, the
    /// given fallback only when the resource is missing or undecodable — a
    /// missing file must never resolve to nothing. Either branch is trimmed
    /// to its opaque bounds so the baked shadow never reaches the mark.
    static func resolve(in bundle: Bundle) -> NSImage {
        resolve(
            resourceURL: bundle.url(forResource: "AppIcon", withExtension: "icns"),
            fallback: NSApp.applicationIconImage
        )
    }

    /// The head-testable core of the resolution above: read the artwork at
    /// `resourceURL` when it decodes, otherwise return the fallback itself,
    /// then cut the result to its opaque shape (bounds from alpha ≥ 0.5,
    /// then the measured rounded shape). A fallback may keep its identity
    /// when it carries no opaque region or no measurable shape — a missing
    /// file must never resolve to nothing.
    static func resolve(resourceURL: URL?, fallback: NSImage) -> NSImage {
        let resolved = resolveArtwork(resourceURL: resourceURL, fallback: fallback)
        return clipToOpaqueShape(resolved)
    }

    private static func resolveArtwork(resourceURL: URL?, fallback: NSImage) -> NSImage {
        if let resourceURL, let icon = NSImage(contentsOf: resourceURL) {
            return icon
        }
        return fallback
    }

    /// The shape the resolution cuts to, measured, not assumed (T9/S9).
    struct MeasuredShape {
        /// The bounding box of the opaque card, in points.
        let bounds: CGRect
        /// The card's corner radius, in points, measured from the alpha map
        /// in the resolved image's own pixel space. Zero when the shape's
        /// corners are sharp or its offsets disagree — either way there is
        /// no measured round corner to cut to.
        let cornerRadius: CGFloat
    }

    /// The alpha above which a pixel counts as the artwork's own card and not
    /// its baked shadow: above the shadow's ~30 % flood-opacity ceiling,
    /// below the card's edges.
    private static let cardAlphaThreshold: CGFloat = 0.5

    /// The render scale every measurement and cut below works at, for a clean
    /// edge estimate on a soft-alpha boundary.
    private static let measureScale: CGFloat = 2

    /// THE measured shape of `image`: its opaque bounds (the bbox of the
    /// pixels at alpha ≥ 0.5) and its corner radius, both in points. The
    /// radius is read from the alpha map, not assumed: on an EDGE ROW of the
    /// card the opaque span starts exactly `radius` pixels in from the box —
    /// likewise on an edge column — so the eight offsets (each edge row and
    /// edge column, scanned from each of its two ends) must agree before an
    /// arc radius is solved at all (see `arcRadiusPixels`: the tangent edge
    /// reads a few percent inside the true arc, so the solved radius comes
    /// from contour probes deeper in the arc). An image that cannot be
    /// measured (no opaque pixels, a render failure) answers nil; a shape
    /// whose corners are sharp, or whose offsets disagree, answers radius
    /// zero — the caller keeps the plain box trim it already had (T9's "do
    /// not start clipping images you cannot measure"). Rendered and measured
    /// at 2×.
    static func measureOpaqueShape(of image: NSImage) -> MeasuredShape? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = measureScale
        let pixelsWide = max(1, Int(size.width * scale))
        let pixelsHigh = max(1, Int(size.height * scale))
        guard let bitmap = makeBitmap(pixelsWide: pixelsWide, pixelsHigh: pixelsHigh, size: size),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        func alpha(_ x: Int, _ y: Int) -> CGFloat {
            bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0
        }

        var minX = pixelsWide, minY = pixelsHigh, maxX = -1, maxY = -1
        for y in 0..<pixelsHigh {
            for x in 0..<pixelsWide {
                if alpha(x, y) >= cardAlphaThreshold {
                    minX = min(minX, x); minY = min(minY, y)
                    maxX = max(maxX, x); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= 0 else { return nil }
        let bounds = CGRect(
            x: CGFloat(minX) / scale,
            y: CGFloat(minY) / scale,
            width: CGFloat(maxX - minX + 1) / scale,
            height: CGFloat(maxY - minY + 1) / scale
        )

        // The corner-radius measurement, from the alpha map itself. Every
        // offset below is the distance from a box edge to the first opaque
        // pixel along that edge — the arc's run-out — so for a rounded square
        // all eight measure the same radius.
        var offsets: [Int] = []
        for y in [minY, maxY] {
            if let x = (minX...maxX).first(where: { pixel in alpha(pixel, y) >= cardAlphaThreshold }) { offsets.append(x - minX) }
            if let x = (minX...maxX).reversed().first(where: { pixel in alpha(pixel, y) >= cardAlphaThreshold }) { offsets.append(maxX - x) }
        }
        for x in [minX, maxX] {
            if let edge = (minY...maxY).first(where: { pixel in alpha(x, pixel) >= cardAlphaThreshold }) { offsets.append(edge - minY) }
            if let edge = (minY...maxY).reversed().first(where: { pixel in alpha(x, pixel) >= cardAlphaThreshold }) { offsets.append(maxY - edge) }
        }
        var cornerRadius: CGFloat = 0
        if let least = offsets.min(), let most = offsets.max(), least > 0,
            most - least <= max(6, (maxX - minX) / 100)
        {
            // The edge offsets are a consistent first guess, but the extreme
            // edge row is TANGENT to the arc and its shallow coverage ramp
            // reads a radius a few percent inside the card's true one
            // (measured 169 px here against the design's 185 px). The radius
            // the cut wants comes from the same alpha map deeper in the arc,
            // where the boundary is steep enough for its ≥ 0.5 contour to
            // track it: see `arcRadiusPixels`.
            if let radiusPixels = arcRadiusPixels(
                initialPixels: CGFloat(least + most) / 2,
                alpha: alpha, minX: minX, minY: minY, maxX: maxX, maxY: maxY
            ) {
                cornerRadius = min(radiusPixels / scale, min(bounds.width, bounds.height) / 2)
            }
        }
        return MeasuredShape(bounds: bounds, cornerRadius: cornerRadius)
    }

    /// The card's true arc radius, in pixels, from contour points deeper in
    /// the arc than the tangent edge rows: at depth `k` pixels inside an edge
    /// the ≥ 0.5 contour sits `d` pixels in from the box, and the arc's
    /// own equation `d = r − sqrt(r² − (r−k)²)` has exactly one usable root in
    /// that range: `r = d + k + sqrt(2·d·k)`. All eight depth probes (each
    /// edge row and edge column, both of whose corners) must agree; a shape
    /// the probes could not read consistently answers nil, which the caller
    /// treats as no measurable corner to cut.
    private static func arcRadiusPixels(
        initialPixels: CGFloat,
        alpha: (Int, Int) -> CGFloat,
        minX: Int, minY: Int, maxX: Int, maxY: Int
    ) -> CGFloat? {
        let depth = max(4, Int(initialPixels / 2))
        guard depth < min(maxX - minX, maxY - minY) / 2 else { return nil }
        let consensus = max(6, (maxX - minX) / 100)
        var estimates: [Int] = []
        func solve(_ offset: Int?) {
            guard let offset, offset > 0 else { return }
            estimates.append(
                Int(((CGFloat(offset + depth)) + (2 * CGFloat(offset) * CGFloat(depth)).squareRoot()).rounded())
            )
        }
        for row in [minY + depth, maxY - depth] {
            if let x = (minX...maxX).first(where: { pixel in alpha(pixel, row) >= cardAlphaThreshold }) { solve(x - minX) }
            if let x = (minX...maxX).reversed().first(where: { pixel in alpha(pixel, row) >= cardAlphaThreshold }) { solve(maxX - x) }
        }
        for column in [minX + depth, maxX - depth] {
            if let y = (minY...maxY).first(where: { pixel in alpha(column, pixel) >= cardAlphaThreshold }) { solve(y - minY) }
            if let y = (minY...maxY).reversed().first(where: { pixel in alpha(column, pixel) >= cardAlphaThreshold }) { solve(maxY - y) }
        }
        guard let least = estimates.min(), let most = estimates.max(), most - least <= consensus else { return nil }
        return CGFloat(least + most) / 2
    }

    /// A bitmap the measurements and cuts render into: `pixelsWide` ×
    /// `pixelsHigh` pixels that present as `size` points.
    private static func makeBitmap(pixelsWide: Int, pixelsHigh: Int, size: NSSize) -> NSBitmapImageRep? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixelsWide, pixelsHigh: pixelsHigh,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        bitmap.size = size
        return bitmap
    }

    /// Cuts `image` to its own opaque shape (T9/S9): first the bounds crop
    /// the baked shadow's padding dies in, then the artwork is clipped to
    /// the MEASURED rounded card, so the soft pixels between the arc and the
    /// box-boundary corners are fully transparent. An image with no
    /// measurable shape, one that is already tight (no padding), fully
    /// transparent, or unrenderable comes back unchanged; a measured but
    /// sharp-cornered shape (radius zero) keeps the plain box trim — the
    /// fallback identity and degenerate inputs stay safe.
    static func clipToOpaqueShape(_ image: NSImage) -> NSImage {
        guard let shape = measureOpaqueShape(of: image) else { return image }
        let bounds = shape.bounds
        let paddedWidth = abs(bounds.minX) < 0.5 && abs(image.size.width - bounds.maxX) < 0.5
        let paddedHeight = abs(bounds.minY) < 0.5 && abs(image.size.height - bounds.maxY) < 0.5
        if paddedWidth && paddedHeight { return image }
        guard shape.cornerRadius > 0.5 else { return boxTrimmed(image, to: bounds) }

        let scale = measureScale
        guard
            let bitmap = makeBitmap(
                pixelsWide: max(1, Int((bounds.width * scale).rounded(.up))),
                pixelsHigh: max(1, Int((bounds.height * scale).rounded(.up))),
                size: bounds.size
            ),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSBezierPath(
            roundedRect: NSRect(origin: .zero, size: bounds.size),
            xRadius: shape.cornerRadius, yRadius: shape.cornerRadius
        ).addClip()
        image.draw(
            in: NSRect(origin: .zero, size: bounds.size),
            from: bounds,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        let cropped = NSImage(size: bounds.size)
        cropped.addRepresentation(bitmap)
        return cropped
    }

    /// The L9 box trim exactly as it was: crops `image` to `bounds`, the
    /// opaque bounding box, keeping everything inside it — the identity the
    /// rounded cut falls back to for sharp or unmeasurable shapes.
    private static func boxTrimmed(_ image: NSImage, to bounds: CGRect) -> NSImage {
        let scale = measureScale
        guard
            let bitmap = makeBitmap(
                pixelsWide: max(1, Int((bounds.width * scale).rounded(.up))),
                pixelsHigh: max(1, Int((bounds.height * scale).rounded(.up))),
                size: bounds.size
            ),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(
            in: NSRect(origin: .zero, size: bounds.size),
            from: bounds,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        let cropped = NSImage(size: bounds.size)
        cropped.addRepresentation(bitmap)
        return cropped
    }

    private enum Cached {
        static let main = resolve(in: .main)
    }
}

/// App version from the bundle, with the dev-runner fallback: `swift run` has
/// no Info.plist, and "0.2.0" is the version the changelog continues.
enum AppVersion {
    static let short = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String ?? "0.2.0"
}

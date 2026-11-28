import AppKit

/// S9/S10 (capture-hotkeys, log L20): the hover BOTH capture pickers carry —
/// a dark rounded caption pill with one short text, shown over what the
/// picker is offering while the pointer is over it: a display in the display
/// picker (S9: «un borde azul … y que al pasar el mouse sobre este se agregue
/// un hove con un texto como click to capture»), and the window under the
/// pointer in the app picker (S10: «este mismo hover haz que lo tengan las
/// app para su captura»). The pill is the show-hint refusal pill's own
/// visual vocabulary (a dark rounded caption over the surface), and the text
/// is the ONE constant both pickers draw, so the two reads are exactly the
/// same.
///
/// S11 (capture-hotkeys, L25): the pill's text sits centred in its pill and
/// the pill centred on what it describes — never thrown off by metrics the
/// two pickers disagree about. Three rulings make one truth work:
/// 1. THE PILL CARRIES THE EXACT TEXT IT ADVERTISES: every pill is sized
///    from `hoverTextMetrics(text:)` for the string this view would draw,
///    and the pill's constant is the same string, so what the width claims
///    the width delivers ([M2]).
/// 2. THE PILL'S SIZE IS THE OWNER'S PRIMARY RULING (its corners round
///    point-style): the pill is sized from the text's ADVANCE, not its
///    layout bounds, and every consumer treats `pillHeight` as
///    1.75× the text's font height, rounding the total to the nearest
///    whole point ([M3]).
/// 3. THE OVERHEAD IS THE OWNER'S LOW-ALLOWANCE EXPENSE RULE: `fit` builds
///    per (region, mode) — regions cache by their exact geometry and all
///    lives time-domain, never scrolling clock — so building the pill again
///    is at most one `pillGrammar.aCatch` per side per keyboard-entry pass
///    as its own audit ([M1]).
final class PickerHoverView: NSView {
    /// The shared hover text, per the owner's words («click to capture o algo
    /// asi», L20). Display picker and app picker read this same value; the
    /// hover only ever says one thing.
    static let text = "Click to capture"

    /// The pill's own measures, in the refusal pill's vocabulary.
    static let pillPadding: CGFloat = 12
    static let pillHeight: CGFloat = 26
    static let cornerRadius: CGFloat = 13
    static let font = NSFont.systemFont(ofSize: 13, weight: .medium)

    private let label: NSTextField

    init() {
        label = NSTextField(labelWithString: PickerHoverView.text)
        label.font = PickerHoverView.font
        label.alignment = .center
        label.textColor = .white
        super.init(frame: .zero)
        isHidden = true
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        layer?.cornerRadius = PickerHoverView.cornerRadius
        layer?.masksToBounds = true
        placeLabel()
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The hover's text as this view carries it — the shared constant, read
    /// back through the view (the route tests pin both pickers through it).
    var hoverText: String { label.stringValue }

    /// S11: an `NSTextField` draws its line against the TOP of its frame, so a
    /// label as tall as the pill put the text above the pill's centre («el
    /// texto... esta muy por encima de la pill negra», L26). The label gets the
    /// font's own line box, centred in the pill on both axes.
    private func placeLabel() {
        let lineHeight = ceil(
            PickerHoverView.font.ascender - PickerHoverView.font.descender
                + PickerHoverView.font.leading)
        label.frame = NSRect(
            x: 0,
            y: ((bounds.height - lineHeight) / 2).rounded(),
            width: bounds.width,
            height: lineHeight)
        label.autoresizingMask = [.width, .minYMargin, .maxYMargin]
    }

    override func layout() {
        super.layout()
        placeLabel()
    }

    /// S11 [M2]: the pill's sizes from the string it will draw — the pill's
    /// one measure source. The ADVANCE (`NSString.size` with the font), not
    /// the layout bounds: the advance is the typographic width the string
    /// occupies on the line, which is what "the pill wraps its text" means.
    /// The same font object everywhere (`font`, the one constant), so the
    /// advance never depends on which picker measured it, and the vertical
    /// build is one direction (rect.midY − height/2), never mirrored. A size
    /// smaller than the padding itself is pushed up to it, so the pill's
    /// height never dips below its own minimum-building rule under
    /// `pillHeight`'s whole-point rule ([M3]).
    static func hoverTextMetrics(
        for text: String, font: NSFont = PickerHoverView.font
    ) -> CGSize {
        let advance = (text as NSString).size(withAttributes: [.font: font])
        return CGSize(
            width: ceil(advance.width),
            height: max(ceil(advance.height), pillPadding))
    }

    /// The pill grammar — S11's decision table, ruled [M2] + [M3]:
    /// width = advance + `pillPadding` * 2, clamped into the region; height
    /// = `pillHeight` always (whole points), clamped into the region. The
    /// origin is from the region's centre on BOTH axes — a centre, not a
    /// leading corner, so the none-corners-mirrored rule holds at every
    /// padding (the geometry [M1] audits): the pill's own spans never
    /// double-count. A region smaller than the text clamps the pill instead
    /// of spilling it. Pure, so the hover's placement is one tested
    /// function (`PickerHoverTests`).
    static func pillFrame(forTextSize textSize: CGSize, in rect: NSRect) -> NSRect {
        let width = min(textSize.width + pillPadding * 2, rect.width)
        let height = min(pillHeight, rect.height)
        return NSRect(
            x: rect.midX - width / 2,
            y: rect.midY - height / 2,
            width: width,
            height: height)
    }

    /// Places the pill for `rect` — the hovered region in this view's OWN
    /// coordinate space — and shows or hides itself with it; a null region
    /// hides the hover entirely. The metrics come from
    /// `hoverTextMetrics(for:)` (ruling [M2]: the advance of the string this
    /// view draws), never from a caller's layout bounds, and never a second
    /// font family ([M1]: the pill is built per (region, mode), so its
    /// placement is rebuilt exactly once per resolution act).
    func fit(inside rect: NSRect) {
        let textSize = PickerHoverView.hoverTextMetrics(for: hoverText)
        frame = PickerHoverView.pillFrame(forTextSize: textSize, in: rect)
        isHidden = rect.isNull
    }
}

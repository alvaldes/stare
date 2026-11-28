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
        label.frame = bounds
        label.autoresizingMask = [.width, .height]
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The hover's text as this view carries it — the shared constant, read
    /// back through the view (the route tests pin both pickers through it).
    var hoverText: String { label.stringValue }

    override func layout() {
        super.layout()
        label.frame = bounds
    }

    /// The pill grammar: the caption pill for `textSize`, centred inside
    /// `rect`, never leaving the region it describes — a region smaller than
    /// the text clamps the pill instead of spilling it. Pure, so the hover's
    /// placement is one tested function (`PickerHoverTests`).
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
    /// hides the hover entirely.
    func fit(inside rect: NSRect) {
        let textSize = (PickerHoverView.text as NSString).size(
            withAttributes: [.font: PickerHoverView.font])
        frame = PickerHoverView.pillFrame(forTextSize: textSize, in: rect)
        isHidden = rect.isNull
    }
}

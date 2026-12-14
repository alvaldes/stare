import AppKit

/// The short-lived hint pill the drawing overlay and the capture editor show
/// for things the user must know without a dialog ("Pen size 4/6"). One
/// drawing, so both surfaces show the same pill.
enum HintPill {
    static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let padding = CGSize(width: 18, height: 10)

    /// The pill's frame for `message`, centred across `bounds` with its top at
    /// `top` (flipped view coordinates).
    static func frame(for message: String, in bounds: CGRect, top: CGFloat) -> CGRect {
        let textSize = (message as NSString).size(withAttributes: [.font: font])
        let width = textSize.width + padding.width * 2
        return CGRect(
            x: (bounds.midX - width / 2).rounded(),
            y: top,
            width: width,
            height: textSize.height + padding.height * 2
        )
    }

    /// Draws `message` in a dark rounded pill at `pill`.
    static func draw(_ message: String, in pill: CGRect, context: CGContext) {
        context.setFillColor(CGColor(gray: 0, alpha: 0.74))
        context.addPath(CGPath(
            roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil))
        context.fillPath()
        (message as NSString).draw(
            at: CGPoint(x: pill.minX + padding.width, y: pill.minY + padding.height),
            withAttributes: [.font: font, .foregroundColor: NSColor.white]
        )
    }
}

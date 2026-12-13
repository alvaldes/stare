import Foundation

/// The armed style of the tools that have one (toolbar-style-strip S1): the
/// blur's redaction mode, the arrow's head, fill or outline for the shapes
/// (one value Rectangle and Ellipse share), and the pen's plain or pressure
/// ink (pressure-pen S1).
public struct ToolStyles: Equatable, Sendable {
    public var redaction: RedactionStyle
    public var head: ArrowHeadStyle
    public var filled: Bool
    public var pressure: Bool

    public init(redaction: RedactionStyle, head: ArrowHeadStyle, filled: Bool, pressure: Bool = false) {
        self.redaction = redaction
        self.head = head
        self.filled = filled
        self.pressure = pressure
    }
}

/// One button of the style strip.
public enum ToolStyleChoice: Hashable, Sendable {
    case redaction(RedactionStyle)
    case head(ArrowHeadStyle)
    case fill(Bool)
    /// The pen's ink: plain, or following the stylus pressure.
    case pressure(Bool)

    /// The strip's short label.
    public var title: String {
        switch self {
        case .redaction(.randomizedPixelate): "Pixelate"
        case .redaction(.secureBlur): "Secure"
        case .redaction(.blur): "Smooth"
        case .redaction(.blackOut): "Black Out"
        case .head(.open): "Open head"
        case .head(.filled): "Filled head"
        case .fill(false): "Outline"
        case .fill(true): "Filled"
        case .pressure(false): "Plain"
        case .pressure(true): "Pressure"
        }
    }

    /// The tooltip: the mode's full name where the label shortens it.
    public var help: String {
        switch self {
        case .redaction(let style): style.title
        case .pressure(true): "Pressure: the width follows a tablet stylus"
        default: title
        }
    }
}

/// What the style strip offers for a tool, which choice is armed, and the
/// order a second press of the tool's key cycles through (S2).
public enum ToolStyleStrip {
    /// The tool's choices in the strip's order; empty for a tool without a
    /// style, which shows no strip.
    public static func choices(for tool: Tool) -> [ToolStyleChoice] {
        switch tool {
        case .blur: RedactionStyle.menuOrder.map { .redaction($0) }
        case .arrow: [.head(.open), .head(.filled)]
        case .rectangle, .ellipse: [.fill(false), .fill(true)]
        case .pen: [.pressure(false), .pressure(true)]
        default: []
        }
    }

    /// The armed choice for `tool`, or nil for a tool without a style.
    public static func chosen(for tool: Tool, in styles: ToolStyles) -> ToolStyleChoice? {
        switch tool {
        case .blur: .redaction(styles.redaction)
        case .arrow: .head(styles.head)
        case .rectangle, .ellipse: .fill(styles.filled)
        case .pen: .pressure(styles.pressure)
        default: nil
        }
    }

    /// `styles` with `choice` armed; the other styles are untouched.
    public static func applying(_ choice: ToolStyleChoice, to styles: ToolStyles) -> ToolStyles {
        var result = styles
        switch choice {
        case .redaction(let style): result.redaction = style
        case .head(let head): result.head = head
        case .fill(let filled): result.filled = filled
        case .pressure(let pressure): result.pressure = pressure
        }
        return result
    }

    /// `styles` with `tool`'s next choice armed, wrapping after the last.
    public static func cycled(_ tool: Tool, in styles: ToolStyles) -> ToolStyles {
        let choices = choices(for: tool)
        guard let current = chosen(for: tool, in: styles),
              let index = choices.firstIndex(of: current) else { return styles }
        return applying(choices[(index + 1) % choices.count], to: styles)
    }
}

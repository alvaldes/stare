import CoreGraphics

/// The shape the backdrop's canvas keeps (backdrop-ratio S1/S2): the frame
/// holds this width:height whatever the padding, inset or shadow, so moving
/// a dial grows the frame without ever changing its shape — no odd jumps
/// between edits. `auto` is the capture's own shape, which is what a style
/// saved before ratios existed keeps composing.
///
/// The raw values are the stored form, so they are written as people read
/// ratios and never renamed: a blob saved today must decode tomorrow.
public enum CaptureBackdropRatio: String, CaseIterable, Codable, Sendable {
    case auto
    case square = "1:1"
    case fourThree = "4:3"
    case threeTwo = "3:2"
    case sixteenTen = "16:10"
    case sixteenNine = "16:9"
    case threeFour = "3:4"
    case nineSixteen = "9:16"

    /// The label a picker shows.
    public var title: String {
        self == .auto ? "Auto" : rawValue
    }

    /// The widest and tallest shape Auto follows (the owner's limit): past
    /// 3:1 a thin strip's frame would grow its long side by the padding
    /// times its own shape — a 4000×20 strip with 128 px of padding asked for
    /// a canvas 55,200 px wide. Inside the limit nothing changes; past it the
    /// frame stays at the limit and the alignment places the slack.
    public static let autoAspectLimit: ClosedRange<CGFloat> = (1.0 / 3.0)...3

    /// The canvas' width over its height for a capture of this size. Auto
    /// answers the capture's own shape, held inside `autoAspectLimit`; a
    /// degenerate capture answers square rather than dividing by zero,
    /// because the layout must never blank or explode the canvas.
    public func aspect(for captureSize: CGSize) -> CGFloat {
        switch self {
        case .auto:
            guard captureSize.width > 0, captureSize.height > 0 else { return 1 }
            let shape = captureSize.width / captureSize.height
            return min(max(shape, Self.autoAspectLimit.lowerBound), Self.autoAspectLimit.upperBound)
        case .square: return 1
        case .fourThree: return 4.0 / 3.0
        case .threeTwo: return 3.0 / 2.0
        case .sixteenTen: return 16.0 / 10.0
        case .sixteenNine: return 16.0 / 9.0
        case .threeFour: return 3.0 / 4.0
        case .nineSixteen: return 9.0 / 16.0
        }
    }
}

/// Where the capture sits inside a canvas larger than it needs (backdrop-ratio
/// S3, the 3×3 grid): it decides which side the ratio's slack goes to. The
/// uniform margin — padding, shadow room and inset — is kept on every side
/// whatever the alignment; only the slack beyond it moves.
public enum CaptureBackdropAlignment: String, CaseIterable, Codable, Sendable {
    case topLeading, top, topTrailing
    case leading, center, trailing
    case bottomLeading, bottom, bottomTrailing

    /// The share of the horizontal slack that goes to the LEFT of the
    /// capture: 0 hugs the leading edge, 1 the trailing one.
    public var horizontal: CGFloat {
        switch self {
        case .topLeading, .leading, .bottomLeading: return 0
        case .top, .center, .bottom: return 0.5
        case .topTrailing, .trailing, .bottomTrailing: return 1
        }
    }

    /// The share of the vertical slack that goes ABOVE the capture, counted
    /// from the visual top (not CoreGraphics' bottom-left origin): 0 hugs
    /// the top edge, 1 the bottom one.
    public var vertical: CGFloat {
        switch self {
        case .topLeading, .top, .topTrailing: return 0
        case .leading, .center, .trailing: return 0.5
        case .bottomLeading, .bottom, .bottomTrailing: return 1
        }
    }
}

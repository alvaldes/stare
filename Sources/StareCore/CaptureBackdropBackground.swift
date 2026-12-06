import CoreGraphics
import Foundation
import ImageIO

/// The background the editor's backdrop tool paints behind a capture
/// (T4/S2-S5): the reference's four categories — Gradients, Wallpapers,
/// Blurred, Plain colour — plus the `None` the panel offers above them, as
/// one value small enough to store in a preference and to hand to the
/// renderer.
///
/// The value is a token, not a blob: `none`, `gradient:3`, `colour:7`,
/// `blurred:1`, `wallpaper:/a/b.png`. A token this build does not know
/// decodes to `none`, so a preference written by a newer build paints no
/// background instead of the wrong one.
public struct CaptureBackdropBackground: Equatable, Hashable, Sendable {
    /// The reference's category list, in the order its panel shows them.
    public enum Kind: String, CaseIterable, Sendable, Codable {
        case none
        case gradient
        case wallpaper
        /// Retired (background-tool S1): the capture at a fixed blur. A
        /// stored `blurred:N` still reads as this, and the style migrates it
        /// to `.capture` with the N-th blur amount; nothing offers it any more.
        case blurred
        case plainColour
        /// The capture the backdrop is composed around, as an image source
        /// — the Wallpapers category's first sample (background-tool S1).
        case capture
    }

    public var kind: Kind
    /// The sample's position inside its category. Ignored by `none` and
    /// `wallpaper`, which have no library of their own.
    public var index: Int
    /// The wallpaper image's path. Only `wallpaper` reads it — and
    /// `plainColour`, where it holds a custom colour's `#RRGGBB`
    /// (background-tool S4) instead of a library index.
    public var path: String

    public init(kind: Kind = .none, index: Int = 0, path: String = "") {
        self.kind = kind
        self.index = max(0, index)
        self.path = path
    }

    /// The `None` the panel puts above every category: draws no background,
    /// which is the backdrop exactly as it was before this feature.
    public static let none = CaptureBackdropBackground()

    public var isNone: Bool { kind == .none }

    /// Whether a blur changes what this paints (background-tool S2): only
    /// an image source — the capture, a wallpaper — has pixels a blur moves.
    public var takesBlur: Bool { kind == .capture || kind == .wallpaper }

    /// A plain colour the person picked rather than one of the library's
    /// twenty (background-tool S4). Stored as `#RRGGBB`, so the components
    /// are clamped into `0...1` and rounded to a byte each.
    public static func customColour(_ rgb: CaptureBackdropLibrary.RGB) -> CaptureBackdropBackground {
        CaptureBackdropBackground(kind: .plainColour, path: rgb.hex)
    }

    /// The custom colour this value paints, or nil for a library colour and
    /// for every other kind.
    public var customColour: CaptureBackdropLibrary.RGB? {
        guard kind == .plainColour, !path.isEmpty else { return nil }
        return CaptureBackdropLibrary.RGB(hex: path)
    }

    /// The category's samples, resolved once so the panel's grid and the
    /// renderer read the same list. Empty for `none` and for `wallpaper`,
    /// whose samples are the user's own images.
    public var samples: [CaptureBackdropLibrary.Fill] {
        CaptureBackdropLibrary.fills(for: kind)
    }

    /// The fill this value paints, or nil when it paints none.
    public var sample: CaptureBackdropLibrary.Fill? {
        CaptureBackdropLibrary.sample(self)
    }

    /// How the panels name this value in a list: the category and the
    /// sample's position for the library samples, the file's own name for a
    /// wallpaper, and the reference's own word for its `None`. One spelling
    /// for both surfaces, so a stored default and the editor's tool never
    /// call the same sample two different things.
    public var displayName: String {
        switch kind {
        case .none: return "None"
        case .gradient: return "Gradient \(index + 1)"
        case .blurred: return "Blurred \(index + 1)"
        case .plainColour:
            if customColour != nil { return "Colour \(path)" }
            return "Colour \(index + 1)"
        case .wallpaper: return (path as NSString).lastPathComponent
        case .capture: return "This capture"
        }
    }
}

extension CaptureBackdropBackground: Codable {
    /// The stored spelling of the whole value: one token.
    public var token: String {
        switch kind {
        case .none: return "none"
        case .capture: return "capture"
        case .wallpaper: return "wallpaper:\(path)"
        case .plainColour: return customColour != nil ? "colour:\(path)" : "colour:\(index)"
        case .gradient, .blurred: return "\(kind.rawValue):\(index)"
        }
    }

    /// Reads a stored token, degrading to `none` for anything this build does
    /// not know — an unknown category, a missing index, a malformed path — so
    /// an old build reading a new preference never paints a wrong picture.
    public init(token: String) {
        let parts = token.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let head = parts.first.map(String.init) ?? "none"
        let tail = parts.count > 1 ? String(parts[1]) : ""
        switch head {
        case "gradient":
            self.init(kind: .gradient, index: Int(tail) ?? 0)
        case "blurred":
            self.init(kind: .blurred, index: Int(tail) ?? 0)
        case "colour", "plainColour":
            if tail.hasPrefix("#") {
                // background-tool S4: a custom colour. A malformed one paints
                // nothing rather than a colour nobody picked.
                guard let rgb = CaptureBackdropLibrary.RGB(hex: tail) else {
                    self.init()
                    return
                }
                self = .customColour(rgb)
            } else {
                self.init(kind: .plainColour, index: Int(tail) ?? 0)
            }
        case "wallpaper":
            self.init(kind: tail.isEmpty ? .none : .wallpaper, path: tail)
        case "capture":
            self.init(kind: .capture)
        default:
            self.init()
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try? decoder.singleValueContainer()
        self.init(token: (try? container?.decode(String.self)) ?? "none")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(token)
    }
}

/// The samples the backdrop panel draws and the renderer paints (T4/S2).
/// Pure CoreGraphics values with no assets behind them: the repository has
/// no bundled-resource channel, and gradients, colours and a blur of the
/// capture itself need none. Wallpapers are the user's own images, so their
/// "library" is the list of paths the preference carries, not this one.
public enum CaptureBackdropLibrary {
    /// A colour as three components in `0...1`, so a sample is a value a
    /// test can compare and a context can paint without an asset.
    public struct RGB: Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        public static let white = RGB(red: 1, green: 1, blue: 1)

        /// `#RRGGBB`, upper case: each component clamped into `0...1` and
        /// rounded to a byte.
        public var hex: String {
            func byte(_ value: Double) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
            return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
        }

        /// A colour from a `0xRRGGBB` literal — the library's own spelling.
        init(_ value: UInt32) {
            self.init(
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255)
        }

        /// Reads `#RRGGBB` in either case; nil for anything else. The
        /// components come back exactly as the bytes they stored.
        public init?(hex: String) {
            guard hex.hasPrefix("#") else { return nil }
            let digits = hex.dropFirst()
            guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
            self.init(
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255)
        }
        /// A light grey kept for the plain-colour vocabulary. It WAS the
        /// reference's third Blurred sample until R4 replaced that row with
        /// three blurs of the capture.
        public static let lightGrey = RGB(red: 0.93, green: 0.93, blue: 0.93)

        /// Painted in sRGB explicitly, not in the generic space the bare
        /// initialiser picks: inside an sRGB context the two differ by more
        /// than rounding, and a sample must paint the colour it publishes.
        public var cgColor: CGColor { cgColor(alpha: 1) }

        public func cgColor(alpha: Double) -> CGColor {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let colour = CGColor(colorSpace: space, components: [red, green, blue, alpha])
            else {
                return CGColor(red: red, green: green, blue: blue, alpha: alpha)
            }
            return colour
        }
    }

    /// One sample of one category: what to paint, nothing else.
    public struct Fill: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case gradient(top: RGB, bottom: RGB)
            case colour(RGB)
            /// The capture the backdrop is composed around, blurred (R4):
            /// the reference's Blurred row becomes THREE blurs of the
            /// capture's own pixels — soft, medium and strong — carried as
            /// the integer factor the paint reduces the capture by before it
            /// fills it back (the two passes are the box blur, no filter).
            /// Bigger factor, blurrier. Factor 24 is precisely the blur the
            /// row's first stop composed before this change, byte for byte
            /// (pinned in `testTheLegacyBlurredLookStillComposesItsRecordedBytes`).
            case blurredCapture(factor: Int)
            /// A rich gradient (background-tool S5): a diagonal from the
            /// visual top-left `start` to the bottom-right `end`, with soft
            /// colour blobs over it.
            case mesh(start: RGB, end: RGB, blobs: [Blob])
        }

        public var kind: Kind

        public init(_ kind: Kind) {
            self.kind = kind
        }
    }

    /// One soft colour patch of a rich gradient: its centre as a fraction
    /// of the frame from the VISUAL top-left, and its reach as a fraction of
    /// the frame's longer side, fading from the colour to nothing.
    public struct Blob: Equatable, Sendable {
        public var colour: RGB
        public var x: Double
        public var y: Double
        public var radius: Double

        public init(_ colour: RGB, x: Double, y: Double, radius: Double) {
            self.colour = colour
            self.x = x
            self.y = y
            self.radius = radius
        }
    }

    /// The Gradients grid: the twenty two-stop gradients, then the fifteen
    /// rich ones (background-tool S5, the owner's choice: "van al lado"), so
    /// a stored `gradient:N` keeps naming the gradient it always named.
    public static let gradients: [Fill] = classicGradients + meshGradients

    /// The fifteen rich gradients, in the order the owner saw them proposed:
    /// Sunset, Aurora, Ocean, Peach, Lavender, Forest, Candy, Midnight,
    /// Citrus, Mint, Ember, Glacier, Dusk, Lagoon, Graphite.
    public static let meshGradients: [Fill] = [
        mesh(0xFF5F6D, 0xFFC371, [(0xC2185B, 0.15, 0.85, 0.7), (0xFFE29F, 0.9, 0.15, 0.6)]),
        mesh(0x0B1D3A, 0x1A0B3A, [(0x00F5A0, 0.2, 0.25, 0.65), (0x7B2FF7, 0.85, 0.8, 0.7), (0x00D9F5, 0.75, 0.2, 0.45)]),
        mesh(0x0F2027, 0x2C5364, [(0x00C9FF, 0.8, 0.2, 0.7), (0x1E3C72, 0.1, 0.9, 0.6)]),
        mesh(0xFFDEE9, 0xFFC3A0, [(0xB5FFFC, 0.85, 0.85, 0.7), (0xFF9A9E, 0.1, 0.15, 0.55)]),
        mesh(0xE0C3FC, 0x8EC5FC, [(0xF9C5D1, 0.15, 0.8, 0.6), (0xA18CD1, 0.85, 0.2, 0.6)]),
        mesh(0x134E5E, 0x71B280, [(0xF9D423, 0.9, 0.1, 0.55), (0x0B3D2E, 0.1, 0.9, 0.7)]),
        mesh(0xFF9A9E, 0xFAD0C4, [(0xA18CD1, 0.85, 0.85, 0.7), (0xFBC2EB, 0.15, 0.2, 0.6)]),
        mesh(0x141E30, 0x243B55, [(0x8E2DE2, 0.8, 0.75, 0.65), (0x4A00E0, 0.15, 0.2, 0.5)]),
        mesh(0xF7971E, 0xFFD200, [(0xFF5E62, 0.1, 0.85, 0.7), (0xFFF6B7, 0.85, 0.15, 0.5)]),
        mesh(0xD4FC79, 0x96E6A1, [(0x43C6AC, 0.85, 0.85, 0.7), (0xF8FFAE, 0.15, 0.15, 0.5)]),
        mesh(0x200122, 0x6F0000, [(0xFF512F, 0.8, 0.8, 0.7), (0xDD2476, 0.2, 0.25, 0.55)]),
        mesh(0xE6F0FF, 0xC9D6FF, [(0x89F7FE, 0.15, 0.85, 0.6), (0x66A6FF, 0.85, 0.2, 0.6)]),
        mesh(0x2E1437, 0x948E99, [(0xFF7E5F, 0.85, 0.85, 0.65), (0x6A3093, 0.15, 0.2, 0.6)]),
        mesh(0x11998E, 0x38EF7D, [(0x0575E6, 0.85, 0.2, 0.65), (0x00F260, 0.15, 0.85, 0.5)]),
        mesh(0x232526, 0x414345, [(0x5C6B7A, 0.8, 0.2, 0.6), (0x0F1012, 0.15, 0.85, 0.6)]),
    ]

    private static func mesh(
        _ start: UInt32, _ end: UInt32, _ blobs: [(UInt32, Double, Double, Double)]
    ) -> Fill {
        Fill(.mesh(
            start: RGB(start), end: RGB(end),
            blobs: blobs.map { Blob(RGB($0.0), x: $0.1, y: $0.2, radius: $0.3) }))
    }

    /// The reference's Gradients grid as it first shipped: five columns,
    /// four rows of two-stop linear gradients.
    public static let classicGradients: [Fill] = [
        Fill(.gradient(top: RGB(red: 0.16, green: 0.16, blue: 0.20), bottom: RGB(red: 0.05, green: 0.05, blue: 0.08))),
        Fill(.gradient(top: RGB(red: 0.28, green: 0.32, blue: 0.62), bottom: RGB(red: 0.72, green: 0.36, blue: 0.66))),
        Fill(.gradient(top: RGB(red: 0.10, green: 0.42, blue: 0.58), bottom: RGB(red: 0.05, green: 0.12, blue: 0.28))),
        Fill(.gradient(top: RGB(red: 0.10, green: 0.68, blue: 0.60), bottom: RGB(red: 0.05, green: 0.30, blue: 0.42))),
        Fill(.gradient(top: RGB(red: 0.96, green: 0.36, blue: 0.42), bottom: RGB(red: 0.62, green: 0.13, blue: 0.34))),
        Fill(.gradient(top: RGB(red: 0.42, green: 0.30, blue: 0.78), bottom: RGB(red: 0.16, green: 0.10, blue: 0.42))),
        Fill(.gradient(top: RGB(red: 0.92, green: 0.92, blue: 0.95), bottom: RGB(red: 0.70, green: 0.74, blue: 0.86))),
        Fill(.gradient(top: RGB(red: 0.98, green: 0.82, blue: 0.62), bottom: RGB(red: 0.88, green: 0.52, blue: 0.42))),
        Fill(.gradient(top: RGB(red: 0.38, green: 0.62, blue: 0.98), bottom: RGB(red: 0.28, green: 0.20, blue: 0.62))),
        Fill(.gradient(top: RGB(red: 0.14, green: 0.14, blue: 0.24), bottom: RGB(red: 0.36, green: 0.16, blue: 0.40))),
        Fill(.gradient(top: RGB(red: 0.28, green: 0.42, blue: 0.72), bottom: RGB(red: 0.58, green: 0.76, blue: 0.94))),
        Fill(.gradient(top: RGB(red: 0.96, green: 0.58, blue: 0.28), bottom: RGB(red: 0.86, green: 0.22, blue: 0.34))),
        Fill(.gradient(top: RGB(red: 0.10, green: 0.20, blue: 0.32), bottom: RGB(red: 0.35, green: 0.60, blue: 0.70))),
        Fill(.gradient(top: RGB(red: 0.52, green: 0.86, blue: 0.72), bottom: RGB(red: 0.16, green: 0.44, blue: 0.48))),
        Fill(.gradient(top: RGB(red: 0.86, green: 0.30, blue: 0.50), bottom: RGB(red: 0.36, green: 0.08, blue: 0.32))),
        Fill(.gradient(top: RGB(red: 0.98, green: 0.94, blue: 0.86), bottom: RGB(red: 0.92, green: 0.74, blue: 0.62))),
        Fill(.gradient(top: RGB(red: 0.22, green: 0.24, blue: 0.30), bottom: RGB(red: 0.08, green: 0.09, blue: 0.12))),
        Fill(.gradient(top: RGB(red: 0.66, green: 0.42, blue: 0.96), bottom: RGB(red: 0.28, green: 0.72, blue: 0.90))),
        Fill(.gradient(top: RGB(red: 0.98, green: 0.72, blue: 0.78), bottom: RGB(red: 0.62, green: 0.40, blue: 0.86))),
        Fill(.gradient(top: RGB(red: 0.16, green: 0.56, blue: 0.38), bottom: RGB(red: 0.06, green: 0.24, blue: 0.22))),
    ]

    /// The reference's Plain color grid: two rows of ten.
    public static let plainColours: [Fill] = [
        Fill(.colour(RGB(red: 0, green: 0, blue: 0))),
        Fill(.colour(.white)),
        Fill(.colour(RGB(red: 1, green: 0, blue: 0))),
        Fill(.colour(RGB(red: 1, green: 0.55, blue: 0.16))),
        Fill(.colour(RGB(red: 1, green: 0.78, blue: 0.20))),
        Fill(.colour(RGB(red: 1, green: 0.94, blue: 0.24))),
        Fill(.colour(RGB(red: 0.62, green: 0.88, blue: 0.24))),
        Fill(.colour(RGB(red: 0.20, green: 0.72, blue: 0.38))),
        Fill(.colour(RGB(red: 0.10, green: 0.72, blue: 0.66))),
        Fill(.colour(RGB(red: 0.16, green: 0.52, blue: 0.94))),
        Fill(.colour(RGB(red: 0.28, green: 0.32, blue: 0.72))),
        Fill(.colour(RGB(red: 0.60, green: 0.36, blue: 0.94))),
        Fill(.colour(RGB(red: 0.44, green: 0.20, blue: 0.72))),
        Fill(.colour(RGB(red: 0.86, green: 0.24, blue: 0.72))),
        Fill(.colour(RGB(red: 0.96, green: 0.62, blue: 0.72))),
        Fill(.colour(RGB(red: 0.84, green: 0.82, blue: 0.78))),
        Fill(.colour(RGB(red: 0.60, green: 0.60, blue: 0.62))),
        Fill(.colour(RGB(red: 0.88, green: 0.88, blue: 0.90))),
        Fill(.colour(RGB(red: 0.36, green: 0.40, blue: 0.46))),
        Fill(.colour(RGB(red: 0.16, green: 0.17, blue: 0.20))),
    ]

    /// The reference's Blurred row, re-derived (R4, the owner's decision):
    /// the two fixed fills (white, light grey) had "no sense" — they were
    /// not the picture being edited. The row is now three blurs of the
    /// CAPTURE's own pixels: soft, medium and strong, and the medium one is
    /// exactly the blur the old single `blurredCapture` stop composed, byte
    /// for byte, so the look the row already drew stays in it.
    public static let blurred: [Fill] = [
        // Soft: the capture bleeds through with its shapes still readable.
        Fill(.blurredCapture(factor: 12)),
        // Medium: the old first stop's look, pinned byte for byte.
        Fill(.blurredCapture(factor: 24)),
        // Strong: shapes gone, the capture's colour washes only.
        Fill(.blurredCapture(factor: 48)),
    ]

    /// The category's samples in the order its grid draws them.
    public static func fills(for kind: CaptureBackdropBackground.Kind) -> [Fill] {
        switch kind {
        case .gradient: return gradients
        case .plainColour: return plainColours
        case .blurred: return blurred
        case .none, .wallpaper, .capture: return []
        }
    }

    /// The fill a value paints, or nil when the category has no library or
    /// the index is out of range — an index from a newer build paints
    /// nothing rather than a sample nobody chose.
    public static func sample(_ background: CaptureBackdropBackground) -> Fill? {
        if let custom = background.customColour { return Fill(.colour(custom)) }
        let fills = fills(for: background.kind)
        guard fills.indices.contains(background.index) else { return nil }
        return fills[background.index]
    }
}

/// Everything the backdrop tool sets for one capture (T4/S1-S6): the
/// background it paints, the reference's Padding and Inset dials, the
/// Corner radius, and the Shadow dial.
///
/// Every value has an "off" and the off values compose nothing at all, which
/// is what keeps a preference nobody touched writing today's bytes.
public struct CaptureBackdropStyle: Equatable, Sendable {
    public var background: CaptureBackdropBackground
    /// The margin between the capture and the frame's edge, in pixels.
    public var padding: Int
    /// The frame's inner thickness (R21), in pixels: the capture is inset
    /// from the frame's edge by this amount on all four sides, so it is
    /// space around the capture, never a bottom-only margin. The stored
    /// `autoBalance` flag still decodes from saved blobs but is ignored by
    /// the layout under this rule.
    public var inset: Int
    /// Retired (R21): the stored flag keeps decoding from old blobs so
    /// nothing saved breaks, but a symmetric inset leaves nothing to
    /// balance, so the layout ignores it.
    public var autoBalance: Bool
    /// The capture's corner radius, in pixels.
    public var cornerRadius: Int
    /// The reference's Shadow dial, `0...1`. Zero is no shadow and the
    /// canvas reserves no room for one; one is exactly the shadow this
    /// backdrop drew before the dial existed.
    public var shadowStrength: Double

    /// The shadow's direction (B4/R1), a compass bearing for where the
    /// shadow is thrown: 0 throws it up, 90 right, 180 DOWN — the shipped
    /// look — and 270 left. The offset derives from this angle and the
    /// distance.
    public var shadowAngle: Double
    /// How far the shadow reaches out from the capture, in pixels (B4/R1).
    public var shadowDistance: Double
    /// The shadow's blur radius, in pixels (B4/R1) — the fixed shadow
    /// blurred at 12; zero is a hard shadow.
    public var shadowDiffusion: Double

    /// How an image source is blurred behind the capture (background-tool
    /// S2): a style and an amount. A gradient, a plain colour and None
    /// ignore it. It replaced the background-blur switch; a blob that
    /// carries the switch migrates on decode (S3).
    public var blur: CaptureBackdropBlur

    /// The shape the canvas keeps (backdrop-ratio S1/S2): the padding, inset
    /// and shadow grow the frame inside this ratio instead of reshaping it.
    /// Auto is the capture's own shape.
    public var ratio: CaptureBackdropRatio
    /// Where the ratio's slack goes (backdrop-ratio S3); the uniform margin
    /// stays on every side whatever this says.
    public var alignment: CaptureBackdropAlignment

    public init(
        background: CaptureBackdropBackground = .none,
        padding: Int = 0,
        inset: Int = 0,
        autoBalance: Bool = false,
        cornerRadius: Int = 0,
        shadowStrength: Double = 0,
        // A fresh style starts on the soft drop shadow; a blob without the
        // dials decodes to the shipped geometry instead (see the decoder).
        shadowAngle: Double = 180,
        shadowDistance: Double = CaptureBackdrop.defaultShadowDistance,
        shadowDiffusion: Double = CaptureBackdrop.defaultShadowDiffusion,
        // background-tool S2: no blur is the look every style composed
        // before the blur existed.
        blur: CaptureBackdropBlur = .none,
        // backdrop-ratio S2/S3, appended: Auto keeps the capture's own shape
        // and centre splits the slack evenly — the look a style saved before
        // them composes.
        ratio: CaptureBackdropRatio = .auto,
        alignment: CaptureBackdropAlignment = .center
    ) {
        self.background = background
        self.padding = padding
        self.inset = inset
        self.autoBalance = autoBalance
        self.cornerRadius = cornerRadius
        self.shadowStrength = shadowStrength
        self.shadowAngle = shadowAngle
        self.shadowDistance = shadowDistance
        self.shadowDiffusion = shadowDiffusion
        self.blur = blur
        self.ratio = ratio
        self.alignment = alignment
    }

    /// Whether this style composes anything: a background to paint, or any
    /// dial off its rest. The editor's save path asks this to know whether
    /// the JPEG flatten applies. The ratio and alignment are not dials of
    /// their own here (backdrop-ratio S4): a ratio with nothing to paint and
    /// no margin would only pad the capture with transparency nobody asked
    /// for, so on their own they compose nothing.
    public var isActive: Bool {
        // A shadow alone has no room to draw in (it lives inside the frame
        // the padding makes), so on its own it composes nothing.
        !background.isNone || padding > 0 || inset > 0 || cornerRadius > 0
    }

    /// The same style with every dial inside its range, the way the
    /// preference stores it: a silly value degrades to the nearest honest
    /// one and never blanks the canvas or grows it enormous.
    ///
    /// It also reads a retired Blurred sample as the capture and its blur
    /// (background-tool S3), so every path that clamps a style — decode,
    /// compose — paints one model.
    public var clamped: CaptureBackdropStyle {
        let source = CaptureBackdropBlur.migrated(background: background, blur: blur, legacySwitch: false)
        return CaptureBackdropStyle(
            background: source.background,
            padding: CaptureBackdrop.clampedPadding(padding),
            inset: CaptureBackdrop.clampedInset(inset),
            autoBalance: autoBalance,
            cornerRadius: CaptureBackdrop.clampedCornerRadius(cornerRadius),
            shadowStrength: CaptureBackdrop.clampedShadowStrength(shadowStrength),
            shadowAngle: CaptureBackdrop.clampedShadowAngle(shadowAngle),
            shadowDistance: CaptureBackdrop.clampedShadowDistance(shadowDistance),
            shadowDiffusion: CaptureBackdrop.clampedShadowDiffusion(shadowDiffusion),
            blur: source.blur,
            ratio: ratio,
            alignment: alignment
        )
    }
}

extension CaptureBackdropStyle: Codable {
    private enum CodingKeys: String, CodingKey {
        case background, padding, inset, autoBalance, cornerRadius, shadowStrength
        // B4/R1, appended: the shadow's three geometry dials. A blob written
        // before them carries none and decodes the shipped look (below).
        case shadowAngle, shadowDistance, shadowDiffusion
        // background-tool S2, appended: the blur's style and amount. A blob
        // written before it decodes from the retired switch (below).
        case blur
        // backdrop-ratio S4, appended: the canvas' ratio and the capture's
        // alignment in it. A blob written before them decodes Auto + centre.
        case ratio, alignment
    }

    /// Keys this build only reads: the retired background-blur switch.
    private enum LegacyKeys: String, CodingKey {
        case backgroundBlur
    }

    /// Lenient on every field, like the preference that stores styles: a
    /// missing or unreadable dial falls back to its off value instead of
    /// dropping the whole preset.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
        // S3: a blob written before the blur reads its look from the retired
        // switch and the retired Blurred category.
        let source = CaptureBackdropBlur.migrated(
            background: (try? container.decodeIfPresent(CaptureBackdropBackground.self, forKey: .background)) ?? .none,
            blur: (try? container.decodeIfPresent(CaptureBackdropBlur.self, forKey: .blur)) ?? .none,
            legacySwitch: (try? legacy?.decodeIfPresent(Bool.self, forKey: .backgroundBlur)) ?? false)
        let style = CaptureBackdropStyle(
            background: source.background,
            padding: (try? container.decodeIfPresent(Int.self, forKey: .padding)) ?? 0,
            inset: (try? container.decodeIfPresent(Int.self, forKey: .inset)) ?? 0,
            autoBalance: (try? container.decodeIfPresent(Bool.self, forKey: .autoBalance)) ?? false,
            cornerRadius: (try? container.decodeIfPresent(Int.self, forKey: .cornerRadius)) ?? 0,
            shadowStrength: (try? container.decodeIfPresent(Double.self, forKey: .shadowStrength)) ?? 0,
            // The three geometry dials (B4/R1): a blob written before them
            // decodes to the shipped shadow's own numbers — the look every
            // build before composed with — never to a look nobody chose.
            shadowAngle: (try? container.decodeIfPresent(Double.self, forKey: .shadowAngle))
                ?? CaptureBackdrop.shippedShadowAngle,
            shadowDistance: (try? container.decodeIfPresent(Double.self, forKey: .shadowDistance))
                ?? CaptureBackdrop.shippedShadowDistance,
            shadowDiffusion: (try? container.decodeIfPresent(Double.self, forKey: .shadowDiffusion))
                ?? CaptureBackdrop.shippedShadowDiffusion,
            blur: source.blur,
            // A ratio or alignment from a newer build (or none at all) reads
            // as Auto + centre: the capture's own shape, never a crop of it.
            ratio: (try? container.decodeIfPresent(CaptureBackdropRatio.self, forKey: .ratio)) ?? .auto,
            alignment: (try? container.decodeIfPresent(CaptureBackdropAlignment.self, forKey: .alignment))
                ?? .center
        )
        self = style.clamped
    }
}

/// Where the capture sits inside the frame the backdrop composes (T4/S4).
/// One place computes this, so the renderer and the editor's live surface
/// cannot disagree about the margins.
public struct CaptureBackdropLayout: Equatable, Sendable {
    public var canvas: CGSize
    /// The capture's rect in the canvas' own coordinates, origin bottom-left
    /// as CoreGraphics draws.
    public var imageRect: CGRect
    /// The margins on each side, in pixels. They differ once the ratio
    /// leaves slack (backdrop-ratio S3): the alignment hands it to one side
    /// or splits it, and the uniform margin is always the floor of each.
    public var leftMargin: Int
    public var rightMargin: Int
    /// The margin above the capture as a person sees it (the VISUAL top), and
    /// below it — not CoreGraphics' bottom-left order.
    public var topMargin: Int
    public var bottomMargin: Int

    /// The smaller of the two side margins — what a caller means when it asks
    /// for "the side margin" without caring which side holds the slack. Kept
    /// for callers written when both sides were always even.
    public var horizontalMargin: Int { min(leftMargin, rightMargin) }

    /// The smaller of the two vertical margins — what a caller means when it
    /// asks for "the margin" without caring which side is taller.
    public var verticalMargin: Int { min(topMargin, bottomMargin) }
}

/// A saved background combination the panel's `Presets…` row lists (T4/S2):
/// a name a person recognises and the whole style it restores. Applying one
/// writes every dial of the style, which is the point — a preset that moved
/// only some of them would not be the look it was saved from.
public struct CaptureBackdropPreset: Equatable, Sendable, Codable {
    public var name: String
    public var style: CaptureBackdropStyle

    public init(name: String, style: CaptureBackdropStyle) {
        self.name = name
        self.style = style
    }

    /// The name a new preset takes when none is typed (background-tool S8):
    /// its position, so the list never holds two a person cannot tell apart.
    public static func defaultName(existing count: Int) -> String {
        "Preset \(count + 1)"
    }

    /// The typed name, trimmed, or the default when nothing was typed.
    public static func resolvedName(_ typed: String, existing count: Int) -> String {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultName(existing: count) : trimmed
    }

    /// Whether this preset IS the look: every dial equal once both are
    /// clamped. The retired auto-balance flag is ignored — the layout
    /// ignores it, and Settings never writes it back.
    public func matches(_ style: CaptureBackdropStyle) -> Bool {
        var mine = self.style.clamped
        var theirs = style.clamped
        mine.autoBalance = false
        theirs.autoBalance = false
        return mine == theirs
    }
}

extension Array where Element == CaptureBackdropPreset {
    /// The preset the Presets dropdown shows as selected (background-tool
    /// S8): the first whose look is the current one, or nil once a dial has
    /// moved off every preset.
    public func selectedIndex(for style: CaptureBackdropStyle) -> Int? {
        firstIndex { $0.matches(style) }
    }
}

/// Reads a wallpaper off disk as a `CGImage` (T4/S2). StareCore never opens a
/// window and never touches AppKit, so the file is read through ImageIO and
/// anything that is not an image answers nothing — which is the contract the
/// renderer wants: an unreadable wallpaper paints nothing at all.
public enum CaptureBackdropImage {
    public static func load(path: String) -> CGImage? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            CGImageSourceGetCount(source) > 0
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

import Foundation

/// How the backdrop blurs an image source behind the capture
/// (background-tool S2): a style — how the blur looks — and an amount — how
/// much. It applies to the capture itself and to a wallpaper; a gradient, a
/// plain colour and None have nothing a blur changes, so they ignore it.
///
/// It replaces two things that mixed source and effect: the Blurred
/// category (the capture at three fixed blurs) and the background-blur
/// switch (a wallpaper at the strongest one). `migrated` reads both.
public struct CaptureBackdropBlur: Equatable, Hashable, Sendable {
    public enum Style: String, CaseIterable, Sendable, Codable {
        /// The reduce-and-fill-back blur every earlier build drew.
        case box
        /// A gaussian blur: no blocks, softer edges.
        case smooth

        public var title: String {
            switch self {
            case .box: return "Box"
            case .smooth: return "Smooth"
            }
        }
    }

    public enum Amount: String, CaseIterable, Sendable, Codable {
        case none
        case light
        case medium
        case strong

        /// The factor the box blur reduces the image by: the three the
        /// Blurred category drew (12, 24, 48), so a saved look keeps its
        /// bytes. Zero is no blur.
        public var factor: Int {
            switch self {
            case .none: return 0
            case .light: return 12
            case .medium: return 24
            case .strong: return 48
            }
        }

        public var title: String {
            switch self {
            case .none: return "None"
            case .light: return "Light"
            case .medium: return "Medium"
            case .strong: return "Strong"
            }
        }
    }

    public var style: Style
    public var amount: Amount

    public init(style: Style = .box, amount: Amount = .none) {
        self.style = style
        self.amount = amount
    }

    public static let none = CaptureBackdropBlur()

    public var isNone: Bool { amount == .none }

    /// What a look saved before the split meant, as a source and a blur
    /// (S3): the Blurred category's sample N is the capture at the N-th
    /// amount, Box; the old switch over a wallpaper was Box Strong (its
    /// factor 48); the switch over anything else changed nothing, so it
    /// reads as no blur. A Blurred index this build never drew painted
    /// nothing, so it reads as None. Anything else passes through.
    public static func migrated(
        background: CaptureBackdropBackground,
        blur: CaptureBackdropBlur,
        legacySwitch: Bool
    ) -> (background: CaptureBackdropBackground, blur: CaptureBackdropBlur) {
        if background.kind == .blurred {
            let amounts: [Amount] = [.light, .medium, .strong]
            guard amounts.indices.contains(background.index) else { return (.none, blur) }
            let migratedBlur = blur.isNone ? CaptureBackdropBlur(style: .box, amount: amounts[background.index]) : blur
            return (CaptureBackdropBackground(kind: .capture), migratedBlur)
        }
        if legacySwitch, blur.isNone, background.kind == .wallpaper {
            return (background, CaptureBackdropBlur(style: .box, amount: .strong))
        }
        return (background, blur)
    }
}

extension CaptureBackdropBlur: Codable {
    private enum CodingKeys: String, CodingKey {
        case style, amount
    }

    /// Field by field: a style or an amount from a newer build reads as Box
    /// or None on its own, never dropping the other one.
    public init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        self.init(
            style: (try? container?.decodeIfPresent(Style.self, forKey: .style)) ?? .box,
            amount: (try? container?.decodeIfPresent(Amount.self, forKey: .amount)) ?? .none
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(style, forKey: .style)
        try container.encode(amount, forKey: .amount)
    }
}

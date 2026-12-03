import CoreGraphics
import Foundation

/// Which bottom corner the capture card's stack hangs from (S1):
/// bottom-right by default, as every build before this feature drew, or
/// bottom-left. Raw values are what the versioned preferences blob
/// persists; an unknown raw value decodes back to `.bottomRight` (see
/// `CardPreference.init(from:)`).
public enum CardCorner: String, CaseIterable, Sendable {
    /// Today's corner: the stack grows from the frame's right edge.
    case bottomRight = "bottom-right"
    /// The other edge: the stack grows from the frame's left edge.
    case bottomLeft = "bottom-left"

    /// English label shown in Settings.
    public var title: String {
        switch self {
        case .bottomRight: "Bottom right"
        case .bottomLeft: "Bottom left"
        }
    }
}

/// Where the capture card's stack first appears (S2). Settings offers the
/// Mac's own main display (the default), the display being captured — what
/// every build before this feature did silently — or a specific attached
/// display. A specific display is stored BY ITS UUID, never by name or
/// index, so the choice survives reconnection, rearrangement and a rename;
/// the `localizedName` is only what the list shows.
public enum CardDisplay: Equatable, Sendable {
    /// The Mac's own main display: the first attached screen, the one with
    /// the menu bar. Deliberately NOT `NSScreen.main`, which follows the key
    /// window and can flip between displays.
    case main
    /// The display the capture came from — not today's behaviour: a fresh card is created at the origin, so its `screen` is already the main display and today's stack lands there (measured 2026-12-04). This choice is new, kept available.
    case captured
    /// One attached display, named by its UUID string
    /// (`CGDisplayCreateUUIDFromDisplayID`).
    case chosen(uuid: String)

    /// The choice a document without one, or with one this build cannot
    /// honour, decodes to: the main display (S2's default).
    static let storedFallback = CardDisplay.main

    /// The plain `kind` token the blob stores, with the UUID beside it for
    /// `.chosen`.
    var encodedKind: String {
        switch self {
        case .main: "main"
        case .captured: "captured"
        case .chosen: "chosen"
        }
    }

    var encodedUUID: String? {
        guard case .chosen(let uuid) = self else { return nil }
        return uuid
    }

    /// Rebuilds one display choice from the stored kind and optional UUID:
    /// nil when the value is not one this build can honour — an unknown
    /// kind, or a `.chosen` with no UUID beside it, both fall back at the
    /// decoder instead of failing the document.
    static func from(
        kind: String,
        uuid: String?
    ) -> CardDisplay? {
        switch (kind, uuid ?? "") {
        case ("main", _): .main
        case ("captured", _): .captured
        case ("chosen", let uuid) where !uuid.isEmpty: .chosen(uuid: uuid)
        default: nil
        }
    }
}

extension CardDisplay: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, uuid
    }

    /// Lenient decoding: an unknown `kind`, a missing field or a `chosen`
    /// without its UUID decodes to `.main` — never fails the blob.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = (try? container.decode(String.self, forKey: .kind)) ?? ""
        let uuid = try? container.decode(String.self, forKey: .uuid)
        self = Self.from(kind: kind, uuid: uuid) ?? .storedFallback
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(encodedKind, forKey: .kind)
        if let uuid = encodedUUID {
            try container.encode(uuid, forKey: .uuid)
        }
    }
}

/// The optional follow behaviour (S4, S5): by default the stack never
/// follows anything; `.focus` moves it to the display of the app the owner
/// moves to, and `.pointer` to the display the pointer is over — two
/// different answers, both selected in Settings. Raw values are what the
/// blob persists; an unknown raw value decodes back to `.none`.
public enum CardFollow: String, CaseIterable, Sendable {
    case none
    case focus
    case pointer

    /// English label shown in Settings.
    public var title: String {
        switch self {
        case .none: "Don't follow"
        case .focus: "Focused app"
        case .pointer: "Display under pointer"
        }
    }
}

/// One attached display the Settings list can show: the UUID the blob
/// stores (`CGDisplayCreateUUIDFromDisplayID`) and the name it shows
/// (`localizedName`). Pure data, so the row's fallback rule is testable
/// without a screen.
public struct CardDisplayOption: Equatable, Sendable {
    /// The display's UUID string as the preference stores it.
    public let uuid: String
    /// The display's `localizedName`, what the row shows.
    public let name: String

    public init(uuid: String, name: String) {
        self.uuid = uuid
        self.name = name
    }
}

/// What the Settings display row presents for one stored choice against the
/// attached display list (S2/S3): the named display while it holds, or the
/// fallback state when the chosen display is not attached — shown as a
/// fallback, never pretended to still hold.
public enum CardDisplayRowState: Equatable, Sendable {
    /// The main display is chosen.
    case main
    /// The display being captured is chosen.
    case captured
    /// A chosen attached display, shown by its name.
    case attached(name: String)
    /// A chosen display that is not attached (S3): the row says the stack
    /// falls back to the Mac's own main display until it reconnects.
    case missing(fallbackName: String)
}

/// The capture card's persisted placement: which corner the stack hangs
/// from, which display it first appears on, and what (if anything) it
/// follows. One value edited from the Capture pane's Settings rows; `.standard`
/// reproduces today's look byte for byte on every machine with the main
/// display as the stack's home.
public struct CardPreference: Codable, Equatable, Sendable {
    /// The corner the stack hangs from (S1). Default `.bottomRight`, today.
    public var corner: CardCorner

    /// The display the stack first appears on (S2). Default `.main`.
    public var display: CardDisplay

    /// The optional follow behaviour (S4/S5). Default `.none`.
    public var follow: CardFollow

    /// The placement a fresh install gets: today's corner, today's main
    /// display, nothing followed.
    public static let standard = CardPreference()

    /// Creates the placement; every unset parameter takes its shipped
    /// default.
    public init(
        corner: CardCorner = .bottomRight,
        display: CardDisplay = .main,
        follow: CardFollow = .none
    ) {
        self.corner = corner
        self.display = display
        self.follow = follow
    }

    private enum CodingKeys: String, CodingKey {
        case corner, display, follow
    }

    /// Lenient decoding, like the rest of the blob: an unknown corner or
    /// follow raw value, or an unfriendly display choice, falls back to its
    /// shipped default instead of failing the whole document — and a field
    /// unknown to an older build is simply absent, which decodes the same.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawCorner = try? container.decode(String.self, forKey: .corner)
        self.corner = rawCorner.flatMap(CardCorner.init(rawValue:)) ?? CardPreference.standard.corner
        self.display = (try? container.decode(CardDisplay.self, forKey: .display)) ?? .storedFallback
        let rawFollow = try? container.decode(String.self, forKey: .follow)
        self.follow = rawFollow.flatMap(CardFollow.init(rawValue:)) ?? CardPreference.standard.follow
    }

    /// Encodes every field: the enums by their raw values (the enums are
    /// plain data, not `Codable` themselves) and the display through its own
    /// tolerant document.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(corner.rawValue, forKey: .corner)
        try container.encode(display, forKey: .display)
        try container.encode(follow.rawValue, forKey: .follow)
    }

    /// The Settings display row's state for this choice against the attached
    /// display list (S3).
    public func displayRowState(in options: [CardDisplayOption]) -> CardDisplayRowState {
        display.rowState(in: options)
    }
}

public extension CardDisplay {
    /// What the Settings display row presents for this choice against the
    /// attached display list (S3): a pure rule, pinned without a window.
    func rowState(in options: [CardDisplayOption]) -> CardDisplayRowState {
        switch self {
        case .main: return .main
        case .captured: return .captured
        case .chosen(let uuid):
            if let name = options.first(where: { $0.uuid == uuid })?.name {
                return .attached(name: name)
            }
            // S3: the display left — the fallback is the Mac's own main
            // display, whose name the row names when it knows it.
            return .missing(fallbackName: options.first?.name ?? "")
        }
    }
}

/// Where the cards stand on a display: the pure part of the controller, so
/// the stacking rule is pinned without a window. The corner is a parameter
/// (S1): whichever bottom edge the stack hangs from, the only difference is
/// the x — the heights are one rule.
public enum CaptureCardLayout {
    /// Gap the stack keeps from the visible frame's corner.
    public static let margin: CGFloat = 20
    /// Gap between stacked cards.
    public static let gap: CGFloat = 10

    /// The origin for a card of `cardSize` in the chosen bottom corner of
    /// `visibleFrame`, above `stackedHeight` points of cards already stacked
    /// there. The stack is packed: cards kept open keep their slot in it (they only
    /// stop counting for the cap and never dismiss themselves), so a card that
    /// outlives the ones under it drops into the free slot instead of hanging
    /// where the stack had grown to (S1, owner's second pass).
    public static func nextOrigin(
        visibleFrame: CGRect,
        cardSize: CGSize,
        stackedHeight: CGFloat,
        corner: CardCorner
    ) -> CGPoint {
        let x: CGFloat
        switch corner {
        case .bottomRight: x = visibleFrame.maxX - cardSize.width - margin
        case .bottomLeft: x = visibleFrame.minX + margin
        }
        return CGPoint(x: x.rounded(), y: (visibleFrame.minY + margin + stackedHeight).rounded())
    }

    /// The origins of a whole column of cards in one display corner, oldest
    /// first — the first card at the corner's margin and every next one
    /// `gap` above it. The one rule `repack` lays a stack down with, kept
    /// here so the stacking order from either edge is pinned without a
    /// window.
    public static func origins(
        sizes: [CGSize],
        visibleFrame: CGRect,
        corner: CardCorner
    ) -> [CGPoint] {
        var origins: [CGPoint] = []
        var stackedHeight: CGFloat = 0
        for size in sizes {
            origins.append(nextOrigin(visibleFrame: visibleFrame, cardSize: size, stackedHeight: stackedHeight, corner: corner))
            stackedHeight += size.height + gap
        }
        return origins
    }
}

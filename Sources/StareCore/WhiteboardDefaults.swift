import Foundation

/// The background a new whiteboard board starts with (T13/S8): white, black,
/// or System, which resolves from the app's appearance when a board opens —
/// white on light mode, black on dark mode. White and black reproduce today's
/// choices exactly; `BoardBackground` (the per-page colour, flipped with ⌘B)
/// stays white/black only, untouched.
///
/// Persistence note: older blobs stored `"white"|"black"` under the same
/// `background` key, so a previous choice decodes straight into this enum —
/// a stored black board never resets to white.
public enum WhiteboardBackgroundChoice: String, CaseIterable, Equatable, Sendable {
    case white
    case black
    /// Resolves from the app's appearance at board-open time.
    case system

    /// The picker's label.
    public var title: String {
        switch self {
        case .white: "White"
        case .black: "Black"
        case .system: "System"
        }
    }

    /// One line under the picker; the System entry states what it resolves
    /// to, so the choice is not a mystery in either theme.
    public var detail: String {
        switch self {
        case .white: "Every page starts white."
        case .black: "Every page starts black."
        case .system: "White in light mode, black in dark mode \u{2014} set when the board opens."
        }
    }
}

/// Persisted whiteboard defaults (T3/S6, T13/S8, whiteboard-2/S2-S3): what a
/// fresh whiteboard opens with — page background, page count, which displays
/// it covers, whether its border is drawn and whether its dot grid is.
///
/// `pagesOnOpen` is clamped to 1...10 on every path (init, assignment and
/// decoding), so a malformed blob or UI value can never yield zero pages or a
/// runaway count. Decoding is lenient: an unknown background falls back to
/// white instead of failing the whole document, and blobs written before the
/// System choice existed decode from the same `background` key unchanged.
public struct WhiteboardDefaults: Codable, Equatable, Sendable {
    /// Valid range for the number of pages a whiteboard opens with.
    public static let pageRange: ClosedRange<Int> = 1...10

    /// Background choice the board's first page gets; white and black are
    /// today's behaviour, `system` resolves from the app's appearance when a
    /// board opens.
    public var background: WhiteboardBackgroundChoice

    /// How many pages a whiteboard opens with, always clamped to `pageRange`.
    public var pagesOnOpen: Int {
        didSet { pagesOnOpen = Self.clamped(pagesOnOpen) }
    }

    /// Which displays the board covers — RETIRED from board placement by the
    /// single-board rule (board-single-display/S4): the board is always one
    /// canvas, on the display it was called from. The field stays encoded and
    /// decoded exactly as before so old preference documents keep loading;
    /// nothing reads it to place the board any more.
    public var scope: OverlayScope

    /// Whether the board draws its border frame (whiteboard-2/S2), decided
    /// independently of the drawing overlay's armed frame (`showArmedFrame`).
    public var showsBorder: Bool

    /// Whether the board draws its dot grid. On by default — today's board —
    /// and off leaves the page one plain colour.
    public var showsDotGrid: Bool

    /// The whiteboard defaults a fresh install gets, matching today's board.
    public static let standard = WhiteboardDefaults()

    /// Creates defaults, clamping `pagesOnOpen` into `pageRange`.
    public init(
        background: WhiteboardBackgroundChoice = .white,
        pagesOnOpen: Int = 1,
        scope: OverlayScope = .all,
        showsBorder: Bool = true,
        showsDotGrid: Bool = true
    ) {
        self.background = background
        self.pagesOnOpen = Self.clamped(pagesOnOpen)
        self.scope = scope
        self.showsBorder = showsBorder
        self.showsDotGrid = showsDotGrid
    }

    /// Resolves the stored choice into a board page colour: `system` becomes
    /// black when the app is in dark appearance and white otherwise, while
    /// white and black resolve to themselves. The call site reads the
    /// appearance at board-open time, so a theme change later never repaints
    /// an already open board.
    public func resolvedBackground(isDarkAppearance: Bool) -> BoardBackground {
        switch background {
        case .system: isDarkAppearance ? .black : .white
        case .white: .white
        case .black: .black
        }
    }

    /// Returns a copy with the given page count, clamped into `pageRange`,
    /// leaving the receiver untouched.
    public func assigning(pagesOnOpen newCount: Int) -> WhiteboardDefaults {
        var copy = self
        copy.pagesOnOpen = newCount
        return copy
    }

    private enum CodingKeys: String, CodingKey {
        case background, pagesOnOpen, scope, showsBorder, showsDotGrid
    }

    /// Lenient decoding: a missing or unknown background falls back to white,
    /// a missing or out-of-range page count takes the default of 1 or clamps
    /// into range, a missing or unknown scope still decodes into the retired
    /// field (board-single-display/S4 — old documents must keep loading),
    /// and a missing border flag falls back to shown. The dot grid is newer
    /// than the rest, so its missing flag falls back to dots — the page a
    /// board has always had. The same raw string also carries the pre-System
    /// shapes (`"white"`, `"black"`), so old blobs migrate without a reset.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawBackground = try? container.decode(String.self, forKey: .background)
        self.background = rawBackground.flatMap(WhiteboardBackgroundChoice.init(rawValue:)) ?? .white
        let decodedCount = (try? container.decodeIfPresent(Int.self, forKey: .pagesOnOpen)) ?? 1
        self.pagesOnOpen = Self.clamped(decodedCount)
        let rawScope = try? container.decode(String.self, forKey: .scope)
        self.scope = rawScope.flatMap(OverlayScope.init(rawValue:)) ?? .all
        self.showsBorder = (try? container.decodeIfPresent(Bool.self, forKey: .showsBorder)) ?? true
        self.showsDotGrid = (try? container.decodeIfPresent(Bool.self, forKey: .showsDotGrid)) ?? true
    }

    /// Encodes the background as its raw string (`"white"`, `"black"` or
    /// `"system"` — the same key and shape older writers used, so the
    /// document stays understandable to future readers) and the retired
    /// scope the same way, matching the overlay's persisted strings, so a
    /// document written by this build still loads in an older one.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(background.rawValue, forKey: .background)
        try container.encode(pagesOnOpen, forKey: .pagesOnOpen)
        try container.encode(scope.rawValue, forKey: .scope)
        try container.encode(showsBorder, forKey: .showsBorder)
        try container.encode(showsDotGrid, forKey: .showsDotGrid)
    }

    private static func clamped(_ count: Int) -> Int {
        min(max(count, pageRange.lowerBound), pageRange.upperBound)
    }
}

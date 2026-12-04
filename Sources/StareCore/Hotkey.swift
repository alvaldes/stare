import Foundation

/// Modifier flags of a global hotkey. The raw values are plain single bits
/// chosen for stable persistence; the Carbon `EventModifiers` flag values are
/// derived in `carbonFlags`, so this file needs no Carbon import.
public struct HotkeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let command = HotkeyModifiers(rawValue: 1 << 0)
    public static let option = HotkeyModifiers(rawValue: 1 << 1)
    public static let control = HotkeyModifiers(rawValue: 1 << 2)
    public static let shift = HotkeyModifiers(rawValue: 1 << 3)

    /// Carbon event-flag mask for `RegisterEventHotKey`, built from the plain
    /// `EventModifiers` constants this file cannot import: `cmdKey` 256,
    /// `shiftKey` 512, `optionKey` 2048, `controlKey` 4096.
    ///
    /// The values are checked against Carbon itself by
    /// `testCarbonFlagsMatchTheCarbonConstants` — an earlier version of this
    /// mapping sent 4096 for command (which is `controlKey`) and 16384 for
    /// control (which is `rightOptionKey`), so `⌘⇧1` registered as `⌃⇧1` and
    /// every Command shortcut the app showed did nothing when pressed.
    public var carbonFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.command) { flags |= 256 } // cmdKey
        if contains(.option) { flags |= 2048 } // optionKey
        if contains(.control) { flags |= 4096 } // controlKey
        if contains(.shift) { flags |= 512 } // shiftKey
        return flags
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UInt.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A physical key on the ANSI layout. The key codes are fixed platform data
/// (the `kVK_ANSI_*` constants from `Events.h`) and never change across macOS
/// releases, so they are written as literals here instead of imported.
public enum VirtualKey: String, Codable, CaseIterable, Sendable {
    case a, b, c, d, e, f, g, h, i, j, k, l, m
    case n, o, p, q, r, s, t, u, v, w, x, y, z
    case zero = "0"
    case one = "1"
    case two = "2"
    case three = "3"
    case four = "4"
    case five = "5"
    case six = "6"
    case seven = "7"
    case eight = "8"
    case nine = "9"

    /// macOS virtual key code for the ANSI layout (`kVK_ANSI_*`), fixed
    /// platform data: a = 0, s = 1, d = 2, …, m = 46; the digits are not
    /// sequential (1 = 18 … 9 = 25, 0 = 29).
    public var keyCode: UInt32 {
        switch self {
        case .a: 0 // kVK_ANSI_A
        case .s: 1 // kVK_ANSI_S
        case .d: 2 // kVK_ANSI_D
        case .f: 3 // kVK_ANSI_F
        case .h: 4 // kVK_ANSI_H
        case .g: 5 // kVK_ANSI_G
        case .z: 6 // kVK_ANSI_Z
        case .x: 7 // kVK_ANSI_X
        case .c: 8 // kVK_ANSI_C
        case .v: 9 // kVK_ANSI_V
        case .b: 11 // kVK_ANSI_B
        case .q: 12 // kVK_ANSI_Q
        case .w: 13 // kVK_ANSI_W
        case .e: 14 // kVK_ANSI_E
        case .r: 15 // kVK_ANSI_R
        case .y: 16 // kVK_ANSI_Y
        case .t: 17 // kVK_ANSI_T
        case .one: 18 // kVK_ANSI_1
        case .two: 19 // kVK_ANSI_2
        case .three: 20 // kVK_ANSI_3
        case .four: 21 // kVK_ANSI_4
        case .six: 22 // kVK_ANSI_6
        case .five: 23 // kVK_ANSI_5
        case .nine: 25 // kVK_ANSI_9
        case .seven: 26 // kVK_ANSI_7
        case .eight: 28 // kVK_ANSI_8
        case .zero: 29 // kVK_ANSI_0
        case .o: 31 // kVK_ANSI_O
        case .u: 32 // kVK_ANSI_U
        case .i: 34 // kVK_ANSI_I
        case .p: 35 // kVK_ANSI_P
        case .l: 37 // kVK_ANSI_L
        case .j: 38 // kVK_ANSI_J
        case .k: 40 // kVK_ANSI_K
        case .n: 45 // kVK_ANSI_N
        case .m: 46 // kVK_ANSI_M
        }
    }

    /// The character the key produces on the ANSI layout: a lowercase letter
    /// or a digit. Callers that display the key uppercase it themselves.
    public var character: Character {
        Character(rawValue)
    }

    /// Matches a typed character to its key, case-insensitively, or nil for
    /// characters no covered key produces.
    public init?(character: Character) {
        let lower = Character(character.lowercased())
        self.init(rawValue: String(lower))
    }
}

/// One global hotkey: a physical key plus the modifiers that must be held.
/// The invariant it holds: `isValid` is true only with at least one modifier,
/// because Carbon refuses to register a modifier-less hotkey.
public struct HotkeyBinding: Codable, Hashable, Sendable {
    public var key: VirtualKey
    public var modifiers: HotkeyModifiers

    public init(key: VirtualKey, modifiers: HotkeyModifiers) {
        self.key = key
        self.modifiers = modifiers
    }

    /// A binding is usable only with at least one modifier: Carbon refuses a
    /// modifier-less hotkey registration.
    public var isValid: Bool {
        !modifiers.isEmpty
    }
}

/// A global key combination macOS itself answers to, before any app sees the
/// keystroke: the Screenshots pane of Keyboard Shortcuts. The app never
/// refuses such a binding — the decision belongs to the owner, not to macOS
/// (v0.8 R8) — it tells which macOS entry holds the same combination, named
/// exactly as macOS names it, and where that pane lives. These are also the
/// combinations whose press a focused recorder cannot hear at all, which is
/// why a binding of theirs reaches the app only through a temporary
/// registration while it is being recorded (see `ReservedShortcutProbe` in
/// the Stare layer).
public struct ReservedMacOSShortcut: Hashable, Sendable {
    /// The combination macOS answers.
    public let binding: HotkeyBinding
    /// The entry macOS shows for it, verbatim.
    public let menuEntry: String

    /// The combinations the Screenshots pane answers out of the box, with
    /// the entry names verbatim from macOS's own Keyboard Shortcuts table
    /// (`DefaultShortcutsTable` of the Keyboard settings extension, this
    /// OS build). ⇧⌘5 keeps its single entry: the menu it opens owns and
    /// renames the recording shortcuts beside it.
    public static let screenshotsPane: [ReservedMacOSShortcut] = [
        ReservedMacOSShortcut(
            binding: HotkeyBinding(key: .three, modifiers: [.command, .shift]),
            menuEntry: "Save picture of screen as a file"
        ),
        ReservedMacOSShortcut(
            binding: HotkeyBinding(key: .three, modifiers: [.control, .command, .shift]),
            menuEntry: "Copy picture of screen to the clipboard"
        ),
        ReservedMacOSShortcut(
            binding: HotkeyBinding(key: .four, modifiers: [.command, .shift]),
            menuEntry: "Save picture of selected area as a file"
        ),
        ReservedMacOSShortcut(
            binding: HotkeyBinding(key: .four, modifiers: [.control, .command, .shift]),
            menuEntry: "Copy picture of selected area to the clipboard"
        ),
        ReservedMacOSShortcut(
            binding: HotkeyBinding(key: .five, modifiers: [.command, .shift]),
            menuEntry: "Screenshot and recording options"
        ),
    ]

    /// Where the entries live, as a person reads it and clicks it.
    public static let settingsPath = "System Settings → Keyboard → Keyboard Shortcuts → Screenshots"

    /// The macOS entry holding `binding`, if macOS owns that combination.
    public static func owner(for binding: HotkeyBinding) -> ReservedMacOSShortcut? {
        screenshotsPane.first { $0.binding == binding }
    }
}

/// A global hotkey the app registers. The defaults reproduce today's
/// bindings exactly (S7): ⌥⇧A draw, ⌥⇧M pointer, ⌥⇧P pin, ⌥⇧W whiteboard —
/// plus ⌥⇧I for the capture history (T2a/S2), ⌘⇧1 / ⌘⇧2 / ⌘⇧4 for the
/// three capture hotkeys (T2/capture-hotkeys S1, S4; L14 asked for command
/// instead of control, and keeps off ⌘⇧3 because macOS's own full-screen
/// shortcut owns it), and ⌘⇧0 for Recognise Text (S7), which moves from its
/// own out-of-map registration into the rebindable map here.
public enum HotkeyAction: String, Codable, CaseIterable, Sendable {
    case drawOverlay
    case pointerHighlight
    case pin
    case whiteboard
    case captureHistory
    /// The three capture hotkeys (T2/capture-hotkeys S1, S4): full display,
    /// one app, and an area, reached without entering any drawing mode.
    case captureFullDisplay
    case captureApp
    case captureArea
    /// The OCR/QR gesture (S7): its own action in the map at last, so it
    /// records and restores like every other shortcut through the one
    /// manager.
    case recognizeText

    /// Human-readable name shown in Settings.
    public var title: String {
        switch self {
        case .drawOverlay: "Draw Over Screen"
        case .pointerHighlight: "Pointer Highlight"
        case .pin: "Pin"
        case .whiteboard: "Whiteboard"
        case .captureHistory: "Capture History"
        case .captureFullDisplay: "Capture Display"
        case .captureApp: "Capture App"
        case .captureArea: "Capture Area"
        case .recognizeText: "Recognise Text"
        }
    }

    /// The binding the app ships with, identical to today's hard-coded
    /// ⌥⇧A / ⌥⇧M / ⌥⇧P / ⌥⇧W, plus ⌥⇧I for the capture history (T2a/S2).
    /// Recognise Text's default is the shipped constant itself (S7), so the
    /// map and anything that reads the constant name the same combination.
    public var defaultBinding: HotkeyBinding {
        switch self {
        case .drawOverlay: HotkeyBinding(key: .a, modifiers: [.option, .shift])
        case .pointerHighlight: HotkeyBinding(key: .m, modifiers: [.option, .shift])
        case .pin: HotkeyBinding(key: .p, modifiers: [.option, .shift])
        case .whiteboard: HotkeyBinding(key: .w, modifiers: [.option, .shift])
        case .captureHistory: HotkeyBinding(key: .i, modifiers: [.option, .shift])
        // L14: the digits the owner asked for with ⌘⇧, skipping ⌘⇧3, which
        // macOS's own full-screen screenshot shortcut owns. ⌘⇧4 is macOS's
        // area shortcut, so it is the one that may be refused at registration;
        // a refusal keeps the previous binding live and reports itself in
        // Settings, and every one of these stays rebindable.
        case .captureFullDisplay: HotkeyBinding(key: .one, modifiers: [.command, .shift])
        case .captureApp: HotkeyBinding(key: .two, modifiers: [.command, .shift])
        case .captureArea: HotkeyBinding(key: .four, modifiers: [.command, .shift])
        case .recognizeText: TextRecognitionHotkeyDefaults.binding
        }
    }
}

/// Error of a refused hotkey assignment.
public enum HotkeyAssignmentError: Error, Equatable, Sendable {
    /// The binding carries no modifier, which Carbon cannot register.
    case invalidBinding
    /// The binding is already used by the carried action.
    case conflict(HotkeyAction)
}

/// The persisted map of every `HotkeyAction` to its binding. The invariant it
/// holds: the map is complete and conflict-free — every action has a binding,
/// no two actions share one — after decoding as well as after assignment.
public struct HotkeyBindings: Codable, Equatable, Sendable {
    private var bindings: [HotkeyAction: HotkeyBinding]
    /// The shipped-defaults version this map has been reconciled with. It is
    /// persisted with the map so a migration runs once: an install that stored
    /// a replaced default is moved to the new one, and a later deliberate
    /// rebind to that same combination is never stomped.
    private var defaultsVersion: Int

    public init() {
        self = .standard
    }

    private init(bindings: [HotkeyAction: HotkeyBinding]) {
        self.bindings = bindings
        self.defaultsVersion = HotkeyBindings.currentDefaultsVersion
    }

    /// The version of `HotkeyAction.defaultBinding` this build ships. Bump it
    /// and append the replaced binding to `supersededDefaults` whenever a
    /// shipped default changes, or installs that saved the old one keep it.
    static let currentDefaultsVersion = 2

    /// Shipped defaults that no longer ship, per action: entry `i` was the
    /// default of shipped-defaults version `i + 1`. A stored binding equal to
    /// one of them is a saved copy of a default this build replaced, never a
    /// choice about a combination nobody ships, so decoding follows the
    /// current default instead of preserving it.
    static let supersededDefaults: [HotkeyAction: [HotkeyBinding]] = [
        .captureFullDisplay: [HotkeyBinding(key: .one, modifiers: [.control, .shift])],
        .captureApp: [HotkeyBinding(key: .two, modifiers: [.control, .shift])],
        .captureArea: [HotkeyBinding(key: .three, modifiers: [.control, .shift])],
    ]

    /// Every action bound to its `defaultBinding`, reproducing today's
    /// ⌥⇧A / ⌥⇧M / ⌥⇧P / ⌥⇧W.
    public static let standard = HotkeyBindings(bindings: Dictionary(
        uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, $0.defaultBinding) }
    ))

    /// The binding of `action`; always present.
    public subscript(action: HotkeyAction) -> HotkeyBinding {
        bindings[action, default: action.defaultBinding]
    }

    /// The action already holding `binding`, if any.
    public func conflictingAction(for binding: HotkeyBinding) -> HotkeyAction? {
        HotkeyAction.allCases.first { bindings[$0, default: $0.defaultBinding] == binding }
    }

    /// Sets `binding` for `action`, or refuses it and leaves the previous
    /// value in place when the binding is modifier-less or already used by
    /// another action.
    @discardableResult
    public mutating func assigning(_ binding: HotkeyBinding, to action: HotkeyAction) -> Result<Void, HotkeyAssignmentError> {
        guard binding.isValid else { return .failure(.invalidBinding) }
        if let other = conflictingAction(for: binding), other != action {
            return .failure(.conflict(other))
        }
        bindings[action] = binding
        return .success(())
    }

    private enum ActionKey: String, CodingKey {
        case drawOverlay, pointerHighlight, pin, whiteboard, captureHistory
        case captureFullDisplay, captureApp, captureArea, recognizeText
    }

    private enum VersionKey: String, CodingKey {
        case defaultsVersion
    }

    /// Encodes each action's binding at the top level, the shape
    /// `init(from:)` reads, plus the shipped-defaults version the map was
    /// reconciled with.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: ActionKey.self)
        for action in HotkeyAction.allCases {
            guard let key = ActionKey(rawValue: action.rawValue) else { continue }
            try container.encode(self[action], forKey: key)
        }
        var version = encoder.container(keyedBy: VersionKey.self)
        try version.encode(defaultsVersion, forKey: .defaultsVersion)
    }

    /// Lenient decoding: a missing or corrupt entry, or one carrying an
    /// invalid binding, falls back to the action's default; a duplicate entry
    /// whose binding is already taken yields to the action holding it and
    /// falls back to its own default; an entry still carrying a replaced
    /// shipped default follows the current one. A map written before this
    /// version existed carries no version key and counts as version 1. The
    /// result is always complete, conflict-free, and reconciled with the
    /// defaults this build ships.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: ActionKey.self)
        let storedVersion = Self.storedDefaultsVersion(from: decoder)
        let migrating = storedVersion < Self.currentDefaultsVersion
        var loaded: [HotkeyAction: HotkeyBinding] = [:]
        for action in HotkeyAction.allCases {
            guard let key = ActionKey(rawValue: action.rawValue),
                  let binding = try? container.decode(HotkeyBinding.self, forKey: key),
                  binding.isValid
            else { continue }
            if migrating, Self.supersededDefaults[action]?.contains(binding) == true { continue }
            loaded[action] = binding
        }
        self = HotkeyBindings(resolving: loaded)
    }

    /// The shipped-defaults version a document was written with; a document
    /// that predates the key carries version 1.
    private static func storedDefaultsVersion(from decoder: Decoder) -> Int {
        guard let version = try? decoder.container(keyedBy: VersionKey.self),
              let stored = try? version.decode(Int.self, forKey: .defaultsVersion)
        else { return 1 }
        return stored
    }

    /// Restores completeness and conflict-freedom from leniently loaded
    /// entries: defaults first (they are pairwise distinct), then each loaded
    /// binding that is valid, not another action's default, and not already
    /// taken — a conflicting loaded entry keeps the default instead.
    private init(resolving loaded: [HotkeyAction: HotkeyBinding]) {
        var resolved: [HotkeyAction: HotkeyBinding] = [:]
        var taken = Set<HotkeyBinding>()
        for action in HotkeyAction.allCases {
            resolved[action] = action.defaultBinding
            taken.insert(action.defaultBinding)
        }
        for action in HotkeyAction.allCases {
            guard let binding = loaded[action], binding != action.defaultBinding, !taken.contains(binding) else {
                continue
            }
            resolved[action] = binding
            taken.insert(binding)
        }
        bindings = resolved
        defaultsVersion = HotkeyBindings.currentDefaultsVersion
    }
}

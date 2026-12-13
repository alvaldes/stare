import Foundation

/// Single persisted owner of app-wide preferences. Everything is stored as one
/// versioned JSON blob, so new fields join the same document instead of
/// gaining their own UserDefaults keys. Loading falls back to `standard` plus
/// legacy migration and never traps; saving writes only the versioned blob and
/// never touches legacy keys.
public struct AppPreferences: Codable, Equatable, Sendable {
    /// Versioned storage key holding the JSON blob.
    public static let storageKey = "preferences.v1"

    /// Style of the pointer highlight (⌥⇧M).
    public var pointer: PointerStyle

    /// The armed frame, the ONE display the overlay draws on (T6/S8), the
    /// retired scope and palette-placement choices kept decodable, and the
    /// laser lifetime (T6 slice 1/S4). These used to be lone UserDefaults
    /// keys; they now ride in the same versioned blob as everything else.
    public var general: GeneralPreferences

    /// Per-tool keyboard shortcuts; the router reads this map.
    public var toolShortcuts: ToolShortcutMap

    /// The four global hotkeys (⌥⇧A/M/P/W) as data.
    public var hotkeys: HotkeyBindings

    /// The capture editor's Save key (toolbar-style-strip S4): ⌘S by default.
    /// A menu key equivalent, not a global hotkey.
    public var editorSave: HotkeyBinding = EditorSaveShortcut.standard

    /// The tool drawing starts with (T8/S6): what the palette arms on open.
    public var tool: Tool

    /// The ink drawing starts with (T8/S6): what the palette's swatch shows
    /// as active on open.
    public var ink: Ink

    /// Capture format, destination and file name prefix.
    public var capture: CapturePreference

    /// What a whiteboard opens with: background and page count.
    public var whiteboard: WhiteboardDefaults

    /// Update check schedule and the last successful check.
    public var updates: UpdateSchedulePreference

    /// Whether the first-run guide (T5/S3) has been shown and dismissed. Once
    /// true the guide never reappears on its own; the menu bar's "Setup
    /// Guide…" item can still open it by hand without touching this flag.
    public var hasCompletedOnboarding: Bool

    /// What a blur mark produces over what it covers (T6b/S13): the audited
    /// gaussian blur (odd/tasks/capture-extras.md L4) or the randomized
    /// pixelate beside it. Since B2 the shipped default is the randomized
    /// pixelate. Appended at the END of the versioned blob — an append never
    /// reorders what a document already carried — and decoded leniently: a
    /// missing or unknown value falls back to the shipped `.randomizedPixelate`.
    ///
    /// Round-three S4 REVERSES the earlier never-migrate decision on a stored
    /// `blur`: the owner, presented with the pixelated look against his own
    /// reference image, asked the app to redact that way again ("no tiene el
    /// estilo pixelado que esperaba que ya tuviera"), so a stored `.blur` now
    /// decodes as the shipped `.randomizedPixelate`. The old reason — that a
    /// `blur` in the blob may be a visible Redaction-picker choice the app
    /// must not override — is withdrawn on his say-so, with the S4 record in
    /// odd/tasks/round-three.md: the blur he was seeing was the old shipped
    /// default his pre-B2 document still carried, not a deliberate pick he
    /// made there. He asked for the pixelate; the migration gives it to every
    /// stored blob that still says blur, and the next save persists the
    /// migrated value.
    ///
    /// The stroke-level and session-level decode fallbacks (`Stroke(persisted:)`,
    /// the session restore) stay `.blur`: a drawing saved before B2 keeps
    /// painting exactly what it painted — that pin concerns saved marks, whose
    /// look the owner did not dispute, never the stored preference.
    public var redactionStyle: RedactionStyle

    /// The capture history's own look (B1): how wide a grid cell asks to be,
    /// so a window shows a few large previews or many small ones. Appended at
    /// the END for the same reason `redactionStyle` is, and decoded leniently
    /// so every earlier blob loads with the shipped thumbnail size.
    public var history: HistoryPreference = HistoryPreference()

    /// The capture card's persisted placement (S1-S5): which corner the
    /// stack hangs from, which display it first appears on — a chosen one
    /// stored BY ITS UUID — and what (if anything) it follows. Appended at
    /// the END for the same reason `history` is; a blob written before it
    /// existed decodes with it at `.standard`, today's placement, and an
    /// unknown value inside it falls back per field instead of failing the
    /// whole document.
    public var card: CardPreference

    /// The preferences a fresh install gets, matching the look the app ships
    /// today.
    public static let standard = AppPreferences()

    /// Creates preferences with the given pointer style, general settings,
    /// tool shortcuts, hotkeys, capture, whiteboard and update settings; each
    /// unset parameter takes its shipped default.
    public init(
        pointer: PointerStyle = .standard,
        general: GeneralPreferences = .standard,
        toolShortcuts: ToolShortcutMap = .standard,
        hotkeys: HotkeyBindings = .standard,
        tool: Tool = .pen,
        ink: Ink = .red,
        capture: CapturePreference = .standard,
        whiteboard: WhiteboardDefaults = .standard,
        updates: UpdateSchedulePreference = .standard,
        hasCompletedOnboarding: Bool = false,
        // The shipped default (B2): a fresh install redacts with the pixelate.
        redactionStyle: RedactionStyle = .randomizedPixelate,
        // The capture card's placement (S1-S5): corner, display (a UUID
        // choice) and the optional follow rule. Appended LAST for the same
        // reason `history` is, so an older blob decodes with it at its
        // default — today's placement.
        card: CardPreference = .standard
    ) {
        self.pointer = pointer
        self.general = general
        self.toolShortcuts = toolShortcuts
        self.hotkeys = hotkeys
        self.tool = tool
        self.ink = ink
        self.capture = capture
        self.whiteboard = whiteboard
        self.updates = updates
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.redactionStyle = redactionStyle
        self.card = card
    }

    /// Loads preferences from `store`. A corrupt or absent blob falls back to
    /// `standard`, plus migration from the legacy pointer keys and the legacy
    /// general keys (`showArmedFrame`, `overlayScope`, `palettePlacement`,
    /// `laserLifetime`) when they are present. Legacy keys are only read,
    /// never deleted or rewritten.
    public init(store: PreferenceStore) {
        self = AppPreferences.load(from: store)
    }

    private enum CodingKeys: String, CodingKey {
        case pointer, general, toolShortcuts, hotkeys, tool, ink, capture, whiteboard, updates, hasCompletedOnboarding, redactionStyle, history, card
        case editorSave
    }

    /// Lenient decoding: a missing or undecodable field falls back to its
    /// `standard` instead of failing the whole document, and blobs written
    /// before the shortcut, capture/whiteboard/update or general fields
    /// existed load complete defaults for them.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.pointer = (try? container.decode(PointerStyle.self, forKey: .pointer)) ?? .standard
        self.general = (try? container.decode(GeneralPreferences.self, forKey: .general)) ?? .standard
        self.toolShortcuts = (try? container.decode(ToolShortcutMap.self, forKey: .toolShortcuts)) ?? .standard
        self.hotkeys = (try? container.decode(HotkeyBindings.self, forKey: .hotkeys)) ?? .standard
        // Tool and ink persist as their raw values: the enums are plain data
        // types, not Codable themselves, and an unknown raw value from a
        // foreign document falls back to the shipped defaults instead of
        // failing the whole blob.
        self.tool = (try? container.decode(String.self, forKey: .tool)).flatMap(Tool.init(rawValue:)) ?? .pen
        self.ink = (try? container.decode(String.self, forKey: .ink)).flatMap(Ink.init(rawValue:)) ?? .red
        self.capture = (try? container.decode(CapturePreference.self, forKey: .capture)) ?? .standard
        self.whiteboard = (try? container.decode(WhiteboardDefaults.self, forKey: .whiteboard)) ?? .standard
        self.updates = (try? container.decode(UpdateSchedulePreference.self, forKey: .updates)) ?? .standard
        self.hasCompletedOnboarding = (try? container.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? false
        // Appended last (T6b/S13): like `tool` and `ink`, an unknown raw
        // value — a foreign document — falls back to the shipped default
        // instead of failing the whole blob. Since B2 that shipped default is
        // the randomized pixelate. Round-three S4 (the owner's reversal,
        // recorded in the field's doc above): a stored `blur` decodes as the
        // shipped `.randomizedPixelate` now — his own pre-B2 blob still said
        // blur and he asked the app to redact the pixelated way. The
        // stroke- and session-level decode fallbacks stay `.blur`, so a
        // pre-B2 drawing keeps painting exactly what it painted.
        self.redactionStyle = (try? container.decode(String.self, forKey: .redactionStyle))
            .flatMap(RedactionStyle.init(rawValue:))
            .map { $0 == .blur ? .randomizedPixelate : $0 } ?? .randomizedPixelate
        self.history = (try? container.decode(HistoryPreference.self, forKey: .history)) ?? .standard
        // Card placement (S1-S5): appended last, decoded leniently through
        // the preference's own per-field fallbacks.
        self.card = (try? container.decode(CardPreference.self, forKey: .card)) ?? .standard
        // The editor's Save key: appended last; a missing entry, or one
        // without ⌘ (which the recorder never stores), loads ⌘S.
        self.editorSave = (try? container.decode(HotkeyBinding.self, forKey: .editorSave))
            .flatMap { $0.modifiers.contains(.command) ? $0 : nil } ?? EditorSaveShortcut.standard
    }

    /// Encodes the preferences as JSON under the versioned key. `tool` and
    /// `ink` are written as their raw values (`Tool`/`Ink` are plain data
    /// enums, not `Codable`). Legacy keys stay untouched; they stop being
    /// read once the blob exists.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pointer, forKey: .pointer)
        try container.encode(general, forKey: .general)
        try container.encode(toolShortcuts, forKey: .toolShortcuts)
        try container.encode(hotkeys, forKey: .hotkeys)
        try container.encode(tool.rawValue, forKey: .tool)
        try container.encode(ink.rawValue, forKey: .ink)
        try container.encode(capture, forKey: .capture)
        try container.encode(whiteboard, forKey: .whiteboard)
        try container.encode(updates, forKey: .updates)
        try container.encode(hasCompletedOnboarding, forKey: .hasCompletedOnboarding)
        try container.encode(redactionStyle.rawValue, forKey: .redactionStyle)
        try container.encode(history, forKey: .history)
        try container.encode(card, forKey: .card)
        try container.encode(editorSave, forKey: .editorSave)
    }

    /// Encodes the preferences as JSON under the versioned key. Legacy keys
    /// stay untouched; they stop being read once the blob exists.
    public func save(to store: PreferenceStore) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        store.set(data, forKey: Self.storageKey)
    }

    private static func load(from store: PreferenceStore) -> AppPreferences {
        if let data = store.data(forKey: storageKey) {
            if let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
                return decoded
            }
            // Corrupt blob: fall through to legacy migration or `standard`;
            // the next save overwrites it with a valid document.
        }
        let pointer = PreferencesMigration.migratedPointerStyle(in: store)
        let general = PreferencesMigration.migratedGeneralPreferences(in: store)
        // The whiteboard's own legacy keys (whiteboard-2): a build that
        // stored the board choices per key keeps them; the blob's own field
        // defaults take over for anything not stored.
        let whiteboard = PreferencesMigration.migratedWhiteboardDefaults(in: store)
        if pointer != nil || general != nil || whiteboard != nil {
            return AppPreferences(
                pointer: pointer ?? .standard,
                general: general ?? .standard,
                whiteboard: whiteboard ?? .standard
            )
        }
        return .standard
    }
}

/// Persisted update-check settings (T3/S6): how often to check and when one
/// last succeeded. The schedule's raw value is what the blob persists; the
/// timestamp is only ever written by a successful check, never guessed.
public struct UpdateSchedulePreference: Codable, Equatable, Sendable {
    /// How often to check for updates. Default `.weekly` — a sensible default
    /// for a feature that did not exist before; the Settings pane exposes the
    /// picker.
    public var schedule: UpdateCheckSchedule

    /// When the last successful check ran; nil until one does.
    public var lastCheck: Date?

    /// The newest version an update notification announced; nil until one
    /// does. Kept so a relaunch never announces the same version twice.
    public var lastNotifiedVersion: SemanticVersion?

    /// The update settings a fresh install gets.
    public static let standard = UpdateSchedulePreference()

    /// Creates the update settings.
    public init(schedule: UpdateCheckSchedule = .weekly, lastCheck: Date? = nil, lastNotifiedVersion: SemanticVersion? = nil) {
        self.schedule = schedule
        self.lastCheck = lastCheck
        self.lastNotifiedVersion = lastNotifiedVersion
    }

    private enum CodingKeys: String, CodingKey {
        case schedule, lastCheck, lastNotifiedVersion
    }

    /// Lenient decoding: a missing or unknown schedule falls back to the
    /// standard one, and a missing timestamp or announced version stays nil.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawSchedule = try? container.decode(String.self, forKey: .schedule)
        self.schedule = rawSchedule.flatMap(UpdateCheckSchedule.init(rawValue:)) ?? UpdateSchedulePreference.standard.schedule
        self.lastCheck = try? container.decodeIfPresent(Date.self, forKey: .lastCheck)
        self.lastNotifiedVersion = try? container.decodeIfPresent(SemanticVersion.self, forKey: .lastNotifiedVersion)
    }
}

/// Load-time migration from the legacy per-key pointer preferences
/// (`pointerSize.v3`, `pointerShape`, `pointerGlow`, `pointerFadeWhenIdle`)
/// into a `PointerStyle`. The legacy keys are never deleted or rewritten; the
/// versioned blob takes over on the next save.
public enum PreferencesMigration {
    /// Legacy key holding the highlight diameter in points.
    public static let legacySizeKey = "pointerSize.v3"
    /// Legacy key holding `"circle"` or `"squircle"`.
    public static let legacyShapeKey = "pointerShape"
    /// Legacy key holding whether the glow was on.
    public static let legacyGlowKey = "pointerGlow"
    /// Legacy key holding whether the highlight faded when idle.
    public static let legacyFadeKey = "pointerFadeWhenIdle"

    /// Builds the pointer style the legacy keys describe, or nil when none of
    /// them is stored. A missing legacy key keeps today's default; the shape
    /// maps like today's renderer — `"squircle"` stays a squircle and any
    /// other value is a ring.
    public static func migratedPointerStyle(in store: PreferenceStore) -> PointerStyle? {
        let hasSize = store.object(forKey: legacySizeKey) != nil
        let hasShape = store.object(forKey: legacyShapeKey) != nil
        let hasGlow = store.object(forKey: legacyGlowKey) != nil
        let hasFade = store.object(forKey: legacyFadeKey) != nil
        guard hasSize || hasShape || hasGlow || hasFade else { return nil }

        // The style those legacy users were actually running — the factory
        // look before v0.4/S9 (squircle, ink, 0.26 band). S9 changes what a
        // fresh install gets; it must not repaint someone's existing setup with
        // the owner's colours, so migration starts from the old look and only
        // overrides the keys the user really had.
        var style = PointerStyle(
            preset: .squircle,
            size: 72,
            colorSource: .ink,
            bandWidth: 0.26
        )
        if hasSize {
            style.size = store.double(forKey: legacySizeKey, default: style.size)
        }
        if hasShape {
            style.preset = store.string(forKey: legacyShapeKey) == "squircle" ? .squircle : .ring
        }
        if hasGlow {
            style.glowIntensity = store.bool(forKey: legacyGlowKey, default: true) ? 1 : 0
        }
        if hasFade {
            style.fadeWhenIdle = store.bool(forKey: legacyFadeKey, default: true)
        }
        return style
    }

    /// Legacy key holding whether the armed frame is drawn.
    public static let legacyFrameKey = "showArmedFrame"
    /// Legacy key holding `"all"` or `"active"` — the overlay scope the Draw
    /// on row offered before T6/S8. It keeps migrating into the decodable
    /// retired field so old installs keep loading (the board's scope key,
    /// the same discipline); nothing reads it to build the canvases any more.
    public static let legacyScopeKey = "overlayScope"
    /// Legacy key holding `"cursor"`, `"frontWindow"` or `"fixed"` — the
    /// palette placement the Toolbar pane's row offered before T6/S9 retired
    /// it. It keeps migrating into the decodable retired field the same way.
    public static let legacyPlacementKey = "palettePlacement"
    /// Legacy key holding the laser lifetime in seconds.
    public static let legacyLifetimeKey = "laserLifetime"

    /// Legacy keys carrying the whiteboard's board choices (whiteboard-2):
    /// the page-colour choice (`"system"|"white"|"black"`), the board's
    /// display scope (`"all"|"active"` — retired from board placement by the
    /// single-board rule, board-single-display/S4, but still migrated into
    /// the decodable field so old documents load) and whether the border is
    /// drawn. These were the board's only persistence before the one blob
    /// owned them; they are read during migration and never written.
    public static let legacyBoardBackgroundKey = "boardPageBackground"
    public static let legacyBoardScopeKey = "boardScope"
    public static let legacyBoardBorderKey = "boardShowBorder"

    /// Builds the general preferences the legacy keys describe, or nil when
    /// none of them is stored. A missing legacy key keeps today's default, an
    /// unknown string maps to the field's default like today's renderer —
    /// anything but `"active"` draws everywhere, anything but
    /// `"frontWindow"`/`"fixed"` opens the palette at the pointer — and the
    /// legacy keys are never deleted or rewritten.
    public static func migratedGeneralPreferences(in store: PreferenceStore) -> GeneralPreferences? {
        let hasFrame = store.object(forKey: legacyFrameKey) != nil
        let hasScope = store.object(forKey: legacyScopeKey) != nil
        let hasPlacement = store.object(forKey: legacyPlacementKey) != nil
        let hasLifetime = store.object(forKey: legacyLifetimeKey) != nil
        guard hasFrame || hasScope || hasPlacement || hasLifetime else { return nil }

        var general = GeneralPreferences.standard
        if hasFrame {
            general.showArmedFrame = store.bool(forKey: legacyFrameKey, default: true)
        }
        if hasScope {
            general.scope = store.string(forKey: legacyScopeKey).flatMap(OverlayScope.init(rawValue:)) ?? .all
        }
        if hasPlacement {
            general.palettePlacement = store.string(forKey: legacyPlacementKey).flatMap(PalettePlacement.init(rawValue:)) ?? .cursor
        }
        if hasLifetime {
            general.laserLifetime = LaserLifetime(
                rawValue: store.double(forKey: legacyLifetimeKey, default: GeneralPreferences.standard.laserLifetime.rawValue)
            ) ?? .twoPointFive
        }
        return general
    }

    /// Builds the whiteboard defaults the legacy board keys describe, or nil
    /// when none of them is stored. A user who ran a per-key build keeps the
    /// choice those keys carried: the stored page colour (an unknown value
    /// falls back to following the system, the documented per-key default),
    /// the stored scope, and the stored border flag. The legacy keys are
    /// never deleted or rewritten.
    public static func migratedWhiteboardDefaults(in store: PreferenceStore) -> WhiteboardDefaults? {
        let hasBackground = store.object(forKey: legacyBoardBackgroundKey) != nil
        let hasScope = store.object(forKey: legacyBoardScopeKey) != nil
        let hasBorder = store.object(forKey: legacyBoardBorderKey) != nil
        guard hasBackground || hasScope || hasBorder else { return nil }

        var whiteboard = WhiteboardDefaults.standard
        if hasBackground {
            whiteboard.background = store.string(forKey: legacyBoardBackgroundKey)
                .flatMap(WhiteboardBackgroundChoice.init(rawValue:)) ?? .system
        }
        if hasScope {
            whiteboard.scope = store.string(forKey: legacyBoardScopeKey)
                .flatMap(OverlayScope.init(rawValue:)) ?? .all
        }
        if hasBorder {
            whiteboard.showsBorder = store.bool(forKey: legacyBoardBorderKey, default: true)
        }
        return whiteboard
    }
}

/// How the capture history labels each capture (S3, D1). The owner wanted
/// both: grouped by day as the default, with the option to switch to relative
/// time — and one value the panel's header switch and the Settings row both
/// edit, so the last choice made anywhere is what the next open shows.
public enum HistoryDateStyle: String, Codable, CaseIterable, Sendable {
    /// Today, Yesterday, then a short date per day; each cell shows its time.
    case groupedByDay
    /// No sections; each cell says "12 min ago", "Yesterday", "3 days ago".
    case relative

    /// What a fresh install gets (S3: "por defecto el de agrupar por dia").
    public static let standard: HistoryDateStyle = .groupedByDay
}

/// The capture history's own persisted look (B1). Today it is the thumbnail
/// size: the width a grid cell asks for in the history panel, so the window
/// shows a few large previews or many small ones. S3/S10 adds how the cells
/// label each capture.
///
/// The value is clamped in the initialiser and in the setter, the way
/// `PointerStyle.size` is: a hand-edited or foreign document can carry
/// anything, and a cell narrower than its own controls or wider than the panel
/// is not a preference, it is a broken window.
public struct HistoryPreference: Codable, Equatable, Sendable {
    /// The smallest and largest thumbnail width the pane offers, in points.
    /// The floor keeps a cell's metadata line readable and the ceiling keeps
    /// two of them on one row of the shipped panel width.
    public static let thumbnailSizeRange: ClosedRange<Double> = 120...280
    /// The thumbnail slider's stops: 10 pt, so the shipped 170 is one.
    public static let thumbnailSizeSteps = SliderSteps(range: thumbnailSizeRange, step: 10)
    /// The size a fresh install gets: the grid the panel shipped with.
    public static let defaultThumbnailSize: Double = 170

    /// Thumbnail width in points, always clamped to `thumbnailSizeRange`.
    public var thumbnailSize: Double {
        didSet { thumbnailSize = Self.clamp(thumbnailSize, to: Self.thumbnailSizeRange) }
    }

    /// S3/S10: how the panel labels each capture. ONE stored value, edited from
    /// the panel's header switch and from Settings — never a separate default
    /// beside a current value.
    public var dateStyle: HistoryDateStyle

    /// The history settings a fresh install gets.
    public static let standard = HistoryPreference()

    public init(
        thumbnailSize: Double = defaultThumbnailSize,
        dateStyle: HistoryDateStyle = .standard
    ) {
        self.thumbnailSize = Self.clamp(thumbnailSize, to: Self.thumbnailSizeRange)
        self.dateStyle = dateStyle
    }

    private enum CodingKeys: String, CodingKey {
        case thumbnailSize
        case dateStyle
    }

    /// Lenient decoding, like the rest of the blob: a missing or foreign value
    /// falls back to the shipped one instead of failing the whole document —
    /// a document written before S10 has no date style at all.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = (try? container.decode(Double.self, forKey: .thumbnailSize)) ?? Self.defaultThumbnailSize
        self.thumbnailSize = Self.clamp(stored, to: Self.thumbnailSizeRange)
        let storedStyle = (try? container.decode(String.self, forKey: .dateStyle)) ?? nil
        self.dateStyle = storedStyle.flatMap(HistoryDateStyle.init(rawValue:)) ?? .standard
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return defaultThumbnailSize }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

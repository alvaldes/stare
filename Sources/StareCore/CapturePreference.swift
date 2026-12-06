import Foundation

/// Image format a capture is written in. Raw values are what the versioned
/// preferences blob persists; an unknown raw value decodes back to `.png`.
public enum CaptureFormat: String, Codable, CaseIterable, Sendable {
    /// Lossless PNG — today's format, and the default.
    case png
    /// Smaller JPEG for photographic captures.
    case jpeg

    /// English label shown in Settings.
    public var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        }
    }

    /// Extension appended to capture file names; `.jpeg` uses the common
    /// three-letter `"jpg"`.
    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        }
    }
}

/// Where a capture went. `.clipboard` reproduced the clipboard behaviour and
/// `.folder` the file write; since the v3 shape (S4/IA) this value is only
/// read out of a stored v2 blob during migration and accepted as the legacy
/// `destination:` parameter of `CapturePreference.init` — this build itself
/// writes only the v3 fields (`copyToClipboard`, `saveToFile`, `folder`).
public enum CaptureDestination: Codable, Equatable, Sendable {
    /// Copy the capture to the pasteboard — today's behaviour.
    case clipboard
    /// Write the capture into this directory.
    case folder(path: String)

    /// The destination a stored document without a destination key decodes
    /// to: the clipboard, the default of every era that could store one.
    /// A stored preference keeps what it holds; the fresh-install default
    /// (`~/Downloads`, S6) never reaches back into a stored document.
    static let storedFallback = CaptureDestination.clipboard

    private enum CodingKeys: String, CodingKey {
        case clipboard, folder
    }

    /// True when the path can name a capture directory: non-empty and rooted
    /// at an absolute path or the home shortcut. A relative path would
    /// silently move with the process's working directory, so it is unusable.
    public var isUsablePath: Bool {
        switch self {
        case .clipboard:
            return true
        case .folder(let path):
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && (trimmed.hasPrefix("/") || trimmed.hasPrefix("~"))
        }
    }

    /// Lenient decoding: an unusable folder path falls back to `.clipboard`
    /// instead of failing the whole document.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.clipboard) {
            self = .clipboard
            return
        }
        if let path = try? container.decode(String.self, forKey: .folder),
            CaptureDestination.folder(path: path).isUsablePath {
            self = .folder(path: path)
            return
        }
        self = .clipboard
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .clipboard: try container.encode(true, forKey: .clipboard)
        case .folder(let path): try container.encode(path, forKey: .folder)
        }
    }
}

/// Persisted capture settings (T3/S6): format, destination and the prefix of
/// generated capture file names. Today's capture is a PNG to the clipboard
/// named "Stare.png", which `.standard` reproduces exactly.
///
/// Every value is guarded on every path (init, assignment and decoding): the
/// file name prefix keeps only characters that need no escaping, so a capture
/// file name can never need quoting, and an unusable destination degrades to
/// `.clipboard` rather than storing a path that cannot be written.
public struct CapturePreference: Codable, Equatable, Sendable {
    /// Prefix used when the whole given one is unusable (empty, or carrying a
    /// character outside the safe set).
    public static let defaultPrefix = "Stare"

    /// The only characters a file name prefix may carry: ASCII letters,
    /// digits, hyphen, underscore and dot. Anything else — spaces, path
    /// separators, shell metacharacters, non-ASCII — makes the whole prefix
    /// fall back to `"Stare"`, so no character needing quoting or escaping
    /// can ever reach the filesystem.
    static let safePrefixCharacters: CharacterSet = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."
    )

    /// Image format the capture is written in; default `.png`.
    public var format: CaptureFormat

    /// Copy the delivered capture onto the pasteboard (S4/IA): together
    /// with `saveToFile` the whole delivery decision the funnel serves.
    /// Default OFF — the v2 fresh default (`destination = .folder(Downloads)`,
    /// both after-capture options off) copied nothing, and so does this. The
    /// `didSet` guard keeps at least one delivery on, so a preference can
    /// never hold a value that leaves a capture with nowhere to go.
    public var copyToClipboard: Bool {
        didSet { if !(copyToClipboard || saveToFile) { copyToClipboard = true } }
    }

    /// Write the delivered capture as a file into `folder` (S4/IA). Default
    /// ON — the v2 fresh shape saved `~/Downloads`, and this reproduces it
    /// byte for byte. The same `didSet` guard: never both flags off.
    public var saveToFile: Bool {
        didSet { if !(copyToClipboard || saveToFile) { saveToFile = true } }
    }

    /// The ONE remembered folder path captures are written into when
    /// `saveToFile` is on. Kept as stored — never rewritten, so a stored
    /// path never silently moves somewhere else (S6's stored-destination
    /// rule). An unusable path fails at write time and the delivery copies
    /// instead: a capture is never lost.
    public var folder: String {
        didSet { folder = Self.sanitisedFolder(folder) }
    }

    /// The remembered folder names a capture directory: non-empty and rooted
    /// at an absolute path or the home shortcut. A relative path would
    /// silently move with the process's working directory, so it is unusable.
    public var isUsableFolder: Bool {
        let trimmed = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && (trimmed.hasPrefix("/") || trimmed.hasPrefix("~"))
    }

    /// The stored folder path, trimmed; nothing else is ever rewritten.
    static func sanitisedFolder(_ folder: String) -> String {
        folder.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// First part of generated capture file names, always from the safe
    /// character set; default `"Stare"`.
    public var fileNamePrefix: String {
        didSet { fileNamePrefix = Self.sanitisedPrefix(fileNamePrefix) }
    }

    /// Save-time downscaling for folder saves (T7/S14): off by default —
    /// today's behaviour, where every capture is saved exactly as captured.
    public var downscaleMode: CaptureDownscale.Mode

    /// The pixel width `.maxWidth` scales wider captures down to; narrower
    /// captures are left alone. Never stored below 1, so nothing degrades to
    /// nothing. The default is comfortably under a Retina display's width.
    public var maxSaveWidth: Int {
        didSet { maxSaveWidth = Self.clampedSaveWidth(maxSaveWidth) }
    }

    /// The maximum width a fresh install gets for `.maxWidth` saves.
    public static let defaultMaxSaveWidth = 1600

    /// The file-name template a fresh install gets: the explicit shape that
    /// says what it does and renders, byte for byte, the same name the
    /// legacy branch produced — `Stare-2026-11-21-at-14-05-33.png` — so the
    /// field documents itself instead of relying on an empty string. The
    /// empty template keeps one meaning for preferences this build has
    /// stored itself: since the version stamp (S8) a stored `""` at the
    /// current version is the cleared choice, and every sanitisation refusal
    /// still lands on `""`, so the empty case in `fileName(at:)` stays for
    /// them, never a fresh-install state. A template stored before the stamp
    /// with `""` — the old shipped default — migrates once on load (S8).
    public static let defaultFileNameTemplate = "Stare-{date}-at-{time}"

    /// The stored document's shape version (S8). Version stamping began with
    /// the change that shipped `defaultFileNameTemplate`: a document without
    /// a `version` key predates it, and that — plus any readable older
    /// version — is the only kind the one-time migration may move. Whatever
    /// this build saves is stamped `currentVersion` and never looked at
    /// again, so an explicitly cleared template survives every later load.
    public static let currentVersion = 3

    /// The last shape version the delivery was a `destination` plus the two
    /// after-capture flags (S4/IA). The delivery migration moves every
    /// readable document below it; one whose version cannot be read counts
    /// as current (the toolbar's garbled-version rule) and never moves.
    private static let deliveryMigrationBase = 2

    /// Whether the stored document may still be migrated below `limit` (S8,
    /// on the toolbar's pattern S3, `ToolbarToolLayout.mayMigrate`): a
    /// document that carries **no** version at all predates stamping and may
    /// move; a version that exists but cannot be read as an integer is a
    /// document this build does not understand, and reading it as 0 would
    /// re-run the migration on a choice the user made — so it is treated as
    /// current, never as pre-change. A readable version below `limit` still
    /// migrates. Two migrations share the gate at different limits: the
    /// TEMPLATE migration stops at `deliveryMigrationBase` (the version
    /// numbering began with it), the DELIVERY migration stops at
    /// `currentVersion` (it adds the first v3 fields).
    private static func mayMigrate(
        _ container: KeyedDecodingContainer<CodingKeys>, below limit: Int
    ) -> Bool {
        if !container.contains(.version) { return true }
        guard let version = try? container.decode(Int.self, forKey: .version) else { return false }
        return version < limit
    }

    /// Whether the stored template bytes are exactly the old shipped default
    /// (S8): the field absent, or the empty string the template-era builds
    /// shipped. Anything else — a custom template, a value a hand edit
    /// mangled — is not one this build can prove was the shipped default, so
    /// it stays and the lenient sanitising decides what it means, as always.
    private static func storedTheOldDefault(_ rawTemplate: String?) -> Bool {
        (rawTemplate ?? "").isEmpty
    }

    /// The only words a `{…}` token may carry in a template (T10/S17). Any
    /// other word — or any brace left dangling, empty or nested — makes the
    /// whole template fall back to today's prefix-based name.
    static let templateTokens: Set<String> = ["date", "time", "app", "display"]

    /// Token-driven name template for folder saves (T10/S17): a fresh
    /// install gets `Stare-{date}-at-{time}` (S4), which renders exactly the
    /// name the legacy branch produced; an empty stored template keeps
    /// today's behaviour byte for byte for preferences already on disk.
    /// Literal text
    /// keeps the same safe character set as the prefix, and every `{date}`,
    /// `{time}`, `{app}` and `{display}` token is substituted; anything a
    /// template cannot honour — an unknown token, malformed braces, an unsafe
    /// literal, or a token whose value is unavailable — degrades to today's
    /// name instead of writing one nobody asked for. The extension is
    /// appended after rendering — never doubled when the rendered name
    /// already ends in it — so the written name carries exactly one
    /// extension.
    public var fileNameTemplate: String {
        didSet { fileNameTemplate = Self.sanitisedTemplate(fileNameTemplate) }
    }

    /// Save backdrop (T11/S18), one field per feature, all optional and
    /// appended at the end of the document after the template — never
    /// inserted, so an older blob decodes with them at their defaults. The
    /// padding is a transparent margin in pixels; the corner radius rounds
    /// the capture; the shadow is a fixed cheap shadow. Zero padding, zero
    /// radius and no shadow together are today's behaviour, byte for byte.
    /// Both sizes clamp so a silly preference can neither blank the capture
    /// nor grow the canvas enormous; the radius is clamped again at compose
    /// time by half of the capture.
    public var backdropPadding: Int {
        didSet { backdropPadding = CaptureBackdrop.clampedPadding(backdropPadding) }
    }

    /// The backdrop's corner radius in pixels, clamped on every path.
    public var backdropCornerRadius: Int {
        didSet { backdropCornerRadius = CaptureBackdrop.clampedCornerRadius(backdropCornerRadius) }
    }

    /// Whether the save carries the fixed shadow behind the capture.
    public var backdropShadow: Bool

    /// The background the backdrop tool paints (T4/S1): the reference's
    /// Gradients, Wallpapers, Blurred and Plain colour categories, or None.
    /// Stored as its one token, so a category a newer build knows and this
    /// one does not reads as None instead of painting a wrong picture.
    public var backdropBackground: CaptureBackdropBackground

    /// The reference's Inset dial, in pixels, clamped on every path.
    public var backdropInset: Int {
        didSet { backdropInset = CaptureBackdrop.clampedInset(backdropInset) }
    }

    /// The retired Auto-balance checkbox (R21): the field a stored blob
    /// written before a symmetric inset carries. It still decodes and
    /// round-trips so nothing saved breaks, and the layout ignores it.
    public var backdropAutoBalance: Bool

    /// The reference's Shadow dial, `0...1`, clamped on every path.
    /// `backdropShadow` stays the switch — it is the field a preference
    /// written before this dial carries, and an old blob's shadow must not
    /// disappear — while the dial only decides how strong the shadow it
    /// turns on is. One is the shadow this backdrop always drew.
    public var backdropShadowStrength: Double {
        didSet { backdropShadowStrength = CaptureBackdrop.clampedShadowStrength(backdropShadowStrength) }
    }

    /// The user's own images for the reference's Wallpapers category, in the
    /// order the panel draws them. Trimmed and deduplicated on every write.
    public var backdropWallpapers: [String] {
        didSet { backdropWallpapers = Self.sanitisedWallpapers(backdropWallpapers) }
    }

    /// The saved presets the panel's `Presets…` row lists. Each one is a name
    /// and the whole style it restores.
    public var backdropPresets: [CaptureBackdropPreset]

    /// The shadow's direction (B4/R1), in degrees counterclockwise from due
    /// east — 0 right, 90 the shipped straight-up look, 180 left, 270 down —
    /// clamped on every path.
    public var backdropShadowAngle: Double {
        didSet { backdropShadowAngle = CaptureBackdrop.clampedShadowAngle(backdropShadowAngle) }
    }
    /// How far the shadow reaches out from the capture, in pixels (B4/R1).
    public var backdropShadowDistance: Double {
        didSet { backdropShadowDistance = CaptureBackdrop.clampedShadowDistance(backdropShadowDistance) }
    }
    /// The shadow's blur radius, in pixels (B4/R1); zero is a hard shadow.
    public var backdropShadowDiffusion: Double {
        didSet { backdropShadowDiffusion = CaptureBackdrop.clampedShadowDiffusion(backdropShadowDiffusion) }
    }

    /// The blur's style and amount (background-tool S2): the stored default
    /// the editor seeds from. None, because every look before it composed
    /// without one. A blob that carries the retired switch migrates (S3).
    public var backdropBlur: CaptureBackdropBlur

    /// The canvas' ratio (backdrop-ratio S2/S4): the stored default the
    /// editor seeds from. Auto, the capture's own shape, because every look
    /// before this round composed in it.
    public var backdropRatio: CaptureBackdropRatio
    /// Where the capture sits in the ratio's slack (backdrop-ratio S3/S4).
    /// Centre, the even split every earlier look had.
    public var backdropAlignment: CaptureBackdropAlignment

    /// The whole backdrop as one value, built here and nowhere else, so
    /// Settings and the editor cannot drift: the stored shadow switch gates
    /// the dial, and an off switch composes no shadow whatever the dial says.
    /// The wallpaper list as the panel can draw it: no blanks, no duplicates
    /// and no stray whitespace, in the order it was given. Idempotent, so the
    /// `didSet` clamp converges instead of recursing.
    static func sanitisedWallpapers(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var kept: [String] = []
        for path in paths {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            kept.append(trimmed)
        }
        return kept
    }

    public var backdropStyle: CaptureBackdropStyle {
        CaptureBackdropStyle(
            background: backdropBackground,
            padding: backdropPadding,
            inset: backdropInset,
            autoBalance: backdropAutoBalance,
            cornerRadius: backdropCornerRadius,
            shadowStrength: backdropShadow ? backdropShadowStrength : 0,
            shadowAngle: backdropShadowAngle,
            shadowDistance: backdropShadowDistance,
            shadowDiffusion: backdropShadowDiffusion,
            blur: backdropBlur,
            ratio: backdropRatio,
            alignment: backdropAlignment
        )
    }

    /// Area drag chrome (S1/S2), appended last like every other generational
    /// field: whether the `⇧S` drag's magnifier loupe paints over the frozen
    /// frame. Default ON — a user who dislikes it turns it off; nobody has to
    /// discover it to get the good default (S2). The loupe keeps its honesty
    /// gate in the view either way: without a frozen frame it never paints.
    public var showAreaLoupe: Bool

    /// Whether the drag draws the dotted guides from the selection's four
    /// edges out to the display's edges (S1). Default ON (S2).
    public var showAreaGuides: Bool

    /// Where captures land on a fresh install (S6): the folder the fresh
    /// document writes into, stored as the home shortcut and expanded at
    /// write time — Settings offers it when the user first turns the save
    /// on, and a fresh `CapturePreference` starts there. A stored preference
    /// keeps whatever folder it holds; nothing migrates.
    public static let defaultDestinationFolder = "~/Downloads"

    /// The capture preferences a fresh install gets: a PNG written into
    /// `~/Downloads`, the v2 fresh default's delivery byte for byte.
    public static let standard = CapturePreference()

    /// Creates capture preferences, sanitising the prefix and the template.
    ///
    /// The v3 parameters are the delivery decisions themselves:
    /// `copyToClipboard` (default OFF), `saveToFile` (default ON, the fresh
    /// install saves into `~/Downloads` S6) and `folder` (default
    /// `defaultDestinationFolder`). At least one of copy/save is always
    /// stored on (S4/IA).
    ///
    /// The LEGACY parameters — `destination`, `copyAfterCapture`,
    /// `saveAfterCapture` — exist so every call site the v2 shape served
    /// keeps compiling and keeps behaving as it did: a non-nil `destination`
    /// maps through the migration formula verbatim
    /// (`copyToClipboard = (destination == .clipboard) || copyAfterCapture`,
    /// `saveToFile = (destination == .folder) || saveAfterCapture`,
    /// `folder = the destination's path, else
    /// `defaultDestinationFolder`), and an unusable folder destination
    /// degrades to the clipboard EXACTLY as the v2 init did before the
    /// mapping. The v3 parameters are ignored while the legacy shape is
    /// given, so one shape decides and there is never a blend.
    public init(
        format: CaptureFormat = .png,
        // The legacy v2 delivery shape (S4/IA): nil lets the v3 parameters
        // decide; non-nil maps through the migration formula verbatim.
        destination: CaptureDestination? = nil,
        // The v3 delivery decision (S4/IA): two booleans, one folder. The
        // fresh shape is the v2 fresh delivery: a file written into
        // `~/Downloads`, no copy on the pasteboard.
        copyToClipboard: Bool? = nil,
        saveToFile: Bool? = nil,
        folder: String? = nil,
        fileNamePrefix: String = defaultPrefix,
        downscaleMode: CaptureDownscale.Mode = .off,
        maxSaveWidth: Int = defaultMaxSaveWidth,
        fileNameTemplate: String = defaultFileNameTemplate,
        backdropPadding: Int = 0,
        backdropCornerRadius: Int = 0,
        backdropShadow: Bool = false,
        backdropBackground: CaptureBackdropBackground = .none,
        backdropInset: Int = 0,
        backdropAutoBalance: Bool = false,
        backdropShadowStrength: Double = 1,
        backdropWallpapers: [String] = [],
        backdropPresets: [CaptureBackdropPreset] = [],
        showAreaLoupe: Bool = true,
        showAreaGuides: Bool = true,
        // The legacy after-capture flags (B9/S1), read ONLY with `destination`.
        copyAfterCapture: Bool? = nil,
        saveAfterCapture: Bool? = nil,
        // B4/R1, appended last: the shadow's three geometry dials. Their
        // defaults are the shipped shadow's look, so a preference whose
        // dials were never moved composes exactly what every earlier build
        // composed.
        backdropShadowAngle: Double = 180,
        backdropShadowDistance: Double = CaptureBackdrop.defaultShadowDistance,
        backdropShadowDiffusion: Double = CaptureBackdrop.defaultShadowDiffusion,
        // background-tool S2, in the retired switch's place: the default IS
        // today's look (no blur).
        backdropBlur: CaptureBackdropBlur = .none,
        // backdrop-ratio S4, appended last like every other generational
        // field: the defaults ARE today's look (the capture's shape, centred).
        backdropRatio: CaptureBackdropRatio = .auto,
        backdropAlignment: CaptureBackdropAlignment = .center
    ) {
        self.format = format
        // The delivery decision (S4/IA): the legacy `destination:`
        // compatibility shape maps v2's `destination` + flags into the new
        // fields through the migration formula — the same formula the
        // decoder runs on a stored v2 blob, so a constructed preference and
        // its re-encoded blob always deliver identically. An unusable legacy
        // folder degrades to the clipboard first, exactly as the v2 init did
        // (`destination.isUsablePath ? destination : .clipboard`).
        if let destination {
            let legacy = destination.isUsablePath ? destination : .clipboard
            switch legacy {
            case .clipboard:
                // copyToClipboard = (destination == .clipboard) || copyAfterCapture:
                self.copyToClipboard = true || (copyAfterCapture ?? false)
                self.saveToFile = saveAfterCapture ?? false
                self.folder = Self.defaultDestinationFolder
            case .folder(let path):
                self.copyToClipboard = copyAfterCapture ?? false
                self.saveToFile = true
                self.folder = Self.sanitisedFolder(path)
            }
        } else {
            self.copyToClipboard = copyToClipboard ?? false
            self.saveToFile = saveToFile ?? true
            self.folder = Self.sanitisedFolder(folder ?? Self.defaultDestinationFolder)
        }
        // S4's invariant holds on EVERY path, the constructor included: a
        // capture must have somewhere to go, and a caller that asks for
        // neither gets the file — the same rule the decoder and the panes
        // apply. Assignments in an initialiser do not run the `didSet`s, so
        // without this line two `false`s produced a preference that delivered
        // nothing at all.
        if !self.copyToClipboard && !self.saveToFile { self.saveToFile = true }
        self.fileNamePrefix = Self.sanitisedPrefix(fileNamePrefix)
        self.downscaleMode = downscaleMode
        self.maxSaveWidth = Self.clampedSaveWidth(maxSaveWidth)
        self.fileNameTemplate = Self.sanitisedTemplate(fileNameTemplate)
        self.backdropPadding = CaptureBackdrop.clampedPadding(backdropPadding)
        self.backdropCornerRadius = CaptureBackdrop.clampedCornerRadius(backdropCornerRadius)
        self.backdropShadow = backdropShadow
        self.backdropBackground = backdropBackground
        self.backdropInset = CaptureBackdrop.clampedInset(backdropInset)
        self.backdropAutoBalance = backdropAutoBalance
        self.backdropShadowStrength = CaptureBackdrop.clampedShadowStrength(backdropShadowStrength)
        self.backdropWallpapers = Self.sanitisedWallpapers(backdropWallpapers)
        self.backdropPresets = backdropPresets
        self.showAreaLoupe = showAreaLoupe
        self.showAreaGuides = showAreaGuides
        self.backdropShadowAngle = CaptureBackdrop.clampedShadowAngle(backdropShadowAngle)
        self.backdropShadowDistance = CaptureBackdrop.clampedShadowDistance(backdropShadowDistance)
        self.backdropShadowDiffusion = CaptureBackdrop.clampedShadowDiffusion(backdropShadowDiffusion)
        self.backdropBlur = backdropBlur
        self.backdropRatio = backdropRatio
        self.backdropAlignment = backdropAlignment
    }

    /// Encodes the document with its shape version first (S8): whatever this
    /// build writes is stamped `currentVersion` and never migrated again.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentVersion, forKey: .version)
        try container.encode(format, forKey: .format)
        // The v3 delivery fields (S4/IA): the pasteboard copy, the file
        // write and the ONE remembered folder. The v2 keys (`destination`,
        // `copyAfterCapture`, `saveAfterCapture`) are never written again —
        // a v3 blob names no destination this build never chose.
        try container.encode(copyToClipboard, forKey: .copyToClipboard)
        try container.encode(saveToFile, forKey: .saveToFile)
        try container.encode(folder, forKey: .folder)
        try container.encode(fileNamePrefix, forKey: .fileNamePrefix)
        try container.encode(downscaleMode, forKey: .downscaleMode)
        try container.encode(maxSaveWidth, forKey: .maxSaveWidth)
        try container.encode(fileNameTemplate, forKey: .fileNameTemplate)
        try container.encode(backdropPadding, forKey: .backdropPadding)
        try container.encode(backdropCornerRadius, forKey: .backdropCornerRadius)
        try container.encode(backdropShadow, forKey: .backdropShadow)
        try container.encode(backdropBackground, forKey: .backdropBackground)
        try container.encode(backdropInset, forKey: .backdropInset)
        try container.encode(backdropAutoBalance, forKey: .backdropAutoBalance)
        try container.encode(backdropShadowStrength, forKey: .backdropShadowStrength)
        try container.encode(backdropWallpapers, forKey: .backdropWallpapers)
        try container.encode(backdropPresets, forKey: .backdropPresets)
        try container.encode(showAreaLoupe, forKey: .showAreaLoupe)
        try container.encode(showAreaGuides, forKey: .showAreaGuides)
        // B4/R1, appended last like every other generational field.
        try container.encode(backdropShadowAngle, forKey: .backdropShadowAngle)
        try container.encode(backdropShadowDistance, forKey: .backdropShadowDistance)
        try container.encode(backdropShadowDiffusion, forKey: .backdropShadowDiffusion)
        // background-tool S2: the blur. The retired switch is never written.
        try container.encode(backdropBlur, forKey: .backdropBlur)
        // backdrop-ratio S4, appended last like every other generational field.
        try container.encode(backdropRatio, forKey: .backdropRatio)
        try container.encode(backdropAlignment, forKey: .backdropAlignment)
    }

    private enum CodingKeys: String, CodingKey {
        // The v3 delivery fields (S4/IA) sit at the head of the document
        // beside the format: written by this build from v3 on.
        case format, copyToClipboard, saveToFile, folder, fileNamePrefix
        // The downscale settings sit at the end of the document (T7/S14), so
        // an older blob decodes with them at their defaults.
        case downscaleMode, maxSaveWidth
        // The template sits after them (T10/S17) — fields are appended,
        // never inserted, so an older blob decodes with it at its default.
        case fileNameTemplate
        // The document's own shape version (S8): written by this build on
        // every encode, and the key that decides whether a stored document
        // may still migrate.
        case version
        // The backdrop sits after the template (T11/S18), appended all the
        // same. The background tool's own fields (T4/S1) are appended after
        // the first three, so a blob written before the tool decodes with
        // them at their off values.
        case backdropPadding, backdropCornerRadius, backdropShadow
        case backdropBackground, backdropInset, backdropAutoBalance
        case backdropShadowStrength, backdropWallpapers, backdropPresets
        // The drag's chrome switches (S1/S2) sit after the backdrop, appended
        // all the same — an older blob decodes with both at their ON default.
        case showAreaLoupe, showAreaGuides
        // The v2 delivery keys (S4/IA): NOT written by this build anymore —
        // they are read only when a stored v2 blob migrates, and keeping the
        // cases is what lets the migrating decoder name them.
        case destination, copyAfterCapture, saveAfterCapture
        // The shadow's geometry dials (B4/R1) sit after those, appended all
        // the same — an older blob decodes them at the shipped shadow's look.
        case backdropShadowAngle, backdropShadowDistance, backdropShadowDiffusion
        // The retired background-blur switch (B5/R4): read only, to migrate
        // a blob written before the blur (background-tool S3).
        case backdropBackgroundBlur
        // The canvas' ratio and the capture's alignment (backdrop-ratio S4)
        // sit after those, appended all the same — an older blob decodes
        // Auto + centre, today's look.
        case backdropRatio, backdropAlignment
        // The blur (background-tool S2), appended all the same — an older
        // blob decodes it from the retired switch and Blurred category.
        case backdropBlur
    }

    /// Lenient decoding. The v3 fields are read leniently like every other
    /// one; at least one of copy/save is always stored ON (S4/IA), so a
    /// mangled delivery field degrades to the fresh shape and still leaves a
    /// capture somewhere to go.
    ///
    /// A stored document at or beyond `currentVersion` reads the v3 delivery
    /// fields and never moves. A readable document below `deliveryMigrationBase` —
    /// including a document with no `version` key at all — carries the v2
    /// delivery shape, and it migrates ONCE through the S4 formula, with
    /// today's behaviour preserved:
    ///
    ///     copyToClipboard = (destination == .clipboard) || copyAfterCapture
    ///     saveToFile      = (destination == .folder) || saveAfterCapture
    ///     folder          = the destination's path, else defaultDestinationFolder
    ///
    /// A stored v2 blob whose version is unreadable counts as current (the
    /// toolbar's garbled-version rule): the v3 fields are read and nothing
    /// migrates, so the migration never re-runs on a choice the user made.
    ///
    /// An unknown format falls back to `.png`, an unusable legacy destination
    /// to the clipboard, and an empty or unsafe prefix to `"Stare"` — every
    /// other field of the document still decodes. A stored document that
    /// predates the template stamp (no `version` key, or a readable older
    /// one) carries the old shipped default `""` as its template, and that
    /// default is migrated once to the shipped `defaultFileNameTemplate`
    /// (S8), so the template default reaches the installs that stored `""`
    /// before it existed. A template that reads as anything else — a custom
    /// template, or a value a hand edit mangled — is not one this build can
    /// prove was the shipped default, so it stays and the lenient
    /// sanitising decides what it means, as always. At the template's own
    /// base (`deliveryMigrationBase`) nothing moves: an explicitly empty
    /// template is the cleared choice, never the old default.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let migratesTemplate = Self.mayMigrate(container, below: Self.deliveryMigrationBase)
        let migratesDelivery = Self.mayMigrate(container, below: Self.currentVersion)
        let rawFormat = try? container.decode(String.self, forKey: .format)
        self.format = rawFormat.flatMap(CaptureFormat.init(rawValue:)) ?? .png
        // The delivery decision (S4/IA). A migrating document maps its v2
        // `destination` and flags; anything current reads the v3 fields and
        // defaults onto the fresh shape, which always has somewhere to go.
        if migratesDelivery {
            let delivered =
                (try? container.decode(CaptureDestination.self, forKey: .destination))
                ?? CaptureDestination.storedFallback
            let rawCopyAfter = (try? container.decode(Bool.self, forKey: .copyAfterCapture)) ?? false
            let rawSaveAfter = (try? container.decode(Bool.self, forKey: .saveAfterCapture)) ?? false
            switch delivered {
            case .clipboard:
                // copyToClipboard = (dest == .clipboard) || copyAfterCapture,
                // and the clipboard clauses the OR's first term.
                self.copyToClipboard = true
                self.saveToFile = rawSaveAfter
                self.folder = Self.defaultDestinationFolder
            case .folder(let path):
                self.copyToClipboard = rawCopyAfter
                // saveToFile = (dest == .folder) || saveAfterCapture,
                // and the folder destination settles the first term.
                self.saveToFile = true
                self.folder = Self.sanitisedFolder(path)
            }
        } else {
            self.copyToClipboard = (try? container.decode(Bool.self, forKey: .copyToClipboard)) ?? false
            self.saveToFile = (try? container.decode(Bool.self, forKey: .saveToFile)) ?? true
            self.folder = Self.sanitisedFolder(
                (try? container.decode(String.self, forKey: .folder)) ?? Self.defaultDestinationFolder)
        }
        // Encode and assignment guards can never store both flags off — but
        // a hand-edited v3 blob can, and decode is no didSet: the invariant
        // is re-asserted here so a capture always has somewhere to go.
        if !(self.copyToClipboard || self.saveToFile) { self.copyToClipboard = true }
        let rawPrefix = try? container.decode(String.self, forKey: .fileNamePrefix)
        self.fileNamePrefix = Self.sanitisedPrefix(rawPrefix)
        self.downscaleMode =
            (try? container.decode(CaptureDownscale.Mode.self, forKey: .downscaleMode)) ?? .off
        let rawMaxSaveWidth = try? container.decode(Int.self, forKey: .maxSaveWidth)
        self.maxSaveWidth = Self.clampedSaveWidth(rawMaxSaveWidth ?? Self.defaultMaxSaveWidth)
        let rawTemplate = try? container.decode(String.self, forKey: .fileNameTemplate)
        self.fileNameTemplate = Self.sanitisedTemplate(rawTemplate)
        if migratesTemplate, Self.storedTheOldDefault(rawTemplate) {
            self.fileNameTemplate = Self.defaultFileNameTemplate
        }
        let rawBackdropPadding = try? container.decode(Int.self, forKey: .backdropPadding)
        self.backdropPadding = CaptureBackdrop.clampedPadding(rawBackdropPadding ?? 0)
        let rawBackdropCornerRadius = try? container.decode(Int.self, forKey: .backdropCornerRadius)
        self.backdropCornerRadius = CaptureBackdrop.clampedCornerRadius(rawBackdropCornerRadius ?? 0)
        self.backdropShadow = (try? container.decode(Bool.self, forKey: .backdropShadow)) ?? false
        self.backdropBackground =
            (try? container.decode(CaptureBackdropBackground.self, forKey: .backdropBackground)) ?? .none
        let rawBackdropInset = try? container.decode(Int.self, forKey: .backdropInset)
        self.backdropInset = CaptureBackdrop.clampedInset(rawBackdropInset ?? 0)
        self.backdropAutoBalance = (try? container.decode(Bool.self, forKey: .backdropAutoBalance)) ?? false
        // One is the shadow this backdrop always drew, so an old blob's
        // stored shadow keeps its pixels; the dial only moves once a build
        // that has it writes one.
        let rawShadowStrength = try? container.decode(Double.self, forKey: .backdropShadowStrength)
        self.backdropShadowStrength = CaptureBackdrop.clampedShadowStrength(rawShadowStrength ?? 1)
        self.backdropWallpapers = Self.sanitisedWallpapers(
            (try? container.decode([String].self, forKey: .backdropWallpapers)) ?? []
        )
        self.backdropPresets =
            (try? container.decode([CaptureBackdropPreset].self, forKey: .backdropPresets)) ?? []
        self.showAreaLoupe = (try? container.decode(Bool.self, forKey: .showAreaLoupe)) ?? true
        self.showAreaGuides = (try? container.decode(Bool.self, forKey: .showAreaGuides)) ?? true
        // The three shadow-geometry dials (B4/R1), appended after everything
        // else: an older blob decodes them at the shipped shadow's look,
        // which is exactly what the build without the dials composed with.
        self.backdropShadowAngle = CaptureBackdrop.clampedShadowAngle(
            (try? container.decode(Double.self, forKey: .backdropShadowAngle))
                ?? CaptureBackdrop.shippedShadowAngle)
        self.backdropShadowDistance = CaptureBackdrop.clampedShadowDistance(
            (try? container.decode(Double.self, forKey: .backdropShadowDistance))
                ?? CaptureBackdrop.shippedShadowDistance)
        self.backdropShadowDiffusion = CaptureBackdrop.clampedShadowDiffusion(
            (try? container.decode(Double.self, forKey: .backdropShadowDiffusion))
                ?? CaptureBackdrop.shippedShadowDiffusion)
        // The blur (background-tool S2/S3): a blob written before it reads
        // its look from the retired switch and the retired Blurred category.
        let source = CaptureBackdropBlur.migrated(
            background: backdropBackground,
            blur: (try? container.decode(CaptureBackdropBlur.self, forKey: .backdropBlur)) ?? .none,
            legacySwitch: (try? container.decode(Bool.self, forKey: .backdropBackgroundBlur)) ?? false)
        self.backdropBackground = source.background
        self.backdropBlur = source.blur
        // The ratio and alignment (backdrop-ratio S4), appended after
        // everything else: an older blob — or a value from a newer build this
        // one cannot read — decodes Auto + centre, the look it composed with.
        self.backdropRatio =
            (try? container.decode(CaptureBackdropRatio.self, forKey: .backdropRatio)) ?? .auto
        self.backdropAlignment =
            (try? container.decode(CaptureBackdropAlignment.self, forKey: .backdropAlignment)) ?? .center
    }

    /// Builds a capture file name: `<prefix>-<YYYY>-<MM>-<DD>-at-<HH>-<MM>-<SS>`
    /// `.<ext>`, for example `Stare-2026-11-21-at-14-05-33.png` — or, when a
    /// template is set (T10/S17), the template with its tokens substituted.
    ///
    /// - Parameters:
    ///   - app: the frontmost app's name when the caller knows it; `nil`
    ///     means unavailable, which refuses `{app}` and produces today's
    ///     name instead of a name with a hole in it.
    ///   - display: the capture's display name when the caller knows it;
    ///     `nil` refuses `{display}` exactly as `app` does.
    ///
    /// Invariant: no character needing escaping can appear, and the name is
    /// always one component of the destination folder. Substitute values keep
    /// only the safe character set (so no path separator survives) and never
    /// begin with a dot (so the name is never Finder-hidden) and the
    /// extension is appended — at most once, never doubled when the rendered
    /// template already ends in it — so the rendered name is never exactly
    /// `.` or `..`. A template can rename the capture inside the folder but
    /// cannot move it out of it or hide it. The same date, app, display,
    /// template and format always produce the same name.
    public func fileName(
        at date: Date,
        calendar: Calendar = .current,
        app: String? = nil,
        display: String? = nil
    ) -> String {
        guard !fileNameTemplate.isEmpty,
            // The empty case is not dead: a template the user cleared after
            // the version stamp (and every unusable template) stores as `""`,
            // and both must keep the legacy name byte for byte, so no
            // upgraded user's saved names change — the pre-stamp stored `""`
            // is what the S8 migration moves once, and a `""` this build
            // stored itself always carries the version, which is never
            // migrated.
            let rendered = Self.renderedTemplate(
                fileNameTemplate, date: date, calendar: calendar, app: app, display: display
            )
        else { return legacyFileName(at: date, calendar: calendar) }
        // The format's own extension is the one thing a template is never
        // doubled by: a literal template may end in ".png" because the dot is
        // a safe literal, and appending again would write "shot.png.png". A
        // rendered name that already ends in the extension is written as it
        // is — exactly one extension, and in another format the literal is
        // just the stem's tail ("shot.png" stays "shot.png.jpg" for JPEG).
        if rendered.lowercased().hasSuffix(".\(format.fileExtension)") { return rendered }
        return "\(rendered).\(format.fileExtension)"
    }

    /// Today's name, unchanged since before templates existed.
    private func legacyFileName(at date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        let year = String(format: "%04d", components.year ?? 0)
        return "\(fileNamePrefix)-\(year)-\(pad(components.month))-\(pad(components.day))"
            + "-at-\(pad(components.hour))-\(pad(components.minute))-\(pad(components.second))"
            + ".\(format.fileExtension)"
    }

    private enum TemplateSegment: Equatable {
        /// A run of safe literal characters.
        case literal(String)
        /// A known `{token}` word from `templateTokens`.
        case token(String)
    }

    /// The template's segments in order — literal runs of safe characters and
    /// known tokens — or nil when the template is unusable: an unknown or
    /// malformed token (dangling braces, empty or nested, never a known
    /// word), or a literal character outside the safe set. One scanner serves
    /// both storage-time sanitisation (`sanitisedTemplate`) and render-time
    /// substitution (`renderedTemplate`), so a template one accepts the other
    /// cannot fail — loosening one means loosening both, never a template
    /// that validates but silently falls back at render time.
    private static func parsedTemplate(_ template: String) -> [TemplateSegment]? {
        var segments: [TemplateSegment] = []
        var literal = ""
        var index = template.startIndex
        while index < template.endIndex {
            let character = template[index]
            if character == "{" {
                guard let close = template[index...].firstIndex(of: "}"),
                    close > template.index(after: index),
                    // No nested opening brace inside the token.
                    template[template.index(after: index)..<close].allSatisfy({ $0 != "{" }),
                    templateTokens.contains(String(template[template.index(after: index)..<close]))
                else { return nil }
                if !literal.isEmpty {
                    segments.append(.literal(literal))
                    literal = ""
                }
                segments.append(.token(String(template[template.index(after: index)..<close])))
                index = template.index(after: close)
            } else {
                if !isSafeLiteral(character) { return nil }
                literal.append(character)
                index = template.index(after: index)
            }
        }
        if !literal.isEmpty { segments.append(.literal(literal)) }
        return segments
    }

    /// The template with every `{token}` substituted, or nil when the
    /// template cannot be honoured: an unknown or malformed token, or a token
    /// whose value is missing, refuses the whole template.
    private static func renderedTemplate(
        _ template: String,
        date: Date,
        calendar: Calendar,
        app: String?,
        display: String?
    ) -> String? {
        guard let segments = parsedTemplate(template) else { return nil }
        var rendered = ""
        for segment in segments {
            switch segment {
            case .literal(let text):
                rendered += text
            case .token(let token):
                switch token {
                case "date":
                    let components = calendar.dateComponents([.year, .month, .day], from: date)
                    func pad(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
                    let year = String(format: "%04d", components.year ?? 0)
                    rendered += "\(year)-\(pad(components.month))-\(pad(components.day))"
                case "time":
                    let components = calendar.dateComponents([.hour, .minute, .second], from: date)
                    func pad(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
                    rendered += "\(pad(components.hour))-\(pad(components.minute))-\(pad(components.second))"
                case "app":
                    guard let value = sanitisedTokenValue(app) else { return nil }
                    rendered += value
                case "display":
                    guard let value = sanitisedTokenValue(display) else { return nil }
                    rendered += value
                default:
                    return nil
                }
            }
        }
        return rendered
    }

    /// A template is stored verbatim only when every literal character is in
    /// the safe character set and every brace group is a known token — not
    /// empty, not nested, not dangling; anything else stores as `""`,
    /// today's behaviour.
    private static func sanitisedTemplate(_ template: String?) -> String {
        guard let raw = template else { return "" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, parsedTemplate(trimmed) != nil else { return "" }
        return trimmed
    }

    /// A template's literal character is safe when it is exactly one scalar
    /// from the prefix's safe set — a multi-scalar grapheme is never safe.
    private static func isSafeLiteral(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1 && safePrefixCharacters.contains(character.unicodeScalars.first!)
    }

    /// A token's substitute value keeps only the safe character set and must
    /// be non-empty: anything unsafe is dropped character by character, and
    /// an empty result means the value is unavailable, refusing the template.
    /// A value that begins with a dot is unsafe the same way: wherever the
    /// token sits, a dot-leading value at the template's start would render a
    /// dot-prefixed file name, which Finder hides — so an all-dots (or any
    /// dot-leading) value refuses the whole template and falls back to
    /// today's prefix name.
    private static func sanitisedTokenValue(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        let safe = String(value.unicodeScalars.filter { safePrefixCharacters.contains($0) })
        guard !safe.isEmpty, !safe.hasPrefix(".") else { return nil }
        return safe
    }

    /// The given prefix when it is entirely safe, otherwise `defaultPrefix`.
    private static func sanitisedPrefix(_ prefix: String?) -> String {
        guard let prefix, !prefix.isEmpty,
            prefix.unicodeScalars.allSatisfy({ safePrefixCharacters.contains($0) })
        else { return defaultPrefix }
        return prefix
    }

    /// A saved width is never allowed to degrade to nothing: below 1 (a
    /// typo, a garbage blob) it floors at 1 pixel. There is no upper bound —
    /// a limit larger than the capture is a no-op by the never-upscale rule.
    private static func clampedSaveWidth(_ width: Int) -> Int {
        max(1, width)
    }
}

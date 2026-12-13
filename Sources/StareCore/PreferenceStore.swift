import CoreFoundation
import Darwin
import Foundation

/// Read/write seam over the host persistence layer, so app preferences can be
/// tested against an in-memory store instead of `UserDefaults`. The raw
/// `object`/`set` pair is the only contract; the typed conveniences below add
/// the default-on-mismatch behaviour every caller relies on.
public protocol PreferenceStore: AnyObject {
    /// Raw stored value for `key`, or nil when nothing is stored.
    func object(forKey key: String) -> Any?
    /// Stores `value` under `key`; nil removes the key.
    func set(_ value: Any?, forKey key: String)
}

public extension PreferenceStore {
    /// Stored boolean for `key`, or `defaultValue` when the key is absent or
    /// holds a value that is not a boolean. A number stored as a double is not
    /// a boolean, so it yields `defaultValue` instead of its truthiness.
    func bool(forKey key: String, default defaultValue: Bool) -> Bool {
        guard let number = object(forKey: key) as? NSNumber, Self.isBoolean(number) else {
            return defaultValue
        }
        return number.boolValue
    }

    /// Stored double for `key`, or `defaultValue` when the key is absent or
    /// holds a value that is not a number. Booleans are numbers to the host
    /// persistence layer, so they are rejected here: `double(forKey:)` on a
    /// boolean key must yield `defaultValue`, never 0 or 1.
    func double(forKey key: String, default defaultValue: Double) -> Double {
        guard let number = object(forKey: key) as? NSNumber, !Self.isBoolean(number) else {
            return defaultValue
        }
        return number.doubleValue
    }

    /// Distinguishes a stored boolean from the numeric values that share the
    /// same `NSNumber` representation in `UserDefaults`.
    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    /// Stored string for `key`, or nil when the key is absent or holds a value
    /// that is not a string.
    func string(forKey key: String) -> String? {
        object(forKey: key) as? String
    }

    /// Stored data blob for `key`, or nil when the key is absent or holds a
    /// value that is not `Data`.
    func data(forKey key: String) -> Data? {
        object(forKey: key) as? Data
    }
}

/// `PreferenceStore` backed by `UserDefaults`, so the app target can hand in
/// `.standard` (or a suite) without writing an adapter.
public final class UserDefaultsPreferenceStore: PreferenceStore {
    private let defaults: UserDefaults

    /// Wraps `defaults`; defaults to the standard domain.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func object(forKey key: String) -> Any? {
        defaults.object(forKey: key)
    }

    public func set(_ value: Any?, forKey key: String) {
        defaults.set(value, forKey: key)
    }
}

/// The machine's boot instant (T10/S11), read from `sysctl kern.boottime`.
/// A drawing session is stored tagged with this instant, so a session written
/// before a restart is discarded at the next launch instead of being restored
/// into a different boot: the restart is where a stored session's lifetime
/// ends.
public enum BootClock {
    /// The instant this macOS session started, or nil when the kernel call
    /// fails. nil means "tagging is impossible", so nothing is written — an
    /// untagged session could otherwise survive a restart and be restored
    /// into the wrong boot.
    public static func current() -> Date? {
        var boottime = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &boottime, &size, nil, 0) == 0 else { return nil }
        return Date(
            timeIntervalSince1970: Double(boottime.tv_sec) + Double(boottime.tv_usec) / 1_000_000
        )
    }
}

/// The versioned session archive (T10/S11): what was drawn per display (the
/// committed, non-transient marks) and the boards' pages per display, tagged
/// with the machine's boot instant so a restart discards it. Decoding is
/// all-or-nothing at the archive level: a corrupt payload loads as nil, which
/// is exactly a fresh launch — the app never fails because of the archive and
/// never silently paints someone else's partial document.
public struct SessionArchive: Codable, Equatable, Sendable {
    /// Versioned storage key holding the JSON archive.
    public static let storageKey = "session.archive.v1"

    /// The boot the archive was written in. `BootSessionStore.save` stamps
    /// this; readers discard an archive whose stamp is not the running boot.
    public var bootTime: Date
    /// The drawing's marks. Current builds keep ONE entry under
    /// `drawingStorageKey`; older builds wrote one entry per display id, read
    /// once through `sharedDrawing(preferring:)` and retired on the next save.
    public var displays: [String: [PersistedStroke]]
    /// The board's pages. Since the single-board rule (board-single-display)
    /// one board entry sat under `boardStorageKey`, and older builds wrote one
    /// entry per display id. SINCE T7/S10 the board's real home is the
    /// DURABLE key (`BoardDurableStore`); the map here is only ever a
    /// LEGACY home now — read once for the first-read adoption, and never
    /// written by the current save (the save leaves unadopted legacy entries
    /// untouched and takes the adopted ones out as their durable copies
    /// land).
    public var boards: [String: PersistedBoard]

    /// The stable key the one board entry is stored under — never a display
    /// id, so a board keeps its identity whatever display it sat on.
    public static let boardStorageKey = "board"

    public init(bootTime: Date = Date(), displays: [String: [PersistedStroke]], boards: [String: PersistedBoard]) {
        self.bootTime = bootTime
        self.displays = displays
        self.boards = boards
    }

    /// The stable key the one drawing is stored under in `displays` — never a
    /// display id, so the drawing mode shows the same marks whatever display
    /// it opens on (board-single-display L2: "una sola pizarra y dibujo").
    public static let drawingStorageKey = "drawing"

    /// The one drawing: the stable entry when there is one (an emptied
    /// drawing stays empty), else a legacy per-display entry an older build
    /// wrote — the opening display's own first, else the first non-empty one
    /// in key order. nil when the archive holds no drawing at all.
    public func sharedDrawing(preferring displayKey: String?) -> [PersistedStroke]? {
        if let shared = displays[Self.drawingStorageKey] { return shared }
        if let displayKey, let own = displays[displayKey], !own.isEmpty { return own }
        return displays.keys.sorted().lazy.compactMap { displays[$0] }.first { !$0.isEmpty }
    }

    /// Stores the one drawing under the stable key and retires every legacy
    /// per-display entry it supersedes.
    public mutating func storeSharedDrawing(_ strokes: [PersistedStroke]) {
        displays = [Self.drawingStorageKey: strokes]
    }
}

/// The boot-scoped seam over `PreferenceStore` for the session archive
/// (T10/S11). Cheap and safe by contract: every operation either does its
/// small job or does nothing — a failed encode or an unknown boot instant
/// leaves the store untouched and the calling session working.
public final class BootSessionStore {
    /// The archive is only restored when its stamp names the running boot;
    /// clock adjustments inside one boot never reach a minute, and a restart
    /// is hours away at the very least.
    private static let bootTolerance: TimeInterval = 60

    private let store: PreferenceStore
    private let bootTime: () -> Date?
    /// The DURABLE board store (T7/S10): the one non-boot-scoped home the
    /// board's pages live in. Backed by the SAME `PreferenceStore` this
    /// archive uses, under its own storage key — an in-memory test store
    /// keeps both isolated together, and the production standard domain
    /// keeps them neighbours.
    public let boardStore: BoardDurableStore

    /// Reads and writes the archive through `store`, tagging and gating by
    /// `bootTime`. The defaults are the production path: the app's standard
    /// domain and the real boot clock.
    public init(store: PreferenceStore = UserDefaultsPreferenceStore(), bootTime: @escaping () -> Date? = BootClock.current) {
        self.store = store
        self.bootTime = bootTime
        self.boardStore = BoardDurableStore(store: store)
    }

    /// The archive stored for the running boot, or nil when nothing is valid:
    /// no key, an undecodable payload, an unknown boot instant, or a stamp
    /// from an earlier boot. nil always behaves like a fresh launch.
    public func load() -> SessionArchive? {
        guard let current = bootTime(),
              let data = store.data(forKey: SessionArchive.storageKey),
              let archive = try? JSONDecoder().decode(SessionArchive.self, from: data),
              abs(archive.bootTime.timeIntervalSince(current)) < Self.bootTolerance
        else { return nil }
        return archive
    }

    /// Stores `archive` stamped with the current boot instant. Skipped, never
    /// thrown, when the boot instant is unknown or the archive cannot be
    /// encoded: a failed save leaves the in-memory session exactly as it was.
    public func save(_ archive: SessionArchive) {
        guard let bootTime = bootTime() else { return }
        var stamped = archive
        stamped.bootTime = bootTime
        guard let data = try? JSONEncoder().encode(stamped) else { return }
        store.set(data, forKey: SessionArchive.storageKey)
    }

    /// Removes the stored archive entirely, so the next launch starts empty.
    /// The board's DURABLE home is NOT touched here: the archive's lifetime is
    /// one boot, but the board must outlive the machine's restart (T7/S10).
    /// A caller that wants both gone — which the controller's own
    /// exclusion path runs against each store directly.
    public func drop() {
        store.set(nil, forKey: SessionArchive.storageKey)
    }
}

/// The board's durable home (S10/T7): the board's stored form — pages, marks,
/// backgrounds, pan, zoom, image records and layer order, one `PersistedBoard`
/// — lives under a key that is NOT boot-scoped, so a machine restart starts
/// the whiteboard where the last boot left it, exactly like a quit already
/// did. Before this key existed the board was written inside the boot archive
/// and a restart could never see it again; the ONE adoption from that archive
/// key is the controller's job (`OverlayController.board(for:)` and its
/// `saveSession`), and this store is only the plain seam under it.
///
/// SAFETY RULES the reader and writer rely on:
///   - This store is INDEPENDENT of the boot archive's decode: a corrupt or
///     foreign board payload decodes as nil — one fresh board — and can
///     never make the drawing overlay's own restore
///     (`BootSessionStore.load`) fail. The archive stays all-or-nothing
///     about itself.
///   - A fresh install holds no key and opens exactly the fresh board every
///     earlier build opened.
///   - Writes are the same cheap-or-nothing contract the archive has: a
///     failed encode leaves whatever was stored, and the in-memory board the
///     session holds is never escalated out of it.
public final class BoardDurableStore {
    /// Versioned storage key, given deliberately its own number: the
    /// archive's `session.archive.v1` and its `board` entry are different
    /// documents, and this one has a different lifetime (no boot gate).
    public static let storageKey = "board.durable.v1"

    private let store: PreferenceStore

    /// Reads and writes the durable board through `store`; the production
    /// default is the app's standard domain.
    public init(store: PreferenceStore = UserDefaultsPreferenceStore()) {
        self.store = store
    }

    /// The stored board, or nil when nothing valid lives under the key: no
    /// data, or a payload that does not decode. nil always builds a fresh
    /// board and never poisons the drawing overlay's own restore.
    public func load() -> PersistedBoard? {
        guard let data = store.data(forKey: Self.storageKey),
            let board = try? JSONDecoder().decode(PersistedBoard.self, from: data)
        else { return nil }
        return board
    }

    /// Stores `board` under the durable key. Skipped, never thrown, when the
    /// board cannot be encoded: a failed save keeps the in-memory board
    /// exactly as it was and leaves the stored one standing, so the next
    /// restore at worst repeats the previous state.
    public func save(_ board: PersistedBoard) {
        guard let data = try? JSONEncoder().encode(board) else { return }
        store.set(data, forKey: Self.storageKey)
    }

    /// Removes the durable board — the disable path of the persisted switch.
    /// Nothing else drops this key: the archive's `drop` deliberately does
    /// not.
    public func drop() {
        store.set(nil, forKey: Self.storageKey)
    }
}

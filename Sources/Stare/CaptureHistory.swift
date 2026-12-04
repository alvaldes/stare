import AppKit
import Combine
import Foundation
import ImageIO
import StareCore

/// One entry of the persisted capture history (T2a/S2a): the metadata the
/// panel's line shows and the file name the image loads from. Newest-first
/// ordering is the array order the store keeps.
struct PersistedCaptureEntry: Codable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let pixelWidth: Int
    let pixelHeight: Int
    /// PNG file name inside the store's captures folder.
    let fileName: String
}

/// The stored form of `index.json` (T7/S10, pinning): the entries the panel
/// lists, and the PINNED file names — every capture-history file name a
/// board layer names — whose PNG files must outlive the cap and a Clear.
///
/// The decode is tolerant of the older shape, which was a BARE array of
/// entries (T2a's codec): an index written before pinning existed decodes as
/// `pinnedFileNames = []` — nothing pinned — and loses no entry over the new
/// field. That is the safety rule the reader relies on: the pin bookkeeping
/// is additive, so an app that just took T7 can never make an older index
/// unreadable-by-us nor read its entries differently.
struct PersistedCaptureIndex: Codable, Equatable {
    /// Every capture the panel lists, newest first.
    var entries: [PersistedCaptureEntry]
    /// The capture-history file names a board layer names.
    var pinnedFileNames: Set<String>

    init(entries: [PersistedCaptureEntry], pinnedFileNames: Set<String> = []) {
        self.entries = entries
        self.pinnedFileNames = pinnedFileNames
    }

    init(from decoder: Decoder) throws {
        // The old shape: one array of entries, nothing else. It decodes with
        // nothing pinned, then the store operates on it like any other index.
        if let entries = try? decoder.singleValueContainer().decode([PersistedCaptureEntry].self) {
            self.init(entries: entries, pinnedFileNames: [])
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            entries: try container.decode([PersistedCaptureEntry].self, forKey: .entries),
            pinnedFileNames: (try? container.decode(Set<String>.self, forKey: .pinnedFileNames)) ?? [])
    }
}

/// The persisted capture history (T2a/S2a): every finished capture, newest
/// first, capped at 50, stored under a Stare-owned folder in Application
/// Support — one `index.json` beside a `captures/` folder of PNG files.
///
/// The store never breaks a capture: every operation either does its small
/// job or does nothing, and a failed write keeps the capture in memory for
/// the session only (it is not persisted, so a fresh store never sees it)
/// while the failure is logged. A corrupt or partial index loads as empty,
/// and entries whose file went missing are dropped at load, so the panel can
/// never offer a capture it cannot hand out.
final class CaptureHistoryStore {
    /// The history keeps the newest 50 captures (S2a).
    static let maxEntries = 50

    /// The one store the app runs on. The ⌥⇧I panel and the Settings pane both
    /// read the history, and a Clear in one has to be the same history the
    /// other sees: two stores on the same directory diverge in memory (each
    /// caches images and an index) until each re-reads disk, so a capture
    /// cleared in Settings could still sit in an open panel. Tests build their
    /// own store on a throwaway directory and never touch this one.
    static let shared = CaptureHistoryStore()

    /// The store's root: `…/Application Support/Stare/CaptureHistory` in the
    /// production path. Overridable for tests.
    let directory: URL

    private var capturesDirectory: URL {
        directory.appendingPathComponent("captures", isDirectory: true)
    }
    private var indexURL: URL {
        directory.appendingPathComponent("index.json")
    }

    /// Every capture, newest first.
    private(set) var entries: [PersistedCaptureEntry] = []
    /// SAFETY RULE (T7/S10) — the pin: a board layer names its pixels by file
    /// name (`BoardImageSource.captureHistory`), and that file must outlive
    /// everything that would otherwise delete it. A PINNED file name
    ///   - is skipped by the cap's eviction (`pruneToCap` steps over it —
    ///     unpinned entries past it give way instead),
    ///   - survives `clear()` (its PNG stays on disk with the name recorded
    ///     here, even though the entry left the list),
    ///   - refuses `remove(_:)` (the panel's Delete — the pixels are still
    ///     somebody's work),
    ///   - and is dropped ONLY by the board's own reconciliation
    ///     (`setPinned(fileNames:)` with the current board's names), which is
    ///     how a layer that went away stops holding its capture.
    ///
    /// The set rides the persisted index (`PersistedCaptureIndex`), so pinning
    /// survives a restart together with the board it serves; an index without
    /// the field decodes as nothing pinned and loses no entry over it.
    private var pinnedFileNames: Set<String> = []
    /// Images of captures added this session (and lazily loaded ones), so a
    /// capture whose file write failed still has an image to hand out and a
    /// re-open panel does not re-read every file at once.
    private var imageCache: [UUID: CGImage] = [:]
    /// The reduced decodes a grid cell draws (S8), one per entry AND per
    /// requested pixel size — the inner key is the size, so two surfaces that
    /// read the same capture at two widths never fight over one slot.
    /// Eagerly evicted at every site `imageCache` is (rewrite, remove, clear,
    /// the cap and the load's drops), never aged out lazily.
    private var thumbnailCache: [UUID: [Int: CGImage]] = [:]

    /// Creates the store at `directory` (default: the app's Application
    /// Support, `Stare/CaptureHistory`), tolerating anything already there:
    /// a corrupt or partial index loads as empty and the next add rewrites it.
    init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectory()
        createDirectoriesIfNeeded()
        loadIndex()
    }

    /// The production directory: a Stare-owned folder in Application Support.
    static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let bundle = Bundle.main.bundleIdentifier ?? "dev.alvaldes.stare"
        return base
            .appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent("CaptureHistory", isDirectory: true)
    }

    private func createDirectoriesIfNeeded() {
        do {
            try FileManager.default.createDirectory(at: capturesDirectory, withIntermediateDirectories: true)
        } catch {
            // An unusable captures folder (a file in the way, a read-only
            // disk) is a write-failure session: adds keep their captures in
            // memory and log, exactly like any other write failure.
            Diag.log("capture history: captures folder unavailable: \(error)")
        }
    }

    /// Records one finished capture (T2a): writes the PNG beside the index,
    /// prepends the entry, and prunes past the newest 50, deleting the
    /// evicted files. A failed write still returns the entry — the capture
    /// stays in memory for the session — and logs instead of throwing.
    @discardableResult
    func add(_ image: CGImage, date: Date = Date()) -> PersistedCaptureEntry {
        let entry = PersistedCaptureEntry(
            id: UUID(),
            date: date,
            pixelWidth: image.width,
            pixelHeight: image.height,
            fileName: "\(UUID().uuidString).png"
        )
        imageCache[entry.id] = image

        let persisted: Bool
        if let data = CaptureFile.data(for: image, format: .png) {
            do {
                try data.write(to: capturesDirectory.appendingPathComponent(entry.fileName))
                persisted = true
            } catch {
                Diag.log("capture history: png write failed: \(error)")
                persisted = false
            }
        } else {
            Diag.log("capture history: png encoding failed")
            persisted = false
        }

        entries.insert(entry, at: 0)
        if persisted {
            // The cap runs BEFORE the write, so the index on disk is the one
            // the in-memory list already is (the eviction deleted its files;
            // listing them would rely solely on load's self-healing).
            pruneToCap()
            persistIndex()
        }
        return entry
    }

    /// The image of `entry`, from the session cache or the stored file, or
    /// nil when the file is gone (a corrupt entry the index kept).
    func image(for entry: PersistedCaptureEntry) -> CGImage? {
        if let cached = imageCache[entry.id] { return cached }
        guard let url = capturedFileURL(for: entry.fileName) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        imageCache[entry.id] = image
        return image
    }

    /// The image a stored file NAME resolves to — the route a restored board
    /// image layer takes (board persistence S3/S4): the layer's record
    /// carries the capture's file name, and the restore asks here for
    /// the pixels behind it. Two answers:
    ///   - the normal one, an entry in the index whose file decodes; and
    ///   - the PIN fallback (T7/S10): a name a Clear already took out of the
    ///     list but whose file still sits in the captures folder because a
    ///     board layer pins it. Decoded straight from the file — the panel
    ///     never lists it, so it never gains a thumbnail, and the decode is
    ///     not cached (an entry-less name has no per-id cache slot).
    /// Answers nil — and the layer is skipped — when the name is not one an
    /// entry holds AND is not pinned (the capture evicted past the cap of 50,
    /// never pinned, the history cleared without a pin), a name that leaves
    /// the captures folder, or the file is gone. Every miss is logged, so a
    /// skipped layer names its reason.
    func image(forFileName fileName: String) -> CGImage? {
        if let entry = entries.first(where: { $0.fileName == fileName }) {
            guard let image = image(for: entry) else {
                Diag.log("capture history: image file unreadable; file=\(fileName)")
                return nil
            }
            return image
        }
        guard pinnedFileNames.contains(fileName),
            let url = capturedFileURL(for: fileName),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            Diag.log("capture history: image not in the index; file=\(fileName)")
            return nil
        }
        Diag.log("capture history: image resolved through the pin; file=\(fileName)")
        return image
    }

    /// The reduced read a cell draws (S8): a decode of `entry`'s stored file
    /// at `maxPixelSize` — the longest edge in pixels — built with ImageIO's
    /// own downscale (`CGImageSourceCreateThumbnailAtIndex`), so drawing a
    /// small box never rasterizes the whole capture first. Cached per entry
    /// AND per size. The full read (drags, the pick, the context menu) stays
    /// on `image(for:)`, because those hand out the real capture.
    ///
    /// The cache is invalidated wherever `imageCache` is, for the same
    /// reason: a rewrite evicts the entry's thumbnails so the next read is a
    /// fresh decode of the file that is NOW on disk (the open-sheet rule —
    /// stale small pixels are stale pixels all the same), and remove, clear
    /// and the cap's evictions drop them with the files they belong to.
    ///
    /// A file that cannot be decoded falls back to the session image cache: a
    /// capture whose PNG write failed exists only in memory, and the store's
    /// promise is that no entry ever loses its pixels because a smaller read
    /// asked first. Those full pixels are handed out unwritten into a
    /// thumbnail slot — the fallback is a size the cache never saw.
    func thumbnail(for entry: PersistedCaptureEntry, maxPixelSize: Int) -> CGImage? {
        let size = max(1, maxPixelSize)
        if let cached = thumbnailCache[entry.id]?[size] { return cached }
        guard let url = capturedFileURL(for: entry.fileName),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return sessionImage(for: entry) }
        // Always a reduced decode straight from the file — even a thumbnail
        // that would match the file's own size is drawn once, by ImageIO,
        // never by decoding the whole capture into memory in disguise.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return sessionImage(for: entry)
        }
        thumbnailCache[entry.id, default: [:]][size] = image
        return image
    }

    /// The session-only pixels behind an entry whose file cannot be decoded
    /// (a failed write, a vanished file). Not stored into `thumbnailCache`:
    /// the cache's key is the read that DECODED, and a session pixel set is
    /// not a decode of a file at any size.
    private func sessionImage(for entry: PersistedCaptureEntry) -> CGImage? {
        imageCache[entry.id]
    }

    /// The validated URL of `entry`'s stored file (S2), or nil: only for a
    /// file name the hostile-name rule admits AND a file that actually exists
    /// on disk. The context menu's file actions read this — an item is
    /// offered only when there is a real URL behind it, so an offered item
    /// can never fail to find its file.
    func fileURL(for entry: PersistedCaptureEntry) -> URL? {
        guard let url = capturedFileURL(for: entry.fileName),
              FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url
    }

    /// Removes ONE entry (S2, the context menu's Delete): the entry leaves
    /// the in-memory array, its stored PNG is deleted, its session cache is
    /// dropped, and the persisted index is rewritten so a fresh store never
    /// lists it. The deletion goes through `capturedFileURL` and operates on
    /// the store's OWN in-list copy — a fake or hostile argument can only
    /// ever delete a file directly inside the captures folder.
    ///
    /// SAFETY RULE (T7/S10): a PINNED entry refuses. Its pixels are what a
    /// board layer names, so a Delete click that took them would kill the
    /// layer's work while its page still stands — the panel offers Delete
    /// disabled exactly for that reason. It comes back to normal rule as soon
    /// as the board stops naming it (the board's own reconciliation).
    @discardableResult
    func remove(_ entry: PersistedCaptureEntry) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else {
            Diag.log("capture history: remove ignored; not stored")
            return false
        }
        guard !pinnedFileNames.contains(entries[index].fileName) else {
            Diag.log("capture history: remove refused; pinned by a board layer; file=\(entries[index].fileName)")
            return false
        }
        let removed = entries.remove(at: index)
        imageCache.removeValue(forKey: removed.id)
        thumbnailCache[removed.id] = nil
        deleteStoredFile(for: removed)
        persistIndex()
        Diag.log("capture history: removed entries=\(entries.count)")
        return true
    }

    /// Empties the history and deletes the stored captures with it (S2a):
    /// every file in the captures folder, the index, and the session cache.
    ///
    /// SAFETY RULE (T7/S10), the one exception that keeps a board's work
    /// alive: a PINNED file does NOT go — its entry leaves the list (the
    /// panel and the Settings pane really do empty), but its PNG stays in the
    /// captures folder and its name stays recorded in the persisted index, so
    /// the board's restore still finds pixels behind the layer that names it.
    /// The file's day comes when the board stops naming the layer, which is
    /// `setPinned(fileNames:)`'s own work. The index itself must therefore
    /// LIVE through a clear now — it is the only home the pin set has.
    func clear() {
        let pinned = pinnedFileNames
        entries.removeAll()
        imageCache.removeAll()
        thumbnailCache.removeAll()
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: capturesDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        for url in contents {
            guard !pinned.contains(url.lastPathComponent) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
        persistIndex()
    }

    // MARK: Board pinning (T7/S10)

    /// Whether `entry`'s file is pinned by a board layer right now — the read
    /// the panel's Delete affordances run before offering a destructive
    /// action on a capture the board still names.
    func isPinned(_ entry: PersistedCaptureEntry) -> Bool {
        pinnedFileNames.contains(entry.fileName)
    }

    /// Reconciles the pin set with the file names the CURRENT board names.
    /// This is a REPLACE, never an accumulate: the set ends exactly `names`,
    /// so a layer that went away (removed, its page deleted, the board closed
    /// over a different board, its restore skipped the layer) stops holding
    /// its capture, and pins a board carried two generations of sources can
    /// never pile up (two boards worth of names). Names both sides agree on
    /// change nothing.
    ///
    /// A name going UNPINNED whose entry is still listed goes back to the
    /// normal rule on the next state change (nothing else is touched). One
    /// whose entry is NOT listed — a capture already cleared by the user —
    /// has its now-orphaned file deleted, so the captures folder never
    /// accumulates files nobody can see. The deletion goes through
    /// `capturedFileURL`, so a name that cannot live inside the captures
    /// folder never gets a URL and is dropped from the pin set instead.
    func setPinned(fileNames: Set<String>) {
        // Only names that can resolve INSIDE the captures folder are held:
        // the hostile-name rule is the store's own, applied at the door.
        let admitted = Set(fileNames.compactMap { fileName -> String? in
            capturedFileURL(for: fileName) != nil ? fileName : nil
        })
        guard admitted != pinnedFileNames else { return }
        let unpinned = pinnedFileNames.subtracting(admitted)
        pinnedFileNames = admitted
        persistIndex()
        for orphan in unpinned where !entries.contains(where: { $0.fileName == orphan }) {
            // An entry-less orphan: a file the panel can never list but the
            // captures folder still holds. It served its board; gone now.
            if let url = capturedFileURL(for: orphan), FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
                Diag.log("capture history: unpinned orphan file deleted; file=\(orphan)")
            }
        }
        Diag.log("capture history: pins reconciled pinned=\(pinnedFileNames.count) unpinned=\(unpinned.count)")
    }


    // MARK: In-place rewrite (editor-save-in-place S2)

    /// The ONE announcement an in-place rewrite makes (editor-save-in-place,
    /// the Settings pane's half): the store is not observable, and a surface
    /// standing open cannot see an edit save otherwise — the rewritten entry
    /// row is VALUE-EQUAL (same id, same date; a cropless save changes
    /// nothing else), so only a re-key from a fresh revision could re-read
    /// it. A successful rewrite carries the rewritten entry (now at the
    /// front); a failed one announces nothing. The Settings history pane
    /// re-reads on exactly this, running the same revision bump its Clear
    /// re-read already uses — one announcement from the one store every
    /// surface reads, no second observation system.
    let rewriteAnnounced = PassthroughSubject<PersistedCaptureEntry, Never>()

    /// The entry whose session-cached image IS `image` — the one the history
    /// sheet's Edit hands the editor (the panel loads through `image(for:)`,
    /// which returns the cached instance), so the one legitimate match is
    /// that same instance: no pixel scanning, no guessing for an image the
    /// store has never handed out (an edited variant, an evicted capture),
    /// which callers treat as no entry.
    func entry(for image: CGImage) -> PersistedCaptureEntry? {
        guard let (id, _) = imageCache.first(where: { $1 === image }) else { return nil }
        return entries.first { $0.id == id }
    }

    /// Rewrites ONE entry's stored PNG in place (editor-save-in-place S2):
    /// the file keeps its name, the entry keeps its id and date, and only
    /// the pixels — and the pixel size, when the edit cropped it — change,
    /// so a save can never become a second entry or a second file. The
    /// rewritten entry then takes the position a changed capture deserves
    /// (the open-sheet rule, the owner's first report): an edit is a new
    /// version of that capture, so it moves to the FRONT of the newest-first
    /// array, in memory and in the persisted index. The session cache is
    /// EVICTED, not refreshed: the pixels the panel — and any next Edit, and
    /// the Settings pane's re-reads — read come back as a fresh decode of
    /// the file that is now on disk, so every surface answers the SAME
    /// pixels from one source. Stuffing the composed instance into the
    /// cache would keep the cached decoded pixels and the later decodes on
    /// two different stories about what the capture is (owner's report one:
    /// "aun sigo sin ver que se actualice la preview"). False means "the
    /// store does not hold that id, or the write failed" — the caller
    /// decides the fallback.
    @discardableResult
    func rewrite(entryID: UUID, with image: CGImage) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entryID }),
            let data = CaptureFile.data(for: image, format: .png)
        else {
            Diag.log("capture history: rewrite ignored; unknown entry")
            return false
        }
        do {
            try data.write(to: capturesDirectory.appendingPathComponent(entries[index].fileName))
        } catch {
            Diag.log("capture history: rewrite failed: \(error)")
            return false
        }
        let written = entries[index]
        // The move is a re-position, never a re-entry: the id, the date and
        // the file name stay the capture's own; only the pixels change —
        // and the position, to the front the newest-first order gives a
        // changed capture.
        entries[index] = PersistedCaptureEntry(
            id: written.id,
            date: written.date,
            pixelWidth: image.width,
            pixelHeight: image.height,
            fileName: written.fileName
        )
        if index != 0 {
            entries.move(fromOffsets: IndexSet(integer: index), toOffset: 0)
        }
        // The cache must not keep ANY decode from before the save: the next
        // `image(for:)` decodes the file this write just replaced, so the
        // panel cell, a re-open editor and a fresh store all agree pixel for
        // pixel. (Editor-save-in-place S2 — the store cache half of the
        // owner's first report.) The thumbnails go with it: a cached small
        // decode is a decode from before the save, and a cell that reads
        // reduced (S8) must meet the same fresh-file rule as the full read.
        imageCache.removeValue(forKey: written.id)
        thumbnailCache[written.id] = nil
        persistIndex()
        // The announcement the pane re-reads on: `entries[0]` is the
        // rewritten entry, already moved to the front. Produced on the
        // caller's thread — both production callers rewrite on the main
        // thread (the editor's seam owns that hop, the pane's own mutations
        // are main) — so a main-actor subscriber reads it as-is.
        rewriteAnnounced.send(entries[0])
        Diag.log("capture history: rewrote \(written.fileName) \(image.width)x\(image.height) front=\(index == 0 ? 0 : 1)")
        return true
    }

    // MARK: Index

    /// The stored file's URL only when `fileName` names a file directly
    /// inside the captures folder: a single path component — no separator,
    /// no `..`, no empty or dot name. A hostile index entry naming a file
    /// outside the store (`../x.png`, `a/b.png`) never gets a URL, so it is
    /// never loaded and never deleted.
    private func capturedFileURL(for fileName: String) -> URL? {
        guard !fileName.isEmpty,
              fileName == (fileName as NSString).lastPathComponent,
              fileName != ".",
              fileName != ".."
        else { return nil }
        return capturesDirectory.appendingPathComponent(fileName)
    }

    /// Deletes the stored file of `entry` — through `capturedFileURL`, so
    /// even a hostile name can only ever reach a file directly inside the
    /// captures folder.
    private func deleteStoredFile(for entry: PersistedCaptureEntry) {
        guard let url = capturedFileURL(for: entry.fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        // Tolerant load over BOTH index shapes (T2a's bare array and T7/S10's
        // entry+pin object): corrupt or partial behaves like a fresh store;
        // the next add rewrites the index. A pin the older shape never had
        // decodes as an empty set — nothing pinned — and loses no entry over
        // the new field (the safety rule the codec exists for).
        guard let loaded = try? JSONDecoder().decode(PersistedCaptureIndex.self, from: data) else {
            Diag.log("capture history: index unreadable; starting empty")
            return
        }
        // Tolerant load: an entry whose file went missing (a partial write,
        // a manual deletion) cannot hand out an image, so it leaves; an
        // entry whose `fileName` leaves the captures folder is hostile and
        // leaves with it. Hostile names are also dropped from the pin set:
        // the set is only ever admitted names.
        let valid = loaded.entries.filter { entry in
            guard let url = capturedFileURL(for: entry.fileName) else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        }
        pinnedFileNames = loaded.pinnedFileNames.filter { capturedFileURL(for: $0) != nil }
        // The cap is enforced at load too, and it already steps over pins
        // (T7/S10): unpinned entries past the 50 drop with their files, a
        // pinned one keeps its place and its file — it is somebody's live
        // board layer, not old history.
        entries = Array(valid.prefix(Self.maxEntries))
        for entry in valid.dropFirst(Self.maxEntries) {
            guard !pinnedFileNames.contains(entry.fileName) else {
                entries.append(entry)
                continue
            }
            imageCache.removeValue(forKey: entry.id)
            thumbnailCache[entry.id] = nil
            deleteStoredFile(for: entry)
        }
    }

    private func persistIndex() {
        // The index carries BOTH halves the store operates on: the entries
        // the panel lists and the pin set a board's layers rely on (T7/S10).
        guard let data = try? JSONEncoder().encode(PersistedCaptureIndex(
            entries: entries,
            pinnedFileNames: pinnedFileNames))
        else {
            Diag.log("capture history: index encoding failed")
            return
        }
        do {
            try data.write(to: indexURL)
        } catch {
            Diag.log("capture history: index write failed: \(error)")
        }
    }

    /// Evicts the OLDEST UNPINNED entries past the cap of 50 (T7/S10): the
    /// tail is walked and deletion only ever takes a name no board layer
    /// pins, so an entry past the cap that a board still names keeps both its
    /// list row and its file (the list may run past 50 while pins hold — a
    /// pinned capture is live work, not old history, and unpinning by the
    /// board's reconciliation puts it back under the normal rule).
    private func pruneToCap() {
        var survivors: [PersistedCaptureEntry] = []
        var evicted: [PersistedCaptureEntry] = []
        // Walk from the oldest back, step over pinned ones, evict unpinned
        // ones until the cap is met.
        var dropped = 0
        for entry in entries.enumerated().reversed() {
            let position = entry.offset
            if position < Self.maxEntries {
                survivors.append(entry.element)
                continue
            }
            if pinnedFileNames.contains(entry.element.fileName) {
                survivors.append(entry.element)
                continue
            }
            evicted.append(entry.element)
            dropped += 1
        }
        guard dropped > 0 || survivors.count != entries.count else { return }
        guard dropped > 0 else { return }
        entries = survivors.reversed()
        for entry in evicted {
            imageCache.removeValue(forKey: entry.id)
            thumbnailCache[entry.id] = nil
            deleteStoredFile(for: entry)
        }
    }
}

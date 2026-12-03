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
            persistIndex()
            pruneToCap()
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
    /// image layer takes (board persistence S3/S4): the layer's archive
    /// record carries the capture's file name, and the restore asks here for
    /// the pixels behind it. Answers nil — and the layer is skipped — when
    /// the name is not one an entry in the index holds (the capture evicted
    /// past the cap of 50, the history cleared), a name that leaves the
    /// captures folder, or the file itself is gone. Every miss is logged, so
    /// a skipped layer names its reason.
    func image(forFileName fileName: String) -> CGImage? {
        guard let entry = entries.first(where: { $0.fileName == fileName }) else {
            Diag.log("capture history: image not in the index; file=\(fileName)")
            return nil
        }
        guard let image = image(for: entry) else {
            Diag.log("capture history: image file unreadable; file=\(fileName)")
            return nil
        }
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
    @discardableResult
    func remove(_ entry: PersistedCaptureEntry) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else {
            Diag.log("capture history: remove ignored; not stored")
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
    func clear() {
        entries.removeAll()
        imageCache.removeAll()
        thumbnailCache.removeAll()
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: capturesDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        for url in contents {
            try? FileManager.default.removeItem(at: url)
        }
        try? FileManager.default.removeItem(at: indexURL)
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
        guard let loaded = try? JSONDecoder().decode([PersistedCaptureEntry].self, from: data) else {
            // Corrupt or partial index: behave like a fresh store; the next
            // add rewrites the index.
            Diag.log("capture history: index unreadable; starting empty")
            return
        }
        // Tolerant load: an entry whose file went missing (a partial write,
        // a manual deletion) cannot hand out an image, so it leaves; an
        // entry whose `fileName` leaves the captures folder is hostile and
        // leaves with it.
        let valid = loaded.filter { entry in
            guard let url = capturedFileURL(for: entry.fileName) else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        }
        entries = Array(valid.prefix(Self.maxEntries))
        // The cap is enforced at load too: the entries `prefix` drops leave
        // no orphan files behind, the same way `pruneToCap` evicts.
        for entry in valid.dropFirst(Self.maxEntries) {
            imageCache.removeValue(forKey: entry.id)
            thumbnailCache[entry.id] = nil
            deleteStoredFile(for: entry)
        }
    }

    private func persistIndex() {
        guard let data = try? JSONEncoder().encode(entries) else {
            Diag.log("capture history: index encoding failed")
            return
        }
        do {
            try data.write(to: indexURL)
        } catch {
            Diag.log("capture history: index write failed: \(error)")
        }
    }

    private func pruneToCap() {
        guard entries.count > Self.maxEntries else { return }
        // Entries are newest first, so the oldest ones sit at the tail: the
        // cap evicts from the back, never from the front.
        let evicted = entries[Self.maxEntries...]
        entries.removeLast(entries.count - Self.maxEntries)
        for entry in evicted {
            imageCache.removeValue(forKey: entry.id)
            thumbnailCache[entry.id] = nil
            deleteStoredFile(for: entry)
        }
    }
}

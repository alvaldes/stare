import CoreGraphics
import XCTest
@testable import Stare
@testable import StareCore

/// The History pane and the editor handoff (T3/S12). The reopen has to reuse
/// the capture card's editor path — one editor, no second implementation — so
/// the reopening pane hands the remembered capture to the history's reopen
/// hook and the overlay routes that hook through the same handoff the card
/// fires. No windows are opened: the editor handoff is a test witness.
final class CaptureHistoryPaneTests: XCTestCase {

    private func solidImage(_ width: Int, _ height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// A store on a throwaway directory, so the pane never touches the
    /// user's real history.
    private func makeStore(_ images: [(Int, Int)]) throws -> CaptureHistoryStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = CaptureHistoryStore(directory: directory)
        for (width, height) in images {
            _ = store.add(try XCTUnwrap(solidImage(width, height)))
        }
        return store
    }

    // MARK: The pane's reopen routes through the history hook

    func testOpeningAStoredCaptureHandsItToTheReopenHook() throws {
        let store = try makeStore([(10, 10)])
        let history = CaptureHistory(capacity: 2)
        var handed: CaptureHistoryEntry?
        history.onReopen = { handed = $0 }
        let pane = HistoryPane(store: store, history: history)

        let stored = try XCTUnwrap(store.entries.first)
        pane.open(stored)

        // A capture from an earlier session reopens exactly like one from this
        // one: the hook is the history's only editor path.
        XCTAssertEqual(handed?.id, stored.id)
        XCTAssertEqual(handed?.image.width, 10)
        XCTAssertEqual(handed?.image.height, 10)
        XCTAssertEqual(handed?.date, stored.date)
    }

    func testOpeningWithNoHookWiredChangesNothing() throws {
        let store = try makeStore([(10, 10)])
        let pane = HistoryPane(store: store, history: CaptureHistory(capacity: 2))

        // No reopen closure wired yet — the pane's open is a no-op, not a
        // crash, and it never removes the stored capture.
        pane.open(try XCTUnwrap(store.entries.first))
        XCTAssertEqual(store.entries.count, 1)
    }

    func testClearingThePaneEmptiesThePersistedHistory() throws {
        let store = try makeStore([(10, 10), (20, 10)])
        let pane = HistoryPane(store: store, history: CaptureHistory(capacity: 2))

        pane.clear()

        XCTAssertEqual(store.entries, [], "Clear forgets the stored history, not the session's list")
    }

    // MARK: The overlay wires the reopen through the editor handoff

    @MainActor
    func testTheOverlayWiresTheHistoryReopenToTheEditorHandoff() {
        let history = CaptureHistory(capacity: 2)
        let controller = OverlayController(
            captureService: CaptureService(),
            history: history
        )

        XCTAssertNotNil(
            history.onReopen,
            "the history pane's reopen must be wired by the overlay, or nothing in it can reopen a capture"
        )
    }

    @MainActor
    func testReopenHandsTheRememberedCaptureToTheEditorHandoff() throws {
        let history = CaptureHistory(capacity: 2)
        let composed = try XCTUnwrap(solidImage(10, 10))
        history.record(composed, at: Date())
        var handedImages: [CGImage] = []
        var handedPreferences: [CapturePreference] = []
        // Hold the controller: its reopen wiring is `[weak self]`, and a
        // controller nobody keeps would have its handoff torn down first.
        let controller = OverlayController(
            captureService: CaptureService(),
            history: history,
            editorHandoff: { image, preference in
                handedImages.append(image)
                handedPreferences.append(preference)
            }
        )
        defer { _ = controller }

        history.onReopen?(history.entries[0])

        XCTAssertEqual(handedImages.count, 1)
        // The image the editor receives is the capture as composed at
        // delivery — never a recomposition over the session's later state.
        XCTAssertTrue(handedImages[0] === composed)
        XCTAssertEqual(handedPreferences.count, 1)
        XCTAssertEqual(handedPreferences[0], .standard)
    }

    @MainActor
    func testTheEditorHandoffIsTheOneEntryTheCardAndTheHistoryShare() throws {
        let history = CaptureHistory(capacity: 2)
        let composed = try XCTUnwrap(solidImage(10, 10))
        var opened: [CGImage] = []
        let controller = OverlayController(
            captureService: CaptureService(),
            history: history,
            editorHandoff: { image, _ in
                opened.append(image)
            }
        )

        // The single handoff both entrances share: the card's onOpen calls it,
        // and so does the history reopen. With no mode active the guards
        // no-op and the editor still receives its call.
        controller.openCaptureEditor(composed)
        history.onReopen?(CaptureHistoryEntry(id: UUID(), image: composed, date: Date()))

        XCTAssertEqual(opened.count, 2)
        XCTAssertTrue(opened[0] === composed)
        XCTAssertTrue(opened[1] === composed)
    }
}

@testable import Stare

/// Tests for the persisted capture history store (S2/S2a): Application
/// Support layout, newest 50, newest-first order, clearing deletes the files,
/// and a corrupt or partial index never breaks a fresh load.
final class CaptureHistoryTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    // MARK: Helpers

    private func makeStoreDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-history-tests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makeImage(width: Int = 8, height: Int = 6) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func capturesDirectory(of directory: URL) -> URL {
        directory.appendingPathComponent("captures", isDirectory: true)
    }

    private func indexURL(of directory: URL) -> URL {
        directory.appendingPathComponent("index.json")
    }

    private func indexEntries(of directory: URL) -> [PersistedCaptureEntry]? {
        guard let data = try? Data(contentsOf: indexURL(of: directory)) else { return nil }
        return (try? JSONDecoder().decode(PersistedCaptureIndex.self, from: data))?.entries
    }

    private func storedFileNames(in directory: URL) -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: capturesDirectory(of: directory).path)) ?? []
        return Set(files)
    }

    // MARK: Order

    func testEntriesAreNewestFirst() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)

        let first = store.add(makeImage(), date: Date(timeIntervalSince1970: 100))
        let second = store.add(makeImage(), date: Date(timeIntervalSince1970: 200))
        let third = store.add(makeImage(), date: Date(timeIntervalSince1970: 300))

        XCTAssertEqual(store.entries.map(\.id), [third.id, second.id, first.id])
    }

    // MARK: Cap

    func testStoreKeepsOnlyTheNewest50AndDeletesEvictedFiles() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)

        var added: [PersistedCaptureEntry] = []
        for index in 0..<55 {
            added.append(store.add(makeImage(width: 4 + index % 3, height: 5), date: Date(timeIntervalSince1970: TimeInterval(index))))
        }

        XCTAssertEqual(store.entries.count, 50)
        // The newest 50 survive: the first five adds are evicted, the rest
        // stay, newest first.
        XCTAssertEqual(store.entries.map(\.id), added[5...].reversed().map(\.id))
        XCTAssertEqual(storedFileNames(in: directory), Set(store.entries.map(\.fileName)))
    }

    // MARK: Clear

    func testClearEmptiesTheEntriesAndDeletesTheStoredFiles() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        _ = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        _ = store.add(makeImage(), date: Date(timeIntervalSince1970: 2))

        store.clear()

        XCTAssertTrue(store.entries.isEmpty)
        // T7/S10: the captures folder is empty of UNPINNED files (no pin set
        // has ever been written on this one), and the index itself LIVES — it
        // is the only home a pin set has, so the next capture's store keeps
        // the pin bookkeeping instead of inventing a blank one.
        XCTAssertTrue(storedFileNames(in: directory).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: indexURL(of: directory).path))
        XCTAssertEqual(indexEntries(of: directory), [], "the cleared store's index lists no entries")
    }

    // MARK: Persistence

    func testAFreshStoreInstanceSeesThePersistedEntriesAndImages() {
        let directory = makeStoreDirectory()
        let first = CaptureHistoryStore(directory: directory)
        let older = first.add(makeImage(width: 10, height: 4), date: Date(timeIntervalSince1970: 1))
        let newer = first.add(makeImage(width: 6, height: 12), date: Date(timeIntervalSince1970: 2))

        let second = CaptureHistoryStore(directory: directory)

        XCTAssertEqual(second.entries.map(\.id), [newer.id, older.id])
        XCTAssertEqual(second.entries.map(\.pixelWidth), [6, 10])
        XCTAssertEqual(second.entries.map(\.pixelHeight), [12, 4])
        XCTAssertEqual(second.image(for: newer)?.width, 6)
        XCTAssertEqual(second.image(for: older)?.height, 4)
    }

    // MARK: Corrupt or partial index

    func testACorruptIndexLoadsAsEmptyAndTheStoreKeepsWorking() {
        let directory = makeStoreDirectory()
        _ = CaptureHistoryStore(directory: directory).add(makeImage(), date: Date(timeIntervalSince1970: 1))
        try! Data("not an index".utf8).write(to: indexURL(of: directory))

        let fresh = CaptureHistoryStore(directory: directory)

        XCTAssertTrue(fresh.entries.isEmpty)
        // The store keeps working: the next add rebuilds a valid index.
        _ = fresh.add(makeImage(), date: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(CaptureHistoryStore(directory: directory).entries.count, 1)
    }

    func testEntriesWhoseFileIsMissingAreDroppedOnLoad() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let older = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        _ = store.add(makeImage(), date: Date(timeIntervalSince1970: 2))
        try! FileManager.default.removeItem(at: capturesDirectory(of: directory).appendingPathComponent(older.fileName))

        let fresh = CaptureHistoryStore(directory: directory)

        XCTAssertEqual(fresh.entries.count, 1)
        XCTAssertEqual(fresh.entries.first?.date.timeIntervalSince1970, 2)
    }

    // MARK: Write failure never breaks the capture

    func testAWriteFailureKeepsTheCaptureInMemoryForTheSessionAndLogsIt() {
        let directory = makeStoreDirectory()
        // Make the captures folder unusable: a regular file sits where the
        // folder would be, so every PNG write fails.
        try! Data().write(to: capturesDirectory(of: directory))

        let store = CaptureHistoryStore(directory: directory)
        let entry = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))

        // The capture stays in memory for the session: the panel can still
        // show and hand it out.
        XCTAssertEqual(store.entries.map(\.id), [entry.id])
        XCTAssertNotNil(store.image(for: entry))
        // Nothing was persisted: a fresh store sees nothing.
        XCTAssertTrue(CaptureHistoryStore(directory: directory).entries.isEmpty)
    }
}

/// The store's `remove` and `fileURL` (S2, the history's right-click menu):
/// removing ONE entry takes the entry, the stored PNG, the session cache and
/// the persisted index with it, and `fileURL` hands out the validated URL or
/// nil. Every byte these APIs touch lives inside the captures folder — the
/// hostile-name rule that guards load and prune guards them too.
final class CaptureHistoryStoreMenuAPITests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    // MARK: Helpers

    private func makeStoreDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-history-remove-tests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makeImage(width: Int = 8, height: Int = 6) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func makeStore(entries count: Int = 1) -> (CaptureHistoryStore, [PersistedCaptureEntry]) {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        var added: [PersistedCaptureEntry] = []
        for index in 0..<count {
            added.append(store.add(
                makeImage(width: 10 + index, height: 8),
                date: Date(timeIntervalSince1970: TimeInterval(index + 1))
            ))
        }
        return (store, added.reversed())
    }

    private func capturesDirectory(of directory: URL) -> URL {
        directory.appendingPathComponent("captures", isDirectory: true)
    }

    private func indexURL(of directory: URL) -> URL {
        directory.appendingPathComponent("index.json")
    }

    private func storedIndexIDs(of directory: URL) -> [UUID]? {
        guard let data = try? Data(contentsOf: indexURL(of: directory)) else { return nil }
        // T7/S10: the index is an entry+pin object now; the old bare-array
        // shape decodes as an empty pin set beside the entries.
        return (try? JSONDecoder().decode(PersistedCaptureIndex.self, from: data))?.entries.map(\.id)
    }

    // MARK: fileURL

    func testFileURLReturnsTheValidatedURLInsideTheCapturesFolder() {
        let (store, entries) = makeStore(entries: 2)
        let entry = entries[1]

        let url = store.fileURL(for: entry)

        XCTAssertEqual(url, capturesDirectory(of: store.directory).appendingPathComponent(entry.fileName))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url!.path))
    }

    func testFileURLIsNilWhenTheFileIsGone() {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        let entry = store.add(makeImage())
        try! FileManager.default.removeItem(
            at: capturesDirectory(of: store.directory).appendingPathComponent(entry.fileName)
        )

        XCTAssertNil(store.fileURL(for: entry), "a URL handed out for a missing file would end in a failing action")
    }

    func testFileURLIsNilForANameThatLeavesTheCapturesFolder() {
        let store = CaptureHistoryStore(directory: makeStoreDirectory())
        for name in [
            "../outside.png",
            "a/b.png",
            "",
            ".",
            "..",
            "/etc/passwd",
            "sub/../kept.png",
        ] {
            let hostile = PersistedCaptureEntry(
                id: UUID(), date: Date(), pixelWidth: 1, pixelHeight: 1, fileName: name
            )
            XCTAssertNil(store.fileURL(for: hostile), "the hostile name \(name) must never get a URL")
        }
    }

    // MARK: remove

    func testRemoveTakesTheEntryItsFileTheCacheAndTheIndexWithIt() {
        let (store, entries) = makeStore(entries: 2)
        let gone = entries[1] // the older of the two
        let survivors = entries[0]

        XCTAssertTrue(store.remove(gone))

        XCTAssertFalse(store.entries.map(\.id).contains(gone.id))
        XCTAssertEqual(store.entries.map(\.id), [survivors.id], "the other entry is untouched")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: capturesDirectory(of: store.directory).appendingPathComponent(gone.fileName).path
        ), "the removed entry's stored file is deleted")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: capturesDirectory(of: store.directory).appendingPathComponent(survivors.fileName).path
        ))
        XCTAssertNil(store.image(for: gone), "the removed entry's cache line is dropped with it")
        XCTAssertEqual(storedIndexIDs(of: store.directory), [survivors.id],
                       "the persisted index no longer lists the removed entry")
        // A fresh store agrees: nothing about the removal lives only in memory.
        let fresh = CaptureHistoryStore(directory: store.directory)
        XCTAssertEqual(fresh.entries.map(\.id), [survivors.id])
        XCTAssertNil(fresh.image(for: gone))
    }

    func testRemovingAnEntryThatIsNotInTheStoreChangesNothing() {
        let (store, entries) = makeStore(entries: 2)
        let outsider = PersistedCaptureEntry(
            id: UUID(), date: Date(), pixelWidth: 3, pixelHeight: 3, fileName: entries[0].fileName
        )

        XCTAssertFalse(store.remove(outsider))
        XCTAssertEqual(store.entries.map(\.id), entries.map(\.id))
        XCTAssertEqual(
            Set((try? FileManager.default.contentsOfDirectory(
                atPath: capturesDirectory(of: store.directory).path
            )) ?? []),
            Set(store.entries.map(\.fileName))
        )
    }

    func testARemoveArgumentWhoseIDMatchesCannotSendADeletionOutsideTheCapturesFolder() {
        let (store, entries) = makeStore(entries: 1)
        let victim = store.directory.appendingPathComponent("victim.png")
        try! Data("sentinel".utf8).write(to: victim) // outside captures/, inside the store root
        let deceitful = PersistedCaptureEntry(id: entries[0].id, date: Date(), pixelWidth: 1, pixelHeight: 1, fileName: "../victim.png")

        XCTAssertTrue(store.remove(deceitful), "the ID matches the stored entry, so the ENTRY leaves")
        // The removal operates on the store's OWN in-list copy: its real,
        // admitted file name went with it, and the deceitful name never
        // reached the disk at all.
        XCTAssertTrue(FileManager.default.fileExists(atPath: victim.path),
                      "a hostile file name can never delete anything outside captures/")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: capturesDirectory(of: store.directory).appendingPathComponent(entries[0].fileName).path
        ), "the real entry's file went with the real entry")
    }
}

/// The capture store's BOARD pinning (T7/S10): a file name a board layer
/// carries (`BoardImageSource.captureHistory`) is PINNED — the cap's eviction
/// steps over it, a Clear leaves its file, Delete refuses it — and the pin
/// rides the persisted index, tolerant of the older bare-array shape. The
/// SAFETY RULE every one of these tests leans on: the whiteboard's pixels are
/// the board's own work, never the history's tail, so anything the store
/// would do to its own history must leave a layered board's capture behind.
final class CaptureHistoryPinTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    private func makeStoreDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-history-pin-tests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makeImage(width: Int = 8, height: Int = 6) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func capturesDirectory(of directory: URL) -> URL {
        directory.appendingPathComponent("captures", isDirectory: true)
    }

    private func storedFileNames(in directory: URL) -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: capturesDirectory(of: directory).path)) ?? []
        return Set(files)
    }

    /// The cap's eviction: 50 further captures evict history tail entries, but
    /// the PINNED one keeps its list row and its file.
    func testEvictionStepsOverAPinnedEntry() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let pinned = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        let second = store.add(makeImage(), date: Date(timeIntervalSince1970: 2))
        store.setPinned(fileNames: [pinned.fileName])

        for index in 0..<50 {
            _ = store.add(makeImage(width: 6 + index, height: 4), date: Date(timeIntervalSince1970: TimeInterval(10 + index)))
        }

        XCTAssertEqual(store.entries.count, 51, "a pinned entry past the cap is kept — the cap rules the unpinned")
        XCTAssertTrue(store.entries.contains(where: { $0.id == pinned.id }), "the pinned entry keeps its list row")
        XCTAssertFalse(store.entries.contains(where: { $0.id == second.id }), "the unpinned evictions went as usual")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: capturesDirectory(of: directory).appendingPathComponent(pinned.fileName).path
        ), "the pinned file is still on disk")
        XCTAssertTrue(store.isPinned(pinned))
        XCTAssertNotNil(store.image(forFileName: pinned.fileName), "the layer's restore route still resolves")
        // The normal rule returns the moment the board stops naming it: an
        // add re-prunes, and the now-over-cap unpinned entry goes with it.
        store.setPinned(fileNames: [])
        _ = store.add(makeImage(), date: Date(timeIntervalSince1970: 100))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: capturesDirectory(of: directory).appendingPathComponent(pinned.fileName).path
        ), "unpinned again, the entry is under the cap's normal rule")
        XCTAssertFalse(store.entries.contains(where: { $0.id == pinned.id }))
    }

    /// A Clear empties the panel's list but keeps the pinned files — and the
    /// fresh store still resolves the names through the pin.
    func testAClearEmptiesTheListButKeepsThePinnedFilesAndTheirResolution() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let keep = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        let drop = store.add(makeImage(), date: Date(timeIntervalSince1970: 2))
        store.setPinned(fileNames: [keep.fileName])

        store.clear()

        XCTAssertTrue(store.entries.isEmpty, "the panel really does empty")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: capturesDirectory(of: directory).appendingPathComponent(drop.fileName).path
        ), "the unpinned capture's file went with the Clear")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: capturesDirectory(of: directory).appendingPathComponent(keep.fileName).path
        ), "the pinned capture's file survived the Clear")

        // A next session's store: no entries, and the pin still answers.
        let fresh = CaptureHistoryStore(directory: directory)
        XCTAssertTrue(fresh.entries.isEmpty)
        XCTAssertNil(fresh.image(for: drop), "an unpinned capture is unreachable, as a Clear means")
        XCTAssertNotNil(
            fresh.image(forFileName: keep.fileName),
            "the pinned file's name still resolves through the pin — the board need never lose its layer")
        XCTAssertNil(fresh.image(forFileName: "\(UUID().uuidString).png"), "a foreign name still answers nil")
        XCTAssertTrue(fresh.isPinned(keep), "the pin rides the index, not the session")
    }

    /// Delete — the history's own context-menu and cell delete — refuses a
    /// pinned entry and takes an unpinned one as always.
    func testRemoveRefusesAPinnedEntryAndTakesAnUnpinnedOne() throws {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let pinned = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        store.setPinned(fileNames: [pinned.fileName])

        XCTAssertFalse(store.remove(pinned), "the store refuses to delete what the board names")
        XCTAssertEqual(store.entries.map(\.id), [pinned.id], "the entry stays listed")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: capturesDirectory(of: directory).appendingPathComponent(pinned.fileName).path
        ))

        store.setPinned(fileNames: [])
        XCTAssertTrue(store.remove(pinned), "unpinned, the normal Delete works")
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(storedFileNames(in: directory).isEmpty)
    }

    /// Reconcile is a REPLACE — the safety rule the reconcile contract is: a
    /// layer removed twice, a page deleted, a board closed over another one,
    /// and the pins shrink to exactly what the CURRENT board names.
    func testSetPinnedReplacesTheWholeSetNotAccumulates() throws {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let first = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        let second = store.add(makeImage(), date: Date(timeIntervalSince1970: 2))
        let third = store.add(makeImage(), date: Date(timeIntervalSince1970: 3))

        store.setPinned(fileNames: [first.fileName, second.fileName])
        XCTAssertTrue(store.isPinned(first) && store.isPinned(second))
        XCTAssertFalse(store.isPinned(third))

        // The board now names only `third` (a layer replaced by another
        // capture): the old names drop, including an entry-less one — and a
        // listed entry goes back under the normal rule.
        store.setPinned(fileNames: [third.fileName])
        XCTAssertTrue(store.isPinned(third))
        XCTAssertFalse(store.isPinned(first))
        XCTAssertFalse(store.isPinned(second))
        XCTAssertTrue(storedFileNames(in: directory) == [first.fileName, second.fileName, third.fileName] as Set,
                      "entries still listed keep their files whatever pins do")

        // A name that is not the store's learns nothing from the reconcile.
        store.setPinned(fileNames: ["../outside.png", third.fileName])
        XCTAssertTrue(store.isPinned(third), "the honest name stays pinned")
        XCTAssertEqual(
            Set((try! XCTUnwrap(JSONDecoder().decode(
                PersistedCaptureIndex.self,
                from: try! Data(contentsOf: directory.appendingPathComponent("index.json"))
            ).pinnedFileNames))),
            [third.fileName],
            "a hostile name never enters the persisted pin set")
    }

    /// The persisted index: pins survive a restart with the board they serve,
    /// and a shape the older build wrote decodes as nothing pinned and loses
    /// no entry over the new field.
    func testThePinRidesTheIndexAndAnOlderShapeDecodesAsNothingPinned() throws {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let entry = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        store.setPinned(fileNames: [entry.fileName])

        let data = try Data(contentsOf: directory.appendingPathComponent("index.json"))
        let decoded = try JSONDecoder().decode(PersistedCaptureIndex.self, from: data)
        XCTAssertEqual(decoded.entries.map(\.id), [entry.id])
        XCTAssertEqual(decoded.pinnedFileNames, [entry.fileName])
        XCTAssertEqual(
            CaptureHistoryStore(directory: directory).isPinned(entry), true,
            "a fresh store reads the pin back")

        // An OLD index — a bare array, the shape before pinning existed.
        let oldShape = try JSONEncoder().encode([decoded.entries[0]])
        let olderParse = try JSONDecoder().decode(PersistedCaptureIndex.self, from: oldShape)
        XCTAssertNil(olderParse.pinnedFileNames.first, "an index without pins pins nothing")
        XCTAssertEqual(olderParse.entries.map(\.id), [entry.id], "and loses no entry over the new field")

        // A store opening over that older file: nothing pinned, nothing lost.
        try! oldShape.write(to: directory.appendingPathComponent("index.json"))
        let oldStore = CaptureHistoryStore(directory: directory)
        XCTAssertEqual(oldStore.entries.map(\.id), [entry.id])
        XCTAssertFalse(oldStore.isPinned(entry), "nothing pinned: the normal rule everywhere")
        // And the next save rewrites the index in the CURRENT shape, without
        // losing the entry (the store never loses an entry over the field).
        oldStore.setPinned(fileNames: [entry.fileName])
        let rewritten = try JSONDecoder().decode(
            PersistedCaptureIndex.self,
            from: try! Data(contentsOf: directory.appendingPathComponent("index.json")))
        XCTAssertEqual(rewritten.entries.map(\.id), [entry.id])
        XCTAssertEqual(rewritten.pinnedFileNames, [entry.fileName])
    }

    /// A pinned name whose file is missing (a vanished file) answers nil and
    /// never deletes anything — and the restore route is the one that decides.
    func testAMissingPinnedFileAnswersNilThroughTheRestoreRoute() {
        let directory = makeStoreDirectory()
        let store = CaptureHistoryStore(directory: directory)
        let gone = store.add(makeImage(), date: Date(timeIntervalSince1970: 1))
        store.setPinned(fileNames: [gone.fileName])
        try! FileManager.default.removeItem(at: capturesDirectory(of: directory).appendingPathComponent(gone.fileName))

        let fresh = CaptureHistoryStore(directory: directory)
        XCTAssertNil(fresh.image(forFileName: gone.fileName), "nothing to resolve: nil, the layer is skipped")
        XCTAssertTrue(fresh.isPinned(gone), "the name is still pinned — the board still names it, until it restores and stops")
        // The board's reconcile (setPinned without the name) is the only unpin.
        fresh.setPinned(fileNames: [])
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: capturesDirectory(of: directory).appendingPathComponent(gone.fileName).path
        ), "and nothing was recreated either")
    }
}

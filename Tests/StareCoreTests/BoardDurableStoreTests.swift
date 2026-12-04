import XCTest
@testable import StareCore

/// The board's DURABLE home (T7/S10): its own storage key, not boot-scoped,
/// independent of the boot archive's all-or-nothing decode. SAFETY RULES each
/// test leans on: a corrupt payload is one fresh board — never a poisoned
/// drawing restore —, a fresh install holds nothing, and a failed write is a
/// skipped write, never a lost board drive-by.
final class BoardDurableStoreTests: XCTestCase {
    private final class MemoryStore: PreferenceStore {
        var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) {
            if let value { values[key] = value } else { values.removeValue(forKey: key) }
        }
    }

    private func board(background: BoardBackground = .black) -> PersistedBoard {
        let page = BoardPage(session: .restored(strokes: []), background: background)
        return WhiteboardPages(background: .white).persistedBoard().replacing(pages: [page.persisted])
    }

    // MARK: round trip and the clean key

    func testTheBoardSavesAndLoadsUnderItsOwnKey() throws {
        let store = MemoryStore()
        let durable = BoardDurableStore(store: store)
        let stored = board()

        durable.save(stored)

        XCTAssertEqual(try XCTUnwrap(store.data(forKey: BoardDurableStore.storageKey)).count > 0, true)
        XCTAssertEqual(durable.load(), stored)
    }

    func testAFreshInstallHoldsNothing() {
        let durable = BoardDurableStore(store: MemoryStore())
        XCTAssertNil(durable.load(), "no key: a fresh board, exactly as before T7")
    }

    // MARK: the boot archive is untouched business

    func testTheDurableKeyNeverTouchesTheArchiveKey() throws {
        let store = MemoryStore()
        let sessionStore = BootSessionStore(store: store, bootTime: { Date() })
        let archived = try XCTUnwrap(JSONEncoder().encode(
            SessionArchive(bootTime: Date(), displays: [:], boards: [:])))
        store.set(archived, forKey: SessionArchive.storageKey)
        let board = self.board()

        sessionStore.boardStore.save(board)

        XCTAssertNil(sessionStore.load().flatMap { $0.boards[SessionArchive.boardStorageKey] },
                     "the archive is untouched by a durable write (its decode stays all-or-nothing about itself)")
        XCTAssertEqual(store.data(forKey: SessionArchive.storageKey), archived,
                       "byte-identical: no rewrite beside the durable key either")
        XCTAssertEqual(sessionStore.boardStore.load(), board)
    }

    func testACorruptDurablePayloadIsOneFreshBoardAndNeverPoisonsTheArchive() throws {
        let store = MemoryStore()
        let boot = Date()
        let sessionStore = BootSessionStore(store: store, bootTime: { boot })
        sessionStore.boardStore.save(board())
        let archive = try XCTUnwrap(JSONDecoder().decode(
            SessionArchive.self,
            from: try XCTUnwrap(JSONEncoder().encode(
                SessionArchive(bootTime: boot, displays: ["123": []], boards: [:])))))
        sessionStore.save(archive)
        store.set(Data("not a board".utf8), forKey: BoardDurableStore.storageKey)

        XCTAssertNil(sessionStore.boardStore.load(), "corrupt durable payload: nil, a fresh board")
        // And the archive's own restore never noticed the durable key at all:
        // the two decodes are independent.
        XCTAssertEqual(try sessionStore.load()?.displays["123"], [], "the archive reads as it always did")
    }

    /// Sharing the backing store is deliberate: an in-memory test store keeps
    /// the archive and the durable board isolated together, exactly like one
    /// production session.
    func testTheSessionStoreCarriesTheSameBackingDurableStore() throws {
        let store = MemoryStore()
        let sessionStore = BootSessionStore(store: store, bootTime: { Date() })
        let board = self.board()

        sessionStore.boardStore.save(board)

        XCTAssertEqual(sessionStore.boardStore.load(), board)
        XCTAssertNil(try sessionStore.load().flatMap { $0.boards[SessionArchive.boardStorageKey] })
    }

    // MARK: the drop

    func testDropsTheDurableBoardOnly() throws {
        let store = MemoryStore()
        let sessionStore = BootSessionStore(store: store, bootTime: { Date() })
        sessionStore.boardStore.save(board())
        let archive = try XCTUnwrap(JSONEncoder().encode(
            SessionArchive(bootTime: Date(), displays: [:], boards: [:])))
        sessionStore.save(try XCTUnwrap(JSONDecoder().decode(SessionArchive.self, from: archive)))

        sessionStore.boardStore.drop()

        XCTAssertNil(sessionStore.boardStore.load())
        XCTAssertNotNil(sessionStore.load(), "the archive's drop is not the board's (they have separate lives)")
    }
}

private extension PersistedBoard {
    func replacing(pages: [PersistedBoardPage]) -> PersistedBoard {
        PersistedBoard(pages: pages, currentIndex: min(currentIndex, pages.count - 1))
    }
}

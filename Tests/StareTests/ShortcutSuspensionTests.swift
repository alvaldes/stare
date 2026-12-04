import XCTest

@testable import Stare
import StareCore

/// The one place a recording suspends the app's live global registrations
/// (T3/S5): while a keycap records, the app's own Carbon registrations are
/// released, so a combination another action already owns reaches the
/// recorder instead of firing its action; on capture and on cancel they
/// come back exactly as they were — same bindings, same handlers — so a
/// refused assignment leaves the previous registration working.
///
/// Every case here runs without a window: the manager's registry and the
/// recording's suspension depth are the observable state.
@MainActor
final class ShortcutSuspensionTests: XCTestCase {
    /// In-memory store double, so persistence never touches real
    /// `UserDefaults` (the same double the other Settings tests keep
    /// privately).
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var storage: [String: Any] = [:]

        func object(forKey key: String) -> Any? { storage[key] }

        func set(_ value: Any?, forKey key: String) {
            storage[key] = value
        }
    }

    private var manager: GlobalHotkeyManager!
    private var model: PreferencesModel!
    private var recorder: ShortcutRecording!
    private var liveFired = 0

    override func setUp() {
        super.setUp()
        liveFired = 0
        manager = GlobalHotkeyManager()
        // The hub routes a recording's suspension to this test's own
        // manager, exactly the one-seam way the AppDelegate installs it.
        GlobalHotkeySuspension.install(
            suspend: { [manager] in manager?.suspendAll() },
            restore: { [manager] in manager?.restoreAll() }
        )
        model = PreferencesModel(store: InMemoryPreferenceStore())
        recorder = ShortcutRecording(model: model)
    }

    override func tearDown() {
        recorder.cancel()
        recorder = nil
        model = nil
        manager = nil
        GlobalHotkeySuspension.reset()
        super.tearDown()
    }

    // MARK: The registry halves of the rule

    func testSuspendEmptiesTheLiveRegistry() throws {
        let binding = HotkeyBinding(key: .b, modifiers: [.command, .option])
        XCTAssertTrue(manager.apply(binding, to: .drawOverlay, handler: { self.liveFired += 1 }))

        manager.suspendAll()

        XCTAssertEqual(manager.registeredBindings, [:], "no registration of this app stays live during a recording")
        XCTAssertEqual(liveFired, 0, "suspending never fires an action")
    }

    func testRestorePutsBackExactlyTheSameBindings() throws {
        let draw = HotkeyBinding(key: .b, modifiers: [.command, .option])
        let pin = HotkeyBinding(key: .i, modifiers: [.option])
        XCTAssertTrue(manager.apply(draw, to: .drawOverlay, handler: { self.liveFired += 1 }))
        XCTAssertTrue(manager.apply(pin, to: .pin, handler: { self.liveFired += 1 }))
        let before = manager.registeredBindings

        manager.suspendAll()
        manager.restoreAll()

        XCTAssertEqual(
            manager.registeredBindings, before,
            "the registry comes back exactly as it was — same bindings, same actions")
    }

    func testSuspendingWithNothingLiveIsQuietAndRestoringItIsQuiet() {
        manager.suspendAll()
        manager.restoreAll()

        XCTAssertEqual(manager.registeredBindings, [:])
    }

    // MARK: The recording loops the rule in

    func testARecordingSuspendsTheLiveRegistrationsWhileItWaits() throws {
        let binding = HotkeyBinding(key: .b, modifiers: [.command, .option])
        XCTAssertTrue(manager.apply(binding, to: .drawOverlay, handler: { self.liveFired += 1 }))

        recorder.start(.pointerHighlight)

        XCTAssertEqual(
            manager.registeredBindings, [:],
            "while the keycap records, the app's own combination is no longer live")
        XCTAssertTrue(GlobalHotkeySuspension.isSuspended)

        recorder.cancel()

        XCTAssertEqual(
            manager.registeredBindings[.drawOverlay], binding,
            "cancelling puts the registration back")
        XCTAssertFalse(GlobalHotkeySuspension.isSuspended)
    }

    func testACaptureDuringSuspensionRecordsTheCombinationInsteadOfDelegating() throws {
        // The owner's exact case: the combination another action already
        // owns is pressed while the keycap records — it lands as a capture
        // into the recording, and the action it would have fired never runs.
        let binding = HotkeyBinding(key: .b, modifiers: [.command, .option])
        XCTAssertTrue(manager.apply(binding, to: .drawOverlay, handler: { self.liveFired += 1 }))

        recorder.start(.pointerHighlight)
        recorder.captured(binding)

        XCTAssertEqual(model.hotkeys[.pointerHighlight], binding, "the press reached the recorder")
        XCTAssertEqual(recorder.recording, nil, "one keystroke ends one recording")
        XCTAssertEqual(liveFired, 0, "the combination never fired its action")
        XCTAssertFalse(GlobalHotkeySuspension.isSuspended, "the recording ended")
    }

    func testARefusedAssignmentLeavesThePreviousRegistrationWorking() throws {
        // The registration the app had, restored when the recording ended;
        // the conflict the recorder answers with is the model's own value —
        // the one it can finally see because the combination never fired.
        let draw = HotkeyBinding(key: .b, modifiers: [.command, .option])
        XCTAssertTrue(manager.apply(draw, to: .drawOverlay, handler: { self.liveFired += 1 }))

        recorder.start(.pin)
        // The map already holds ⌥⇧A for Draw Over Screen (its default).
        recorder.captured(HotkeyBinding(key: .a, modifiers: [.option, .shift]))

        XCTAssertEqual(
            recorder.notice, "⌥⇧A is already used by Draw Over Screen.",
            "the conflict refusal speaks about the value that is already there")
        XCTAssertEqual(
            manager.registeredBindings[.drawOverlay], draw,
            "the refused assignment leaves the previous registration live")
        XCTAssertEqual(liveFired, 0)
        XCTAssertFalse(
            GlobalHotkeySuspension.isSuspended,
            "the recording ended, so nothing keeps the app's own shortcuts down")
    }

    func testReplacedAndCancelledRecordingsStayBalanced() throws {
        let draw = HotkeyBinding(key: .b, modifiers: [.command, .option])
        XCTAssertTrue(manager.apply(draw, to: .drawOverlay, handler: { self.liveFired += 1 }))

        // A second Record while one waits replaces the first without a
        // cancel in between — the suspension stays one deep, not two.
        recorder.start(.pin)
        recorder.start(.captureHistory)
        recorder.cancel()

        XCTAssertEqual(
            manager.registeredBindings[.drawOverlay], draw,
            "one suspend, one restore: the registry is exactly what it was")
        XCTAssertFalse(GlobalHotkeySuspension.isSuspended)
    }
}

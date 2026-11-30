import XCTest

@testable import Stare
import StareCore

/// v0.8 R8: the Shortcuts pane's recording pipeline for a binding macOS
/// itself answers to. The owner asked for ⇧⌘3 as the Capture Area shortcut
/// and it must go through like any other binding — completing at the moment
/// he presses it, never silently refusing — while the pane says that macOS's
/// own "Save picture of screen as a file" still answers the same
/// combination and where it is unticked. Whatever the system later does at
/// registration, the pane never leaves him with less than that line.
@MainActor
final class ShortcutsPaneRecordingTests: XCTestCase {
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

    private var model: PreferencesModel!
    private var recorder: ShortcutRecording!

    override func setUp() {
        super.setUp()
        model = PreferencesModel(store: InMemoryPreferenceStore())
        recorder = ShortcutRecording(model: model)
    }

    override func tearDown() {
        recorder = nil
        model = nil
        super.tearDown()
    }

    // MARK: RED — the binding the owner asked for

    func testRecordedCommandShiftThreeBecomesTheCaptureAreaShortcutAndSaysWhatMacOSOwns() throws {
        recorder.start(.captureArea)
        XCTAssertEqual(recorder.recording, .captureArea)

        recorder.captured(HotkeyBinding(key: .three, modifiers: [.command, .shift]))

        // The binding went through exactly like any other.
        XCTAssertEqual(recorder.recording, nil, "one keystroke ends one recording")
        XCTAssertEqual(
            model.hotkeys[.captureArea],
            HotkeyBinding(key: .three, modifiers: [.command, .shift])
        )
        // And the pane says what macOS owns, named as macOS names it, and
        // where to untick it — at the moment he binds it.
        let notice = try XCTUnwrap(recorder.notice)
        XCTAssertTrue(notice.contains("Save picture of screen as a file"))
        XCTAssertTrue(notice.contains(ReservedMacOSShortcut.settingsPath))
        XCTAssertTrue(notice.contains("⇧⌘3"))
    }

    func testANotReservedBindingCompletesWithoutTheMacOSNotice() {
        recorder.start(.captureFullDisplay)
        recorder.captured(HotkeyBinding(key: .nine, modifiers: [.command, .shift]))

        XCTAssertEqual(model.hotkeys[.captureFullDisplay], HotkeyBinding(key: .nine, modifiers: [.command, .shift]))
        XCTAssertNil(recorder.notice, "nothing to say about a combination macOS does not own")
    }

    func testAPressedCommandShiftThreeReachesTheRecordingThroughTheProbesRealRoute() throws {
        // The whole owner flow in one closure chain: while Capture Area
        // records, the probe holds ⇧⌘3 temporarily; the press arrives
        // through that temporary registration's own route (the same
        // closure real Carbon fire calls), lands in the recording, and
        // carries the macOS line.
        recorder.start(.captureArea)
        let binding = HotkeyBinding(key: .three, modifiers: [.command, .shift])
        try XCTUnwrap(recorder.probeRoute(for: binding), "the combination is probed while it records")()

        XCTAssertEqual(model.hotkeys[.captureArea], binding)
        XCTAssertTrue(recorder.notice?.contains("Save picture of screen as a file") ?? false)
        for action in HotkeyAction.allCases where action != .captureArea {
            XCTAssertEqual(model.hotkeys[action], action.defaultBinding)
        }
    }

    // MARK: The recording lifecycle, preserved from today's pane

    func testRecordingIsOneActionAtATimeAndEscCancelsWithoutTouchingTheMap() {
        recorder.start(.captureArea)
        recorder.start(.pin)
        XCTAssertEqual(recorder.recording, .pin, "a second Record arms its own action")

        recorder.cancel()
        XCTAssertEqual(recorder.recording, nil)
        XCTAssertEqual(model.hotkeys[.pin], HotkeyAction.pin.defaultBinding, "esc leaves the map exactly as it was")
    }

    func testTheRefusalNoticesKeepTodaysWords() {
        recorder.start(.captureArea)
        recorder.captured(HotkeyBinding(key: .s, modifiers: []))
        XCTAssertEqual(
            recorder.notice,
            "Add a modifier — a shortcut needs at least one modifier key."
        )
        XCTAssertEqual(model.hotkeys[.captureArea], HotkeyAction.captureArea.defaultBinding)

        recorder.start(.captureArea)
        recorder.captured(nil)
        XCTAssertEqual(recorder.notice, "That key can't be a shortcut.")

        recorder.start(.captureArea)
        recorder.captured(HotkeyBinding(key: .a, modifiers: [.option, .shift]))
        XCTAssertEqual(
            recorder.notice,
            "⌥⇧A is already used by Draw Over Screen.",
            "the conflict notice keeps today's wording"
        )
        XCTAssertEqual(model.hotkeys[.captureArea], HotkeyAction.captureArea.defaultBinding)
    }

    func testRecordingDoesNotMoveAnyOtherAction() {
        recorder.start(.captureHistory)
        recorder.captured(HotkeyBinding(key: .u, modifiers: [.control, .command]))

        XCTAssertEqual(model.hotkeys[.captureHistory], HotkeyBinding(key: .u, modifiers: [.control, .command]))
        for action in HotkeyAction.allCases where action != .captureHistory {
            XCTAssertEqual(model.hotkeys[action], action.defaultBinding)
        }
    }

    // MARK: The refused registration keeps its explanation (v0.8 R8, third bullet)

    func testASystemRejectionOfAReservedBindingAlsoSaysWhereToFreeIt() {
        // The binding a system rejection reverts from is macOS-owned: the
        // line keeps today's "another app owns … kept …" explanation and
        // adds the place macOS's own twin is unticked.
        let rejection = HotkeyRejection(
            action: .captureArea,
            binding: HotkeyBinding(key: .three, modifiers: [.command, .shift])
        )
        let pane = ShortcutsPane(model: model, cardsWidth: 600)
        let line = pane.rejectionText(rejection)

        XCTAssertTrue(line.contains("Another app owns ⇧⌘3"))
        XCTAssertTrue(line.contains("Capture Area kept ⇧⌘4"))
        XCTAssertTrue(line.contains("Save picture of screen as a file"))
        XCTAssertTrue(line.contains(ReservedMacOSShortcut.settingsPath))
    }

    func testASystemRejectionOfANotReservedBindingKeepsTodaysLineAlone() {
        let rejection = HotkeyRejection(
            action: .pin,
            binding: HotkeyBinding(key: .k, modifiers: [.command, .shift])
        )
        let pane = ShortcutsPane(model: model, cardsWidth: 600)
        XCTAssertEqual(pane.rejectionText(rejection), "Another app owns ⇧⌘K; Pin kept ⌥⇧P.")
    }
}

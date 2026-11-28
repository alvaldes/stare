import Foundation
import XCTest

@testable import StareCore

/// Tests for the persisted global-hotkey bindings (S6/S7): the defaults must
/// reproduce today's ⌥⇧A / ⌥⇧M / ⌥⇧P / ⌥⇧W exactly, and the map must refuse
/// invalid or conflicting assignments without changing what it already holds.

fileprivate extension Result {
    /// True when the result is a success.
    var isOk: Bool { if case .success = self { return true }; return false }
    /// The failure payload, if the result failed.
    var failureValue: Failure? { if case .failure(let error) = self { return error }; return nil }
}

final class HotkeyBindingsTests: XCTestCase {
    // MARK: Carbon flags

    func testCarbonFlagsMatchTheCarbonConstants() {
        // EventModifiers constants: cmdKey 4096, optionKey 2048,
        // controlKey 16384, shiftKey 512.
        XCTAssertEqual(HotkeyModifiers.command.carbonFlags, 4096)
        XCTAssertEqual(HotkeyModifiers.option.carbonFlags, 2048)
        XCTAssertEqual(HotkeyModifiers.control.carbonFlags, 16384)
        XCTAssertEqual(HotkeyModifiers.shift.carbonFlags, 512)
        XCTAssertEqual(HotkeyModifiers([.option, .shift]).carbonFlags, 2048 + 512)
    }

    // MARK: Virtual key codes

    func testVirtualKeyCodesMatchTheANSIKeyCodes() {
        // kVK_ANSI_* codes: a = 0, s = 1, d = 2, … m = 46, and the digits are
        // not sequential: 1 = 18 … 9 = 25, 0 = 29.
        XCTAssertEqual(VirtualKey.a.keyCode, 0)
        XCTAssertEqual(VirtualKey.s.keyCode, 1)
        XCTAssertEqual(VirtualKey.d.keyCode, 2)
        XCTAssertEqual(VirtualKey.m.keyCode, 46)
        XCTAssertEqual(VirtualKey.w.keyCode, 13)
        XCTAssertEqual(VirtualKey.p.keyCode, 35)
        XCTAssertEqual(VirtualKey.zero.keyCode, 29)
        XCTAssertEqual(VirtualKey.one.keyCode, 18)
        XCTAssertEqual(VirtualKey.nine.keyCode, 25)
    }

    func testVirtualKeyCharacterLookupIsCaseInsensitive() {
        XCTAssertEqual(VirtualKey(character: "a"), .a)
        XCTAssertEqual(VirtualKey(character: "M"), .m)
        XCTAssertEqual(VirtualKey(character: "7"), .seven)
        XCTAssertNil(VirtualKey(character: "!"))
        XCTAssertEqual(VirtualKey.m.character, "m")
        XCTAssertEqual(VirtualKey.three.character, "3")
    }

    // MARK: Defaults reproduce today's hotkeys (S7)

    func testStandardDefaultsAreOptionShiftAMPW() {
        let standard = HotkeyBindings.standard
        let optionShift: HotkeyModifiers = [.option, .shift]

        XCTAssertEqual(standard[.drawOverlay], HotkeyBinding(key: .a, modifiers: optionShift))
        XCTAssertEqual(standard[.pointerHighlight], HotkeyBinding(key: .m, modifiers: optionShift))
        XCTAssertEqual(standard[.pin], HotkeyBinding(key: .p, modifiers: optionShift))
        XCTAssertEqual(standard[.whiteboard], HotkeyBinding(key: .w, modifiers: optionShift))
    }

    func testEveryActionIsPresentInStandard() {
        // T2 (capture-hotkeys): the five original actions plus the three capture
        // hotkeys — the count is pinned on purpose, so a silently dropped or
        // silently added action fails here.
        XCTAssertEqual(HotkeyAction.allCases.count, 8)
        for action in HotkeyAction.allCases {
            XCTAssertEqual(HotkeyBindings.standard[action], action.defaultBinding)
            XCTAssertFalse(action.title.isEmpty)
        }
    }

    // MARK: The capture-history hotkey (T2a/S2)

    func testCaptureHistoryDefaultsToOptionShiftI() {
        let standard = HotkeyBindings.standard
        XCTAssertEqual(
            standard[.captureHistory],
            HotkeyBinding(key: .i, modifiers: [.option, .shift]),
            "the fifth hotkey ships as ⌥⇧I"
        )
        // It must not fight the existing defaults: every action still binds
        // a pairwise distinct binding.
        let values = HotkeyAction.allCases.map { standard[$0] }
        XCTAssertEqual(Set(values).count, HotkeyAction.allCases.count)
    }

    // MARK: The capture hotkeys (T2/capture-hotkeys S1, S4)

    func testCaptureHotkeysDefaultToCommandShift124() {
        // L14: the owner asked for ⌘⇧ digits, keeping off ⌘⇧3 because macOS's
        // own full-screen shortcut owns it. ⌘⇧4 is macOS's area shortcut, so it
        // is the one that may be refused at registration — a refusal leaves the
        // previous binding live and says so in Settings, and all three stay
        // rebindable.
        let standard = HotkeyBindings.standard
        let commandShift: HotkeyModifiers = [.command, .shift]

        XCTAssertEqual(standard[.captureFullDisplay], HotkeyBinding(key: .one, modifiers: commandShift))
        XCTAssertEqual(standard[.captureApp], HotkeyBinding(key: .two, modifiers: commandShift))
        XCTAssertEqual(standard[.captureArea], HotkeyBinding(key: .four, modifiers: commandShift))

        // The exact registration data, by value: the ANSI digit codes and the
        // Carbon cmdKey + shiftKey flags.
        XCTAssertEqual(HotkeyAction.captureFullDisplay.defaultBinding.key.keyCode, 18)
        XCTAssertEqual(HotkeyAction.captureApp.defaultBinding.key.keyCode, 19)
        XCTAssertEqual(HotkeyAction.captureArea.defaultBinding.key.keyCode, 21)
        XCTAssertEqual(commandShift.carbonFlags, UInt32(4096 + 512))
    }

    func testTheCaptureHotkeysDoNotCollideWithTheExistingDefaults() {
        // ⌥⇧A/M/P/W/I and ⌥⇧O (the fixed one) versus ⌘⇧1/2/4: every default is
        // pairwise distinct, so the standard map stays conflict-free.
        let values = HotkeyAction.allCases.map { HotkeyBindings.standard[$0] }
        XCTAssertEqual(Set(values).count, HotkeyAction.allCases.count)
    }

    func testAnOldStoredBlobBeforeTheCaptureHotkeysYieldsTheNewDefaults() throws {
        // A preferences blob written before the three capture actions existed:
        // exactly the pre-capture five keys. Lenient decoding must give the
        // new actions their defaults, never drop them.
        let json = """
        {
          "drawOverlay": {"key": "a", "modifiers": 10},
          "pointerHighlight": {"key": "m", "modifiers": 10},
          "pin": {"key": "p", "modifiers": 10},
          "whiteboard": {"key": "w", "modifiers": 10},
          "captureHistory": {"key": "i", "modifiers": 10}
        }
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))

        XCTAssertEqual(decoded[.captureFullDisplay], HotkeyAction.captureFullDisplay.defaultBinding)
        XCTAssertEqual(decoded[.captureApp], HotkeyAction.captureApp.defaultBinding)
        XCTAssertEqual(decoded[.captureArea], HotkeyAction.captureArea.defaultBinding)
    }

    func testAnOldStoredBlobWithoutTheCaptureHistoryKeyDecodesWithTheDefault() throws {
        // A preferences blob written before the capture-history action
        // existed: the four old keys only.
        let json = """
        {
          "drawOverlay": {"key": "a", "modifiers": 10},
          "pointerHighlight": {"key": "m", "modifiers": 10},
          "pin": {"key": "p", "modifiers": 10},
          "whiteboard": {"key": "w", "modifiers": 10}
        }
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))

        XCTAssertEqual(decoded[.captureHistory], HotkeyAction.captureHistory.defaultBinding)
    }

    // MARK: Validation and refusal

    func testModifierLessBindingIsInvalidAndRefused() {
        let invalid = HotkeyBinding(key: .a, modifiers: [])
        XCTAssertFalse(invalid.isValid)
        XCTAssertTrue(HotkeyBinding(key: .a, modifiers: [.option]).isValid)

        var bindings = HotkeyBindings.standard
        let original = bindings
        let result = bindings.assigning(invalid, to: .drawOverlay)
        XCTAssertEqual(result.failureValue ?? nil, .invalidBinding)
        XCTAssertEqual(bindings, original, "a refused binding must leave the map untouched")
    }

    func testAssigningABindingUsedByAnotherActionIsRefusedAndMapIsUnchanged() {
        var bindings = HotkeyBindings.standard
        let original = bindings
        // ⌥⇧M is pointerHighlight's binding.
        let taken = HotkeyBindings.standard[.pointerHighlight]
        XCTAssertEqual(bindings.conflictingAction(for: taken), .pointerHighlight)

        let result = bindings.assigning(taken, to: .drawOverlay)
        XCTAssertEqual(result.failureValue ?? nil, .conflict(.pointerHighlight))
        XCTAssertEqual(bindings, original, "a refused assignment must leave the map untouched")
    }

    func testAssigningAFreeBindingSucceeds() {
        var bindings = HotkeyBindings.standard
        let result = bindings.assigning(HotkeyBinding(key: .d, modifiers: [.control]), to: .drawOverlay)
        XCTAssertTrue(result.isOk)
        XCTAssertEqual(bindings[.drawOverlay], HotkeyBinding(key: .d, modifiers: [.control]))
        // The other actions keep their defaults.
        XCTAssertEqual(bindings[.pointerHighlight], HotkeyAction.pointerHighlight.defaultBinding)
    }

    func testReassigningAnActionToItsOwnBindingIsAccepted() {
        var bindings = HotkeyBindings.standard
        let own = bindings[.pin]
        XCTAssertTrue(bindings.assigning(own, to: .pin).isOk)
    }

    // MARK: Round trip

    func testRoundTripsThroughJSON() throws {
        var bindings = HotkeyBindings.standard
        XCTAssertTrue(bindings.assigning(HotkeyBinding(key: .z, modifiers: [.command, .control]), to: .whiteboard).isOk)

        let data = try JSONEncoder().encode(bindings)
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: data)
        XCTAssertEqual(decoded, bindings)
    }

    // MARK: Lenient decoding

    func testLenientDecodingReplacesDuplicateAndMissingWithDefaults() throws {
        // drawOverlay and whiteboard both claim ⌥⇧L; pin is missing.
        let json = """
        {
          "drawOverlay": {"key": "l", "modifiers": 10},
          "whiteboard": {"key": "l", "modifiers": 10}
        }
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))

        XCTAssertEqual(decoded[.drawOverlay], HotkeyBinding(key: .l, modifiers: [.option, .shift]))
        XCTAssertEqual(decoded[.whiteboard], HotkeyAction.whiteboard.defaultBinding, "the later duplicate yields to its default")
        XCTAssertEqual(decoded[.pin], HotkeyAction.pin.defaultBinding, "a missing action falls back to its default")
        XCTAssertEqual(decoded[.pointerHighlight], HotkeyAction.pointerHighlight.defaultBinding)
        // The map is conflict-free and complete.
        let values = HotkeyAction.allCases.map { decoded[$0] }
        XCTAssertEqual(Set(values).count, HotkeyAction.allCases.count)
    }

    func testCorruptEntryDoesNotMakeTheMapIncomplete() throws {
        let json = """
        {
          "pin": {"key": "banana", "modifiers": 0},
          "drawOverlay": {"key": "a"}
        }
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))

        XCTAssertEqual(HotkeyAction.allCases.map { decoded[$0] }, HotkeyAction.allCases.map { $0.defaultBinding })
    }

    func testUnknownKeysInJSONAreIgnored() throws {
        let json = """
        {"drawOverlay": {"key": "a", "modifiers": 10}, "partyMode": {"key": "q", "modifiers": 1}}
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded[.drawOverlay], HotkeyAction.drawOverlay.defaultBinding)
        XCTAssertEqual(HotkeyAction.allCases.map { decoded[$0] }, HotkeyAction.allCases.map { $0.defaultBinding })
    }
}

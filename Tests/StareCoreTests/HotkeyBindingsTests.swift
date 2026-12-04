import Carbon.HIToolbox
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
        // Compared against Carbon itself, never against literals: an earlier
        // version of this test pinned 4096 for command and 16384 for control,
        // which are `controlKey` and `rightOptionKey` — so `⌘⇧1` was registered
        // as `⌃⇧1` and pressing the shortcut the app advertised did nothing.
        // The constants are the only authority here.
        XCTAssertEqual(UInt32(cmdKey), 256)
        XCTAssertEqual(UInt32(shiftKey), 512)
        XCTAssertEqual(UInt32(optionKey), 2048)
        XCTAssertEqual(UInt32(controlKey), 4096)

        XCTAssertEqual(HotkeyModifiers.command.carbonFlags, UInt32(cmdKey))
        XCTAssertEqual(HotkeyModifiers.option.carbonFlags, UInt32(optionKey))
        XCTAssertEqual(HotkeyModifiers.control.carbonFlags, UInt32(controlKey))
        XCTAssertEqual(HotkeyModifiers.shift.carbonFlags, UInt32(shiftKey))
        XCTAssertEqual(
            HotkeyModifiers([.option, .shift]).carbonFlags,
            UInt32(optionKey | shiftKey)
        )
        // The three capture shortcuts travel as exactly what the pane says.
        XCTAssertEqual(
            HotkeyModifiers([.command, .shift]).carbonFlags,
            UInt32(cmdKey | shiftKey)
        )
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
        // hotkeys — and since S7 the Recognise Text gesture, whose ⌘⇧0 moved
        // into the map. The count is pinned on purpose, so a silently dropped
        // or silently added action fails here.
        XCTAssertEqual(HotkeyAction.allCases.count, 9)
        for action in HotkeyAction.allCases {
            XCTAssertEqual(HotkeyBindings.standard[action], action.defaultBinding)
            XCTAssertFalse(action.title.isEmpty)
        }
    }

    // MARK: Recognise Text joins the map (S7)

    func testRecogniseTextJoinsTheMapWithItsShippedDefault() {
        let standard = HotkeyBindings.standard
        // The shipped constant stays exactly what it was — it is now the
        // action's default, never a separately registered binding.
        XCTAssertEqual(standard[.recognizeText], TextRecognitionHotkeyDefaults.binding)
        XCTAssertEqual(
            HotkeyAction.recognizeText.defaultBinding,
            HotkeyBinding(key: .zero, modifiers: [.command, .shift])
        )
        XCTAssertEqual(HotkeyAction.recognizeText.defaultBinding.key.keyCode, 29) // kVK_ANSI_0
        XCTAssertEqual(HotkeyAction.recognizeText.title, "Recognise Text")
        // The shipped defaults are still pairwise distinct, ⌘⇧0 included.
        let values = HotkeyAction.allCases.map { standard[$0] }
        XCTAssertEqual(Set(values).count, HotkeyAction.allCases.count)
    }

    func testAnOldStoredMapWithoutRecogniseTextYieldsTheDefault() throws {
        // A blob written before the action existed decodes with today's
        // behaviour: ⌘⇧0 armed by the map, like every other action.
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
        XCTAssertEqual(decoded[.recognizeText], TextRecognitionHotkeyDefaults.binding)
        XCTAssertEqual(decoded[.captureHistory], HotkeyAction.captureHistory.defaultBinding)
    }

    func testRecogniseTextRefusesWhatTheOthersRefuse() {
        var bindings = HotkeyBindings.standard
        let original = bindings
        // ⌘⇧0 is recogniseText's own binding: another action cannot take it.
        let taken = HotkeyBindings.standard[.recognizeText]
        XCTAssertEqual(bindings.conflictingAction(for: taken), .recognizeText)
        let result = bindings.assigning(taken, to: .captureArea)
        XCTAssertEqual(result.failureValue ?? nil, .conflict(.recognizeText))
        XCTAssertEqual(bindings, original, "a refused assignment leaves the map untouched")

        // A modifier-less binding is refused for this action like any other.
        var second = HotkeyBindings.standard
        let modifierLess = HotkeyBinding(key: .zero, modifiers: [])
        XCTAssertEqual(
            second.assigning(modifierLess, to: .recognizeText).failureValue ?? nil,
            .invalidBinding
        )
    }

    func testRecogniseTextIsRebindableLikeTheOthers() {
        var bindings = HotkeyBindings.standard
        let binding = HotkeyBinding(key: .nine, modifiers: [.control, .option])
        XCTAssertTrue(bindings.assigning(binding, to: .recognizeText).isOk)
        XCTAssertEqual(bindings[.recognizeText], binding)
        // The other actions keep their defaults.
        XCTAssertEqual(bindings[.captureArea], HotkeyAction.captureArea.defaultBinding)
        XCTAssertEqual(bindings.conflictingAction(for: binding), .recognizeText)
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
        XCTAssertEqual(commandShift.carbonFlags, UInt32(cmdKey | shiftKey))
    }

    func testTheCaptureHotkeysDoNotCollideWithTheExistingDefaults() {
        // ⌥⇧A/M/P/W/I and ⌘⇧0 (the fixed one) versus ⌘⇧1/2/4: every default is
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

    // MARK: Migrating a replaced shipped default

    func testAStoredBlobCarryingTheReplacedControlShiftDefaultsIsMigratedToTheShippedCommandShift() throws {
        // The exact document an install that ran the build before the ⌘⇧ change
        // saved: modifiers 12 is control + shift, keys 1 / 2 / 3. The shipped
        // defaults became ⌘⇧1 / ⌘⇧2 / ⌘⇧4, so a stored entry that merely repeats
        // the replaced default must follow it instead of preserving it — that is
        // why the three shortcuts looked dead on that install.
        let json = """
        {
          "drawOverlay": {"key": "a", "modifiers": 10},
          "pointerHighlight": {"key": "m", "modifiers": 10},
          "pin": {"key": "p", "modifiers": 10},
          "whiteboard": {"key": "w", "modifiers": 10},
          "captureHistory": {"key": "i", "modifiers": 10},
          "captureFullDisplay": {"key": "1", "modifiers": 12},
          "captureApp": {"key": "2", "modifiers": 12},
          "captureArea": {"key": "3", "modifiers": 12}
        }
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))

        XCTAssertEqual(decoded[.captureFullDisplay], HotkeyBinding(key: .one, modifiers: [.command, .shift]))
        XCTAssertEqual(decoded[.captureApp], HotkeyBinding(key: .two, modifiers: [.command, .shift]))
        XCTAssertEqual(decoded[.captureArea], HotkeyBinding(key: .four, modifiers: [.command, .shift]))
        // The actions whose default never changed keep their stored values.
        XCTAssertEqual(decoded[.drawOverlay], HotkeyBinding(key: .a, modifiers: [.option, .shift]))
        XCTAssertEqual(decoded[.captureHistory], HotkeyBinding(key: .i, modifiers: [.option, .shift]))
    }

    func testAReconciledBlobKeepsADeliberateRebindToTheOldCombination() throws {
        // The migration runs once. A map written after it — here with the user
        // deliberately putting the area shortcut back on ⌃⇧3 — is left alone,
        // so rebinding to an old default still means what it says.
        var bindings = HotkeyBindings.standard
        let oldArea = HotkeyBinding(key: .three, modifiers: [.control, .shift])
        XCTAssertTrue(bindings.assigning(oldArea, to: .captureArea).isOk)

        let data = try JSONEncoder().encode(bindings)
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: data)

        XCTAssertEqual(decoded[.captureArea], oldArea)
    }

    func testAStoredCaptureBindingThatWasNeverAShippedDefaultIsKept() throws {
        // Only the exact replaced defaults migrate. A binding the owner chose
        // himself — ⌃⇧9 was never shipped — survives the migration untouched.
        let json = """
        {"captureArea": {"key": "9", "modifiers": 12}}
        """
        let decoded = try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))

        XCTAssertEqual(decoded[.captureArea], HotkeyBinding(key: .nine, modifiers: [.control, .shift]))
        XCTAssertEqual(decoded[.captureFullDisplay], HotkeyAction.captureFullDisplay.defaultBinding)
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

    // MARK: An ordinary, macOS-owned binding (v0.8 R8)

    func testCommandShiftThreeBindsAsAnOrdinaryCaptureAreaShortcut() {
        // R8: "al intentar poner cmd+shift+3 como shortcut para captura de
        // area no me deja" — the app accepts it like any other binding and
        // leaves the decision to the human, never refusing a combination on
        // macOS's behalf.
        var bindings = HotkeyBindings.standard
        let commandShiftThree = HotkeyBinding(key: .three, modifiers: [.command, .shift])
        XCTAssertTrue(bindings.assigning(commandShiftThree, to: .captureArea).isOk)
        XCTAssertEqual(bindings[.captureArea], commandShiftThree)
        // The map stays complete and conflict-free afterwards.
        XCTAssertEqual(bindings.conflictingAction(for: commandShiftThree), .captureArea)
        let values = HotkeyAction.allCases.map { bindings[$0] }
        XCTAssertEqual(Set(values).count, HotkeyAction.allCases.count)
    }

    func testTheAppNamesTheMacOSOwnerOfAReservedBindingAndWhereToFreeIt() {
        // R8: with the binding accepted, the companion line remembers the
        // owner that macOS's own shortcut has to be unticked first, and
        // where. The pure half this layer owns: the location, verbatim, and
        // the entry, verbatim as macOS names it in that pane — the wording
        // around them is pinned at the Stare layer beside `displayTitle`.
        XCTAssertEqual(
            ReservedMacOSShortcut.settingsPath,
            "System Settings → Keyboard → Keyboard Shortcuts → Screenshots"
        )
        XCTAssertEqual(
            ReservedMacOSShortcut.owner(for: HotkeyBinding(key: .three, modifiers: [.command, .shift]))?.menuEntry,
            "Save picture of screen as a file",
            "the entry is named as macOS names it in the Screenshots pane"
        )
        // A combination macOS does not itself answer has no owner.
        XCTAssertNil(ReservedMacOSShortcut.owner(
            for: HotkeyBinding(key: .nine, modifiers: [.command, .shift])
        ))
        XCTAssertNil(ReservedMacOSShortcut.owner(
            for: HotkeyBinding(key: .a, modifiers: [.option, .shift])
        ))
    }

    func testTheReservedOwnersAreTheScreenshotsPaneEntriesNamedAsMacOSNamesThem() {
        // Every macOS-owned combination of the Screenshots pane, with the
        // entry name this very machine's pane reads it under. Only these
        // combos are owned; ⌘⇧1 and ⌘⇧2 are free, which is why the shipped
        // defaults work.
        let expected: [HotkeyBinding: String] = [
            HotkeyBinding(key: .three, modifiers: [.command, .shift]):
                "Save picture of screen as a file",
            HotkeyBinding(key: .three, modifiers: [.control, .command, .shift]):
                "Copy picture of screen to the clipboard",
            HotkeyBinding(key: .four, modifiers: [.command, .shift]):
                "Save picture of selected area as a file",
            HotkeyBinding(key: .four, modifiers: [.control, .command, .shift]):
                "Copy picture of selected area to the clipboard",
            HotkeyBinding(key: .five, modifiers: [.command, .shift]):
                "Screenshot and recording options",
        ]
        for (binding, entry) in expected {
            XCTAssertEqual(ReservedMacOSShortcut.owner(for: binding)?.menuEntry, entry,
                           "the combination of \(binding.key.character) and \(binding.modifiers.rawValue) is owned by macOS's “\(entry)”")
        }
        XCTAssertNil(ReservedMacOSShortcut.owner(
            for: HotkeyBinding(key: .one, modifiers: [.command, .shift])
        ))
        XCTAssertNil(ReservedMacOSShortcut.owner(
            for: HotkeyBinding(key: .two, modifiers: [.command, .shift])
        ))
    }
}

import XCTest

@testable import Stare
import StareCore

/// v0.8 R8, the delivery half: macOS answers its own Screenshots
/// combinations (⇧⌘3 among them) before any app sees the keystroke, so a
/// focused recorder receives nothing and the owner's press looks like a
/// refusal (what he reported). While a global hotkey is being recorded,
/// Stare registers those few combinations as temporary hotkeys of its own —
/// the same registration the app already trusts for its live bindings — so
/// the press reaches the recorder through Stare instead of being eaten, and
/// at the end of the recording every temporary registration lets go.
@MainActor
final class ReservedShortcutProbeTests: XCTestCase {
    private var captured: [HotkeyBinding] = []
    private var probe: ReservedShortcutProbe?
    /// A registration a test made live, released in teardown after the
    /// probe's own registrations let go.
    private var live: GlobalHotkeyManager?

    override func setUp() {
        super.setUp()
        captured = []
        probe = ReservedShortcutProbe()
        live = nil
    }

    override func tearDown() {
        // Always let go, so no test leaves the press of a Screenshots
        // combination routed into a dead handler for the rest of the suite.
        probe?.disarm()
        probe = nil
        live = nil
        captured = []
        super.tearDown()
    }

    // MARK: RED — the probe the owner's press needs

    func testArmingRegistersEveryScreenshotsCombinationStareDoesNotOwn() {
        func arm() { probe?.arm { [weak self] binding in self?.captured.append(binding) } }
        arm()

        XCTAssertEqual(probe?.armed.count, ReservedMacOSShortcut.screenshotsPane.count,
                       "all five Screenshots combinations are probed, registered through the real Carbon path")
        for reserved in ReservedMacOSShortcut.screenshotsPane {
            XCTAssertEqual(probe?.armed.contains(reserved.binding), true,
                           "\(reserved.binding.key.rawValue) with \(reserved.binding.modifiers.rawValue) is probed")
        }

        // The combinations are free again (teardown disarmed, re-armed
        // here): an immediate re-arm after a disarm succeeds through the
        // real Carbon registry, which refuses a duplicate.
        probe?.disarm()
        arm()
        XCTAssertEqual(probe?.armed.count, ReservedMacOSShortcut.screenshotsPane.count)
    }

    func testTheProbeDeliversThePressedBindingToTheRecorder() {
        // This is the owner's press, delivered: ⇧⌘3 for Capture Area.
        probe?.arm { [weak self] binding in self?.captured.append(binding) }
        probe?.routes[HotkeyBinding(key: .three, modifiers: [.command, .shift])]?()

        XCTAssertEqual(captured, [HotkeyBinding(key: .three, modifiers: [.command, .shift])],
                       "the route hands the recorder the combination that was pressed, not a canned one")
    }

    func testDisarmLetsEveryCombinationGo() {
        probe?.arm { [weak self] binding in self?.captured.append(binding) }
        probe?.disarm()

        XCTAssertEqual(probe?.armed.isEmpty, true)
        XCTAssertTrue(probe?.routes.isEmpty ?? false, "no route can fire a dead recording")
        XCTAssertEqual(captured.isEmpty, true)
    }

    func testACombinationTheAppAlreadyOwnsStaysWithItsOwner() {
        // A live registration of the app owns ⇧⌘3: the probe cannot and must
        // not take it (Carbon refuses the duplicate), so the probe leaves
        // that combination out and the owner binding keeps answering.
        let manager = GlobalHotkeyManager()
        var liveFired = 0
        let binding = HotkeyBinding(key: .three, modifiers: [.command, .shift])
        XCTAssertTrue(manager.apply(binding, to: .captureHistory, handler: { liveFired += 1 }))
        live = manager

        probe?.arm { [weak self] binding in self?.captured.append(binding) }

        XCTAssertEqual(probe?.armed.contains(binding), false,
                       "the combination Stare itself owns is not probed twice")
        XCTAssertTrue(probe?.routes.isEmpty ?? false || !(probe?.routes ?? [:]).keys.contains(binding),
                      "no probe route exists for the combination the live binding answers")
    }
}

import AppKit
import XCTest

@testable import Stare
import StareCore

/// S1 (v0.6): the FIRST click on either capture picker's surface is a capture.
///
/// Both pickers are `.borderless` + `.nonactivatingPanel` windows, and at open
/// time only the panel under the pointer is made key. A click that arrives
/// while a panel is not key is that window's *first mouse*, and AppKit answers
/// a first mouse by consuming it unless the hit view says it accepts it. The
/// owner reported the consequence exactly: "se captura la app pero solo si doy
/// click sobre el texto/pill si doy click sobre cualquier otra cosa no hace
/// nada" — the hover pill's own `NSTextField` is a control, and controls accept
/// the first mouse, so the pill was the only place where one click captured.
///
/// The rule is per view, so the pin is per view: every picker surface the user
/// can click answers `acceptsFirstMouse` with true. Nothing here drives a real
/// mouse — xctest cannot, and the route tests' own note says so — so the pin is
/// the decision AppKit reads, not the click it produces.
@MainActor
final class PickerFirstClickTests: XCTestCase {

    // MARK: - The app picker

    /// S1: the window picker's surface captures on the first click, anywhere on
    /// it — not only over the pill.
    func testTheAppPickerSurfaceAcceptsTheFirstMouse() {
        let view = AppPickerContentView(controller: makeAppPickerController())
        XCTAssertTrue(
            view.acceptsFirstMouse(for: firstMouseEvent()),
            "S1: the app picker's first click must reach the click path instead of being swallowed by AppKit")
    }

    // MARK: - The display picker

    /// S1: the display picker's borders answer the same way, so one click on a
    /// display's border captures it even when that panel never became key.
    func testTheDisplayPickerBorderAcceptsTheFirstMouse() {
        let controller = DisplayPickerController(
            cardFrames: [CGRect(x: 0, y: 0, width: 100, height: 100)],
            displayIDs: [1],
            onSelect: { _ in },
            onCancel: {})
        let view = DisplayPickerBorderView(
            frame: NSRect(x: 0, y: 0, width: 100, height: 100),
            displayID: 1,
            controller: controller)
        XCTAssertTrue(
            view.acceptsFirstMouse(for: firstMouseEvent()),
            "S1: the display picker's first click on a border must reach the choose path too")
    }

    // MARK: - Fixtures

    private func makeAppPickerController() -> AppPickerController {
        AppPickerController(
            screenFrames: [CGRect(x: 0, y: 0, width: 100, height: 100)],
            candidates: { [] },
            ownPID: 0,
            primaryScreenTop: 100,
            makeTarget: { _ in nil },
            onSelect: { _ in },
            onCancel: {})
    }

    /// The event AppKit passes to `acceptsFirstMouse(for:)`: a left click at the
    /// view's own origin. Its fields are not what the rule reads — the answer is
    /// the only thing under test.
    private func firstMouseEvent() -> NSEvent? {
        NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1)
    }
}

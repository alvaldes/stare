import AppKit
import XCTest
@testable import Stare
import StareCore

/// No control of the guide holds keyboard focus when a screen appears: the
/// focus ring shows up only once the user presses Tab. Return and Escape keep
/// working without focus, because they are key equivalents of the window.
///
/// Opens the real guide window through its controller, so this class puts a
/// window on screen.
@MainActor
final class OnboardingInitialFocusTests: XCTestCase {
    private final class DeniedClient: ScreenRecordingClient, @unchecked Sendable {
        func preflight() -> Bool { false }
        func request() -> Bool { false }
        func canCapture() -> Bool { false }
        func openPrivacySettings() {}
    }

    private var controller: OnboardingWindowController?

    override func tearDown() {
        controller?.window?.close()
        controller = nil
        super.tearDown()
    }

    private func makeController() -> OnboardingWindowController {
        let controller = OnboardingWindowController(
            permission: ScreenRecordingPermission(client: DeniedClient()),
            onDismissOverlay: {},
            onFinish: { _ in }
        )
        self.controller = controller
        return controller
    }

    private func settle(_ seconds: TimeInterval = 0.4) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    func testTheWelcomeOpensWithNothingFocused() throws {
        let controller = makeController()
        controller.show(startingAt: .welcome)
        settle()

        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(controller.flow.step, .welcome)
        XCTAssertTrue(window.firstResponder === window, "no control may hold focus before the first Tab, found \(String(describing: window.firstResponder))")
    }

    func testThePermissionStepOpensWithNothingFocused() throws {
        let controller = makeController()
        controller.show(startingAt: .welcome)
        settle()
        controller.flow.advance()
        settle()

        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(controller.flow.step, .permission)
        XCTAssertTrue(window.firstResponder === window, "no control may hold focus before the first Tab, found \(String(describing: window.firstResponder))")
    }

    /// Reopening the guide from the menu bar or Settings: straight to the
    /// permission, with nothing focused either.
    func testReopeningTheGuideOpensOnThePermissionWithNothingFocused() throws {
        let controller = makeController()
        controller.show()
        settle()

        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(controller.flow.step, .permission)
        XCTAssertTrue(window.firstResponder === window, "no control may hold focus before the first Tab, found \(String(describing: window.firstResponder))")
    }
}

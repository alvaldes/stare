import XCTest
@testable import StareCore

/// The first-run guide opens on a welcome step that says what Stare is and
/// how to start it, before it asks for Screen Recording. Reopening the guide
/// later (menu bar, Settings) goes straight to the permission.
@MainActor
final class OnboardingFlowTests: XCTestCase {
    func testFirstRunStartsOnTheWelcomeStep() {
        let flow = OnboardingFlow()
        flow.start(at: OnboardingFlow.initialStep(isFirstRun: true))
        XCTAssertEqual(flow.step, .welcome)
    }

    func testReopeningTheGuideStartsOnThePermissionStep() {
        let flow = OnboardingFlow()
        flow.start(at: OnboardingFlow.initialStep(isFirstRun: false))
        XCTAssertEqual(flow.step, .permission)
    }

    func testContinueFromWelcomeMovesToThePermissionStep() {
        let flow = OnboardingFlow()
        flow.start(at: .welcome)
        flow.advance()
        XCTAssertEqual(flow.step, .permission)
    }

    func testContinueOnThePermissionStepStaysThere() {
        let flow = OnboardingFlow()
        flow.start(at: .permission)
        flow.advance()
        XCTAssertEqual(flow.step, .permission)
    }

    func testStartingAgainResetsAFlowThatHadAdvanced() {
        let flow = OnboardingFlow()
        flow.start(at: .welcome)
        flow.advance()
        flow.start(at: .welcome)
        XCTAssertEqual(flow.step, .welcome)
    }
}

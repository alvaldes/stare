import XCTest

@testable import Stare
import StareCore

/// screen-permission S1/S2/S4, from the independent verifier of the first
/// version of this change, kept as regression coverage: nothing the app does on
/// its own may capture the screen, and the one thing that can — the guide's
/// Check again, or the pane's Refresh — settles a grant TCC already recorded.
@MainActor
final class PermissionHonestyProbes: XCTestCase {
    private final class FakeClient: ScreenRecordingClient, @unchecked Sendable {
        var preflightResult = true
        var captureResult = true
        private(set) var preflightCalls = 0
        private(set) var captureCalls = 0
        private(set) var requestCalls = 0

        func preflight() -> Bool {
            preflightCalls += 1
            return preflightResult
        }
        func request() -> Bool {
            requestCalls += 1
            return preflightResult
        }
        func canCapture() -> Bool {
            captureCalls += 1
            return captureResult
        }
        func openPrivacySettings() {}
    }

    /// S2: activation — what opening the board does — captures nothing.
    func testActivationNeverCaptures() {
        let client = FakeClient()
        let pane = PermissionProbe(permission: ScreenRecordingPermission(client: client))
        XCTAssertNotNil(pane)

        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        XCTAssertEqual(client.captureCalls, 0, "activation must not capture (S2)")
        XCTAssertGreaterThan(client.preflightCalls, 0, "it asks the non-prompting question instead")
    }

    /// S4: the guide's Check again is the user's action, and it settles a grant
    /// the poll could never settle on its own.
    func testTheGuidesCheckAgainCanProveTheGrant() {
        let client = FakeClient()
        let model = OnboardingModel(permission: ScreenRecordingPermission(client: client))
        model.refresh()
        XCTAssertEqual(model.access, .grantedPendingRestart)

        model.probe()

        XCTAssertEqual(model.access, .granted, "the guide's own action must be able to settle")
        XCTAssertEqual(client.captureCalls, 1, "settling needs exactly one explicit capture")
    }

    /// S4: the poll stays capture-free and never settles by itself, however many
    /// times it runs.
    func testARepeatedCaptureFreePollNeverSettles() {
        let client = FakeClient()
        let model = OnboardingModel(permission: ScreenRecordingPermission(client: client))
        for _ in 0..<5 { model.refresh() }

        XCTAssertEqual(model.access, .grantedPendingRestart)
        XCTAssertEqual(client.captureCalls, 0)
    }

    /// S1/S5: asking the system for the permission is not a capture.
    func testRequestAccessNeverCaptures() {
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)

        _ = permission.requestAccess()

        XCTAssertEqual(client.captureCalls, 0)
        XCTAssertEqual(client.requestCalls, 1)
    }

    /// Known gap, documented rather than fixed (verifier's F1): a grant proven
    /// earlier is kept, so a user who switches Stare off and on in System
    /// Settings during the same run is still told the grant is on while the
    /// next real capture fails. Pinned so a change is visible.
    func testAProvenGrantIsKeptEvenWhenTheCaptureNowFails() {
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.probe()
        XCTAssertEqual(permission.access, .granted)

        client.captureResult = false

        XCTAssertEqual(permission.refresh(), .granted, "current behaviour: a proven grant is sticky")
        XCTAssertEqual(client.captureCalls, 1, "refresh did not re-prove it")
    }
}

import XCTest

@testable import Stare
import StareCore

/// screen-permission S1/S2: the paths that refresh on their own — the app
/// becoming active (which is what opening the board does), the Permissions
/// pane appearing, the guide's poll — never start a real capture, because a
/// real capture without the per-process grant is exactly what shows macOS's
/// "bypass the system private window picker" dialog. Only the pane's Refresh
/// button asks for one.
@MainActor
final class ScreenRecordingProbeGatingTests: XCTestCase {
    /// Records every call so the test can count the ones that matter.
    private final class RecordingClient: ScreenRecordingClient, @unchecked Sendable {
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
            return captureResult
        }

        func canCapture() -> Bool {
            captureCalls += 1
            return captureResult
        }

        func openPrivacySettings() {}
    }

    /// A refresh of the probe the pane publishes — what activation and
    /// `onAppear` run — captures nothing, whatever the system would answer.
    func testARefreshNeverCaptures() {
        let client = RecordingClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))

        probe.refresh()

        XCTAssertEqual(client.captureCalls, 0, "a plain refresh never starts a real capture")
        XCTAssertGreaterThan(client.preflightCalls, 0, "it still asks the non-prompting question")
    }

    /// The one button that is allowed to prove the grant does capture.
    func testTheExplicitProbeCapturesOnce() {
        let client = RecordingClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))
        client.captureResult = true

        probe.probe()

        XCTAssertEqual(client.captureCalls, 1, "the explicit probe is the one capture")
        XCTAssertEqual(probe.access, .granted)
    }

    /// A grant that no capture has proven yet reads as pending, and the
    /// capture-free refresh keeps saying so instead of quietly proving it.
    func testAGrantWithoutAProvenCaptureStaysPendingUntilTheProbe() {
        let client = RecordingClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))

        probe.refresh()
        XCTAssertEqual(probe.access, .grantedPendingRestart)
        XCTAssertEqual(client.captureCalls, 0)

        probe.probe()
        XCTAssertEqual(probe.access, .granted)
        XCTAssertEqual(client.captureCalls, 1)
    }

    /// TCC saying no short-circuits both paths: nothing is captured either way.
    func testADeniedGrantCapturesNothingOnEitherPath() {
        let client = RecordingClient()
        client.preflightResult = false
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))

        probe.refresh()
        XCTAssertEqual(probe.access, .denied)
        probe.probe()
        XCTAssertEqual(probe.access, .denied)

        XCTAssertEqual(client.captureCalls, 0, "TCC says no: the probe has nothing to prove")
    }
}

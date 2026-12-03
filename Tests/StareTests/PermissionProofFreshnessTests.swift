import XCTest

@testable import Stare
import StareCore

/// screen-permission S7: the grant is only as fresh as its evidence. Being sent
/// to System Settings makes that evidence stale — the grant may have been
/// switched off and on while the user was away — so nothing may claim `.granted`
/// until a probe or a real capture proves it again.
@MainActor
final class PermissionProofFreshnessTests: XCTestCase {
    private final class FakeClient: ScreenRecordingClient, @unchecked Sendable {
        var preflightResult = true
        var captureResult = true
        private(set) var preflightCalls = 0
        private(set) var captureCalls = 0

        func preflight() -> Bool {
            preflightCalls += 1
            return preflightResult
        }
        func request() -> Bool { preflightResult }
        func canCapture() -> Bool {
            captureCalls += 1
            return captureResult
        }
        func openPrivacySettings() {}
    }

    func testGoingToSystemSettingsMakesTheProofStale() {
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.probe()
        XCTAssertEqual(permission.access, ScreenRecordingAccess.granted)

        permission.openSettings()

        XCTAssertEqual(
            permission.refresh(), ScreenRecordingAccess.grantedPendingRestart,
            "the grant may have changed at the pane the user was sent to"
        )
        XCTAssertEqual(client.captureCalls, 1, "and refresh still never captures")
        XCTAssertEqual(permission.probe(), ScreenRecordingAccess.granted, "asking settles it again")
        XCTAssertEqual(client.captureCalls, 2)
    }

    /// A real capture re-proves a stale grant without anyone asking, so the
    /// board settles itself as soon as the user captures again.
    func testARealCaptureSettlesAStaleProof() {
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.probe()
        permission.openSettings()
        XCTAssertEqual(permission.refresh(), ScreenRecordingAccess.grantedPendingRestart)

        XCTAssertEqual(permission.noteCaptureSucceeded(), ScreenRecordingAccess.granted)
        XCTAssertEqual(permission.refresh(), ScreenRecordingAccess.granted, "the evidence is fresh again")
    }

    /// A TCC revocation is still read as it always was: preflight says no, so the
    /// state is denied whatever was proven before.
    func testARevokedGrantIsDeniedNotStale() {
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.probe()
        XCTAssertEqual(permission.access, ScreenRecordingAccess.granted)

        client.preflightResult = false

        XCTAssertEqual(permission.refresh(), ScreenRecordingAccess.denied)
    }
}

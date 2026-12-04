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

    /// owner pass 2026-12-04, S1: the pane listens to the permission's own
    /// change signal. A grant proven by another consumer — a capture the app
    /// delivered, the guide's Check again — lands in the probe without the
    /// owner pressing Refresh, and the banner and the sidebar dot follow it.
    func testAChangeProvenByAnotherConsumerLandsInTheProbeWithoutARefresh() {
        let client = RecordingClient()
        let permission = ScreenRecordingPermission(client: client)
        let probe = PermissionProbe(permission: permission)
        XCTAssertEqual(probe.access, .denied, "fixture: the fresh probe reads the unproven state")

        // The delivery seam proves the grant from a capture the app performed
        // (S7) — nobody touches the settings probe.
        XCTAssertEqual(permission.noteCaptureSucceeded(), .granted)
        XCTAssertEqual(
            probe.access, .granted,
            "the delivered capture reached the pane — the owner had no Refresh press to make")

        // A real capture that fails for permission demotes it; the pane
        // follows again, and the listening itself never captured anything.
        client.preflightResult = false
        XCTAssertEqual(permission.noteCaptureDenied(), .denied, "fixture: TCC also dropped the grant")
        XCTAssertEqual(
            probe.access, .denied,
            "the change lands in the pane too, without anyone calling refresh()")
        XCTAssertEqual(
            client.captureCalls, 0,
            "listening is an echo of real evidence — it never starts its own capture")
    }

    // MARK: - owner pass round three, S17: the permission syncs when Settings opens

    /// S17: every Settings open refreshes the state AND runs the real probe
    /// when the capture-free refresh already says the system allows a capture
    /// (preflight true: `.grantedPendingRestart` here). In that state a probe
    /// cannot raise the macOS bypass dialog, the reason opens used to hold it
    /// back — so a grant whose per-process half landed while Settings was
    /// closed shows as `.granted` the moment the owner opens Settings, with
    /// no press. The probe is bounded to ONE per open: the activations after
    /// the open keep the capture-free refresh.
    func testSettingsOpenWithAPendingRestartStateProbesOnceAndLandsGranted() {
        let client = RecordingClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))
        probe.refresh()
        XCTAssertEqual(probe.access, .grantedPendingRestart, "fixture: TCC grants, no real capture has proven it")
        XCTAssertEqual(client.captureCalls, 0, "fixture: the plain refresh never captures")

        probe.settingsOpened()

        XCTAssertEqual(probe.access, .granted, "the pending-restart grant proves itself on the open")
        XCTAssertEqual(client.captureCalls, 1, "the ONE probe the open may run")

        // The bound does not lift while the window sits open: an ordinary
        // activation after the open stays capture-free.
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(client.captureCalls, 1, "never per activation — once per open")
        XCTAssertEqual(probe.access, .granted, "the state holds")
    }

    /// S17: a Settings open at a `.denied` state refreshes, and probes ZERO
    /// times — that is the state where a real capture would ask.
    /// Non-prompting preflight questions only.
    func testSettingsOpenWithADeniedStateProbesZeroTimes() {
        let client = RecordingClient()
        client.preflightResult = false
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))

        probe.settingsOpened()

        XCTAssertEqual(probe.access, .denied, "TCC says no: the open cannot prove anything")
        XCTAssertEqual(client.captureCalls, 0, "a real capture while denied would raise the prompt — the open never probes")
        XCTAssertGreaterThanOrEqual(client.preflightCalls, 1, "the capture-free refresh always runs")
    }
}

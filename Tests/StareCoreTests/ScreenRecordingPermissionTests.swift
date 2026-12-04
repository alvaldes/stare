import XCTest

@testable import StareCore

/// Tests for the Screen Recording permission state machine (T4/S1–S2): an
/// injected client answers the TCC questions (preflight, request, real
/// capture probe) and the model turns the answers into an observable
/// `ScreenRecordingAccess`. Every test asserts both the observed state and the
/// exact client call log — what the client was asked, and what it was not.
///
/// The refresh rule (screen-permission T1/S1): `refresh()` is *capture-free*.
/// It consults the non-prompting `preflight()` only; the real capture probe is
/// the separate, explicit `probe()` and runs only when a user action asks for
/// it. The rules each test pins:
///
/// - `preflight()` false → `.denied`; nothing else is consulted (unchanged).
/// - `preflight()` true → the state the last real capture evidence
///   established: `.grantedPendingRestart` — the honest reading of a TCC
///   grant this process has not proven capturing with — unless real capture
///   evidence has proven `.granted` and nothing has demoted it (S7). A
///   proven `.granted` is only as fresh as its evidence: a later real
///   capture that fails for permission demotes it. No capture is ever
///   started by `refresh()`.
/// - `probe()` asks `canCapture()` and lands on `.granted` or
///   `.grantedPendingRestart` (and on `.denied` without any capture when
///   preflight says no).
///
/// The observations (screen-permission T4/S7): the two outcomes a real
/// capture can have are reported to the model — `noteCaptureSucceeded()`
/// proves `.granted`, `noteCaptureDenied()` demotes a proven grant to
/// `.grantedPendingRestart` — and neither observation captures anything
/// itself: the evidence is a capture that already happened elsewhere.

/// Recording fake: every method increments a counter and returns a value the
/// test set beforehand, so each rule can assert the calls that happened *and*
/// the calls that must not happen. Tests confine it to the main actor, so the
/// mutable state never races.
private final class FakeScreenRecordingClient: ScreenRecordingClient, @unchecked Sendable {
    var preflightResult = false
    var requestResult = false
    var canCaptureResult = false

    private(set) var preflightCalls = 0
    private(set) var requestCalls = 0
    private(set) var canCaptureCalls = 0
    private(set) var openSettingsCalls = 0

    func preflight() -> Bool {
        preflightCalls += 1
        return preflightResult
    }

    func request() -> Bool {
        requestCalls += 1
        return requestResult
    }

    func canCapture() -> Bool {
        canCaptureCalls += 1
        return canCaptureResult
    }

    func openPrivacySettings() {
        openSettingsCalls += 1
    }
}

@MainActor
final class ScreenRecordingPermissionTests: XCTestCase {
    // MARK: refresh — denied

    /// First refresh with preflight false → `.denied`, and nothing else is
    /// asked: no capture probe, no request, no settings round trip.
    func testFirstRefreshPreflightFalseIsDeniedWithoutProbeRequestOrSettings() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = false
        client.canCaptureResult = true  // must not be consulted
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }

        permission.refresh()

        XCTAssertEqual(permission.access, .denied)
        XCTAssertEqual(client.preflightCalls, 1)
        XCTAssertEqual(client.canCaptureCalls, 0)
        XCTAssertEqual(client.requestCalls, 0)
        XCTAssertEqual(client.openSettingsCalls, 0)
        XCTAssertTrue(changes.isEmpty, "denied → denied is not a change")
    }

    // MARK: refresh — capture-free (screen-permission T1/S1)

    /// Preflight true never starts the real capture probe: `refresh()` reports
    /// `.grantedPendingRestart` — the honest reading of a TCC grant this
    /// process has not proven capturing with — with zero probes, and a later
    /// refresh keeps reporting it without asking the probe again.
    func testPreflightTrueRefreshesGrantedPendingRestartWithoutEverProbing() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = true  // consulted only by the explicit probe
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }

        XCTAssertEqual(permission.refresh(), .grantedPendingRestart)
        XCTAssertEqual(permission.access, .grantedPendingRestart)

        // Even with the capture now succeeding, a plain refresh may not start
        // one: the probe is the explicit operation's job.
        XCTAssertEqual(permission.refresh(), .grantedPendingRestart)
        XCTAssertEqual(client.preflightCalls, 2)
        XCTAssertEqual(client.canCaptureCalls, 0, "refresh() is capture-free")
        XCTAssertEqual(client.requestCalls, 0)
        XCTAssertEqual(client.openSettingsCalls, 0)
        XCTAssertEqual(changes, [.grantedPendingRestart], "denied → grantedPendingRestart is the one change")
    }

    /// A `.granted` state can only be established by real capture evidence —
    /// the explicit probe here — and once proven, `refresh()` keeps reporting
    /// it without capturing again: the state is as fresh as its evidence, and
    /// a refresh re-proves nothing.
    func testRefreshKeepsAProvenGrantedStateWithoutCapturing() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = false
        let permission = ScreenRecordingPermission(client: client)
        permission.refresh()
        let preflightCallsAfterDenial = client.preflightCalls

        client.preflightResult = true
        client.canCaptureResult = true
        permission.probe()
        XCTAssertEqual(permission.access, .granted)
        let probeCalls = client.canCaptureCalls

        XCTAssertEqual(permission.refresh(), .granted)
        XCTAssertEqual(permission.access, .granted)
        XCTAssertEqual(client.canCaptureCalls, probeCalls, "refresh() never captures")
        // One preflight for the explicit probe, one for the capture-free refresh.
        XCTAssertEqual(client.preflightCalls, preflightCallsAfterDenial + 2)
    }

    // MARK: refresh — granted but this process still cannot capture

    /// The grant appeared mid-session (a previous refresh saw preflight
    /// false): the capture-free refresh reports `.grantedPendingRestart`
    /// without any capture.
    func testGrantAppearedMidSessionAndRefreshIsCaptureFreeGrantedPendingRestart() {
        let client = FakeScreenRecordingClient()
        let permission = ScreenRecordingPermission(client: client)

        client.preflightResult = false
        client.canCaptureResult = true
        permission.refresh()
        XCTAssertEqual(permission.access, .denied)

        // The user flips the switch in System Settings; TCC now says granted,
        // and this instance has no proof of a capture.
        client.preflightResult = true
        client.canCaptureResult = false
        permission.refresh()

        XCTAssertEqual(permission.access, .grantedPendingRestart)
        XCTAssertEqual(client.preflightCalls, 2)
        XCTAssertEqual(client.canCaptureCalls, 0, "refresh() is capture-free")
        XCTAssertEqual(client.requestCalls, 0)
    }

    /// After a restart the state is the same: a fresh instance whose *first*
    /// refresh already sees preflight true reports `.grantedPendingRestart`
    /// too, without any capture. Documented rule — `.denied` would contradict
    /// preflight, and the restart copy is accurate whatever the grant's age
    /// (see `ScreenRecordingPermission.refresh`).
    func testGrantExistedBeforeFirstLaunchAndRefreshReportsGrantedPendingRestartWithoutProbing() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = false
        let permission = ScreenRecordingPermission(client: client)

        permission.refresh()

        XCTAssertEqual(permission.access, .grantedPendingRestart)
        XCTAssertEqual(permission.access.isGranted, false)
        XCTAssertEqual(client.preflightCalls, 1)
        XCTAssertEqual(client.canCaptureCalls, 0)
    }

    // MARK: observations — a real capture is the proof (screen-permission T4/S7)

    /// A real capture that succeeded proves `.granted` without ever answering
    /// through the capture probe, and every later capture-free refresh keeps
    /// reporting it without capturing either.
    func testCaptureSucceededProvesGrantedAndRefreshReportsItWithoutCapturing() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = true  // the evidence is the capture; the probe stays untouched
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }

        XCTAssertEqual(permission.noteCaptureSucceeded(), .granted)
        XCTAssertEqual(permission.access, .granted)
        XCTAssertEqual(
            client.canCaptureCalls, 0,
            "the observation reports a capture that already happened — it never probes")
        XCTAssertEqual(changes, [.granted], "the proof registers as exactly one change")

        XCTAssertEqual(
            permission.refresh(), .granted,
            "the proven state survives a capture-free refresh")
        XCTAssertEqual(permission.access, .granted)
        XCTAssertEqual(client.canCaptureCalls, 0, "refresh() never re-proves it")
    }

    /// A real capture that failed for permission demotes a proven `.granted`
    /// back to `.grantedPendingRestart` — the same-run case that used to lie —
    /// and fires `onChange` exactly once for the demotion; the later
    /// capture-free refresh reports the demoted state, never the stale grant.
    func testCaptureDeniedDemotesAProvenGrantedToPendingAndFiresOnChangeOnce() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = true
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }

        _ = permission.probe()  // an earlier real capture proved it
        XCTAssertEqual(permission.access, .granted)
        XCTAssertEqual(changes, [.granted])

        client.canCaptureResult = false  // the grant turned stale mid-run

        XCTAssertEqual(
            permission.noteCaptureDenied(), .grantedPendingRestart,
            "the failed real capture demotes the proven grant")
        XCTAssertEqual(permission.access, .grantedPendingRestart)
        XCTAssertEqual(
            client.canCaptureCalls, 1,
            "the demotion came from the failed capture — the observation never started another")
        XCTAssertEqual(changes, [.granted, .grantedPendingRestart], "onChange fires once for it")

        XCTAssertEqual(permission.refresh(), .grantedPendingRestart)
        XCTAssertEqual(
            changes, [.granted, .grantedPendingRestart],
            "the refresh reports the last evidence, not the stale grant")
    }

    /// A denied capture while TCC has not granted this process reports
    /// `.denied`, not pending: a missing grant is never "granted pending".
    func testCaptureDeniedWithPreflightFalseReportsDeniedNotPending() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = false
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }

        XCTAssertEqual(permission.noteCaptureDenied(), .denied)
        XCTAssertEqual(permission.access, .denied, "not granted pending")
        XCTAssertEqual(client.canCaptureCalls, 0)
        XCTAssertTrue(changes.isEmpty, "denied → denied is not a change")
    }

    /// Neither observation starts a capture itself: a recording fake proves
    /// zero captures across both.
    func testNeitherObservationStartsACaptureProbe() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = true  // must never be consulted by an observation
        let permission = ScreenRecordingPermission(client: client)

        _ = permission.noteCaptureSucceeded()
        _ = permission.noteCaptureDenied()

        XCTAssertEqual(
            client.canCaptureCalls, 0,
            "an observation reports a capture it saw — it never captures")
        XCTAssertEqual(client.requestCalls, 0)
        XCTAssertEqual(client.openSettingsCalls, 0)
    }

    // MARK: probe — the explicit real-capture operation (screen-permission T1/S3)

    /// The explicit probe consults the real capture: a successful capture
    /// lifts the state to `.granted`, and the very probe that proved it is the
    /// only capture the instance paid for.
    func testProbeCallsTheCaptureAndGrantsOnSuccess() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = false
        let permission = ScreenRecordingPermission(client: client)
        permission.refresh()
        XCTAssertEqual(permission.access, .grantedPendingRestart)

        client.canCaptureResult = true
        let afterProbe = permission.probe()

        XCTAssertEqual(afterProbe, .granted)
        XCTAssertEqual(permission.access, .granted)
        XCTAssertEqual(client.canCaptureCalls, 1, "the probe is one real capture")
        XCTAssertEqual(client.requestCalls, 0)
        XCTAssertEqual(client.openSettingsCalls, 0)
    }

    /// A failing real capture lands on `.grantedPendingRestart`: preflight
    /// says granted, so `.denied` would contradict the system, and the only
    /// other truthful state is "granted but this process cannot capture yet".
    func testProbeWithFailingCaptureLandsOnGrantedPendingRestart() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        client.canCaptureResult = false
        let permission = ScreenRecordingPermission(client: client)

        let afterProbe = permission.probe()

        XCTAssertEqual(afterProbe, .grantedPendingRestart)
        XCTAssertEqual(permission.access, .grantedPendingRestart)
        XCTAssertEqual(client.preflightCalls, 1)
        XCTAssertEqual(client.canCaptureCalls, 1)
        XCTAssertEqual(client.requestCalls, 0)
    }

    /// Preflight false short-circuits the probe too: `.denied` without any
    /// capture, exactly the refresh rule.
    func testProbeWithPreflightFalseIsDeniedWithoutCapturing() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = false
        client.canCaptureResult = true  // must not be consulted
        let permission = ScreenRecordingPermission(client: client)

        XCTAssertEqual(permission.probe(), .denied)
        XCTAssertEqual(permission.access, .denied)
        XCTAssertEqual(client.preflightCalls, 1)
        XCTAssertEqual(client.canCaptureCalls, 0)
        XCTAssertEqual(client.requestCalls, 0)
        XCTAssertEqual(client.openSettingsCalls, 0)
    }

    // MARK: onChange

    /// denied → grantedPendingRestart via a capture-free refresh, then
    /// granted via the explicit probe, fire `onChange` exactly once each;
    /// refreshing again with the same answers fires nothing.
    func testTransitionDeniedToPendingRestartAndProbeToGrantedFireOnChangeOnce() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = false
        client.canCaptureResult = true
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }

        permission.refresh()
        XCTAssertTrue(changes.isEmpty, "denied → denied is not a change")

        client.preflightResult = true
        client.canCaptureResult = false
        permission.refresh()
        XCTAssertEqual(changes, [.grantedPendingRestart])

        client.canCaptureResult = true
        permission.probe()
        XCTAssertEqual(changes, [.grantedPendingRestart, .granted])

        permission.refresh()
        permission.refresh()
        XCTAssertEqual(changes, [.grantedPendingRestart, .granted], "same answer must not notify again")
    }

    // MARK: requestAccess

    /// `requestAccess()` calls `request()` exactly once per call and then
    /// refreshes capture-free, so the caller observes the post-request state —
    /// `.grantedPendingRestart` or `.denied` in practice, never `.granted`:
    /// requesting never starts the real capture probe.
    func testRequestAccessCallsRequestOnceAndRefreshesCaptureFree() {
        let client = FakeScreenRecordingClient()
        let permission = ScreenRecordingPermission(client: client)

        client.requestResult = true
        client.preflightResult = false
        client.canCaptureResult = true  // must not be consulted
        XCTAssertEqual(permission.requestAccess(), .denied)
        XCTAssertEqual(permission.access, .denied)

        // The user accepts the system prompt: preflight turns true, but a
        // fresh TCC grant only becomes usable after a restart, so the state is
        // pending — the real capture is nobody's business except the explicit
        // probe.
        client.preflightResult = true
        let afterGrant = permission.requestAccess()

        XCTAssertEqual(afterGrant, .grantedPendingRestart)
        XCTAssertEqual(permission.access, .grantedPendingRestart)
        XCTAssertEqual(client.requestCalls, 2, "one call per requestAccess()")
        XCTAssertEqual(client.preflightCalls, 2, "requestAccess() refreshes exactly once")
        XCTAssertEqual(client.canCaptureCalls, 0, "requestAccess() never starts the capture probe")
    }

    // MARK: openSettings

    /// `openSettings()` forwards to the client exactly once per call.
    func testOpenSettingsForwardsOncePerCall() {
        let client = FakeScreenRecordingClient()
        let permission = ScreenRecordingPermission(client: client)

        permission.openSettings()
        permission.openSettings()

        XCTAssertEqual(client.openSettingsCalls, 2)
        XCTAssertEqual(client.preflightCalls, 0)
        XCTAssertEqual(client.canCaptureCalls, 0)
        XCTAssertEqual(client.requestCalls, 0)
    }

    // MARK: observer list (owner pass 2026-12-04, S1)

    /// The permission's change reaches the registered observations alongside
    /// `onChange`, which keeps firing for the onboarding exactly as it always
    /// did. A grant proven by ANY consumer — the guide's own probe, a capture
    /// the app delivered — is observable the same way.
    func testAnObservationHearsChangesAlongsideChangeCallback() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }
        var observed: [ScreenRecordingAccess] = []
        permission.addObservation { observed.append($0) }

        _ = permission.noteCaptureSucceeded()
        XCTAssertEqual(permission.access, .granted)
        XCTAssertEqual(
            changes, [.granted],
            "onChange keeps its single-callback contract for the onboarding guide")
        XCTAssertEqual(
            observed, [.granted],
            "the registered observation heard the same change")

        client.preflightResult = false
        _ = permission.noteCaptureDenied()
        XCTAssertEqual(permission.access, .denied)
        XCTAssertEqual(changes, [.granted, .denied])
        XCTAssertEqual(observed, [.granted, .denied])
    }

    /// A released observation hears no more, and `onChange` keeps working
    /// for the onboarding: the release drains the list, it never touches the
    /// single callback.
    func testAReleasedObservationHearsNoMoreAndOnChangeKeepsFiring() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        let permission = ScreenRecordingPermission(client: client)
        var changes: [ScreenRecordingAccess] = []
        permission.onChange = { changes.append($0) }
        var observed: [ScreenRecordingAccess] = []
        let observation = permission.addObservation { observed.append($0) }
        permission.removeObservation(observation)

        _ = permission.noteCaptureSucceeded()

        XCTAssertEqual(
            changes, [.granted],
            "onChange still fires after an observation was released")
        XCTAssertEqual(observed, [], "the released observation heard nothing")
    }

    /// A registered observation is a change listener only: a state the
    /// permission already held, and any repeated answer, fires nothing at
    /// all — the rule `onChange` already lives by.
    func testObservationsFireOnlyOnAnActualChange() {
        let client = FakeScreenRecordingClient()
        client.preflightResult = true
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.refresh()  // denied → grantedPendingRestart, before anyone listens
        XCTAssertEqual(permission.access, .grantedPendingRestart)

        var observed: [ScreenRecordingAccess] = []
        permission.addObservation { observed.append($0) }

        XCTAssertEqual(permission.refresh(), .grantedPendingRestart)
        XCTAssertEqual(
            observed, [],
            "the unchanged state fired nothing — a listener fed stale states would stay permanently behind")
    }

    // MARK: isGranted

    /// `isGranted` is true only for `.granted`: a pending-restart state can
    /// never be mistaken for a working permission.
    func testIsGrantedIsTrueOnlyForGranted() {
        XCTAssertFalse(ScreenRecordingAccess.denied.isGranted)
        XCTAssertTrue(ScreenRecordingAccess.granted.isGranted)
        XCTAssertFalse(ScreenRecordingAccess.grantedPendingRestart.isGranted)
    }

    // MARK: UI copy

    /// Each state carries English title/detail copy for the onboarding UI.
    /// The pending-restart detail must name the restart *and* the other way
    /// out: after a rebuild TCC's stored authorization stops matching the
    /// binary, and no restart repairs that, so the copy may not promise that a
    /// restart alone is enough.
    func testStatesCarryUITitlesAndDetails() {
        for state in [ScreenRecordingAccess.denied, .granted, .grantedPendingRestart] {
            XCTAssertFalse(state.title.isEmpty, "\(state) needs a title")
            XCTAssertFalse(state.detail.isEmpty, "\(state) needs a detail")
        }
        XCTAssertTrue(
            ScreenRecordingAccess.grantedPendingRestart.detail.localizedCaseInsensitiveContains("restart"),
            "the pending-restart detail must tell the user to restart the app"
        )
        XCTAssertTrue(
            ScreenRecordingAccess.grantedPendingRestart.detail.localizedCaseInsensitiveContains("System Settings"),
            "the pending-restart detail must also say to re-authorize in System Settings, the only remedy that survives an app update"
        )
    }
}

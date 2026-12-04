import XCTest
import SwiftUI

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

    /// screen-permission S7 (the verifier's F1, resolved): a grant an earlier
    /// real capture proved is demoted by the next real capture that fails for
    /// permission — even in the same run — and the capture-free refresh
    /// reports the demotion, so the pane cannot keep saying "on" while the
    /// next real capture fails.
    func testADeniedRealCaptureDemotesAProvenGrantEvenInTheSameRun() {
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.probe()
        XCTAssertEqual(permission.access, .granted)

        client.captureResult = false

        XCTAssertEqual(
            permission.noteCaptureDenied(), .grantedPendingRestart,
            "the failed real capture is the proof the grant turned stale")
        XCTAssertEqual(permission.refresh(), .grantedPendingRestart)
        XCTAssertEqual(
            client.captureCalls, 1,
            "the demotion came from the failed capture — refresh never re-proved it")
    }

    // MARK: - owner pass round two, S14 — the state resolves on the way back

    /// S14: "Open System Settings…" marks the proof stale because WE sent the
    /// user there; the activation right after the trip then runs the real
    /// probe once, so a grant made in System Settings lands as `.granted`
    /// without a manual Refresh. The probe is bounded: exactly one capture
    /// per trip, and the next activation is capture-free again.
    func testComingBackFromOpenSettingsProbesOnceAndLandsGranted() {
        let client = FakeClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))

        // The starting point is the owner's spot: TCC grants, this process
        // has no real-capture evidence yet — the capture-free refresh answers
        // pending-restart and captures nothing.
        probe.refresh()
        XCTAssertEqual(probe.access, .grantedPendingRestart)
        XCTAssertEqual(client.captureCalls, 0)

        probe.openSettings()
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        XCTAssertEqual(
            client.captureCalls, 1,
            "the activation after the trip runs the real probe exactly once")
        XCTAssertEqual(
            probe.access, .granted,
            "the grant made in System Settings proves itself on the way back")

        // The bound: the flag is spent. The next ordinary activation keeps
        // the capture-free refresh.
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(
            client.captureCalls, 1,
            "the probe runs once per System Settings trip, never per activation")
    }

    /// S14: an ordinary activation — coming back from anything else — keeps
    /// the capture-free refresh and never captures.
    func testAnActivationWithoutTheTripNeverCaptures() {
        let client = FakeClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))

        probe.refresh()
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        XCTAssertEqual(client.captureCalls, 0, "an activation without the trip captures nothing")
        XCTAssertGreaterThan(client.preflightCalls, 0, "it asks the non-prompting question instead")
        XCTAssertEqual(probe.access, .grantedPendingRestart, "the state does not change behind the user's back")
    }

    // MARK: - owner pass round three, S17: the open syncs with reality

    /// S17 through the real surface: OPENING Settings — the shell's body, as
    /// `SettingsWindowController` hosts it — refreshes the state and runs the
    /// real probe exactly once when the capture-free refresh already said the
    /// system allows a capture (.grantedPendingRestart). A grant whose
    /// per-process half landed while Settings was closed lands WITHOUT the
    /// owner pressing anything. Bounded: one probe per open; the hosting view
    /// is recreated on every open (`shOw()`), so the shell's `onAppear` runs
    /// its own once, and the activations after it keep the capture-free
    /// refresh.
    func testOpeningSettingsProbesOnceAndLandsGranted() {
        let client = FakeClient()
        let probe = PermissionProbe(permission: ScreenRecordingPermission(client: client))
        probe.refresh()
        XCTAssertEqual(probe.access, .grantedPendingRestart, "fixture: TCC grants, no real capture has proven it")
        XCTAssertEqual(client.captureCalls, 0, "fixture: the plain refresh never captures")

        // The real Settings shell, in a real window like the app hosts it —
        // the render tests' window discipline: primary screen, ordered out
        // before the test ends.
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        // The Updates card starts a due-check the moment it appears; an open
        // of Settings in the test must neither hold network work nor race it.
        model.updateSchedule = .never
        let shell = SettingsView(
            model: model,
            permission: probe,
            minimumContentSize: SettingsWindowController.minimumContentSize
        )
        let hosting = NSHostingView(rootView: shell)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: SettingsWindowController.minimumContentSize),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.confineToPrimaryScreen()
        window.contentView = hosting
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        XCTAssertEqual(client.captureCalls, 1, "the open runs the real probe exactly once")
        XCTAssertEqual(probe.access, .granted, "the pending-restart grant proves itself on the open")

        window.orderOut(nil)
    }

    // MARK: screen-permission T4/S7 — the delivery seam observes real captures

    /// The capture the controller delivers is the proof: one delivered
    /// display capture moves the state to `.granted` without the client's
    /// capture probe ever running — the evidence is the capture itself.
    func testAScreenCaptureTheControllerDeliversProvesTheGrant() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        let service = CaptureNothingFake()

        let controller = self.makeController(captureService: service, permission: permission)
        defer { dismissCards(of: controller) }

        controller.captureFullDisplay(displayID: firstDisplayID())

        XCTAssertEqual(service.captureCount, 1, "the delivery seam ran exactly one real capture")
        XCTAssertEqual(permission.access, .granted, "the delivered capture proved the grant")
        XCTAssertEqual(
            client.captureCalls, 0,
            "the evidence is the capture itself — the client's probe never ran")
    }

    /// The case that used to lie: a grant proven by an earlier capture is
    /// demoted by a real capture the system denies for permission — the
    /// delivery seam sees both outcomes, so the state stops claiming "on"
    /// while the next capture fails.
    func testAScreenCaptureTheSystemDeniesDemotesAProvenGrant() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        let client = FakeClient()
        let permission = ScreenRecordingPermission(client: client)
        _ = permission.probe()
        XCTAssertEqual(permission.access, .granted)
        let service = CaptureNothingFake()
        service.deniesAtCapture = true

        let controller = self.makeController(captureService: service, permission: permission)
        defer { dismissCards(of: controller) }

        controller.captureFullDisplay(displayID: firstDisplayID())

        XCTAssertEqual(service.captureCount, 1, "a real capture was attempted")
        XCTAssertEqual(
            permission.access, .grantedPendingRestart,
            "the denied real capture demoted the proven grant in the same run")
        XCTAssertEqual(
            client.captureCalls, 1,
            "only the user's explicit probe ever captured through the client")
    }

    // MARK: S7 helpers — the delivery seam under test

    /// A `ScreenCapturing` fake: the permission gate inside the controller
    /// sees `hasPermission`, the capture itself either answers with pixels or
    /// — when `deniesAtCapture` — throws the exact error a real
    /// `CaptureService` throws for a missing Screen Recording grant.
    private final class CaptureNothingFake: ScreenCapturing {
        var hasPermission = true
        var deniesAtCapture = false
        private(set) var captureCount = 0

        func requestPermission() {}

        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            captureCount += 1
            if deniesAtCapture { throw CaptureError.permissionDenied }
            return Self.solidPixels()
        }

        private static func solidPixels() -> CGImage {
            let context = CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8,
                bytesPerRow: 8 * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            return context.makeImage()!
        }
    }

    /// The controller with ONE Screen Recording model wired for the delivery
    /// seam (S7), clipboard-only so no capture writes into the user's folders,
    /// and a pasteboard of its own so a live drag elsewhere never blocks.
    private func makeController(
        captureService: ScreenCapturing,
        permission: ScreenRecordingPermission
    ) -> OverlayController {
        let preferences = PreferencesModel(store: InMemoryPreferenceStore())
        preferences.capture = CapturePreference(destination: .clipboard)
        let controller = OverlayController(
            captureService: captureService,
            preferences: preferences,
            history: CaptureHistory(capacity: 4),
            editorHandoff: { _, _ in },
            permission: permission
        )
        controller.pasteboard = NSPasteboard(name: .init("stare.tests.permission-honesty"))
        return controller
    }

    /// The display of the first attached screen — the capture seam answers to
    /// real display ids.
    private func firstDisplayID() -> CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    /// The capture card a delivered capture leaves on screen; the next test
    /// must not inherit it.
    private func dismissCards(of controller: OverlayController) {
        for card in controller.captureCardsForTesting.openCards {
            controller.captureCardsForTesting.dismiss(card)
        }
    }
}

/// The same in-memory store the settings render tests use, so the model never
/// touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

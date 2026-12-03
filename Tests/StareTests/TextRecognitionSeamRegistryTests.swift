import AppKit
import XCTest

@testable import Stare

/// The OCR gesture's two capture seams and its closing re-sync (backdrop
/// round two, R6 — the independent verifier's finding on B6): the OCR gesture
/// (⌘⇧0) is the ONE capture seam that never synced the gesture-surface
/// registry (`ScreenContent.setGestureWindowNumbers`), so the loupe's seed
/// frame captured the gesture's own veil and pill, and a veil number that
/// survived an ended gesture would keep its hole punched into the next
/// capture — the registry is process-wide. These tests pin the SAME sweep the
/// controller runs (`ScreenContent.gestureWindowNumbers(in: NSApp.windows)`),
/// never a second classifier: at the loupe's seam, at the recognition
/// capture's seam, and when the gesture closes.
@MainActor
final class TextRecognitionSeamRegistryTests: XCTestCase {

    private var foundState: LeaveAsFound.State!
    /// The veils a failed test leaves live, closed in teardown.
    private var windows: [TextSelectionWindow] = []

    override func setUp() {
        super.setUp()
        foundState = LeaveAsFound.capture()
        // Same promotion re-establishment TextSelectionWindowTests relies on:
        // the gesture opens a key panel, so this precondition is on this
        // class's own surface.
        let app = NSApplication.shared
        if app.activationPolicy() != .regular, !app.isActive {
            app.setActivationPolicy(.regular)
        }
        // The process-wide registry never carries this class's numbers out.
        ScreenContent.setGestureWindowNumbers([])
    }

    override func tearDown() {
        for window in windows {
            window.closeWithoutCallbacks()
        }
        windows = []
        ScreenContent.setGestureWindowNumbers([])
        LeaveAsFound.restore(foundState)
        super.tearDown()
    }

    // MARK: - Fakes

    final class ClipboardSpy: ClipboardWriting {
        private(set) var copied: [String] = []
        func copyString(_ string: String) { copied.append(string) }
    }

    /// Fake Screen Recording: the pixels are a stub, and at every capture the
    /// spy records exactly what the capture filter would read — the registry
    /// state at the seam, which is where this defect lives.
    final class RegistrySpyScreenCapture: ScreenCapturing {
        private let lock = NSLock()
        private let stub: CGImage

        init() {
            let context = CGContext(
                data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            stub = context.makeImage()!
        }

        var hasPermission = true
        private(set) var captureCount = 0
        private(set) var registries: [[CGWindowID]] = []

        func requestPermission() {}

        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            lock.lock()
            defer { lock.unlock() }
            captureCount += 1
            registries.append(ScreenContent.currentGestureWindowNumbers)
            return stub
        }

        /// For main-actor readers polling on the run loop.
        var anyCaptureRan: Bool {
            lock.lock()
            defer { lock.unlock() }
            return captureCount > 0
        }
    }

    private func waitFor(_ condition: () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    /// Drives one real flow gesture open (the veil on the pointer's display,
    /// the loupe seed capture under way) over the registry spy. Begins with
    /// the registry empty — yesterday's unsynced state the OCR seam never
    /// refreshed — and hands back the live veil window.
    private func openGestureOverFlow(
        spy: RegistrySpyScreenCapture
    ) throws -> (TextRecognitionFlow, TextSelectionWindow) {
        guard let pointerFrame = TextSelectionWindow.screenFrame(
            containing: NSEvent.mouseLocation, in: NSScreen.screens.map(\.frame))
        else {
            throw XCTSkip("the pointer is on no display: the flow would refuse the gesture")
        }
        let flow = TextRecognitionFlow(
            client: TextRecognitionClient(captureService: spy, clipboard: ClipboardSpy()))
        flow.begin()
        XCTAssertTrue(waitFor { spy.anyCaptureRan }, "the loupe's seed capture ran at the seam")
        let veil = try XCTUnwrap(
            NSApp.windows.compactMap { window in window as? TextSelectionWindow }.first,
            "the gesture's own veil is live on screen")
        windows.append(veil)
        return (flow, veil)
    }

    // MARK: - Timing probe (temporary)

    func testProbePanelLeavesTheWindowListAfterCloseAndAfterOrderOut() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty)
        let veil = TextSelectionWindow(pointerFrame: NSScreen.screens.first!.frame)
        windows.append(veil)
        veil.orderFrontRegardless()
        let listedAtFront = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        veil.closeWithoutCallbacks()
        let listedAfterClose = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        veil.orderOut(nil)
        let listedAfterOrderOut = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let listedAfterSpin = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        print("PROBE listedAtFront=\(listedAtFront) listedAfterClose=\(listedAfterClose) listedAfterOrderOut=\(listedAfterOrderOut) listedAfterSpin=\(listedAfterSpin) veilNumber=\(veil.windowNumber)")

        // Same panel with the test's retained window reference dropped: does
        // the listing follow the retention?
        windows.removeAll()
        let veilNumber = veil.windowNumber
        let listedAtTheSameTurn = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let listedAfterAnotherSpin = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        print("PROBE veilNumber=\(veilNumber) listedAtTheSameTurn=\(listedAtTheSameTurn) listedAfterAnotherSpin=\(listedAfterAnotherSpin)")
    }

    // MARK: - The loupe's seed frame runs on the seam's fresh sweep

    func testTheLoupesSeedFrameRunsOnTheSweepTheSeamDerivesWithTheVeilIn() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "a capture gesture needs a display")

        let spy = RegistrySpyScreenCapture()
        let (flow, veil) = try openGestureOverFlow(spy: spy)
        defer { veil.handleEscapeKey() }
        let veilNumber = try XCTUnwrap(CGWindowID(exactly: veil.windowNumber))

        XCTAssertEqual(spy.registries[0], ScreenContent.gestureWindowNumbers(in: NSApp.windows),
                       "the loupe's seam reads exactly the same sweep the controller runs")
        XCTAssertTrue(spy.registries[0].contains(veilNumber),
                      "the veil ordered front at that moment is registered — the loupe's frame keeps it out of the pixels")
    }

    // MARK: - The recognition capture runs on the seam's fresh sweep

    func testTheRecognitionCaptureRunsOnTheFreshRegistryNotAStaleVeilNumber() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "recognition needs a real graphics session")
        let screen = try XCTUnwrap(NSScreen.screens.first)

        // A veil number that survived an ended gesture: the recognition capture
        // must not run on whatever the registry last held.
        ScreenContent.setGestureWindowNumbers([987_654])

        let spy = RegistrySpyScreenCapture()
        let client = TextRecognitionClient(captureService: spy, clipboard: ClipboardSpy())
        let result = await client.recognize(selection: screen.frame.insetBy(dx: 100, dy: 100), on: screen)
        XCTAssertNotEqual(result, .permissionMissing, "the spy carries the permission")

        XCTAssertEqual(spy.captureCount, 1, "the preflight passed and the capture ran")
        XCTAssertEqual(spy.registries[0], ScreenContent.gestureWindowNumbers(in: NSApp.windows),
                       "the recognition capture reads exactly the seam's fresh sweep")
        XCTAssertTrue(spy.registries[0].isEmpty,
                      "no gesture surface is live here — a stale veil number may not exclude anything")
    }

    // MARK: - The closing re-sync

    func testClosingTheGesturePutsItsVeilNumberOutOfTheRegistry() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "a capture gesture needs a display")

        let spy = RegistrySpyScreenCapture()
        let (flow, veil) = try openGestureOverFlow(spy: spy)
        let veilNumber = try XCTUnwrap(CGWindowID(exactly: veil.windowNumber))
        XCTAssertTrue(ScreenContent.currentGestureWindowNumbers.contains(veilNumber),
                      "at the loupe's seam the veil was registered; Escape must retire it")

        let handled = veil.handleEscapeKey()
        XCTAssertTrue(handled, "the veil accepted the escape at all")
        XCTAssertTrue(veil.isDismissed, "the surface dismissed")
        XCTAssertTrue(!ScreenContent.currentGestureWindowNumbers.contains(veilNumber),
                      "immediately after escape: registry=\(ScreenContent.currentGestureWindowNumbers) sweep=\(ScreenContent.gestureWindowNumbers(in: NSApp.windows)) veilNumber=\(veilNumber)")

        XCTAssertTrue(waitFor { !ScreenContent.currentGestureWindowNumbers.contains(veilNumber) },
                      "the close re-syncs: the veil's number can never punch a hole into a later capture")
        // The retained panel stays listed in NSApp.windows, so the sweep
        // alone still finds it — assert the registry without the closed
        // veil's number, alongside everything the sweep still justly holds.
        XCTAssertEqual(ScreenContent.currentGestureWindowNumbers,
                       ScreenContent.gestureWindowNumbers(in: NSApp.windows).filter { $0 != veilNumber })
    }
}

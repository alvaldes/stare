import AppKit
import XCTest

@testable import Stare
import StareCore

/// T7 (S4/S5/S7): the `storesSessionOnExit` guard the route tests do not
/// reach — a drawing session still stores and restores, the lean ⌘⇧4 session
/// neither writes nor drops the archive, a board opened after one still stores,
/// and a display-parameter change mid-gesture never strands the lean session.
@MainActor
final class AreaSessionStoreGuardTests: XCTestCase {
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        var image: CGImage?
        func requestPermission() {}
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            guard hasPermission, let image else { throw CaptureError.permissionDenied }
            return image
        }
    }

    private final class Store: PreferenceStore {
        var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) {
            if let value { values[key] = value } else { values.removeValue(forKey: key) }
        }
        var archiveData: Data? { values[SessionArchive.storageKey] as? Data }
        var archive: SessionArchive? {
            archiveData.flatMap { try? JSONDecoder().decode(SessionArchive.self, from: $0) }
        }
        var durableBoard: PersistedBoard? {
            (values[BoardDurableStore.storageKey] as? Data)
                .flatMap { try? JSONDecoder().decode(PersistedBoard.self, from: $0) }
        }
    }

    private var fake: FakeCapture!
    private var prefs: PreferencesModel!
    private var store: Store!
    private var board: NSPasteboard!
    private let boot = Date(timeIntervalSince1970: 5_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(width: 20, height: 10)
        prefs = PreferencesModel(store: InMemoryPreferenceStore())
        prefs.capture = CapturePreference(destination: .clipboard)
        store = Store()
        board = NSPasteboard(name: .init("stare.tests.area-session-guard"))
        board.clearContents()
    }

    private func makeController() -> OverlayController {
        let controller = OverlayController(
            captureService: fake, preferences: prefs,
            sessionStore: BootSessionStore(store: store, bootTime: { [boot] in boot }),
            history: CaptureHistory(capacity: 4), editorHandoff: { _, _ in })
        controller.pasteboard = board
        controller.state.showArmedFrame = true
        return controller
    }

    private func solid(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func drag(_ view: OverlayView, from a: CGPoint, to b: CGPoint) {
        let window = view.window?.windowNumber ?? 0
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, a))
        view.mouseDragged(with: event(.leftMouseDragged, b))
        view.mouseUp(with: event(.leftMouseUp, b))
    }

    private func drawStroke(_ controller: OverlayController) -> UUID? {
        guard let view = controller.selfTestViews.first else { return nil }
        controller.state.tool = .pen
        drag(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300))
        return view.session.strokes.first?.id
    }

    private func press(_ controller: OverlayController) {
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureArea]?()
    }

    private func hostView(_ controller: OverlayController) -> OverlayView? {
        let location = NSEvent.mouseLocation
        return controller.selfTestViews.first { $0.window?.frame.contains(location) == true }
            ?? controller.selfTestViews.first
    }

    private func escapeEvent() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: 53)!
    }

    /// T7/S11: the guard must never cost drawing mode its own store/restore.
    func testDrawingSessionStillStoresAndRestores() throws {
        let first = makeController()
        first.activate()
        let drawn = try XCTUnwrap(drawStroke(first))
        first.deactivate(restoringFocus: false)
        let archive = try XCTUnwrap(store.archive, "the drawing session was stored")
        XCTAssertEqual(archive.displays.values.reduce(0) { $0 + $1.count }, 1)

        let second = makeController()
        second.activate()
        XCTAssertTrue(
            second.selfTestViews.contains { $0.session.strokes.first?.id == drawn },
            "the same stroke comes back")
        second.deactivate(restoringFocus: false)
    }

    /// T7/S7: a lean session holds no marks, so it must not rewrite what the
    /// last real drawing session archived.
    func testLeanSessionLeavesTheArchiveByteIdentical() throws {
        let first = makeController()
        first.activate()
        drawStroke(first)
        first.deactivate(restoringFocus: false)
        let before = try XCTUnwrap(store.archiveData)

        let second = makeController()
        press(second)
        XCTAssertTrue(second.isActive)
        hostView(second)?.keyDown(with: escapeEvent())
        XCTAssertFalse(second.isActive, "Esc closed the lean session")
        XCTAssertEqual(
            store.archiveData, before,
            "the lean session neither stores nor drops the archive")
    }

    /// T7/S11: the board still stores after a lean session — its flag must be
    /// back to a mode's rule.
    func testBoardOpenedAfterALeanSessionStillStores() throws {
        let controller = makeController()
        press(controller)
        hostView(controller)?.keyDown(with: escapeEvent())
        XCTAssertFalse(controller.isActive)
        controller.toggleBoard()
        drawStroke(controller)
        controller.toggleBoard()
        // T7/S10: the board's DURABLE home is where the pages are stored now;
        // the archive's board map is legacy-only.
        XCTAssertNotNil(
            store.durableBoard, "the board pages were stored in their durable home")
    }

    /// T7/S7: a display-parameter change while the gesture is armed must not
    /// strand the lean session — no drawing edge frame comes back, and the
    /// session still ends without the user hunting for a way out.
    func testScreenParameterChangeMidGestureDoesNotStrandTheLeanSession() throws {
        let controller = makeController()
        press(controller)
        controller.screenParametersChanged()
        XCTAssertTrue(
            controller.selfTestViews.allSatisfy { !$0.showsEdgeFrame },
            "S7: a lean session never shows the drawing edge frame")
        hostView(controller)?.keyDown(with: escapeEvent())
        XCTAssertFalse(controller.isActive, "Esc still closes the lean session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0)
    }
}

private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

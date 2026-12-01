import AppKit
import XCTest
@testable import Stare

/// R17: "el cursor de la captura de texto no es la cruz como en las otras
/// capturas". The surface already carried a cursor rect and a pushed cursor,
/// but AppKit honours cursor rects only for the window it considers active,
/// and this panel is key for part of the gesture and not for the rest — which
/// is where the pointer showed the arrow. The answer is event driven now, from
/// one place, and the tracking area asks for it.
final class TextSelectionGestureCursorTests: XCTestCase {

    private func surface() -> TextSelectionSurfaceView {
        TextSelectionSurfaceView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
    }

    /// The area has to ask: without `.cursorUpdate` nothing calls the answer
    /// and the pointer keeps the system arrow.
    func testTheSurfaceAsksAppKitForTheCursorUpdate() {
        let view = surface()
        view.updateTrackingAreas()
        let asks = view.trackingAreas.contains { $0.options.contains(.cursorUpdate) }
        XCTAssertTrue(
            asks,
            "R17: the tracking area must ask for cursor updates, or the gesture never answers the pointer")
        let always = view.trackingAreas.contains { $0.options.contains(.activeAlways) }
        XCTAssertTrue(always, "and it must be active regardless of which app owns the focus")
    }

    /// The answer itself: while the gesture is open the pointer carries the
    /// crosshair, the same cursor the area drag shows.
    func testTheOpenGestureAnswersTheCrosshair() {
        let view = surface()
        NSCursor.arrow.set()
        view.assertGestureCursor()
        XCTAssertTrue(
            NSCursor.current === NSCursor.crosshair,
            "R17: the recognise-text gesture answers the same crosshair the other captures do")
        NSCursor.arrow.set()
    }
}

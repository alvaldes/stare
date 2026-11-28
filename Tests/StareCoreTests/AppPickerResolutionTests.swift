import CoreGraphics
import XCTest

@testable import StareCore

/// T4 (capture-hotkeys S3): the pure decision behind the ⌘⇧2 app picker —
/// which window the pointer is over. The rules are the ones the picker
/// offers by: only on-screen windows qualify (S3), Stare's own windows are
/// never eligible (S6), and the point decides — the TOPMOST eligible window
/// at that point wins, never the biggest and never the first outside the
/// stacking order. A point over no eligible window resolves to nothing, so
/// the picker's highlight clears.
///
/// Eligibility itself is NOT restated here: `AppPickerResolution` funnels
/// every candidate through `FrontWindowSelection.frontmost`, the one place
/// the other-app / layer 0 / alpha / on-screen / minimum-size rules live,
/// so these tests pin the decision through that shared implementation.
final class AppPickerResolutionTests: XCTestCase {
    // MARK: - Point containment through the shared eligibility

    func testTheTopmostWindowAtThePointWinsOverTheLargest() {
        // Front-to-back: a small window in front, a huge one behind it. Both
        // contain the point; the resolution must answer the TOP one.
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 300, y: 300),
            in: [
                window(12, bounds: CGRect(x: 200, y: 200, width: 200, height: 200)),
                window(11, bounds: CGRect(x: 0, y: 0, width: 1600, height: 1000)),
            ],
            excluding: 999
        )

        XCTAssertEqual(
            picked?.windowID, 12,
            "the front window at the point wins — size decides nothing")
    }

    func testAPointOnlyTheLargerWindowContainsNamesThatWindow() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 900, y: 900),
            in: [
                window(12, bounds: CGRect(x: 200, y: 200, width: 200, height: 200)),
                window(11, bounds: CGRect(x: 0, y: 0, width: 1600, height: 1000)),
            ],
            excluding: 999
        )

        XCTAssertEqual(picked?.windowID, 11, "outside the front window, the one holding the point is offered")
    }

    func testAPointOverNothingEligibleResolvesToNothing() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 5000, y: 5000),
            in: [
                window(11, bounds: CGRect(x: 0, y: 0, width: 100, height: 100)),
                window(12, bounds: CGRect(x: 300, y: 300, width: 100, height: 100)),
            ],
            excluding: 999
        )

        XCTAssertNil(picked, "the highlight clears when the pointer is over no eligible window")
    }

    // MARK: - Own windows are never offered (S6)

    func testAnOwnWindowUnderThePointerNeverResolves() {
        // Stare's own panels sit over everything, so at this point the
        // topmost window is Stare's — it must be skipped, never offered and
        // never blocking the window underneath.
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [
                window(11, pid: 999, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
                window(12, pid: 500, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
            ],
            excluding: 999
        )

        XCTAssertEqual(picked?.windowID, 12, "the other app's window under Stare's own panel is what resolves")
    }

    func testAPointOverOnlyOwnWindowsResolvesToNothing() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [window(11, pid: 999, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))],
            excluding: 999
        )

        XCTAssertNil(picked, "Stare itself is never a choice, so the highlight clears")
    }

    // MARK: - Ineligible windows are never offered

    func testAnOffScreenWindowAtThePointIsSkipped() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [
                window(11, bounds: CGRect(x: 0, y: 0, width: 500, height: 500), onScreen: false),
                window(12, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
            ],
            excluding: 999
        )

        XCTAssertEqual(picked?.windowID, 12, "bounds are not proof that pixels exist (S3: on-screen only)")
    }

    func testAWindowOffScreenWithNothingBehindItAtThePointResolvesToNothing() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [window(11, bounds: CGRect(x: 0, y: 0, width: 500, height: 500), onScreen: false)],
            excluding: 999
        )

        XCTAssertNil(picked)
    }

    func testALayeredHelperWindowAtThePointIsSkipped() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [
                window(11, layer: 25, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
                window(12, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
            ],
            excluding: 999
        )

        XCTAssertEqual(picked?.windowID, 12, "menu bar and floating helpers are not windows a person captures")
    }

    func testATransparentWindowAtThePointIsSkipped() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [
                window(11, alpha: 0, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
                window(12, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
            ],
            excluding: 999
        )

        XCTAssertEqual(picked?.windowID, 12, "an invisible window has nothing to capture")
    }

    func testAnUndersizedWindowAtThePointIsSkipped() {
        let picked = AppPickerResolution.windowAt(
            CGPoint(x: 100, y: 100),
            in: [
                window(11, bounds: CGRect(x: 90, y: 90, width: 49, height: 400)),
                window(12, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
            ],
            excluding: 999
        )

        XCTAssertEqual(picked?.windowID, 12, "anything below the minimum size is a helper, not a choice")
    }

    // MARK: - A window spanning two displays

    func testAWindowSpanningTwoDisplaysResolvesFromEitherSideOfIt() {
        // One window whose rect runs across two displays (as the CG window
        // list reports it, one global space): the resolution is geometric
        // and display-blind — the point inside the window answers the window.
        let spanning = window(11, bounds: CGRect(x: 0, y: 0, width: 2000, height: 600))

        XCTAssertEqual(
            AppPickerResolution.windowAt(CGPoint(x: 500, y: 300), in: [spanning], excluding: 999)?.windowID,
            11,
            "the point on the first display's half is still inside the window")
        XCTAssertEqual(
            AppPickerResolution.windowAt(CGPoint(x: 1500, y: 300), in: [spanning], excluding: 999)?.windowID,
            11,
            "the point on the second display's half is still inside the window")
    }

    // MARK: - The list itself

    func testAnEmptyCandidateListResolvesToNothing() {
        XCTAssertNil(
            AppPickerResolution.windowAt(CGPoint(x: 100, y: 100), in: [], excluding: 999))
    }

    // MARK: - Helpers

    private func window(
        _ id: CGWindowID,
        pid: Int32 = 500,
        layer: Int = 0,
        alpha: Double = 1,
        bounds: CGRect = CGRect(x: 100, y: 200, width: 800, height: 600),
        onScreen: Bool = true
    ) -> WindowCandidate {
        WindowCandidate(
            windowID: id,
            ownerPID: pid,
            layer: layer,
            alpha: alpha,
            bounds: bounds,
            isOnScreen: onScreen
        )
    }
}

/// R3-005 (review-3ff0ece8607a6998): while the picker is up, the pointer
/// poll used to re-enumerate the live window list at 60 Hz, the whole time,
/// useful to nobody. The "should this tick re-enumerate" decision is the
/// pure `AppPickerPointerPoll`: a pointer settled where the last
/// enumeration already answered — inside the ring it drew, or over nothing
/// at all — needs no re-enumeration; real movement past the highlight's own
/// resolution, or the idle staleness tick, does. All coordinates and rects
/// speak the window list's own top-left space, exactly as
/// `WindowCandidate.bounds` and the pointer both arrive.
final class AppPickerPointerPollTests: XCTestCase {
    private let highlight = CGRect(x: 100, y: 200, width: 800, height: 600)
    private let settledPoint = CGPoint(x: 500, y: 500)

    func testTheFirstTickEnumerates() {
        XCTAssertTrue(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: settledPoint,
                highlightedRect: highlight,
                lastEnumeratedPoint: nil,
                secondsSinceLastEnumeration: nil),
            "never enumerated: the answer does not exist yet")
    }

    func testASettledPointerInsideTheCurrentHighlightSkipsTheEnumeration() {
        XCTAssertFalse(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: settledPoint,
                highlightedRect: highlight,
                lastEnumeratedPoint: settledPoint,
                secondsSinceLastEnumeration: 0.01),
            "the pointer stands where the last enumeration answered, inside the ring")
    }

    func testASettledPointerOverNothingHighlightedSkipsTheEnumeration() {
        XCTAssertFalse(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: settledPoint,
                highlightedRect: nil,
                lastEnumeratedPoint: settledPoint,
                secondsSinceLastEnumeration: 0.01),
            "nothing has changed since the last answer said nothing")
    }

    func testTheIdleTickKeepsASettledPointerHonest() {
        // Windows move, stack and vanish without the pointer ever moving:
        // the idle re-enumeration bounds how long a settled answer can go
        // stale, so the highlight still feels live.
        XCTAssertTrue(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: settledPoint,
                highlightedRect: highlight,
                lastEnumeratedPoint: settledPoint,
                secondsSinceLastEnumeration: AppPickerPointerPoll.idleReenumerationInterval),
            "the idle staleness tick re-enumerates")
    }

    func testJitterWithinTheHighlightResolutionStillSkips() {
        // Sub-point jitter inside the ring is not movement the highlight
        // could answer differently about.
        XCTAssertFalse(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: settledPoint,
                highlightedRect: highlight,
                lastEnumeratedPoint: CGPoint(x: 501, y: 499),
                secondsSinceLastEnumeration: 0.01))
    }

    func testMovementPastTheResolutionReenumerates() {
        XCTAssertTrue(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: CGPoint(x: 300, y: 300),
                highlightedRect: highlight,
                lastEnumeratedPoint: settledPoint,
                secondsSinceLastEnumeration: 0.01),
            "the pointer moved past the highlight's own resolution")
    }

    func testASettledPointerOutsideAStaleHighlightReenumerates() {
        // The highlight rect only changes when an enumeration runs, so a
        // settled pointer that no longer sits inside it is a stale ring.
        XCTAssertTrue(
            AppPickerPointerPoll.shouldEnumerate(
                pointer: CGPoint(x: 5, y: 5),
                highlightedRect: highlight,
                lastEnumeratedPoint: CGPoint(x: 5, y: 5),
                secondsSinceLastEnumeration: 0.01))
    }
}

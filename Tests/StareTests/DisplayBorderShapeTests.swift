import AppKit
import XCTest

@testable import Stare
import StareCore

/// T10/S12+S13 (capture-hotkeys, L25): the one display-shape decision — an
/// external display keeps its square border; the built-in panel's border
/// follows that panel's rounded corners, from one documented constant with
/// the built-in detection in one place (`DisplayBorderShape`). These tests
/// pin WHERE the decision lives and WHAT it answers — which display class
/// gets which border path — never a pixel.
@MainActor
final class DisplayBorderShapeTests: XCTestCase {
    // MARK: (a) The one decision: which display gets which radius

    /// The decision is the display's own builtin class: built-in → the
    /// panel's rounded radius, external → 0 (square) — the external monitor
    /// the owner says is right keeps drawing exactly what it drew before.
    func testAnExternalDisplayBorderStaysSquare() {
        // Any display id the system does not class as built-in. In a test
        // host there is no guarantee which real ids are builtin, so the
        // probe is the REAL decision of the real machine's displays — the
        // owner's machine has one external monitor and one built-in panel
        // (L25), and this asserts the rule over what it can observe.
        for id in externalDisplayIDs() {
            XCTAssertEqual(
                DisplayBorderShape.cornerRadius(forDisplay: id), 0,
                "an external display's border stays square — the owner's monitor is right as it is")
        }
    }

    /// The built-in panel gets the documented radius, not 0: its border
    /// follows the panel's corners instead of drawing a square rectangle
    /// over them (S12).
    func testTheBuiltinDisplayBorderFollowsThePanelsRoundedCorners() {
        // The owner's machine carries a built-in panel (L25); a headless run
        // with none attached still pins the constant rule below.
        for id in builtinDisplayIDs() {
            XCTAssertEqual(
                DisplayBorderShape.cornerRadius(forDisplay: id),
                DisplayBorderShape.builtinDisplayCornerRadius,
                "the built-in panel's border carries the documented panel radius")
            XCTAssertGreaterThan(
                DisplayBorderShape.builtinDisplayCornerRadius, 0,
                "the documented radius is a real rounding, not a square corner")
        }
    }

    // MARK: (b) The border path follows the decision

    /// A square-answer display draws the plain rect — the exact stroke the
    /// borders drew before this decision existed.
    func testASquareDisplaysBorderPathIsThePlainRect() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 200)
        for id in externalDisplayIDs() {
            let path = DisplayBorderShape.borderPath(for: rect, displayID: id)
            XCTAssertEqual(
                path.bounds.minX, rect.minX, accuracy: 0.01, "the square path hugs the rect")
            XCTAssertEqual(
                path.bounds.minY, rect.minY, accuracy: 0.01, "the square path hugs the rect")
            XCTAssertEqual(
                path.bounds.width, rect.width, accuracy: 0.01, "the square path hugs the rect")
            XCTAssertEqual(
                path.bounds.height, rect.height, accuracy: 0.01, "the square path hugs the rect")
            var hasCurve = false
            for index in 0..<path.elementCount {
                if case .curveTo = path.element(at: index) { hasCurve = true }
            }
            XCTAssertFalse(
                hasCurve,
                "an external display's border has no curved corner elements")
        }
    }

    /// A built-in panel's path carries curve elements — the rounded corners
    /// the panel's glass actually has (S12/S13) — and stays inside the
    /// display's own bounds.
    func testABuiltinDisplaysBorderPathCarriesRoundedCorners() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 200)
        for id in builtinDisplayIDs() {
            let path = DisplayBorderShape.borderPath(for: rect, displayID: id)
            var hasCurve = false
            for index in 0..<path.elementCount {
                if case .curveTo = path.element(at: index) { hasCurve = true }
            }
            XCTAssertTrue(
                hasCurve,
                "the built-in panel's border rounds its corners — not a square rectangle")
            XCTAssertTrue(
                rect.insetBy(dx: -1, dy: -1).contains(path.bounds),
                "the rounded path stays inside (±1 for the arc's winding) the display rect")
        }
    }

    // MARK: (c) The drawing/whiteboard edge frame follows the same rule (S13)

    /// The edge frame's first curve segment — the path fingerprint its
    /// radius decides.
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
    private func firstCurve(of path: CGPath) -> (cp1: CGPoint, cp2: CGPoint, end: CGPoint)? {
        var found: (cp1: CGPoint, cp2: CGPoint, end: CGPoint)?
        var prev: CGPoint = .zero
        path.applyWithBlock { element in
            let el = element.pointee
            switch el.type {
            case .moveToPoint: prev = el.points[0]
            case .addLineToPoint: prev = el.points[0]
            case .addQuadCurveToPoint: prev = el.points[1]
            case .addCurveToPoint:
                if found == nil {
                    found = (el.points[0], el.points[1], el.points[2])
                }
                prev = el.points[2]
            case .closeSubpath: break
            @unknown default: break
            }
        }
        return found
    }

    /// S13 (T10, L25: "tambien el borde del modo dibujo y el modo pizarra
    /// porque en el externo esta bien asi pero en el de la mac no tiene el
    /// mismo radio el borde superior"): the armed edge frame's path keeps
    /// the drawing frame's own 10 pt rounding on an external display; the
    /// SAME single decision answers the frame as the picker borders.
    func testTheEdgeFrameExternalPathKeepsItsOwnTenPointRounding() throws {
        let rect = CGRect(x: 3, y: 3, width: 1346, height: 872)
        for id in externalDisplayIDs() {
            let path = DisplayBorderShape.edgeFramePath(
                for: rect, displayID: id, fallbackRadius: 10)
            let fallback = CGPath(
                roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            let actual = try XCTUnwrap(firstCurve(of: path))
            let expected = try XCTUnwrap(firstCurve(of: fallback))
            XCTAssertEqual(distance(actual.cp1, expected.cp1), 0, accuracy: 0.001)
            XCTAssertEqual(distance(actual.cp2, expected.cp2), 0, accuracy: 0.001)
            XCTAssertEqual(distance(actual.end, expected.end), 0, accuracy: 0.001,
                "the external display's edge frame keeps its 10 pt drawing-frame rounding")
        }
    }

    /// The built-in panel's edge frame carries the panel's own radius — NOT
    /// the drawing frame's 10 pt «en el de la mac no tiene el mismo radio el
    /// borde superior»: the same decision answers the S13 frame as S12.
    func testTheEdgeFrameOnTheBuiltinPanelCarriesThePanelsRadius() throws {
        let rect = CGRect(x: 3, y: 3, width: 1346, height: 872)
        for id in builtinDisplayIDs() {
            let path = DisplayBorderShape.edgeFramePath(
                for: rect, displayID: id, fallbackRadius: 10)
            let panel = CGPath(
                roundedRect: rect, cornerWidth: DisplayBorderShape.builtinDisplayCornerRadius,
                cornerHeight: DisplayBorderShape.builtinDisplayCornerRadius, transform: nil)
            let fallback = CGPath(
                roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            let actual = try XCTUnwrap(firstCurve(of: path))
            let panelCurve = try XCTUnwrap(firstCurve(of: panel))
            XCTAssertEqual(distance(actual.cp1, panelCurve.cp1), 0, accuracy: 0.001)
            XCTAssertEqual(distance(actual.cp2, panelCurve.cp2), 0, accuracy: 0.001)
            XCTAssertEqual(distance(actual.end, panelCurve.end), 0, accuracy: 0.001,
                "the built-in panel's edge frame carries the panel's own radius")
            let fallbackCurve = try XCTUnwrap(firstCurve(of: fallback))
            XCTAssertGreaterThan(
                distance(actual.cp1, fallbackCurve.cp1), 0.001,
                "the built-in panel's frame must not draw the fallback radius")
        }
    }

    // MARK: (d) The constant is documented and pinned in one place

    /// The radius is ONE documented constant, 16 pt (measured on the
    /// owner's notched MacBook's built-in Liquid Retina XDR panel: the
    /// panel's physical corner arc spans ~32 physical px at 2×). Correct it
    /// here AND in its test when a measurement improves it.
    func testTheDocumentedBuiltinDisplayCornerRadiusIsPinnedInOnePlace() {
        XCTAssertEqual(
            DisplayBorderShape.builtinDisplayCornerRadius, 16,
            "the panel radius is one constant in `DisplayBorderShape` — measured 16 pt on the owner's built-in panel")
    }

    /// An absurdly small surface never rounds with a negative radius: the
    /// builder clamps the radius into the rect's half-extents.
    func testABorderPathClampsTheRadiusToTinySurfaces() {
        for id in builtinDisplayIDs() {
            let path = DisplayBorderShape.borderPath(
                for: CGRect(x: 0, y: 0, width: 8, height: 4), displayID: id)
            XCTAssertNotNil(path, "a tiny surface still gets its path")
            XCTAssertEqual(path.bounds.width, 8, accuracy: 0.01)
            XCTAssertEqual(path.bounds.height, 4, accuracy: 0.01)
        }
    }

    /// The hover's region sits inside the border's ring and clears the
    /// panel's rounded corners on a built-in display (S11's pill anchor).
    func testTheHoverRegionSitsInsideTheBordersRing() {
        let bounds = CGRect(x: 0, y: 0, width: 1352, height: 878)
        for id in builtinDisplayIDs() {
            let region = DisplayBorderShape.hoverRegion(in: bounds, displayID: id)
            XCTAssertTrue(
                bounds.insetBy(dx: 2, dy: 2).contains(region),
                "the hover pill sits inside the border's own ring (the 1 pt ring seat, cleared)")
        }
    }

    // MARK: helpers

    private func externalDisplayIDs() -> [CGDirectDisplayID] {
        NSScreen.screens.compactMap { screen -> CGDirectDisplayID? in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(number.uint32Value)
            return CGDisplayIsBuiltin(id) != 0 ? nil : id
        }
    }

    private func builtinDisplayIDs() -> [CGDirectDisplayID] {
        NSScreen.screens.compactMap { screen -> CGDirectDisplayID? in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(number.uint32Value)
            return CGDisplayIsBuiltin(id) != 0 ? id : nil
        }
    }
}

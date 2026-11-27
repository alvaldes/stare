import CoreGraphics
import XCTest

import StareCore

/// S5: a corner drag deforms the mark along its own axes, and both the default
/// drag and the ⇧ drag keep the opposite corner where it was — whatever the
/// mark's rotation, its text box or its numbered badge.
final class DeformContractTests: XCTestCase {
    private func opposite(_ handle: MarkHandle) -> MarkHandle {
        switch handle {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomLeft: .topRight
        case .bottomRight: .topLeft
        case .rotation, .body: handle
        }
    }

    /// The pointer of an own-axis drag: `x`/`y` are how many times further from
    /// the opposite handle the pointer is than the grabbed handle, along the
    /// mark's own axes. Returns the pointer and where the opposite handle was.
    private func ownAxisDrag(
        _ stroke: Stroke,
        handle: MarkHandle,
        x: CGFloat,
        y: CGFloat
    ) -> (pointer: CGPoint, oppositeAt: CGPoint) {
        let handles = MarkSelection(stroke: stroke)
            .handlePoints(rotationHandleOffset: MarkSelection.defaultRotationHandleOffset)
        let dragged = handles[handle]!
        let anchor = handles[opposite(handle)]!
        let rotate = Stroke.rotationTransform(around: stroke.anchor, by: stroke.rotation)
        let unrotate = Stroke.rotationTransform(around: stroke.anchor, by: -stroke.rotation)
        let localDragged = dragged.applying(unrotate)
        let localAnchor = anchor.applying(unrotate)
        return (
            CGPoint(
                x: localAnchor.x + x * (localDragged.x - localAnchor.x),
                y: localAnchor.y + y * (localDragged.y - localAnchor.y)
            ).applying(rotate),
            anchor
        )
    }

    private func rect() -> Stroke {
        Stroke(
            tool: .rectangle,
            ink: .red,
            points: [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 60)]
        )
    }

    // S5: a one-axis deform of a rotated mark keeps the opposite handle still —
    // the grab point never flies away because the turn moved the pivot.
    func testADeformOfARotatedMarkKeepsTheOppositeHandleStill() {
        for angle in [CGFloat.pi / 2, .pi / 4, .pi / 6] {
            let mark = MarkTransform.rotated(rect(), by: angle)
            let drag = ownAxisDrag(mark, handle: .bottomRight, x: 2, y: 1)
            let deformed = MarkTransform.scaled(mark, dragging: .bottomRight, to: drag.pointer)
            let kept = MarkSelection(stroke: deformed)
                .handlePoints(rotationHandleOffset: MarkSelection.defaultRotationHandleOffset)[.topLeft]!
            XCTAssertEqual(kept.x, drag.oppositeAt.x, accuracy: 0.5,
                           "the opposite handle must not move at \(angle) rad")
            XCTAssertEqual(kept.y, drag.oppositeAt.y, accuracy: 0.5,
                           "the opposite handle must not move at \(angle) rad")
            let box = PathBuilder.path(for: deformed).boundingBoxOfPath
            XCTAssertEqual(box.width, 200, accuracy: 0.01, "the own-axis width still doubles")
            XCTAssertEqual(box.height, 50, accuracy: 0.01, "the own-axis height is untouched")
        }
    }

    // S5: a text mark's font follows its box width, so a vertical-only drag has
    // nothing to change: the box stays exactly where it is instead of sliding.
    func testAVerticalDragOfATextMarkKeepsTheBoxWhereItIs() {
        let text = Stroke(
            tool: .text,
            ink: .blue,
            points: [CGPoint(x: 10, y: 10)],
            text: "Hola",
            textSize: CGSize(width: 100, height: 24)
        )
        for handle in [MarkHandle.topLeft, .bottomRight] {
            let drag = ownAxisDrag(text, handle: handle, x: 1, y: 2)
            let out = MarkTransform.scaled(text, dragging: handle, to: drag.pointer)
            XCTAssertEqual(out.textSize, CGSize(width: 100, height: 24),
                           "the font follows the width, so its height is unchanged")
            XCTAssertEqual(out.bounds, text.bounds,
                           "a width-preserving drag must not move the box (\(handle))")
        }
    }

    // S5: a sideways drag on a text mark squeezes it, and the box follows.
    func testASidewaysDragOfATextMarkSqueezesIt() {
        let text = Stroke(
            tool: .text,
            ink: .blue,
            points: [CGPoint(x: 10, y: 10)],
            text: "Hola",
            textSize: CGSize(width: 100, height: 24)
        )
        let drag = ownAxisDrag(text, handle: .bottomRight, x: 2, y: 1)
        let out = MarkTransform.scaled(text, dragging: .bottomRight, to: drag.pointer)
        XCTAssertEqual(out.textSize, CGSize(width: 200, height: 48),
                       "the box doubles and its height follows the font")
    }

    // S5: a numbered step keeps its badge round and its own corner: it has one
    // dimension to scale, so the width axis is what drives it.
    func testADeformOfANumberedMarkKeepsTheBadgeRoundAndTheOppositeCorner() {
        let badge = Stroke(
            tool: .number,
            ink: .red,
            points: [CGPoint(x: 100, y: 100)],
            badgeSize: PathBuilder.badgeDiameter
        )
        let drag = ownAxisDrag(badge, handle: .bottomRight, x: 2, y: 1)
        let out = MarkTransform.scaled(badge, dragging: .bottomRight, to: drag.pointer)
        let box = PathBuilder.path(for: out).boundingBoxOfPath
        XCTAssertEqual(box.width, box.height, accuracy: 0.01, "the badge stays round")
        // The badge's own corner holds. Its selection chrome widens with the
        // badge, exactly as it always did (the padding scales with the badge).
        let before = PathBuilder.path(for: badge).boundingBoxOfPath
        XCTAssertEqual(box.minX, before.minX, accuracy: 0.5, "the opposite corner stays still")
        XCTAssertEqual(box.minY, before.minY, accuracy: 0.5, "the opposite corner stays still")
        XCTAssertEqual(box.width, before.width * 2, accuracy: 0.01, "the badge doubles")
    }

    // S5: the default drag deforms one axis at a time; ⇧ is the only way to
    // keep the shape.
    func testTheDefaultDragDeformsAndShiftKeepsTheShape() {
        let drag = ownAxisDrag(rect(), handle: .bottomRight, x: 2, y: 1)
        let deformed = MarkTransform.scaled(rect(), dragging: .bottomRight, to: drag.pointer)
        var box = PathBuilder.path(for: deformed).boundingBoxOfPath
        XCTAssertEqual(box.width, 200, accuracy: 0.01, "the default drag stretches the width")
        XCTAssertEqual(box.height, 50, accuracy: 0.01, "and leaves the height alone")

        let kept = MarkTransform.scaled(rect(), dragging: .bottomRight, to: drag.pointer, keepingShape: true)
        box = PathBuilder.path(for: kept).boundingBoxOfPath
        XCTAssertEqual(box.width / box.height, 2, accuracy: 0.01, "⇧ keeps the original shape")
    }

    // S5: a whole drag past the anchor stops at the same floor a uniform scale
    // always had — the mark never mirrors and never collapses to nothing.
    func testADeformNeverMirrorsOrCollapsesARotatedMark() {
        for angle in [CGFloat(0), .pi / 2, .pi / 4] {
            let mark = MarkTransform.rotated(rect(), by: angle)
            let drag = ownAxisDrag(mark, handle: .bottomRight, x: -2, y: 3)
            let out = MarkTransform.scaled(mark, dragging: .bottomRight, to: drag.pointer)
            let box = PathBuilder.path(for: out).boundingBoxOfPath
            XCTAssertGreaterThan(box.width, 0, "no mirror at \(angle) rad")
            XCTAssertGreaterThan(box.height, 0, "no mirror at \(angle) rad")
        }
    }

    // S5: a proportional drag is exactly the shape-preserving result, so the
    // old corner drag never lost its behavior.
    func testAProportionalDragIsTheShapePreservingResult() {
        for angle in [CGFloat(0), .pi / 2, .pi / 4] {
            let mark = MarkTransform.rotated(rect(), by: angle)
            for handle in [MarkHandle.topLeft, .topRight, .bottomLeft, .bottomRight] {
                let drag = ownAxisDrag(mark, handle: handle, x: 2, y: 2)
                let deformed = MarkTransform.scaled(mark, dragging: handle, to: drag.pointer)
                let kept = MarkTransform.scaled(mark, dragging: handle, to: drag.pointer, keepingShape: true)
                for (a, b) in zip(deformed.points, kept.points) {
                    XCTAssertEqual(a.x, b.x, accuracy: 1e-9, "the diagonal drag is the uniform one")
                    XCTAssertEqual(a.y, b.y, accuracy: 1e-9, "the diagonal drag is the uniform one")
                }
            }
        }
    }

    // S5: ⇧ is the old arithmetic — the padded-handle distance ratio applied
    // about the unrotated geometry corner.
    func testTheShiftPathIsTheOldUniformArithmetic() {
        let mark = rect()
        let handles = MarkSelection(stroke: mark)
            .handlePoints(rotationHandleOffset: MarkSelection.defaultRotationHandleOffset)
        let anchorHandle = handles[.topLeft]!
        let dragged = handles[.bottomRight]!
        let pointer = CGPoint(
            x: anchorHandle.x + 2 * (dragged.x - anchorHandle.x),
            y: anchorHandle.y + 1 * (dragged.y - anchorHandle.y)
        )
        let geometry = PathBuilder.path(for: mark).boundingBoxOfPath
        let expected = MarkTransform.scaled(
            mark,
            from: CGPoint(x: geometry.minX, y: geometry.minY),
            by: MarkTransform.scaleFactor(from: anchorHandle, draggedCorner: dragged, to: pointer)
        )
        XCTAssertEqual(
            MarkTransform.scaled(mark, dragging: .bottomRight, to: pointer, keepingShape: true),
            expected,
            "⇧ produces exactly the pre-deform uniform result"
        )
    }
}

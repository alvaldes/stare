import CoreGraphics
import Foundation
import XCTest

@testable import StareCore

/// odd/tasks/tool-size-keys.md S1, S3, S4: the size steps, a mark drawn at a
/// size, and a mark resized one step.
final class MarkSizeTests: XCTestCase {
    private let segment = [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 10)]

    // MARK: S1 — the steps

    func testTheStepsRunFromHalfToTripleWithTodaysLookInTheMiddle() {
        XCTAssertEqual(MarkSize.weights, [0.5, 0.75, 1, 1.5, 2, 3])
        XCTAssertEqual(MarkSize.weights[MarkSize.defaultStep], 1)
    }

    func testSteppingIsClampedAtBothEnds() {
        XCTAssertEqual(MarkSize.step(MarkSize.defaultStep, by: 1), MarkSize.defaultStep + 1)
        XCTAssertEqual(MarkSize.step(0, by: -1), 0, "the smallest stays the smallest")
        XCTAssertEqual(MarkSize.step(MarkSize.weights.count - 1, by: 1), MarkSize.weights.count - 1)
    }

    func testAWeightSnapsToItsNearestStep() {
        XCTAssertEqual(MarkSize.nearestStep(to: 1), MarkSize.defaultStep)
        XCTAssertEqual(MarkSize.nearestStep(to: 1.4), 3)
        XCTAssertEqual(MarkSize.nearestStep(to: 40), MarkSize.weights.count - 1)
    }

    func testOnlyToolsThatDrawALineOrABadgeHaveASize() {
        for tool in [Tool.pen, .highlighter, .line, .arrow, .rectangle, .ellipse, .laser, .number, .text] {
            XCTAssertTrue(MarkSize.isSized(tool), "\(tool) has a size")
        }
        for tool in [Tool.select, .eraser, .blur, .spotlight] {
            XCTAssertFalse(MarkSize.isSized(tool), "\(tool) has no size")
        }
    }

    // MARK: S1/S3 — a mark drawn at a size

    func testTheWeightMultipliesTheLineWidth() {
        let thick = Stroke(tool: .pen, ink: .red, points: segment, weight: 2)
        XCTAssertEqual(thick.lineWidth, 6)
        XCTAssertEqual(Stroke(tool: .highlighter, ink: .yellow, points: segment, weight: 0.5).lineWidth, 9)
        XCTAssertEqual(Stroke(tool: .pen, ink: .red, points: segment).lineWidth, 3, "unsized marks are today's")
    }

    func testTheArrowHeadGrowsWithTheWeight() {
        let plain = PathBuilder.path(for: Stroke(tool: .arrow, ink: .red, points: segment)).boundingBoxOfPath
        let big = PathBuilder.path(for: Stroke(tool: .arrow, ink: .red, points: segment, weight: 2)).boundingBoxOfPath
        XCTAssertGreaterThan(big.height, plain.height * 1.5, "the head spreads wider")
    }

    func testPressureInkScalesItsWidestReach() {
        let ink = Stroke(tool: .pen, ink: .red, points: segment, pressures: [1, 1], weight: 2)
        let box = PathBuilder.path(for: ink).boundingBoxOfPath
        XCTAssertEqual(box.height, PressureInk.maxWidth * 2, accuracy: 0.5)
    }

    func testTheSessionMintsTheMarkAtTheArmedWeight() throws {
        var session = DrawingSession()
        session.begin(at: segment[0], tool: .rectangle, ink: .red, weight: 1.5)
        session.extend(to: segment[1])
        session.commit()
        XCTAssertEqual(try XCTUnwrap(session.strokes.last).weight, 1.5)

        session.begin(at: segment[0], tool: .number, ink: .red, weight: 2)
        let badge = try XCTUnwrap(session.strokes.last)
        XCTAssertEqual(badge.badgeDiameter, PathBuilder.badgeDiameter * 2, "a numbered step's badge is its size")
    }

    func testAToolWithoutASizeIgnoresTheWeight() throws {
        var session = DrawingSession()
        session.begin(at: segment[0], tool: .blur, ink: .red, weight: 3)
        session.extend(to: CGPoint(x: 60, y: 60))
        session.commit()
        XCTAssertEqual(try XCTUnwrap(session.strokes.last).weight, 1)
    }

    func testTheWeightSurvivesTheArchiveAndOldDocumentsReadAsTodays() throws {
        let drawn = Stroke(tool: .ellipse, ink: .blue, points: segment, weight: 0.75)
        let decoded = try JSONDecoder().decode(
            PersistedStroke.self, from: JSONEncoder().encode(drawn.persisted))
        XCTAssertEqual(Stroke(persisted: decoded), drawn)

        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(Stroke(tool: .pen, ink: .red, points: segment).persisted)) as? [String: Any])
        legacy.removeValue(forKey: "weight")
        let old = try JSONDecoder().decode(PersistedStroke.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(try XCTUnwrap(Stroke(persisted: old)).weight, 1)
    }

    func testAnUnsizedMarkStoresNoWeight() {
        XCTAssertNil(Stroke(tool: .pen, ink: .red, points: segment).persisted.weight)
    }

    // MARK: S4 — resizing a mark one step

    func testAResizedLineMarkStepsItsWeight() throws {
        let pen = Stroke(tool: .pen, ink: .red, points: segment)
        let bigger = try XCTUnwrap(MarkSize.resized(pen, by: 1))
        XCTAssertEqual(bigger.weight, 1.5)
        XCTAssertEqual(bigger.points, pen.points, "the geometry stays where it is")
        XCTAssertEqual(try XCTUnwrap(MarkSize.resized(bigger, by: -1)).weight, 1)
    }

    func testAResizedBadgeOrTextScalesAboutItsCentre() throws {
        let badge = Stroke(tool: .number, ink: .red, points: [CGPoint(x: 50, y: 50)], stepNumber: 1,
                           badgeSize: PathBuilder.badgeDiameter)
        let bigger = try XCTUnwrap(MarkSize.resized(badge, by: 1))
        XCTAssertEqual(bigger.badgeDiameter, PathBuilder.badgeDiameter * 1.5, accuracy: 0.001)
        XCTAssertEqual(bigger.anchor.x, badge.anchor.x, accuracy: 0.001)
        XCTAssertEqual(bigger.anchor.y, badge.anchor.y, accuracy: 0.001)

        let text = Stroke(tool: .text, ink: .red, points: [CGPoint(x: 10, y: 10)], text: "Hi",
                          textSize: CGSize(width: 40, height: 20))
        let base = MarkCompositor.textFontSize(for: text)
        let smaller = try XCTUnwrap(MarkSize.resized(text, by: -1))
        let expected = OverlayStyle.textSize * MarkSize.weights[MarkSize.nearestStep(to: base / OverlayStyle.textSize) - 1]
        XCTAssertEqual(MarkCompositor.textFontSize(for: smaller), expected, accuracy: 0.01,
                       "the text box, and so its font, shrinks one step")
    }

    func testAMarkWithoutASizeOrAtTheEndIsNotResized() {
        let blur = Stroke(tool: .blur, ink: .red, points: segment)
        XCTAssertNil(MarkSize.resized(blur, by: 1))
        let largest = Stroke(tool: .pen, ink: .red, points: segment, weight: 3)
        XCTAssertNil(MarkSize.resized(largest, by: 1), "already the largest: nothing to journal")
    }
}

import XCTest

@testable import Stare
import StareCore

/// odd/tasks/tool-size-keys.md S1/S2/S5: each tool keeps its own size step,
/// stepped by `[`/`]` and clamped, and the hint names the tool and the step.
@MainActor
final class ToolSizeStateTests: XCTestCase {
    func testEveryToolStartsAtTodaysSize() {
        let state = EditorState()
        for tool in Tool.allCases {
            XCTAssertEqual(state.sizeWeight(for: tool), 1, "\(tool) starts at ×1")
        }
    }

    /// "por herramienta": the pen's size is not the highlighter's.
    func testEachToolRemembersItsOwnSize() {
        let state = EditorState()
        state.stepSize(of: .pen, by: 1)
        state.stepSize(of: .pen, by: 1)
        state.stepSize(of: .highlighter, by: -1)

        XCTAssertEqual(state.sizeWeight(for: .pen), 2)
        XCTAssertEqual(state.sizeWeight(for: .highlighter), 0.75)
        XCTAssertEqual(state.sizeWeight(for: .arrow), 1, "a tool nobody resized keeps today's size")
    }

    func testTheStepIsClampedAtBothEnds() {
        let state = EditorState()
        for _ in 0..<10 { state.stepSize(of: .line, by: 1) }
        XCTAssertEqual(state.sizeWeight(for: .line), 3)
        for _ in 0..<10 { state.stepSize(of: .line, by: -1) }
        XCTAssertEqual(state.sizeWeight(for: .line), 0.5)
    }

    func testAToolWithoutASizeIsNotStepped() {
        let state = EditorState()
        XCTAssertNil(state.stepSize(of: .blur, by: 1))
        XCTAssertEqual(state.sizeWeight(for: .blur), 1)
        XCTAssertTrue(state.toolSizeSteps.isEmpty)
    }

    func testTheHintNamesTheToolAndTheStep() {
        XCTAssertEqual(EditorState.sizeHint(for: .pen, step: 3), "Pen size 4/6")
        XCTAssertEqual(EditorState.sizeHint(for: .blur, step: nil), "Blur has no size")
    }
}

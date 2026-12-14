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

    /// tool-size-keys S5/S6 in the capture editor: `[`/`]` show the same hint
    /// the overlay shows, on the canvas, instead of changing silently.
    func testTheEditorShowsTheSizeHint() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let canvas = CaptureEditorCanvas(image: try XCTUnwrap(context.makeImage()))
        let state = EditorState()
        canvas.state = state
        state.tool = .pen
        XCTAssertFalse(canvas.isHintShowing)

        canvas.stepSize(by: 1)
        XCTAssertTrue(canvas.isHintShowing)
        XCTAssertEqual(canvas.hintMessage, "Pen size 4/6")

        state.tool = .eraser
        canvas.stepSize(by: -1)
        XCTAssertEqual(canvas.hintMessage, "Eraser has no size")
    }
}

import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// The board's stacking order (S1–S4): marks and image layers share ONE order,
/// and only the four explicit actions change it. Selecting, dragging or pasting
/// never reorders anything behind the user's back.
final class BoardZOrderTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 900, height: 600)

    // MARK: Helpers

    private func solid(_ width: Int, _ height: Int, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A committed mark on the current page, returned by id — the page learns
    /// about marks the way the view teaches it: handing back the session.
    @discardableResult
    private func addMark(_ board: WhiteboardPages, at point: CGPoint = CGPoint(x: 120, y: 120)) -> UUID {
        var session = board.currentPage.session
        session.begin(at: point, tool: .arrow, ink: .red)
        session.extend(to: CGPoint(x: point.x + 40, y: point.y + 40))
        session.commit()
        board.adopt(session)
        return board.currentPage.session.strokes.last!.id
    }

    /// A pasted layer on the current page, returned by id.
    @discardableResult
    private func pasteLayer(_ board: WhiteboardPages) -> UUID {
        let image = solid(40, 30, 0.2, 0.4, 0.9)
        return board.paste(image, inView: visible)!.id
    }

    // MARK: S2 — one order for both kinds

    /// A page that had marks and then receives captures stacks the images
    /// above one another in paste order and BENEATH the marks, exactly the way
    /// the board already drew them before the order became explicit.
    func testImagesPasteBeneathTheMarksThatWereAlreadyThere() {
        let board = WhiteboardPages()
        let firstMark = addMark(board)
        let secondMark = addMark(board, at: CGPoint(x: 240, y: 160))
        let firstImage = pasteLayer(board)
        let secondImage = pasteLayer(board)

        XCTAssertEqual(
            board.zOrder,
            [.image(firstImage), .image(secondImage), .mark(firstMark), .mark(secondMark)]
        )
    }

    /// A mark drawn after a capture lands on top of it: the fresh mark is the
    /// newest thing on the page, which is what the board already did.
    func testAMarkDrawnAfterACaptureLandsOnTopOfIt() {
        let board = WhiteboardPages()
        let image = pasteLayer(board)
        let mark = addMark(board)

        XCTAssertEqual(board.zOrder, [.image(image), .mark(mark)])
    }

    // MARK: S1, S4 — the four actions

    /// Bring Forward lifts a layer exactly one step, and says so.
    func testBringForwardLiftsOneStep() {
        let board = WhiteboardPages()
        let bottom = pasteLayer(board)
        let middle = pasteLayer(board)
        let mark = addMark(board)

        XCTAssertTrue(board.reorder(.image(bottom), .bringForward))
        XCTAssertEqual(board.zOrder, [.image(middle), .image(bottom), .mark(mark)])
    }

    /// Send Backward lowers a layer exactly one step.
    func testSendBackwardLowersOneStep() {
        let board = WhiteboardPages()
        let bottom = pasteLayer(board)
        let middle = pasteLayer(board)
        let mark = addMark(board)

        XCTAssertTrue(board.reorder(.mark(mark), .sendBackward))
        XCTAssertEqual(board.zOrder, [.image(bottom), .mark(mark), .image(middle)])
    }

    /// Bring to Front puts the layer above everything, marks included — the
    /// whole point of one shared order.
    func testBringToFrontLiftsAboveMarksToo() {
        let board = WhiteboardPages()
        let image = pasteLayer(board)
        let mark = addMark(board)

        XCTAssertTrue(board.reorder(.image(image), .bringToFront))
        XCTAssertEqual(board.zOrder, [.mark(mark), .image(image)])
    }

    /// Send to Back puts the layer beneath everything, marks included.
    func testSendToBackLowersBeneathMarksToo() {
        let board = WhiteboardPages()
        let image = pasteLayer(board)
        let mark = addMark(board)

        XCTAssertTrue(board.reorder(.mark(mark), .sendToBack))
        XCTAssertEqual(board.zOrder, [.mark(mark), .image(image)])
    }

    /// The top of the order cannot go further forward, and the bottom cannot go
    /// further back: both are refused and the order is left exactly as it was.
    func testTheTwoExtremesRefuseToMove() {
        let board = WhiteboardPages()
        let bottom = pasteLayer(board)
        let top = addMark(board)

        XCTAssertFalse(board.reorder(.mark(top), .bringForward))
        XCTAssertFalse(board.reorder(.image(bottom), .sendBackward))
        XCTAssertEqual(board.zOrder, [.image(bottom), .mark(top)])
    }

    /// A pile of one refuses every action at once: there is no second place.
    func testASingleLayerRefusesEveryAction() {
        let board = WhiteboardPages()
        let only = pasteLayer(board)

        XCTAssertFalse(board.reorder(.image(only), .bringForward))
        XCTAssertFalse(board.reorder(.image(only), .sendBackward))
        XCTAssertFalse(board.reorder(.image(only), .bringToFront))
        XCTAssertFalse(board.reorder(.image(only), .sendToBack))
        XCTAssertEqual(board.zOrder, [.image(only)])
    }

    /// A layer that is not on the page — a stale id after an undo, say — is
    /// refused instead of inserting something that was never there.
    func testReorderRefusesALayerThePageNoLongerCarries() {
        let board = WhiteboardPages()
        _ = addMark(board)

        XCTAssertFalse(board.reorder(.image(UUID()), .bringToFront))
        XCTAssertFalse(board.reorder(.mark(UUID()), .sendToBack))
    }

    // MARK: S3 — nothing else reorders anything

    /// Drag a layer around, select it, redraw a mark: the order is exactly the
    /// one the user set. Selection never raises anything.
    func testMovingAndResizingALayerLeavesTheOrderAlone() {
        let board = WhiteboardPages()
        let bottom = pasteLayer(board)
        let top = pasteLayer(board)
        let before = board.zOrder

        XCTAssertTrue(board.movePageImage(onLayer: 0, by: CGSize(width: 30, height: 20), clampedTo: visible))
        XCTAssertTrue(board.placePageImage(onLayer: 1, at: CGRect(x: 40, y: 40, width: 120, height: 90), clampedTo: visible))
        _ = addMark(board)

        XCTAssertEqual(Array(before.prefix(2)), Array(board.zOrder.prefix(2)))
        XCTAssertEqual(board.zOrder.first, .image(bottom))
        XCTAssertEqual(board.zOrder[1], .image(top))
    }

    // MARK: S5, S6 — the page keeps its order honest as layers come and go

    /// ⌫ removes the top layer *and* its entry: nothing dangles in the order.
    func testDeletingALayerDropsItsEntry() {
        let board = WhiteboardPages()
        let bottom = pasteLayer(board)
        let top = pasteLayer(board)

        XCTAssertTrue(board.removePageImage())

        XCTAssertEqual(board.zOrder, [.image(bottom)])
        XCTAssertFalse(board.zOrder.contains(.image(top)))
    }

    /// The undo seam puts a whole stack back, so the order has to follow it
    /// both ways — removing what undo took away and restoring what redo
    /// brought back, without disturbing the marks around them.
    func testTheUndoSeamKeepsTheOrderHonest() {
        let board = WhiteboardPages()
        let image = pasteLayer(board)
        let mark = addMark(board)
        let withImage = board.zOrder
        XCTAssertEqual(withImage, [.image(image), .mark(mark)])

        XCTAssertTrue(board.restorePageImages([], at: 0))
        XCTAssertEqual(board.zOrder, [.mark(mark)])

        XCTAssertTrue(board.restorePageImages(withImage.compactMap { layer in
            if case let .image(id) = layer {
                return BoardImage.pasted(
                    solid(40, 30, 0.2, 0.4, 0.9),
                    inView: visible,
                    transform: board.currentPage.transform
                )
            }
            return nil
        }, at: 0))
        XCTAssertEqual(board.zOrder.count, 2)
        XCTAssertEqual(board.zOrder.last, .mark(mark))
    }

    /// Esc clears the marks and the images together, and the order with them:
    /// a page with nothing on it has an empty order.
    func testClearingThePageEmptiesTheOrder() {
        let board = WhiteboardPages()
        _ = pasteLayer(board)
        _ = addMark(board)

        var session = board.currentPage.session
        session.clearForUndo()
        board.adopt(session)
        _ = board.removeAllPageImages()

        XCTAssertTrue(board.zOrder.isEmpty)
    }

    /// Changing pages never mixes orders up: each page remembers its own.
    func testEachPageKeepsItsOwnOrder() {
        let board = WhiteboardPages()
        let pageOne = pasteLayer(board)
        board.selectNext()
        let pageTwoMark = addMark(board)

        XCTAssertEqual(board.zOrder, [.mark(pageTwoMark)])
        board.selectPrevious()
        XCTAssertEqual(board.zOrder, [.image(pageOne)])
    }
}

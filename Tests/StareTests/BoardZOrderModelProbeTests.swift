import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// Independent probes for T1 (S2/S3/S4/S6) of `odd/tasks/board-z-order.md`,
/// written by the verifier that reviewed `46aef71` and kept as regression
/// coverage: they judge the model through its public surface, not through the
/// tests that shipped with it.
final class BoardZOrderModelProbeTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 900, height: 600)

    private func solid() -> CGImage {
        let ctx = CGContext(
            data: nil,
            width: 40,
            height: 30,
            bitsPerComponent: 8,
            bytesPerRow: 160,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        return ctx.makeImage()!
    }

    @discardableResult
    private func mark(_ board: WhiteboardPages, at p: CGPoint = CGPoint(x: 120, y: 120)) -> UUID {
        var s = board.currentPage.session
        s.begin(at: p, tool: .arrow, ink: .red)
        s.extend(to: CGPoint(x: p.x + 40, y: p.y + 40))
        s.commit()
        board.adopt(s)
        return board.currentPage.session.strokes.last!.id
    }

    @discardableResult
    private func paste(_ board: WhiteboardPages) -> UUID { board.paste(solid(), inView: visible)!.id }

    /// S2/S6: an unreordered page keeps the old paint order — images in paste
    /// order, then every mark in draw order.
    func testDefaultOrderIsImagesThenMarks() {
        let board = WhiteboardPages()
        let m1 = mark(board, at: CGPoint(x: 10, y: 10))
        let i1 = paste(board)
        let m2 = mark(board, at: CGPoint(x: 20, y: 20))
        let i2 = paste(board)
        XCTAssertEqual(board.zOrder, [.image(i1), .image(i2), .mark(m1), .mark(m2)])
    }

    /// S1/S4: the four actions move exactly as named, and every refusal writes nothing.
    func testFourActionsAndRefusalsWriteNothing() {
        let board = WhiteboardPages()
        let i = paste(board)
        let m1 = mark(board, at: CGPoint(x: 10, y: 10))
        let m2 = mark(board, at: CGPoint(x: 20, y: 20))
        let base = board.zOrder
        XCTAssertFalse(board.reorder(.mark(m2), .bringForward))
        XCTAssertFalse(board.reorder(.image(i), .sendBackward))
        XCTAssertFalse(board.reorder(.image(UUID()), .bringToFront))
        XCTAssertEqual(board.currentPage.layerOrder, [], "a refused move stores nothing")
        XCTAssertEqual(board.zOrder, base)
        XCTAssertTrue(board.reorder(.image(i), .bringForward))
        XCTAssertEqual(board.zOrder, [.mark(m1), .image(i), .mark(m2)])
        XCTAssertTrue(board.reorder(.image(i), .sendBackward))
        XCTAssertEqual(board.zOrder, base)
        XCTAssertTrue(board.reorder(.mark(m1), .bringToFront))
        XCTAssertEqual(board.zOrder, [.image(i), .mark(m2), .mark(m1)])
        XCTAssertTrue(board.reorder(.mark(m1), .sendToBack))
        XCTAssertEqual(board.zOrder, [.mark(m1), .image(i), .mark(m2)])
    }

    func testSingleLayerRefusesAllFour() {
        let board = WhiteboardPages()
        let only = paste(board)
        for action in [BoardLayerOrder.bringForward, .sendBackward, .bringToFront, .sendToBack] {
            XCTAssertFalse(board.reorder(.image(only), action))
        }
        XCTAssertEqual(board.zOrder, [.image(only)])
    }

    /// S3: dragging, resizing, pasting, panning, zooming never reorder.
    func testNoOtherMutationReorders() {
        let board = WhiteboardPages()
        let i1 = paste(board)
        let i2 = paste(board)
        let m = mark(board, at: CGPoint(x: 10, y: 10))
        XCTAssertTrue(board.reorder(.image(i1), .bringForward))
        let stored = board.currentPage.layerOrder
        _ = board.movePageImage(onLayer: 0, by: CGSize(width: 25, height: 15), clampedTo: visible)
        _ = board.placePageImage(onLayer: 1, at: CGRect(x: 40, y: 40, width: 120, height: 90), clampedTo: visible)
        _ = paste(board)
        board.pan(by: CGSize(width: 10, height: 10))
        _ = board.zoom(to: 2, anchoredAt: CGPoint(x: 100, y: 100))
        board.toggleBackground()
        XCTAssertEqual(board.currentPage.layerOrder, stored)
        XCTAssertEqual(Array(board.zOrder.prefix(2)), [.image(i2), .image(i1)])
        _ = m
    }

    /// S1 (board-image-persistence): the stored form carries the order the
    /// board was left in — an arrange changes what the archive holds — and the
    /// boot path brings that order back, while a layer whose pixels cannot be
    /// resolved stays out of the page (persistence S4).
    func testPersistedFormCarriesTheOrderItWasLeftWith() throws {
        let board = WhiteboardPages()
        let i = paste(board)
        _ = mark(board)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(board.currentPage.persisted)
        XCTAssertTrue(board.reorder(.image(i), .bringForward))
        XCTAssertNotEqual(
            before, try encoder.encode(board.currentPage.persisted),
            "an arrange is part of the stored form now (persistence S1)")
        let restored = WhiteboardPages(restoring: board.persistedBoard(), fallbackBackground: .white) { _ in nil }
        XCTAssertEqual(
            restored.currentPage.layerOrder, board.currentPage.layerOrder,
            "the order comes back exactly as it was left")
        XCTAssertEqual(restored.currentPage.images.count, 0, "pixels that could not be resolved stay out (S4)")
        XCTAssertEqual(restored.zOrder.count, 1, "and the page still draws what it has")
    }

    /// S6: each page keeps its own order.
    func testPagesNeverMixOrders() {
        let board = WhiteboardPages()
        let i = paste(board)
        let m = mark(board)
        XCTAssertTrue(board.reorder(.mark(m), .sendToBack))
        XCTAssertEqual(board.zOrder, [.mark(m), .image(i)])
        board.selectNext()
        let m2 = mark(board, at: CGPoint(x: 300, y: 300))
        XCTAssertEqual(board.zOrder, [.mark(m2)])
        board.selectPrevious()
        XCTAssertEqual(board.zOrder, [.mark(m), .image(i)])
    }

    /// The image undo seam follows the ids; a mark undo/redo returns to its slot
    /// while no reorder happened in between.
    func testUndoSeamKeepsTheOrder() {
        let board = WhiteboardPages()
        let i1 = paste(board)
        let i2 = paste(board)
        let m = mark(board)
        let stack = board.currentPage.images
        XCTAssertTrue(board.reorder(.image(i2), .sendBackward))
        XCTAssertTrue(board.restorePageImages([], at: 0))
        XCTAssertEqual(board.zOrder, [.mark(m)])
        XCTAssertTrue(board.restorePageImages(stack, at: 0))
        XCTAssertEqual(board.zOrder, [.image(i2), .image(i1), .mark(m)])
        var s = board.currentPage.session
        XCTAssertTrue(s.undo())
        board.adopt(s)
        XCTAssertEqual(board.zOrder, [.image(i2), .image(i1)])
        s = board.currentPage.session
        XCTAssertTrue(s.redo())
        board.adopt(s)
        XCTAssertEqual(board.zOrder, [.image(i2), .image(i1), .mark(m)])
    }

    /// S6 as written: a fresh paste goes above the other images and BENEATH the
    /// marks, even once an earlier capture was raised above them.
    func testPasteLandsBeneathTheMarksAfterAnImageWasRaised() {
        let board = WhiteboardPages()
        let i1 = paste(board)
        let m = mark(board)
        XCTAssertTrue(board.reorder(.image(i1), .bringToFront))
        XCTAssertEqual(board.zOrder, [.mark(m), .image(i1)])
        let i2 = paste(board)
        // No room above the images and beneath every mark: with a capture raised
        // above the marks, the next paste lands at the bottom, beneath both.
        XCTAssertEqual(board.zOrder, [.image(i2), .mark(m), .image(i1)])
    }

    /// A mark's slot survives its own undo/redo only while no reorder happens
    /// while it is gone. Pins today's behaviour so a change is visible.
    func testAReorderWhileAMarkIsUndoneLosesItsSlot() {
        let board = WhiteboardPages()
        let m1 = mark(board, at: CGPoint(x: 10, y: 10))
        let m2 = mark(board, at: CGPoint(x: 20, y: 20))
        let m3 = mark(board, at: CGPoint(x: 30, y: 30))
        XCTAssertTrue(board.reorder(.mark(m1), .bringToFront))
        var s = board.currentPage.session
        XCTAssertTrue(s.undo())
        board.adopt(s)
        XCTAssertTrue(board.reorder(.mark(m2), .bringToFront))
        s = board.currentPage.session
        XCTAssertTrue(s.redo())
        board.adopt(s)
        XCTAssertEqual(board.zOrder, [.mark(m1), .mark(m2), .mark(m3)])
    }

    /// A stack handed in twice never yields the same entry twice.
    func testADuplicatedStackNeverDuplicatesAnEntry() {
        let board = WhiteboardPages()
        _ = paste(board)
        let stack = board.currentPage.images
        XCTAssertTrue(board.restorePageImages(stack + stack, at: 0))
        XCTAssertEqual(board.zOrder.count, Set(board.zOrder).count)
        XCTAssertEqual(board.zOrder.count, 1)
    }

    /// One entry per live layer, never a duplicate, over a long random walk.
    func testZOrderHoldsExactlyTheLiveLayers() {
        var state: UInt64 = 0x2545_F491_4F6C_DD1D
        func next(_ n: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(n))
        }
        let board = WhiteboardPages()
        let actions: [BoardLayerOrder] = [.bringForward, .sendBackward, .bringToFront, .sendToBack]
        for _ in 0..<400 {
            let order = board.zOrder
            let images = board.currentPage.images.count
            switch next(7) {
            case 0, 1: _ = paste(board)
            case 2: _ = board.removePageImage(onLayer: next(max(images, 1)))
            case 3:
                _ = board.movePageImage(
                    onLayer: next(max(images, 1)),
                    by: CGSize(width: CGFloat(next(20) - 10), height: 0),
                    clampedTo: visible
                )
            case 4: _ = mark(board, at: CGPoint(x: CGFloat(40 + next(400)), y: CGFloat(40 + next(300))))
            case 5:
                if !order.isEmpty { _ = board.reorder(order[next(order.count)], actions[next(4)]) }
            default:
                var s = board.currentPage.session
                if !s.undo() { _ = s.redo() }
                board.adopt(s)
            }
            let now = board.zOrder
            let page = board.currentPage
            let expected = Set(page.session.strokes.map { BoardLayer.mark($0.id) })
                .union(page.images.map { BoardLayer.image($0.id) })
            XCTAssertEqual(now.count, expected.count)
            XCTAssertEqual(Set(now), expected)
            XCTAssertEqual(now.count, Set(now).count)
        }
    }
}

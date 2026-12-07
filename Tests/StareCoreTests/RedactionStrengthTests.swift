import CoreGraphics
import CoreText
import Foundation
import XCTest

import StareCore

/// redaction-spotlight-parity verification probes (S1-S3 strength).
///
/// The central property: an image whose pixels are shuffled INSIDE each
/// lattice cell (so every cell keeps its exact sum, hence its mean) must
/// redact to exactly the same bytes. Then the output carries no detail below
/// the block: nothing of the glyphs' shapes, only one mean per block. Black
/// Out must not even carry the means.
final class RedactionStrengthTests: XCTestCase {
    // MARK: - Fixtures

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Dark digits on white, `points` pt at `scale` px/pt. Returns the image
    /// and an integer bottom-left pixel rect covering the line of text.
    private func digits(points: CGFloat, scale: CGFloat, text: String = "4111 1111 1111 1111")
        -> (image: CGImage, rect: CGRect)
    {
        let width = Int(260 * scale), height = Int(40 * scale)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: Self.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, points * scale, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = CGPoint(x: 13 * scale, y: 14 * scale)
        CTLineDraw(line, context)
        // 11 px in from the left (not a block multiple), the full text line.
        let rect = CGRect(x: 11 * scale, y: 9 * scale, width: 230 * scale, height: 22 * scale)
        return (context.makeImage()!, rect)
    }

    private func rgba(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: Self.space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return data
    }

    private func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage {
        var data = bytes
        let context = CGContext(
            data: &data, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: Self.space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    /// Reverses the pixel order inside every lattice cell of `pixelRect`
    /// (bottom-left space; the lattice starts at the rect's top-left corner,
    /// cells of `block` px, the last row/column partial). Every cell keeps
    /// its exact sum, so its mean, while every glyph inside it is scrambled.
    private func shuffledInsideCells(_ source: CGImage, pixelRect: CGRect, block: Int) -> CGImage {
        var data = rgba(source)
        let rect = pixelRect.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let x0 = Int(floor(rect.minX)), top = source.height - Int(ceil(rect.maxY))
        let width = Int(ceil(rect.maxX)) - x0, height = Int(ceil(rect.maxY)) - Int(floor(rect.minY))
        var cellY = 0
        while cellY < height {
            let cellHeight = min(block, height - cellY)
            var cellX = 0
            while cellX < width {
                let cellWidth = min(block, width - cellX)
                var indices: [Int] = []
                for dy in 0..<cellHeight {
                    for dx in 0..<cellWidth {
                        indices.append(((top + cellY + dy) * source.width + x0 + cellX + dx) * 4)
                    }
                }
                let pixels = indices.map { Array(data[$0..<($0 + 4)]) }
                for (index, pixel) in zip(indices, pixels.reversed()) {
                    data.replaceSubrange(index..<(index + 4), with: pixel)
                }
                cellX += block
            }
            cellY += block
        }
        return image(data, width: source.width, height: source.height)
    }

    private func luminanceRange(_ image: CGImage) -> (min: Int, max: Int) {
        let data = rgba(image)
        var low = 255, high = 0
        for offset in stride(from: 0, to: data.count, by: 4) {
            let value = (Int(data[offset]) * 30 + Int(data[offset + 1]) * 59 + Int(data[offset + 2]) * 11) / 100
            low = min(low, value)
            high = max(high, value)
        }
        return (low, high)
    }

    private func redact(_ source: CGImage, _ rect: CGRect, _ style: RedactionStyle, scale: CGFloat) -> CGImage {
        MarkRenderer.redactionPatch(source, pixelRect: rect, style: style, scale: scale)!
    }

    private func mark(_ rect: CGRect, _ style: RedactionStyle, rotation: CGFloat = 0) -> Stroke {
        var stroke = Stroke(
            tool: .blur, ink: .blue, points: [rect.origin, CGPoint(x: rect.maxX, y: rect.maxY)], rotation: rotation)
        stroke.redactionStyle = style
        return stroke
    }

    // MARK: - No sub-block detail survives (S1, S2, S3)

    func testPixelateAndSecureBlurKeepOnlyOneMeanPerBlockOfRealText() {
        for scale in [CGFloat(1), 2] {
            for points in [CGFloat(11), 12, 13] {
                let (original, rect) = digits(points: points, scale: scale)
                let block = Int(PixelateEffect.blockSize(scale: scale))
                XCTAssertEqual(block, Int(12 * scale) < 8 ? 8 : Int(12 * scale), "block is 12 pt × scale")
                let shuffled = shuffledInsideCells(original, pixelRect: rect, block: block)
                XCTAssertNotEqual(rgba(original), rgba(shuffled), "the fixture really moved glyph pixels")

                for style in [RedactionStyle.randomizedPixelate, .secureBlur] {
                    let a = redact(original, rect, style, scale: scale)
                    let b = redact(shuffled, rect, style, scale: scale)
                    XCTAssertEqual(a.width, Int(rect.width), "\(style) covers the box's whole width")
                    XCTAssertEqual(a.height, Int(rect.height), "\(style) covers the box's whole height")
                    XCTAssertEqual(
                        rgba(a), rgba(b),
                        "\(style) at \(points) pt @\(scale)x must depend only on each block's mean")
                }
                let black = rgba(redact(original, rect, .blackOut, scale: scale))
                XCTAssertTrue(
                    stride(from: 0, to: black.count, by: 4).allSatisfy {
                        black[$0] == 0 && black[$0 + 1] == 0 && black[$0 + 2] == 0 && black[$0 + 3] == 255
                    }, "Black Out is opaque black everywhere")
            }
        }
    }

    /// Measurement only: how much of the glyphs' contrast survives per mode.


    func testAMarkPartlyOutsideTheImageLeavesNoStripUnredacted() {
        let (original, _) = digits(points: 12, scale: 1)
        // Reaches 30 pt past the left edge and 10 pt past the top.
        let viewRect = CGRect(x: -30, y: -10, width: 200, height: 40)
        let visiblePixels = CGRect(x: 0, y: CGFloat(original.height) - 30, width: 170, height: 30)
        for style in [RedactionStyle.randomizedPixelate, .secureBlur, .blackOut] {
            let shuffled = shuffledInsideCells(original, pixelRect: visiblePixels, block: 12)
            let a = MarkCompositor.composite(marks: [mark(viewRect, style)], over: original, scale: 1)!
            let b = MarkCompositor.composite(marks: [mark(viewRect, style)], over: shuffled, scale: 1)!
            XCTAssertEqual(rgba(a), rgba(b), "\(style): the visible part keeps no detail, no edge strip leaks")
        }
    }

    func testARectSmallerThanOneBlockIsOneFlatColour() {
        let (original, _) = digits(points: 12, scale: 2)
        let rect = CGRect(x: 30, y: 30, width: 10, height: 6)
        for style in [RedactionStyle.randomizedPixelate, .blackOut] {
            let data = rgba(redact(original, rect, style, scale: 2))
            XCTAssertTrue(
                stride(from: 0, to: data.count, by: 4).allSatisfy { Array(data[$0..<($0 + 4)]) == Array(data[0..<4]) },
                "\(style): one colour")
        }
    }

    func testARotatedMarkKeepsNoDetailInsideItsArea() {
        let (original, _) = digits(points: 12, scale: 1)
        let viewRect = CGRect(x: 20, y: 6, width: 180, height: 28)
        let pixelRect = CGRect(
            x: viewRect.minX, y: CGFloat(original.height) - viewRect.maxY,
            width: viewRect.width, height: viewRect.height)
        let angle: CGFloat = 0.25
        let centre = CGPoint(x: viewRect.midX, y: viewRect.midY)
        func inside(_ x: Int, _ y: Int) -> Bool {
            // Inside the rotated rect, inset 2 px, for either turn direction.
            [angle, -angle].allSatisfy { turn in
                let dx = CGFloat(x) + 0.5 - centre.x, dy = CGFloat(y) + 0.5 - centre.y
                let u = dx * cos(turn) + dy * sin(turn), v = -dx * sin(turn) + dy * cos(turn)
                return abs(u) < viewRect.width / 2 - 2 && abs(v) < viewRect.height / 2 - 2
            }
        }
        for style in [RedactionStyle.randomizedPixelate, .secureBlur, .blackOut] {
            let shuffled = shuffledInsideCells(original, pixelRect: pixelRect, block: 12)
            let a = rgba(MarkCompositor.composite(marks: [mark(viewRect, style, rotation: angle)], over: original, scale: 1)!)
            let b = rgba(MarkCompositor.composite(marks: [mark(viewRect, style, rotation: angle)], over: shuffled, scale: 1)!)
            var compared = 0
            for y in 0..<original.height {
                for x in 0..<original.width where inside(x, y) {
                    let offset = (y * original.width + x) * 4
                    XCTAssertEqual(Array(a[offset..<offset + 4]), Array(b[offset..<offset + 4]), "\(style) at (\(x), \(y))")
                    compared += 1
                }
            }
            XCTAssertGreaterThan(compared, 1000)
        }
    }

    func testAnUnknownStoredStyleRestoresAsSmoothBlur() {
        var stored = mark(CGRect(x: 0, y: 0, width: 10, height: 10), .blackOut).persisted
        stored.redactionStyle = "mosaicFromTheFuture"
        XCTAssertEqual(Stroke(persisted: stored)?.redactionStyle, .blur)
    }

    // MARK: - blockScale (the editor's) moves the block only

    func testBlockScaleDecidesThePixelateBlockAndNeverTheSmoothBlur() {
        let (original, rect) = digits(points: 12, scale: 2)
        // The editor zoomed: view scale 0.7, picture scale 2.
        let zoomed = MarkRenderer.redactionPatch(
            original, pixelRect: rect, style: .randomizedPixelate, scale: 0.7, blockScale: 2)!
        let atPicture = MarkRenderer.redactionPatch(
            original, pixelRect: rect, style: .randomizedPixelate, scale: 2)!
        XCTAssertEqual(rgba(zoomed), rgba(atPicture))

        let smooth = MarkRenderer.redactionPatch(original, pixelRect: rect, style: .blur, scale: 0.7, blockScale: 2)!
        let direct = BlurEffect.crop(original, pixelRect: rect, radius: BlurEffect.defaultRadius * 0.7)!
        XCTAssertEqual(rgba(smooth), rgba(direct), "Blur (smooth) is today's gaussian, blockScale has no say")
    }
}

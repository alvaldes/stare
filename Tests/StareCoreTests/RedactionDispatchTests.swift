import CoreGraphics
import Foundation
import XCTest

import StareCore

/// T6b/S13 wiring: the redaction style on the blur mark and the one patch
/// dispatch every painting path shares. The blur audit (odd/tasks/
/// capture-extras.md L4) holds at the shipped parameters, so the gaussian
/// blur stays the shipped default and the randomized pixelate is a plain
/// second option — decided per mark, seeded per mark (the branch review's
/// `R1-pixelate-predictable-offsets`: no public constant may define the
/// grid), and rendered through one dispatch so the live preview and the
/// saved capture can never disagree (L9).
final class RedactionDispatchTests: XCTestCase {
    private let markRect = CGRect(x: 20, y: 20, width: 60, height: 60)

    // MARK: - Fixtures

    /// White with thin black vertical stripes (2 px every 12 px): letter-stroke
    /// thin, so no pixelate block of any mark that covers several of them can
    /// ever sit inside a stroke — what the S23 audit measured for the blur.
    private func stripedBase(width: Int = 120, height: Int = 120) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 30, y: 0, width: 2, height: height))
        context.fill(CGRect(x: 54, y: 0, width: 2, height: height))
        context.fill(CGRect(x: 78, y: 0, width: 2, height: height))
        return context.makeImage()!
    }

    private func compose(_ mark: Stroke, over base: CGImage) -> CGImage {
        MarkCompositor.composite(marks: [mark], over: base, scale: 1)!
    }

    /// Reads the whole image back as raw RGB bytes, row-major from the
    /// top-left, the same space the marks are laid out in.
    private func bytes(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &data,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return data
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let data = bytes(image)
        let offset = (y * image.width + x) * 4
        return (data[offset], data[offset + 1], data[offset + 2])
    }

    private func mark(kind: RedactionStyle, seedless id: UUID = UUID()) -> Stroke {
        var stroke = Stroke(
            id: id,
            tool: .blur,
            ink: .blue,
            points: [markRect.origin, CGPoint(x: markRect.maxX, y: markRect.maxY)]
        )
        stroke.redactionStyle = kind
        return stroke
    }

    // MARK: - The style rides the mark and decodes as today behaves (S13)

    /// A mark drawn before the field existed — the archived shape of every
    /// existing drawing — must come back gaussian-blurred: the legacy decode
    /// falls back to today's behaviour, the same way the peer's `isFilled`
    /// falls back to `false`.
    func testALegacyDocumentDecodesToTodaysBlur() throws {
        // The archived shape of an existing drawing: a `PersistedStroke`
        // document written before the style field existed, decoded verbatim.
        let legacyJSON = """
        {
            "id": "DC1EF1AB-19C2-4C9B-B2FB-760345A02AA6",
            "tool": "blur",
            "ink": "red",
            "points": [[1, 1], [9, 9]],
            "stepNumber": null,
            "text": null,
            "textSize": null,
            "createdAt": null,
            "badgeSize": null,
            "rotation": 0
        }
        """
        let stored = try JSONDecoder().decode(
            PersistedStroke.self,
            from: Data(legacyJSON.utf8)
        )
        let restored = Stroke(persisted: stored)
        XCTAssertEqual(restored?.redactionStyle, .blur)
    }

    func testABlurMarkDefaultsToTodaysBlur() {
        XCTAssertEqual(
            Stroke(tool: .blur, ink: .red, points: [CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 9)])
                .redactionStyle,
            .blur
        )
    }

    // MARK: - The compositor hides what is under a pixelate mark (S13/L9)

    /// The redaction claim of L9: inside the rectangle no glyph colour
    /// survives — the original strokes read as plain black, the patch reads
    /// far from black — and outside it the capture is untouched.
    func testAPixelateMarkHidesThinStrokesInsideItsRectangleOnly() {
        let composed = compose(mark(kind: .randomizedPixelate), over: stripedBase())

        var darkestInside: UInt8 = 255
        for y in 21..<79 {
            for x in 21..<79 {
                let sample = pixel(composed, x: x, y: y)
                darkestInside = min(darkestInside, min(sample.r, min(sample.g, sample.b)))
            }
        }
        XCTAssertGreaterThanOrEqual(
            Int(darkestInside), 120,
            "no glyph colour may survive a randomized pixelate block inside the mark")
        XCTAssertLessThanOrEqual(
            Int(pixel(stripedBase(), x: 31, y: 40).r), 10,
            "the fixture itself must carry the strokes this test hides")

        let outside = pixel(composed, x: 10, y: 10)
        XCTAssertEqual(outside.r, 255)
        XCTAssertEqual(outside.g, 255)
        XCTAssertEqual(outside.b, 255)
    }

    /// Every pixelate block is constant colour: nothing at block scale
    /// survives, and a block's interior never carries structure. At scale 1
    /// the block is 12 px (S1), tiling the 60×60 mark from its corner.
    func testEveryPixelateBlockIsConstantInsideThePatch() {
        let composed = compose(mark(kind: .randomizedPixelate), over: stripedBase())
        for row in 0..<5 {
            for column in 0..<5 {
                let x = 20 + column * 12, y = 20 + row * 12
                let a = pixel(composed, x: x + 1, y: y + 1)
                let b = pixel(composed, x: x + 10, y: y + 10)
                XCTAssertEqual(a.r, b.r, "block (\(column), \(row)) must be constant colour")
                XCTAssertEqual(a.g, b.g)
                XCTAssertEqual(a.b, b.b)
            }
        }
    }

    /// The one dispatch means the mark's style is what renders: the same
    /// mark, geometrically identical, must not rasterize as its blur twin.
    func testAPixelateMarkDoesNotRasterizeAsItsBlurTwin() {
        let pixelated = bytes(compose(mark(kind: .randomizedPixelate), over: stripedBase()))
        let blurred = bytes(compose(mark(kind: .blur), over: stripedBase()))
        XCTAssertNotEqual(pixelated, blurred)
    }

    /// The same pixelate mark renders byte-identically, every time.
    func testTheSameMarkRendersByteIdentically() {
        let mark = mark(kind: .randomizedPixelate)
        XCTAssertEqual(bytes(compose(mark, over: stripedBase())), bytes(compose(mark, over: stripedBase())))
    }

    // MARK: - CleanShot's four modes (redaction-spotlight-parity S3)

    /// The menu offers CleanShot's four, in its order, with its names.
    func testTheModesAreCleanShotsFourInItsOrder() {
        XCTAssertEqual(RedactionStyle.menuOrder, [.randomizedPixelate, .secureBlur, .blur, .blackOut])
        XCTAssertEqual(
            RedactionStyle.menuOrder.map(\.title),
            ["Pixelate", "Blur (secure)", "Blur (smooth)", "Black Out"])
        XCTAssertEqual(Set(RedactionStyle.allCases), Set(RedactionStyle.menuOrder))
    }

    /// Black Out paints the mark's rectangle solid black, and nothing else.
    func testABlackOutMarkPaintsItsRectangleSolidBlack() {
        let composed = compose(mark(kind: .blackOut), over: stripedBase())
        for (x, y) in [(20, 20), (40, 50), (79, 79), (31, 40)] {
            let sample = pixel(composed, x: x, y: y)
            XCTAssertEqual([sample.r, sample.g, sample.b], [0, 0, 0], "(\(x), \(y)) inside is black")
        }
        let outside = pixel(composed, x: 10, y: 10)
        XCTAssertEqual([outside.r, outside.g, outside.b], [255, 255, 255])
    }

    /// Blur (secure) blurs the pixelate: no glyph colour survives, and the
    /// look is neither the plain pixelate nor the smooth blur.
    func testASecureBlurMarkHidesTheStrokesAndIsItsOwnLook() {
        let secure = compose(mark(kind: .secureBlur), over: stripedBase())
        var darkestInside: UInt8 = 255
        for y in 24..<76 {
            for x in 24..<76 {
                let sample = pixel(secure, x: x, y: y)
                darkestInside = min(darkestInside, min(sample.r, min(sample.g, sample.b)))
            }
        }
        XCTAssertGreaterThanOrEqual(Int(darkestInside), 120, "no stroke survives the secure blur")
        XCTAssertNotEqual(bytes(secure), bytes(compose(mark(kind: .randomizedPixelate), over: stripedBase())))
        XCTAssertNotEqual(bytes(secure), bytes(compose(mark(kind: .blur), over: stripedBase())))
    }

    /// The new modes survive the drawing's stored form.
    func testTheNewModesRoundTripThroughTheStoredMark() {
        for style in [RedactionStyle.secureBlur, .blackOut] {
            let restored = Stroke(persisted: mark(kind: style).persisted)
            XCTAssertEqual(restored?.redactionStyle, style)
        }
    }

    /// Board zoom and pan move the mark's rectangle into view space before
    /// any effect crops it: the pixelate the board shows must be the same
    /// patch the placed mark's rectangle defines.
    func testPixelateStaysPlacedThroughZoomAndPan() {
        let pageMark = mark(kind: .randomizedPixelate)
        let panned = MarkCompositor.composite(
            marks: [pageMark],
            over: stripedBase(),
            scale: 1,
            offset: CGSize(width: 10, height: 5),
            zoom: 2
        )!

        var placed = pageMark
        let transform = BoardTransform(offset: CGSize(width: 10, height: 5), zoom: 2)
        placed.points = pageMark.points.map { transform.point(fromPage: $0) }
        let direct = compose(placed, over: stripedBase())

        XCTAssertEqual(bytes(panned), bytes(direct))
    }
}

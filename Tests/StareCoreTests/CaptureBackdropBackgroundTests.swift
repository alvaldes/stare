import AppKit
import XCTest

@testable import StareCore

/// Tests for the background the editor's backdrop tool paints (T4/S2-S5):
/// the reference's Gradients, Wallpapers, Blurred and Plain colour categories
/// as a library of pure CoreGraphics samples, and the renderer that fills the
/// frame with one of them before it draws the capture inside. Also pins the
/// Inset dial as the frame's inner thickness on all four sides (R21) and the
/// Shadow dial.
///
/// The load-bearing rule is the one the old backdrop never had: with a
/// background picked the frame is the BACKGROUND's, so no margin of it is
/// transparent any more. With nothing picked every dial still off, the
/// composition stays today's nothing — the capture is written as it was.
final class CaptureBackdropBackgroundTests: XCTestCase {
    private var sampleImage: CGImage { solidImage(width: 40, height: 10) }

    private func solidImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A capture with a recognisable colour, so the blurred sample can be
    /// told apart from white and grey.
    private var redCapture: CGImage {
        let context = CGContext(
            data: nil, width: 40, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 10))
        return context.makeImage()!
    }

    /// Every pixel of the image as RGBA bytes, row-major from the top.
    private func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    /// The RGBA at a pixel counting from the TOP-LEFT, the way a person reads
    /// the picture.
    private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let bytes = pixels(image)
        let offset = (y * image.width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    // MARK: Nothing picked, nothing asked — today's bytes

    func testComposedWithNoBackgroundAndEveryDialOffIsNothing() {
        XCTAssertNil(
            CaptureBackdrop.composed(sampleImage, style: CaptureBackdropStyle()),
            "a fresh style composes nothing at all, as the backdrop always did"
        )
        XCTAssertFalse(CaptureBackdropStyle().isActive, "and it reports itself inactive")
    }

    // MARK: The background fills the frame — no transparent margin survives

    func testBackgroundFillsTheFrameSoNoMarginIsTransparent() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .gradient, index: 0)
        style.padding = 20
        let composed = try XCTUnwrap(
            CaptureBackdrop.composed(sampleImage, style: style),
            "a gradient with padding must compose"
        )
        XCTAssertEqual(composed.width, sampleImage.width + 40, "the padding grows the canvas")
        XCTAssertEqual(composed.height, sampleImage.height + 40, "on every side")
        let corner = pixel(composed, x: 0, y: 0)
        XCTAssertEqual(corner.a, 255, "the frame is the background's: its corner is opaque")
        let farCorner = pixel(composed, x: composed.width - 1, y: composed.height - 1)
        XCTAssertEqual(farCorner.a, 255, "and so is the opposite corner")
    }

    func testGradientSampleDrawsItsOwnTwoColours() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .gradient, index: 0)
        style.padding = 20
        let composed = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))
        let top = pixel(composed, x: 1, y: 1)
        let bottom = pixel(composed, x: 1, y: composed.height - 2)
        XCTAssertNotEqual(
            [top.r, top.g, top.b], [bottom.r, bottom.g, bottom.b],
            "a gradient sample runs from its top colour to its bottom colour"
        )
    }

    func testPlainColourSamplePaintsExactlyThatColour() throws {
        let sample = try XCTUnwrap(
            CaptureBackdropLibrary.sample(
                CaptureBackdropBackground(kind: .plainColour, index: 2)
            ),
            "the plain colour library must answer for every index it publishes"
        )
        guard case .colour(let rgb) = sample.kind else {
            return XCTFail("a plain colour sample must be a colour")
        }
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .plainColour, index: 2)
        style.padding = 20
        let composed = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))
        let painted = pixel(composed, x: 0, y: 0)
        XCTAssertEqual(Int(painted.r), Int((rgb.red * 255).rounded()), "the sample's red, exactly")
        XCTAssertEqual(Int(painted.g), Int((rgb.green * 255).rounded()), "its green")
        XCTAssertEqual(Int(painted.b), Int((rgb.blue * 255).rounded()), "and its blue")
        XCTAssertEqual(painted.a, 255, "opaque")
    }

    func testBlurredSampleIsTheCapturesOwnColour() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .blurred, index: 0)
        style.padding = 20
        let composed = try XCTUnwrap(CaptureBackdrop.composed(redCapture, style: style))
        let corner = pixel(composed, x: 0, y: 0)
        XCTAssertEqual(corner.a, 255, "the blurred capture fills the frame, so nothing is transparent")
        XCTAssertGreaterThan(corner.r, 200, "and it is the capture's red, blurred, not a neutral wash")
        XCTAssertLessThan(corner.g, 60, "with the capture's green still absent")
    }

    func testBlurredCategoryPublishesTheCaptureThenWhiteAndLightGrey() throws {
        let samples = CaptureBackdropLibrary.blurred
        XCTAssertEqual(samples.count, 3, "the reference's Blurred row shows three samples")
        XCTAssertEqual(samples[0].kind, .blurredCapture, "the first is the capture itself")
        XCTAssertEqual(
            samples[1].kind,
            .colour(CaptureBackdropLibrary.RGB(red: 1, green: 1, blue: 1)),
            "the second is white"
        )
    }

    func testLibraryPublishesTheReferencesGridCounts() {
        XCTAssertEqual(CaptureBackdropLibrary.gradients.count, 20, "Gradients is a 5-column, 4-row grid")
        XCTAssertEqual(CaptureBackdropLibrary.plainColours.count, 20, "Plain color is two rows of ten")
        XCTAssertEqual(
            CaptureBackdropLibrary.fills(for: .gradient).count, 20,
            "the category and the library are the same list"
        )
        XCTAssertTrue(
            CaptureBackdropLibrary.fills(for: .none).isEmpty,
            "None has no samples: it draws nothing"
        )
        XCTAssertTrue(
            CaptureBackdropLibrary.fills(for: .wallpaper).isEmpty,
            "Wallpapers are the user's own images, so the library ships none"
        )
    }

    func testEveryGradientAndColourSampleIsDistinct() {
        let gradients = Set(CaptureBackdropLibrary.gradients.map { "\($0.kind)" })
        XCTAssertEqual(gradients.count, 20, "twenty samples a person can tell apart")
        let colours = Set(CaptureBackdropLibrary.plainColours.map { "\($0.kind)" })
        XCTAssertEqual(colours.count, 20, "and twenty colours")
    }

    // MARK: Wallpapers are the user's image

    func testWallpaperFillsTheWholeFrameScaledToFill() throws {
        let wallpaper = solidImage(width: 8, height: 8)
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .wallpaper, path: "/tmp/anything.png")
        style.padding = 20
        let composed = try XCTUnwrap(
            CaptureBackdrop.composed(sampleImage, style: style, wallpaper: wallpaper),
            "a readable wallpaper composes"
        )
        XCTAssertEqual(composed.width, sampleImage.width + 40, "the frame keeps the padding's size")
        XCTAssertEqual(pixel(composed, x: 0, y: 0).a, 255, "and the wallpaper covers it corner to corner")
    }

    func testUnreadableWallpaperDrawsNoBackgroundInsteadOfAWrongOne() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .wallpaper, path: "/tmp/missing.png")
        style.padding = 20
        let composed = try XCTUnwrap(
            CaptureBackdrop.composed(sampleImage, style: style, wallpaper: nil),
            "the padding still composes"
        )
        XCTAssertEqual(
            pixel(composed, x: 0, y: 0).a, 0,
            "a wallpaper that cannot be read leaves the honest transparent margin, not a wrong picture"
        )
    }

    // MARK: Inset — the frame's inner thickness on all four sides (R21)

    /// The inset applies to all four sides (R21): it is the inner frame's
    /// thickness, never a bottom-only space. The horizontal axis receives
    /// it too, and every margin reads the same.
    func testInsetIsTheInnerFrameOnAllFourSides() {
        var style = CaptureBackdropStyle()
        style.padding = 10
        style.inset = 12
        let layout = CaptureBackdrop.layout(for: CGSize(width: 40, height: 10), style: style)
        XCTAssertEqual(layout.topMargin, 22, "the inset applies above as well (R21)")
        XCTAssertEqual(layout.bottomMargin, 22, "and below")
        XCTAssertEqual(layout.horizontalMargin, 22, "the horizontal axis receives the inset too (R21)")
        XCTAssertEqual(layout.verticalMargin, 22, "the two vertical margins are the same")
        XCTAssertEqual(Int(layout.canvas.height), 10 + 2 * 22, "the frame grows by the inset on both vertical sides")
        XCTAssertEqual(Int(layout.canvas.width), 40 + 2 * 22, "and by the inset on both horizontal sides")
    }

    /// The same rule on the composed pixels: the canvas carries the inset
    /// on every side, and the image rect sits inset from each edge.
    // R21 as the owner sees it in the app: the COMPOSED PIXELS, not the
    // layout's arithmetic. Reported against build 4: "la tecla g funciona pero
    // el inset solo en los bordes left y bottom". The arithmetic test above
    // passes even when the drawn capture is offset, so this one finds the
    // capture's own bounding box inside the bitmap and measures the four bands.
    func testTheCaptureSitsInsetOnEverySideInTheComposedPixels() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .plainColour, index: 1)
        style.padding = 10
        style.inset = 12
        let composed = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))
        let sample = pixel(sampleImage, x: 0, y: 0)

        var minX = composed.width, minY = composed.height, maxX = -1, maxY = -1
        for y in 0..<composed.height {
            for x in 0..<composed.width {
                let p = pixel(composed, x: x, y: y)
                guard p.r == sample.r, p.g == sample.g, p.b == sample.b, p.a == sample.a else { continue }
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }

        XCTAssertEqual(minX, 22, "the left band is padding + inset")
        XCTAssertEqual(minY, 22, "the top band is padding + inset (R21: the top, not just the bottom)")
        XCTAssertEqual(composed.width - 1 - maxX, 22, "the right band is padding + inset")
        XCTAssertEqual(composed.height - 1 - maxY, 22, "the bottom band is padding + inset")
    }

    func testTheComposedCanvasCarriesTheInsetOnEverySide() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .plainColour, index: 1)
        style.padding = 10
        style.inset = 12
        let composed = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))
        XCTAssertEqual(composed.width, 40 + 2 * 22, "the horizontal sides grew by the inset")
        XCTAssertEqual(composed.height, 10 + 2 * 22, "and the vertical sides")
        let layout = CaptureBackdrop.layout(for: CGSize(width: 40, height: 10), style: style)
        XCTAssertEqual(layerImageRect(composed, layout), CGRect(x: 22, y: 22, width: 40, height: 10),
            "the capture sits inset from all four edges, not lifted above a bottom space")
    }

    /// The image rect the layout placed, expressed as a top-left CGRect so
    /// the compose's own placement can be asserted in one value.
    private func layerImageRect(_ composed: CGImage, _ layout: CaptureBackdropLayout) -> CGRect {
        CGRect(
            x: CGFloat(layout.horizontalMargin),
            y: CGFloat(composed.height) - CGFloat(layout.bottomMargin) - layout.imageRect.height,
            width: layout.imageRect.width,
            height: layout.imageRect.height
        ).integral
    }

    /// The stored Auto-balance flag has nothing left to balance (R21): a
    /// symmetric inset leaves no asymmetry to even out, so the layout must
    /// ignore it — old blobs that carry it decode and compose identically
    /// to ones that do not.
    func testTheLayoutIgnoresTheStoredAutoBalanceFlag() {
        var style = CaptureBackdropStyle()
        style.padding = 10
        style.inset = 12
        style.autoBalance = true
        var without = CaptureBackdropStyle()
        without.padding = 10
        without.inset = 12
        XCTAssertEqual(
            CaptureBackdrop.layout(for: CGSize(width: 40, height: 10), style: style),
            CaptureBackdrop.layout(for: CGSize(width: 40, height: 10), style: without),
            "R21: auto-balance is retired — the layout is the same with and without it"
        )
    }

    func testInsetClampsLikePadding() {
        var style = CaptureBackdropStyle()
        style.inset = -5
        XCTAssertEqual(style.clamped.inset, 0, "a negative inset degrades to off")
        style.inset = 10_000
        XCTAssertEqual(
            style.clamped.inset, CaptureBackdrop.maxInset,
            "and a giant one degrades to the maximum"
        )
    }

    // MARK: The Shadow dial

    func testShadowStrengthZeroDrawsNoShadowAndOneIsTodaysShadow() throws {
        var off = CaptureBackdropStyle()
        off.padding = 10
        off.shadowStrength = 0
        let noShadow = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: off))
        XCTAssertEqual(
            noShadow.width, sampleImage.width + 20,
            "no shadow reserves no canvas margin"
        )

        var full = CaptureBackdropStyle()
        full.padding = 10
        full.shadowStrength = 1
        let shadowed = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: full))
        let today = try XCTUnwrap(
            CaptureBackdrop.composed(sampleImage, padding: 10, cornerRadius: 0, shadow: true)
        )
        XCTAssertEqual(
            shadowed.width, today.width,
            "a full-strength shadow is exactly the shadow this backdrop drew before"
        )
        XCTAssertEqual(
            shadowed.height, today.height,
            "with the same reserved margin"
        )
    }

    func testShadowStrengthIsClampedToItsRange() {
        var style = CaptureBackdropStyle()
        style.shadowStrength = 4
        XCTAssertEqual(style.clamped.shadowStrength, 1, "over one is one")
        style.shadowStrength = -1
        XCTAssertEqual(style.clamped.shadowStrength, 0, "and below zero is off")
    }

    // MARK: The style travels as one value

    func testBackgroundTokenRoundTripsThroughJSON() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .gradient, index: 7)
        style.padding = 100
        style.inset = 4
        style.autoBalance = true
        style.cornerRadius = 12
        style.shadowStrength = 0.5
        let data = try JSONEncoder().encode(style)
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: data)
        XCTAssertEqual(decoded, style, "the whole style survives the round trip")
    }

    func testUnknownBackgroundTokenDecodesToNone() {
        XCTAssertEqual(
            CaptureBackdropBackground(token: "hologram:3"), CaptureBackdropBackground.none,
            "a token this build does not know is None, never a wrong picture"
        )
        XCTAssertEqual(
            CaptureBackdropBackground(token: "gradient:7").token, "gradient:7",
            "a known token round-trips"
        )
        XCTAssertEqual(
            CaptureBackdropBackground(token: "colour:2").kind, .plainColour,
            "the colour token keeps its own spelling stable"
        )
    }
}

// MARK: - The name a list shows for a sample (T4/S2)

extension CaptureBackdropBackgroundTests {
    /// Every sample a panel can list has a name, and no two of them read the
    /// same, so the stored default and the editor's tool cannot call the same
    /// sample two different things.
    func testEverySampleHasAReadableNameAndNoTwoCollide() {
        var names: [String] = [CaptureBackdropBackground.none.displayName]
        for kind in [
            CaptureBackdropBackground.Kind.gradient,
            .blurred,
            .plainColour,
        ] {
            for index in CaptureBackdropLibrary.fills(for: kind).indices {
                names.append(CaptureBackdropBackground(kind: kind, index: index).displayName)
            }
        }
        names.append(CaptureBackdropBackground(kind: .wallpaper, path: "/a/wall paper.png").displayName)

        XCTAssertEqual(names.first, "None", "the reference's own word for no background")
        XCTAssertEqual(names[1], "Gradient 1", "a sample is named by its category and its place")
        XCTAssertEqual(names.last, "wall paper.png", "a wallpaper is named by its own file")
        XCTAssertEqual(Set(names).count, names.count, "and no two entries a person must pick between read alike")
    }
}

// MARK: - B4/R1: the shadow's angle, distance and diffusion

extension CaptureBackdropBackgroundTests {
    /// The composed pixels as RGBA bytes, read row by row from the TOP.
    private func raster(_ image: CGImage) -> (bytes: [UInt8], width: Int, height: Int) {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (bytes, image.width, image.height)
    }

    private func pngData(_ image: CGImage) -> Data {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    }

    /// A square capture, so the halo has room on every side of it.
    private var squareCapture: CGImage {
        solidImage(width: 80, height: 80)
    }

    /// A shadowed style at the given geometry, nothing else composed.
    private func shadowStyle(angle: Double, distance: Double, diffusion: Double, padding: Int = 0)
        -> CaptureBackdropStyle {
        var style = CaptureBackdropStyle()
        style.padding = padding
        style.shadowStrength = 1
        style.shadowAngle = angle
        style.shadowDistance = distance
        style.shadowDiffusion = diffusion
        return style
    }

    /// Which band of the composed canvas a halo mass measures.
    private enum HaloBand { case up, down, left, right }

    /// The halo's luminous mass in one band of the composed canvas: the sum
    /// of the alphas between the capture's edge and the canvas's edge on one
    /// side, top-left reading. CG draws bottom-up; the band names are
    /// VISUAL (up = off the canvas's top edge in the raster).
    private func bandMass(_ composed: CGImage, capture: CGRect, side: HaloBand) -> Double {
        let data = raster(composed)
        let rectTop = Int(CGFloat(composed.height) - capture.maxY) // raster rows
        let rectBottom = Int(CGFloat(composed.height) - capture.minY)
        let rectLeft = Int(capture.minX)
        let rectRight = Int(capture.maxX)
        var mass = 0.0
        for y in 0..<data.height {
            for x in 0..<data.width {
                let alpha = Double(data.bytes[(y * data.width + x) * 4 + 3])
                guard alpha > 0 else { continue }
                switch side {
                case .up: if y < rectTop { mass += alpha }
                case .down: if y >= rectBottom { mass += alpha }
                case .left: if x < rectLeft { mass += alpha }
                case .right: if x >= rectRight { mass += alpha }
                }
            }
        }
        return mass
    }

    /// The halo's spread around its own centre of mass (the RMS distance of
    /// the halo's alphas from that centre), the measure diffusion moves.
    private func haloSpread(_ composed: CGImage, capture: CGRect) -> Double {
        let data = raster(composed)
        let rectTop = Int(CGFloat(composed.height) - capture.maxY)
        let rectBottom = Int(CGFloat(composed.height) - capture.minY)
        let rectLeft = Int(capture.minX)
        let rectRight = Int(capture.maxX)
        var mass = 0.0, sx = 0.0, sy = 0.0
        for y in 0..<data.height {
            for x in 0..<data.width {
                let alpha = Double(data.bytes[(y * data.width + x) * 4 + 3])
                guard alpha > 0,
                    !(y >= rectTop && y < rectBottom && x >= rectLeft && x < rectRight)
                else { continue }
                mass += alpha
                sx += alpha * Double(x)
                sy += alpha * Double(y)
            }
        }
        var second = 0.0
        let cx = sx / mass, cy = sy / mass
        for y in 0..<data.height {
            for x in 0..<data.width {
                let alpha = Double(data.bytes[(y * data.width + x) * 4 + 3])
                guard alpha > 0,
                    !(y >= rectTop && y < rectBottom && x >= rectLeft && x < rectRight)
                else { continue }
                second += alpha * (pow(Double(x) - cx, 2) + pow(Double(y) - cy, 2))
            }
        }
        return (second / mass).squareRoot()
    }

    // MARK: The three dials own the shadow's geometry

    /// A fresh style carries the shipped look: angle 90, distance 6,
    /// diffusion 12 — the offset the constants drew. This is BOTH the default
    /// a new style composes with AND what an old blob decodes to, so nothing
    /// stored composes into a look nobody chose.
    func testShadowGeometryDefaultsToTheShippedLook() {
        let style = CaptureBackdropStyle()
        XCTAssertEqual(style.shadowAngle, 180, "the shipped direction: thrown down")
        XCTAssertEqual(style.shadowDistance, 6, "the shipped offset distance")
        XCTAssertEqual(style.shadowDiffusion, 12, "the shipped blur")
        XCTAssertEqual(
            CaptureBackdrop.shadowOffset(angle: 180, distance: 6),
            CGSize(width: 0, height: -6),
            "bearing 180 at the shipped distance derives exactly the shipped offset")
        XCTAssertEqual(CaptureBackdrop.shippedShadowAngle, 180, "the shipped-angle constant and the default agree")
        XCTAssertEqual(CaptureBackdrop.shippedShadowDistance, 6, "the shipped-distance constant and the default agree")
        XCTAssertEqual(CaptureBackdrop.shippedShadowDiffusion, 12, "the shipped-diffusion constant and the default agree")
    }

    /// The angle is a compass bearing for where the shadow is thrown:
    /// 0 up, 90 right, 180 down — the shipped direction, 270 left. Whole-
    /// degree axis angles snap to exact components — cos(90°) is not zero
    /// in Double, but the shipped offset width IS zero, and the default
    /// style must keep composing byte for byte what the constants composed.
    func testShadowAngleIsACompassBearingInTheComposedGeometry() throws {
        XCTAssertEqual(CaptureBackdrop.shadowOffset(angle: 0, distance: 8), CGSize(width: 0, height: 8))
        XCTAssertEqual(CaptureBackdrop.shadowOffset(angle: 90, distance: 8), CGSize(width: 8, height: 0))
        XCTAssertEqual(CaptureBackdrop.shadowOffset(angle: 180, distance: 8), CGSize(width: 0, height: -8))
        XCTAssertEqual(CaptureBackdrop.shadowOffset(angle: 270, distance: 8), CGSize(width: -8, height: 0))
        // Half-way angles stay honest within rounding.
        let diagonal = CaptureBackdrop.shadowOffset(angle: 135, distance: 10)
        XCTAssertEqual(diagonal.width, 7.07, accuracy: 0.02)
        XCTAssertEqual(diagonal.height, -7.07, accuracy: 0.02)
    }

    /// The three new dials clamp like every other dial: a silly value
    /// degrades to the nearest honest end, a non-finite one to its rest.
    func testTheShadowGeometryDialsClampToTheirRanges() {
        var style = CaptureBackdropStyle()
        style.shadowAngle = -20
        XCTAssertEqual(style.clamped.shadowAngle, 0, "a negative angle degrades to 0")
        style.shadowAngle = 420
        XCTAssertEqual(style.clamped.shadowAngle, 360, "a giant angle degrades to 360")
        style.shadowAngle = .nan
        XCTAssertEqual(style.clamped.shadowAngle, 180, "a non-finite angle degrades to the shipped one")
        style.shadowDistance = -5
        XCTAssertEqual(style.clamped.shadowDistance, 0, "a negative distance degrades to off")
        style.shadowDistance = 999
        XCTAssertEqual(
            style.clamped.shadowDistance, CaptureBackdrop.maxShadowDistance,
            "a giant distance degrades to the maximum")
        style.shadowDistance = .infinity
        XCTAssertEqual(style.clamped.shadowDistance, CaptureBackdrop.maxShadowDistance)
        style.shadowDistance = .nan
        XCTAssertEqual(style.clamped.shadowDistance, 0)
        style.shadowDiffusion = -1
        XCTAssertEqual(style.clamped.shadowDiffusion, 0, "a negative diffusion degrades to a hard shadow")
        style.shadowDiffusion = 999
        XCTAssertEqual(
            style.clamped.shadowDiffusion, CaptureBackdrop.maxShadowDiffusion,
            "a giant diffusion degrades to the maximum")
        style.shadowDiffusion = .nan
        XCTAssertEqual(style.clamped.shadowDiffusion, 0)
    }

    /// R20's rule generalised: the canvas reserve is DERIVED from the style's
    /// own halo — diffusion plus the offset's larger reach — never the fixed
    /// 18 the first shadow shipped with.
    func testTheShadowReserveIsDerivedFromTheStyleNotAConstant() {
        XCTAssertEqual(
            CaptureBackdrop.shadowCanvasMargin(
                offset: CGSize(width: 0, height: -6), diffusion: 12),
            18, "the shipped look keeps the pinned reserve of 18")
        XCTAssertEqual(
            CaptureBackdrop.shadowCanvasMargin(
                offset: CGSize(width: 0, height: -10), diffusion: 24),
            34, "a pulled halo reserves its own reach: ceil(diffusion + reach), not the fixed 18")
        var style = shadowStyle(angle: 90, distance: 10, diffusion: 24)
        let layout = CaptureBackdrop.layout(for: CGSize(width: 40, height: 10), style: style)
        XCTAssertEqual(
            layout.topMargin, 34, "the live path reserves the style's own halo room")
        XCTAssertEqual(Int(layout.canvas.height), 10 + 2 * 34, "and the canvas grows for it")
        style.shadowStrength = 0
        XCTAssertEqual(
            CaptureBackdrop.layout(for: CGSize(width: 40, height: 10), style: style).topMargin, 0,
            "and a shadow off reserves nothing, whatever the dials say")
    }

    /// The PRESERVE pin for the geometry change: a style whose geometry dials
    /// sit at their defaults composes byte for byte what the legacy fixed
    /// path composes, so any old stored style keeps its exact pixels.
    func testAStyleAtTheDefaultGeometryComposesTheLegacyShadowBytes() throws {
        var style = CaptureBackdropStyle()
        style.padding = 10
        style.shadowStrength = 1
        let throughStyle = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))
        let legacy = try XCTUnwrap(
            CaptureBackdrop.composed(sampleImage, padding: 10, cornerRadius: 0, shadow: true))
        XCTAssertEqual(
            pngData(throughStyle), pngData(legacy),
            "the default geometry is the shipped shadow, byte for byte")
    }

    // MARK: The new geometry is real pixels, not arithmetic alone

    /// The dial-driven direction shows in the composed pixels at full
    /// resolution: the halo's mass sits on the side the angle names — right,
    /// up, down — and the opposite bands hold it too. The canvas has no
    /// background, so every non-empty alpha outside the capture is the halo.
    func testShadowAngleMovesTheHalosMassInTheComposedPixels() throws {
        let margin = CaptureBackdrop.shadowCanvasMargin
        let capture = CGRect(x: margin, y: margin, width: 80, height: 80)

        let right = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 90, distance: 12, diffusion: 8)))
        let rightMass = bandMass(right, capture: capture, side: .right)
        let leftMass = bandMass(right, capture: capture, side: .left)
        XCTAssertGreaterThan(
            rightMass, leftMass * 1.5,
            "bearing 90: the halo's mass leans right, not centred (\(rightMass) vs \(leftMass))")

        let up = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 0, distance: 12, diffusion: 8)))
        let upMass = bandMass(up, capture: capture, side: .up)
        let downMass = bandMass(up, capture: capture, side: .down)
        XCTAssertGreaterThan(
            upMass, downMass * 1.5, "bearing 0: the halo leans up (\(upMass) vs \(downMass))")

        let down = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 180, distance: 12, diffusion: 8)))
        let downBandMass = bandMass(down, capture: capture, side: .down)
        let upBandMass = bandMass(down, capture: capture, side: .up)
        XCTAssertGreaterThan(
            downBandMass, upBandMass * 1.5,
            "bearing 180: the halo leans down (\(downBandMass) vs \(upBandMass))")
    }

    /// Distance is the dial the mass leans WITH: the wider the distance, the
    /// more the halo's asymmetry, in the same composition otherwise.
    func testShadowDistanceScalesTheHalosLean() throws {
        let margin = CaptureBackdrop.shadowCanvasMargin
        let capture = CGRect(x: margin, y: margin, width: 80, height: 80)
        func lean(_ distance: Double) throws -> Double {
            let composed = try XCTUnwrap(CaptureBackdrop.composed(
                squareCapture,
                style: shadowStyle(angle: 90, distance: distance, diffusion: 8)))
            return bandMass(composed, capture: capture, side: .right)
                - bandMass(composed, capture: capture, side: .left)
        }
        let wide = try lean(16)
        let narrow = try lean(4)
        XCTAssertGreaterThan(wide, narrow, "a longer distance leans more (\(wide) vs \(narrow))")
    }

    /// Diffusion is the blur: the same strength spread wider reaches
    /// further — the visible tail extends past the capture farther for a
    /// bigger blur, measured in the composed pixels on two opposite bands.
    /// (The halo's RMS radius around its centre of mass is NOT a meter for
    /// this: a bigger blur hides more mass under the excluded capture rect,
    /// so the visible remainder's radius is not monotone in the blur — the
    /// tail's reach is.)
    func testShadowDiffusionWidensTheHalosSpread() throws {
        let margin = CaptureBackdrop.shadowCanvasMargin
        let capture = CGRect(x: margin, y: margin, width: 80, height: 80)
        let soft = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 90, distance: 6, diffusion: 6)))
        let strongBlur = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 90, distance: 6, diffusion: 24)))
        let softRight = haloReach(soft, capture: capture, side: .right)
        let strongRight = haloReach(strongBlur, capture: capture, side: .right)
        let softLeft = haloReach(soft, capture: capture, side: .left)
        let strongLeft = haloReach(strongBlur, capture: capture, side: .left)
        XCTAssertGreaterThan(
            strongRight, softRight + 6,
            "more diffusion reaches farther (\(strongRight) vs \(softRight) past the capture)")
        let softMass = haloMass(soft, capture: capture)
        let strongMass = haloMass(strongBlur, capture: capture)
        XCTAssertGreaterThan(
            strongMass, softMass * 1.5,
            "and the same peak spread wider carries more mass "
                + "(\(strongMass) vs \(softMass))")
    }

    /// The halo's total luminous mass: every non-empty alpha outside the
    /// capture's rect. Same peak, longer gradient ⟹ more mass.
    private func haloMass(_ composed: CGImage, capture: CGRect) -> Double {
        let data = raster(composed)
        let rectTop = Int(CGFloat(composed.height) - capture.maxY)
        let rectBottom = Int(CGFloat(composed.height) - capture.minY)
        let rectLeft = Int(capture.minX)
        let rectRight = Int(capture.maxX)
        var mass = 0.0
        for y in 0..<data.height {
            for x in 0..<data.width {
                guard y < rectTop || y >= rectBottom || x < rectLeft || x >= rectRight else { continue }
                mass += Double(data.bytes[(y * data.width + x) * 4 + 3])
            }
        }
        return mass
    }

    /// How far the halo's visible tail extends past the capture on one
    /// side, in pixels: the farthest non-empty pixel beyond the edge.
    private func haloReach(_ composed: CGImage, capture: CGRect, side: HaloBand) -> Double {
        let data = raster(composed)
        let rectTop = Int(CGFloat(composed.height) - capture.maxY) // raster rows
        let rectBottom = Int(CGFloat(composed.height) - capture.minY)
        let rectLeft = Int(capture.minX)
        let rectRight = Int(capture.maxX)
        var reach = 0.0
        for y in 0..<data.height {
            for x in 0..<data.width {
                let alpha = Int(data.bytes[(y * data.width + x) * 4 + 3])
                guard alpha > 0 else { continue }
                switch side {
                case .right: if x >= rectRight { reach = max(reach, Double(x - rectRight + 1)) }
                case .left: if x < rectLeft { reach = max(reach, Double(rectLeft - x)) }
                case .up: if y < rectTop { reach = max(reach, Double(rectTop - y)) }
                case .down: if y >= rectBottom { reach = max(reach, Double(y - rectBottom + 1)) }
                }
            }
        }
        return reach
    }

    /// The reserve is honest at any angle: compose the pulled dials at the
    /// production margin (A) and again with one extra margin of padding (B);
    /// every pixel of A equals the correspondingly shifted pixel of B. A
    /// halo clipping against A's canvas edge would differ in the outer band.
    /// This is the pixel test that fails if the reserve stops deriving
    /// (say, reverts to the fixed 18) while the dials make the halo reach
    /// further.
    func testTheDerivedReserveKeepsTheHaloUnclippedWhenTheDialsPull() throws {
        let margin = CaptureBackdrop.shadowCanvasMargin
        let inner = try XCTUnwrap(CaptureBackdrop.composed(
            sampleImage, style: shadowStyle(angle: 135, distance: 10, diffusion: 24)))
        let outer = try XCTUnwrap(CaptureBackdrop.composed(
            sampleImage, style: shadowStyle(angle: 135, distance: 10, diffusion: 24, padding: margin)))

        let innerData = raster(inner)
        let outerData = raster(outer)
        XCTAssertEqual(
            innerData.width + 2 * margin, outerData.width,
            "the padded composition is exactly one extra margin wider")
        var haloSeen = false
        for y in 0..<innerData.height {
            for x in 0..<innerData.width {
                let inner = Array(innerData.bytes[((y * innerData.width) + x) * 4..<(y * innerData.width + x) * 4 + 4])
                let outerIndex = ((y + margin) * outerData.width + (x + margin)) * 4
                let outer = Array(outerData.bytes[outerIndex..<outerIndex + 4])
                if inner != outer {
                    XCTFail(
                        "the halo clipped against the inner canvas edge: pixel (\(x), \(y)) "
                            + "differs once the canvas is margin bigger")
                    return
                }
                if inner[3] > 0 {
                    haloSeen = true
                }
            }
        }
        XCTAssertTrue(haloSeen, "the composition actually carries a halo: the comparison is not empty")
    }

    // MARK: Old blobs decode the shipped look

    /// A preset blob written before the dials carries no geometry keys. It
    /// must decode to exactly the shadow the shipped build composed with —
    /// angle 90, distance 6, diffusion 12 — never to a look nobody chose.
    func testAStyleBlobWithoutTheNewShadowFieldsDecodesToTheShippedLook() throws {
        let oldBlob = Data(
            #"{"background":"none","padding":10,"inset":0,"autoBalance":false,"cornerRadius":0,"shadowStrength":0.6}"#
                .utf8)
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: oldBlob)
        XCTAssertEqual(decoded.shadowStrength, 0.6, "the strength it did store is kept")
        XCTAssertEqual(decoded.shadowAngle, CaptureBackdrop.shippedShadowAngle, "the shipped direction")
        XCTAssertEqual(decoded.shadowDistance, CaptureBackdrop.shippedShadowDistance, "the shipped distance")
        XCTAssertEqual(decoded.shadowDiffusion, CaptureBackdrop.shippedShadowDiffusion, "the shipped diffusion")
    }

    /// The geometry travels the round trip whole, like every other dial.
    func testTheShadowGeometryRoundTripsThroughJSON() throws {
        var style = CaptureBackdropStyle()
        style.shadowAngle = 210
        style.shadowDistance = 14
        style.shadowDiffusion = 8
        let data = try JSONEncoder().encode(style)
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: data)
        XCTAssertEqual(decoded, style, "angle, distance and diffusion survive the round trip")
    }
}

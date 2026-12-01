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

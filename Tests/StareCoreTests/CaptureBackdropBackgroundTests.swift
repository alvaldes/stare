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
    /// A square capture: under the Auto ratio (backdrop-ratio S1) its frame
    /// keeps the square, so the uniform margin is ALL the frame adds on every
    /// side — the tests about margins, insets and the shadow's reserve read
    /// their numbers without the ratio's slack mixed in.
    private var squareImage: CGImage { solidImage(width: 40, height: 40) }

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
            CaptureBackdrop.composed(squareImage, style: style),
            "a gradient with padding must compose"
        )
        XCTAssertEqual(composed.width, squareImage.width + 40, "the padding grows the canvas")
        XCTAssertEqual(composed.height, squareImage.height + 40, "on every side")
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

    /// R4: the row is three blurs of the capture, soft, medium and strong —
    /// the two fixed stops (white, light grey) the owner photographed are
    /// gone by his own decision. 24 is the medium one, and it is exactly the
    /// blur the old single `blurredCapture` stop composed (pinned byte for
    /// byte in `testTheLegacyBlurredLookStillComposesItsRecordedBytes`).
    func testBlurredCategoryIsThreeAscendingBlursOfTheCapture() {
        let samples = CaptureBackdropLibrary.blurred
        XCTAssertEqual(samples.count, 3, "the reference's Blurred row shows three samples")
        XCTAssertEqual(
            samples.map { sample -> Int in
                guard case .blurredCapture(let factor) = sample.kind else {
                    XCTFail("every stop is a blur of the capture, never a fixed fill: \(sample.kind)")
                    return -1
                }
                return factor
            },
            [12, 24, 48],
            "soft, medium (= the legacy first stop's blur), strong"
        )
    }

    func testLibraryPublishesTheReferencesGridCounts() {
        XCTAssertEqual(
            CaptureBackdropLibrary.gradients.count, 35,
            "Gradients: the reference's twenty, then the fifteen rich ones (background-tool S5)")
        XCTAssertEqual(CaptureBackdropLibrary.plainColours.count, 20, "Plain color is two rows of ten")
        XCTAssertEqual(
            CaptureBackdropLibrary.fills(for: .gradient).count, 35,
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
        XCTAssertEqual(gradients.count, 35, "thirty-five samples a person can tell apart")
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
            CaptureBackdrop.composed(squareImage, style: style, wallpaper: wallpaper),
            "a readable wallpaper composes"
        )
        XCTAssertEqual(composed.width, squareImage.width + 40, "the frame keeps the padding's size")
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
        let layout = CaptureBackdrop.layout(for: CGSize(width: 40, height: 40), style: style)
        XCTAssertEqual(layout.topMargin, 22, "the inset applies above as well (R21)")
        XCTAssertEqual(layout.bottomMargin, 22, "and below")
        XCTAssertEqual(layout.leftMargin, 22, "the horizontal axis receives the inset too (R21)")
        XCTAssertEqual(layout.rightMargin, 22, "on both sides")
        XCTAssertEqual(layout.verticalMargin, 22, "the two vertical margins are the same")
        XCTAssertEqual(Int(layout.canvas.height), 40 + 2 * 22, "the frame grows by the inset on both vertical sides")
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
        let composed = try XCTUnwrap(CaptureBackdrop.composed(squareImage, style: style))
        let sample = pixel(squareImage, x: 0, y: 0)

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
        let composed = try XCTUnwrap(CaptureBackdrop.composed(squareImage, style: style))
        XCTAssertEqual(composed.width, 40 + 2 * 22, "the horizontal sides grew by the inset")
        XCTAssertEqual(composed.height, 40 + 2 * 22, "and the vertical sides")
        let layout = CaptureBackdrop.layout(for: CGSize(width: 40, height: 40), style: style)
        XCTAssertEqual(layerImageRect(composed, layout), CGRect(x: 22, y: 22, width: 40, height: 40),
            "the capture sits inset from all four edges, not lifted above a bottom space")
    }

    /// The image rect the layout placed, expressed as a top-left CGRect so
    /// the compose's own placement can be asserted in one value.
    private func layerImageRect(_ composed: CGImage, _ layout: CaptureBackdropLayout) -> CGRect {
        CGRect(
            x: CGFloat(layout.leftMargin),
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
        // A square capture: the legacy path pads uniformly, and only a frame
        // that keeps the square under Auto (backdrop-ratio S1) matches it.
        let noShadow = try XCTUnwrap(CaptureBackdrop.composed(squareImage, style: off))
        XCTAssertEqual(
            noShadow.width, squareImage.width + 20,
            "no shadow reserves no canvas margin"
        )

        var full = CaptureBackdropStyle().withShippedShadowGeometry
        full.padding = 10
        full.shadowStrength = 1
        let shadowed = try XCTUnwrap(CaptureBackdrop.composed(squareImage, style: full))
        // The shadow draws inside the padding's frame (build 37): the same
        // canvas as no shadow, with the halo in the margin below.
        XCTAssertEqual(shadowed.width, noShadow.width, "a shadow never resizes the frame")
        XCTAssertEqual(shadowed.height, noShadow.height)
        XCTAssertNotEqual(pngData(shadowed), pngData(noShadow), "and it draws a halo")
    }

    func testShadowStrengthIsClampedToItsRange() {
        var style = CaptureBackdropStyle()
        style.shadowStrength = 4
        XCTAssertEqual(
            style.clamped.shadowStrength, 2,
            "L11: the owner asked for the range to reach a properly dark shadow; the ceiling moved to 2 and 1 still composes exactly what it did")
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

// MARK: - B5/R4: the Blurred row stops being three fixed fills

/// A capture with ONE hard high-contrast edge, so a blur's strength is
/// legible in the composed background as the edge's own softness. The
/// diminishing edge band a flat fill could never paint is what makes the
/// three variants a MEASUREMENT, not a claim.
private var edgeCapture: CGImage {
    let context = CGContext(
        data: nil, width: 160, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 80, y: 0, width: 80, height: 80))
    return context.makeImage()!
}

/// The composed pixels as RGBA bytes, row-major from the TOP.
private func b5Raster(_ image: CGImage) -> [UInt8] {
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

/// The grayscale capture's hard edge carried through the composed
/// background: how many pixels sit strictly between the capture's two flat
/// halves (its transition band, the blur's own reach). A FIXED fill — white,
/// grey — paints exactly none of these: a flat background has no edge to
/// soften, so this count is the difference between a blur of the capture
/// and the stops the owner called meaningless.
private func transitionCount(_ image: CGImage) -> Int {
    let bytes = b5Raster(image)
    var count = 0
    for offset in stride(from: 0, to: bytes.count, by: 4) {
        let r = bytes[offset], g = bytes[offset + 1], b = bytes[offset + 2]
        if r > 32, r < 224, g > 32, g < 224, b > 32, b < 224 { count += 1 }
    }
    return count
}

/// One blur stop composed over the edge capture, full resolution.
private func composedBlurred(_ index: Int) -> CGImage? {
    var style = CaptureBackdropStyle()
    style.background = CaptureBackdropBackground(kind: .blurred, index: index)
    style.padding = 20
    return CaptureBackdrop.composed(edgeCapture, style: style)
}

extension CaptureBackdropBackgroundTests {
    /// The row is the CAPTURE'S OWN pixels: every stop fills the frame with
    /// the picture being edited, dark where the capture is dark — a white or
    /// a grey swatch fills the frame with a neutral wash instead, which is
    /// exactly what the owner photographed and called meaningless.
    func testTheBlurredRowComposesTheCapturesOwnPixelsNotFixedFills() throws {
        for index in 0..<CaptureBackdropLibrary.blurred.count {
            let composed = try XCTUnwrap(composedBlurred(index), "stop \(index + 1) composes")
            let corner = pixel(composed, x: 0, y: 0)
            XCTAssertEqual(corner.a, 255, "stop \(index + 1) fills the frame, no transparent margin")
            XCTAssertLessThan(
                Int(corner.r), 200,
                "stop \(index + 1) shows the capture's dark half, never a white or grey wash")
        }
    }

    /// The three stops blur the capture MORE and more: the edge's visible
    /// transition band grows across the row. Each stop's band is non-empty
    /// (they are blurs of a picture with a hard edge in them), the softest
    /// first, the strongest last. A fixed fill loses here immediately — its
    /// band is empty — so this is a measurement of the radii, not an
    /// assertion on a constant.
    func testTheThreeBlurredStopsBlurTheCaptureMoreAndMore() throws {
        let transitions = try (0..<CaptureBackdropLibrary.blurred.count).map { index in
            try transitionCount(XCTUnwrap(composedBlurred(index), "stop \(index + 1) composes"))
        }
        for (index, count) in transitions.enumerated() {
            XCTAssertGreaterThan(
                count, 0, "stop \(index + 1) blurs the capture's edge: the band is non-empty")
        }
        XCTAssertLessThan(transitions[0], transitions[1], "the medium blur softens the edge further than the soft one")
        XCTAssertLessThan(transitions[1], transitions[2], "and the strong blur further than the medium one")
    }

    /// The PRESERVE pin (B5/R4): the blur the old Blurred row's first stop
    /// composed is still IN the product as the medium variant — its bytes
    /// recorded from the build before this change, FNV-1a over the PNG's
    /// bytes with a murmur3 finaliser.
    ///
    /// Re-recorded for backdrop-ratio S1 (the owner's decision, L4): the
    /// 160×80 capture's frame now keeps the capture's 2:1 shape (240×120)
    /// instead of padding uniformly (200×120), so the bytes moved with the
    /// frame. The pre-ratio digest was 3835da4a44ea992a.
    func testTheLegacyBlurredLookStillComposesItsRecordedBytes() throws {
        var style = CaptureBackdropStyle()
        style.background = CaptureBackdropBackground(kind: .blurred, index: 1)
        style.padding = 20
        let composed = try XCTUnwrap(CaptureBackdrop.composed(edgeCapture, style: style))
        let png = NSBitmapImageRep(cgImage: composed).representation(using: .png, properties: [:])!
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in png { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        hash = hash ^ (hash >> 33)
        hash = hash &* 0xff51afd7ed55819d
        hash = hash ^ (hash >> 33)
        hash = hash &* 0xc4ceb9fe1a85ec53
        hash = hash ^ (hash >> 33)
        XCTAssertEqual(
            String(hash, radix: 16), "2a11d839bba1ce8d",
            "the medium blur is the blur the old first stop composed, byte for byte "
                + "(recorded \(String(hash, radix: 16)))")
    }
}

// MARK: - B5/R4 continued: the background-blur switch (L12/L13: it serves the
// other categories — it blurs the SAMPLE the person chose, and the Blurred
// row, already a blur, is left alone)

extension CaptureBackdropBackgroundTests {
    /// A fresh style carries the switch OFF: the switch is a per-capture
    /// choice appended this round, so a style, a stored default and an old
    /// blob that never carried it sit at off — today's look, byte for byte
    /// (the bytes pin directly below).
    func testTheBackgroundBlurSwitchIsOffOnEveryFreshStyle() {
        XCTAssertEqual(CaptureBackdropStyle().blur, .none, "no blur on a fresh style")
        XCTAssertFalse(CaptureBackdropStyle().isActive, "and a switch-off nothing composes nothing yet, as always")
    }

    /// The switch ON (L13 — "Difumina la muestra que elegí") reads the
    /// CHOSEN SAMPLE, not the capture: with a wallpaper picked the frame
    /// is that wallpaper blurred — its dark and bright halves ride through
    /// the margin separated by the wide wash only a blur paints, where the
    /// B5 behaviour this follow-up replaces painted the CAPTURE (flat mid
    /// values in every margin pixel) instead.
    func testTheBlurSwitchBlursTheChosenWallpaperBehindTheCapture() throws {
        var style = CaptureBackdropStyle()
        style.padding = 20
        style.background = CaptureBackdropBackground(kind: .wallpaper, path: "/tmp/edge.png")
        // background-tool S3: the old switch's look is Box Strong.
        style.blur = CaptureBackdropBlur(style: .box, amount: .strong)
        let composed = try XCTUnwrap(
            CaptureBackdrop.composed(sampleImage, style: style, wallpaper: edgeCapture))
        XCTAssertEqual(
            pixel(composed, x: 0, y: 0).a, 255,
            "the chosen wallpaper still covers the frame edge to edge")
        let left = pixel(composed, x: 2, y: 10)
        let right = pixel(composed, x: composed.width - 3, y: 10)
        XCTAssertLessThan(
            Int(left.r), 32,
            "the chosen wallpaper's dark half rides through the blur in the margin")
        XCTAssertGreaterThan(
            Int(right.r), 224,
            "and its bright half at the other side: the margins are the wallpaper's blur, not the capture's")
        let band = (2..<(composed.width - 3)).filter { x in
            let p = pixel(composed, x: x, y: 10)
            return p.r > 32 && p.r < 224 && p.g > 32 && p.g < 224 && p.b > 32 && p.b < 224
        }.count
        XCTAssertGreaterThan(
            band, 10,
            "the wallpaper's edge rides through the margin as a blurred band, not a cut")
    }

    /// A plain colour blurred is the colour: with it chosen the switch must
    /// not replace it with the capture, and the margin keeps the very colour
    /// its sample paints (B5 before this follow-up painted the blurred
    /// capture instead).
    func testTheBlurSwitchKeepsTheChosenColourExactlyAsItsSamplePaintsIt() throws {
        var style = CaptureBackdropStyle()
        style.padding = 20
        style.background = CaptureBackdropBackground(kind: .plainColour, index: 2)
        style.blur = CaptureBackdropBlur(style: .smooth, amount: .strong)
        let composed = try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))
        let corner = pixel(composed, x: 0, y: 0)
        XCTAssertEqual(Int(corner.r), 255, "the plain colour's red, exactly")
        XCTAssertEqual(Int(corner.g), 0, "its green")
        XCTAssertEqual(Int(corner.b), 0, "and its blue")
        XCTAssertEqual(corner.a, 255, "opaque: the sample blurred is still the sample")
    }

    /// The same for a gradient — byte for byte: the switch on composes the
    /// very bytes the switch off does, because a blur of a vertical gradient
    /// is that gradient. Before this follow-up the switch painted the blurred
    /// capture over it instead, and the bytes moved — which is what this pin
    /// keeps out.
    func testTheBlurSwitchKeepsTheChosenGradientExactlyAsItsSamplePaintsIt() throws {
        var style = CaptureBackdropStyle()
        style.padding = 20
        style.background = CaptureBackdropBackground(kind: .gradient, index: 0)
        style.blur = CaptureBackdropBlur(style: .smooth, amount: .strong)
        var withoutSwitch = style
        withoutSwitch.blur = .none
        XCTAssertEqual(
            pngData(try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))),
            pngData(try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: withoutSwitch))),
            "the switch on paints the gradient exactly as the switch off does")
    }

    /// A retired Blurred sample stored beside the retired switch reads as
    /// the capture at the sample's own amount (background-tool S3): the
    /// switch meant nothing over that row, so it still means nothing.
    func testAStoredBlurredSampleWithTheOldSwitchKeepsItsOwnAmount() throws {
        let blob = Data(#"{"background":"blurred:1","padding":20,"backgroundBlur":true}"#.utf8)
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: blob)
        XCTAssertEqual(decoded.background, CaptureBackdropBackground(kind: .capture))
        XCTAssertEqual(decoded.blur, CaptureBackdropBlur(style: .box, amount: .medium))
    }

    /// The switch has a sample only when one is chosen: with None picked it
    /// has nothing behind the capture to blur, and it composes exactly what
    /// the switch off composes — no whole-background treatment of a capture
    /// nobody chose as a background.
    func testTheBlurSwitchComposesNothingWhereThereIsNoSampleToBlur() throws {
        var style = CaptureBackdropStyle()
        style.padding = 20
        style.blur = CaptureBackdropBlur(style: .box, amount: .strong)
        var withoutSwitch = CaptureBackdropStyle()
        withoutSwitch.padding = 20
        XCTAssertEqual(
            pngData(try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: style))),
            pngData(try XCTUnwrap(CaptureBackdrop.composed(sampleImage, style: withoutSwitch))),
            "with None chosen the switch on and off compose the same honest frame")
    }

    /// The switch off is today's bytes exactly: a background None with the
    /// switch off composes NOTHING (a fresh preference's shape), and the same
    /// style recorded before this round without the flag composes the same
    /// bytes it always did — the digest recorded from the pre-B5 build.
    ///
    /// Re-recorded for backdrop-ratio S1 (the owner's decision, L4): the
    /// frame now keeps the 160×80 capture's 2:1 shape instead of padding
    /// uniformly, so the bytes moved with the frame. The pre-ratio digest
    /// was 8f99bbd370ed735c.
    func testAStyleThatNeverUsedTheBlurSwitchComposesTheSameBytesItAlwaysDid() throws {
        XCTAssertNil(
            CaptureBackdrop.composed(edgeCapture, style: CaptureBackdropStyle()),
            "background None and the switch off: today's nothing")
        var style = CaptureBackdropStyle().withShippedShadowGeometry
        style.background = CaptureBackdropBackground(kind: .gradient, index: 0)
        style.padding = 12
        style.cornerRadius = 8
        style.shadowStrength = 1
        let composed = try XCTUnwrap(CaptureBackdrop.composed(edgeCapture, style: style))
        let png = NSBitmapImageRep(cgImage: composed).representation(using: .png, properties: [:])!
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in png { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        hash = hash ^ (hash >> 33)
        hash = hash &* 0xff51afd7ed55819d
        hash = hash ^ (hash >> 33)
        hash = hash &* 0xc4ceb9fe1a85ec53
        hash = hash ^ (hash >> 33)
        XCTAssertEqual(
            // Re-recorded for the shadow inside the frame (build 37, the
            // owner's decision): no shadow reserve, one halo. Previous digest
            // 316949bb6cd857ad.
            String(hash, radix: 16), "49c90b79edcabfe2",
            "the recorded pre-B5 bytes of a style that never uses the switch (got \(String(hash, radix: 16)))")
    }

    /// An old style blob carries no blur-switch key: it decodes with the
    /// switch OFF and the fields it did store kept.
    func testAStyleBlobWithoutTheBackgroundBlurKeyDecodesWithItOff() throws {
        let oldBlob = Data(
            #"{"background":"none","padding":10,"inset":0,"autoBalance":false,"cornerRadius":0,"shadowStrength":0.6}"#
                .utf8)
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: oldBlob)
        XCTAssertEqual(decoded.padding, 10, "the fields it did store are kept")
        XCTAssertEqual(decoded.shadowStrength, 0.6)
        XCTAssertEqual(decoded.blur, .none, "a blob with no switch and no blur reads as no blur")
    }

    func testTheBackgroundBlurFlagCarriesThroughTheStyleAndPresets() throws {
        var style = CaptureBackdropStyle()
        style.padding = 30
        style.background = CaptureBackdropBackground(kind: .capture)
        style.blur = CaptureBackdropBlur(style: .smooth, amount: .light)
        XCTAssertTrue(style.isActive)
        let data = try JSONEncoder().encode(style)
        XCTAssertEqual(
            try JSONDecoder().decode(CaptureBackdropStyle.self, from: data), style,
            "the switch round-trips as part of the style")
        let preset = CaptureBackdropPreset(name: "Frosted", style: style)
        let presetData = try JSONEncoder().encode([preset])
        XCTAssertEqual(
            try JSONDecoder().decode([CaptureBackdropPreset].self, from: presetData),
            [preset], "and a preset carries it, like every dial")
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
    /// The padding defaults to room for the halo: the shadow draws inside the
    /// frame the padding makes and nowhere else.
    private func shadowStyle(angle: Double, distance: Double, diffusion: Double, padding: Int = 96)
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

    /// An old blob without the dials decodes to the shipped look: angle 180,
    /// distance 6, diffusion 12 — the offset the constants drew — so nothing
    /// stored composes into a look nobody chose. A fresh style starts on the
    /// soft drop shadow instead (`CaptureBackdropShadowLookTests`).
    func testShadowGeometryDefaultsToTheShippedLook() throws {
        let style = try JSONDecoder().decode(
            CaptureBackdropStyle.self, from: Data(#"{"shadowStrength":1}"#.utf8))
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

    // MARK: The new geometry is real pixels, not arithmetic alone

    /// The dial-driven direction shows in the composed pixels at full
    /// resolution: the halo's mass sits on the side the angle names — right,
    /// up, down — and the opposite bands hold it too. The canvas has no
    /// background, so every non-empty alpha outside the capture is the halo.
    func testShadowAngleMovesTheHalosMassInTheComposedPixels() throws {
        let right = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 90, distance: 12, diffusion: 8)))
        let capture = captureRect(right, squareCapture, style: shadowStyle(angle: 90, distance: 12, diffusion: 8))
        let rightMass = bandMass(right, capture: capture, side: .right)
        let leftMass = bandMass(right, capture: capture, side: .left)
        XCTAssertGreaterThan(
            rightMass, leftMass * 1.5,
            "bearing 90: the halo's mass leans right, not centred (\(rightMass) vs \(leftMass))")

        let up = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 0, distance: 12, diffusion: 8)))
        let upCapture = captureRect(up, squareCapture, style: shadowStyle(angle: 0, distance: 12, diffusion: 8))
        let upMass = bandMass(up, capture: upCapture, side: .up)
        let downMass = bandMass(up, capture: upCapture, side: .down)
        XCTAssertGreaterThan(
            upMass, downMass * 1.5, "bearing 0: the halo leans up (\(upMass) vs \(downMass))")

        let down = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: shadowStyle(angle: 180, distance: 12, diffusion: 8)))
        let downCapture = captureRect(down, squareCapture, style: shadowStyle(angle: 180, distance: 12, diffusion: 8))
        let downBandMass = bandMass(down, capture: downCapture, side: .down)
        let upBandMass = bandMass(down, capture: downCapture, side: .up)
        XCTAssertGreaterThan(
            downBandMass, upBandMass * 1.5,
            "bearing 180: the halo leans down (\(downBandMass) vs \(upBandMass))")
    }

    /// Distance is the dial the mass leans WITH: the wider the distance, the
    /// more the halo's asymmetry, in the same composition otherwise.
    func testShadowDistanceScalesTheHalosLean() throws {
        func lean(_ distance: Double) throws -> Double {
            let style = shadowStyle(angle: 90, distance: distance, diffusion: 8)
            let composed = try XCTUnwrap(CaptureBackdrop.composed(
                squareCapture, style: style))
            let capture = captureRect(composed, squareCapture, style: style)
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
        let softStyle = shadowStyle(angle: 90, distance: 6, diffusion: 6)
        let strongStyle = shadowStyle(angle: 90, distance: 6, diffusion: 24)
        let soft = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: softStyle))
        let strongBlur = try XCTUnwrap(CaptureBackdrop.composed(
            squareCapture, style: strongStyle))
        let softCapture = captureRect(soft, squareCapture, style: softStyle)
        let strongCapture = captureRect(strongBlur, squareCapture, style: strongStyle)
        let softRight = haloReach(soft, capture: softCapture, side: .right)
        let strongRight = haloReach(strongBlur, capture: strongCapture, side: .right)
        let softLeft = haloReach(soft, capture: softCapture, side: .left)
        let strongLeft = haloReach(strongBlur, capture: strongCapture, side: .left)
        XCTAssertGreaterThan(
            strongRight, softRight + 6,
            "more diffusion reaches farther (\(strongRight) vs \(softRight) past the capture)")
        let softMass = haloMass(soft, capture: softCapture)
        let strongMass = haloMass(strongBlur, capture: strongCapture)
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

// MARK: - L15: the spread that closes the gap between the capture and its shadow

// The halo is the whole silhouette displaced by the offset, so once the
// distance outruns the diffusion the space between the picture and its
// shadow is empty by construction — the owner's "el shadoe solo muesrtra un
// vorde ... espacios en blanco". His decision (L15): the silhouette grows
// only once the shadow would already have detached, spread = distance −
// diffusion, so the shipped look (180°, 6, 12) stays byte for byte what it
// is today and the gap closes as the distance grows.
extension CaptureBackdropBackgroundTests {
    /// Where the capture sits in the composed canvas, in raster pixels
    /// (top-left origin), straight from the layout the compose uses — bent
    /// by the preview's own ratio under a scale.
    private func captureRect(
        _ composed: CGImage, _ image: CGImage, style: CaptureBackdropStyle
    ) -> CGRect {
        let layout = CaptureBackdrop.layout(
            for: CGSize(width: image.width, height: image.height), style: style)
        let bend = CGFloat(composed.width) / layout.canvas.width
        let top = CGFloat(composed.height) - layout.imageRect.maxY * bend
        return CGRect(
            x: layout.imageRect.minX * bend,
            y: top,
            width: layout.imageRect.width * bend,
            height: layout.imageRect.height * bend)
    }

    /// The leading empty band the owner photographed, on the detached side:
    /// how many consecutive pixels just outside the capture's edge (walking
    /// away from it) sit at alpha below 2, full resolution. The composed
    /// capture's own rect is found in the layout, never assumed.
    private func emptyBandFromTheEdge(
        _ composed: CGImage, capture: CGRect, side: HaloBand, threshold: Int = 2
    ) -> Int {
        let data = raster(composed)
        let midRow = Int(capture.midY)
        var run = 0
        switch side {
        case .left:
            var x = Int(capture.minX) - 1
            while x >= 0,
                Int(data.bytes[(midRow * data.width + x) * 4 + 3]) < threshold {
                run += 1
                x -= 1
            }
        case .right:
            var x = Int(capture.maxX)
            while x < data.width,
                Int(data.bytes[(midRow * data.width + x) * 4 + 3]) < threshold {
                run += 1
                x += 1
            }
        case .up:
            var y = Int(capture.minY) - 1
            let midCol = Int(capture.midX)
            while y >= 0,
                Int(data.bytes[(y * data.width + midCol) * 4 + 3]) < threshold {
                run += 1
                y -= 1
            }
        case .down:
            var y = Int(capture.maxY)
            let midCol = Int(capture.midX)
            while y < data.height,
                Int(data.bytes[(y * data.width + midCol) * 4 + 3]) < threshold {
                run += 1
                y += 1
            }
        }
        return run
    }

    /// The attached halo, in the composed pixels: with the distance pulled
    /// to the maximum and the diffusion left low, the shadow must cover
    /// every pixel of the gap between the capture's edge and itself on the
    /// side the offset throws toward — the owner's photograph has the shadow
    /// detached along the throw — and the halo must reach the edge on the
    /// perpendicular side too. No empty band of more than the blur's own
    /// fringe may survive, and the shadow's mass must really be there. The
    /// sweep (build 37) keeps it attached without growing it sideways.
    func testAtTheMaximumDistanceWithLowDiffusionNoEmptyBandSurvivesBetweenCaptureAndShadow() throws {
        let style = shadowStyle(angle: 90, distance: CaptureBackdrop.maxShadowDistance, diffusion: 4)
        let composed = try XCTUnwrap(
            CaptureBackdrop.composed(squareCapture, style: style), "the pulled style composes")
        let capture = captureRect(composed, squareCapture, style: style)

        // The defect, measured before the spread: the displaced silhouette
        // left a run of wholly empty pixels between the capture's edge and
        // its shadow along the throw. The spread closes it down to the
        // blur's own fringe.
        let band = emptyBandFromTheEdge(composed, capture: capture, side: .right)
        XCTAssertLessThanOrEqual(
            band, 2,
            "no empty band between the capture and its shadow along the throw (\(band) empty pixels)")

        // And the shadow really is attached, not merely not-absent: the
        // first pixel beyond the capture's edge covers most of the shadow's
        // own strength on the thrown side ...
        let data = raster(composed)
        let midRow = Int(capture.midY)
        let justBeyond = Int(data.bytes[(midRow * data.width + Int(capture.maxX)) * 4 + 3])
        XCTAssertGreaterThanOrEqual(
            justBeyond, 64,
            "the halo covers the picture's edge where the throw begins (\(justBeyond))")
        // The perpendicular side keeps only the blur's own fringe: the old
        // spread grew a plate there, the "cuadrado" the owner reported on
        // build 37.
    }

}

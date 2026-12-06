import AppKit
import XCTest

@testable import StareCore

/// The editor's background tool, stored (T4/S1, S6): the whole
/// `CaptureBackdropStyle` travels through `CapturePreference` — the default
/// Settings edits and the editor seeds from — one field per dial, appended at
/// the end of the document like every other generational field, so a blob
/// written before this feature decodes to exactly the backdrop it was saved
/// with.
final class CaptureBackdropStylePreferenceTests: XCTestCase {
    private var sampleImage: CGImage { solidImage(width: 40, height: 10) }

    private var folderURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folderURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stare-backdrop-style-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let folderURL {
            try? FileManager.default.removeItem(at: folderURL)
        }
        folderURL = nil
        try super.tearDownWithError()
    }

    private func solidImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func folderPreference() -> CapturePreference {
        CapturePreference(format: .png, destination: .folder(path: folderURL.path))
    }

    private func alpha(_ image: CGImage, x: Int, y: Int) -> Int {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Int(bytes[(y * image.width + x) * 4 + 3])
    }

    // MARK: The whole style travels as one value

    func testThePreferenceCarriesEveryDialAndRoundTrips() throws {
        var preference = folderPreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 4)
        preference.backdropPadding = 60
        preference.backdropInset = 8
        preference.backdropAutoBalance = true
        preference.backdropCornerRadius = 20
        preference.backdropShadow = true
        preference.backdropShadowStrength = 0.5
        preference.backdropShadowAngle = 210
        preference.backdropShadowDistance = 14
        preference.backdropShadowDiffusion = 8

        let data = try JSONEncoder().encode(preference)
        let decoded = try JSONDecoder().decode(CapturePreference.self, from: data)

        XCTAssertEqual(
            decoded.backdropStyle, preference.backdropStyle,
            "the style Settings stores and the editor seeds from survives the round trip whole"
        )
        XCTAssertEqual(decoded.backdropStyle.background.kind, .gradient, "the background itself")
        XCTAssertEqual(decoded.backdropStyle.background.index, 4, "and which sample")
        XCTAssertEqual(decoded.backdropStyle.inset, 8)
        XCTAssertTrue(decoded.backdropStyle.autoBalance)
        XCTAssertEqual(decoded.backdropStyle.shadowStrength, 0.5)
        XCTAssertEqual(decoded.backdropStyle.shadowAngle, 210, "the shadow's direction (B4/R1)")
        XCTAssertEqual(decoded.backdropStyle.shadowDistance, 14, "the shadow's distance (B4/R1)")
        XCTAssertEqual(decoded.backdropStyle.shadowDiffusion, 8, "the shadow's diffusion (B4/R1)")
    }

    /// The style the preference hands the renderer is the one the stored
    /// fields describe — built in one place, so Settings and the editor cannot
    /// drift.
    func testTheStyleIsBuiltFromTheStoredFields() {
        var preference = folderPreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .plainColour, index: 3)
        preference.backdropPadding = 24
        preference.backdropInset = 6
        preference.backdropAutoBalance = true
        preference.backdropCornerRadius = 10
        preference.backdropShadow = false
        preference.backdropShadowStrength = 0.75
        preference.backdropShadowAngle = 210
        preference.backdropShadowDistance = 14
        preference.backdropShadowDiffusion = 8

        XCTAssertEqual(
            preference.backdropStyle,
            CaptureBackdropStyle(
                background: CaptureBackdropBackground(kind: .plainColour, index: 3),
                padding: 24,
                inset: 6,
                autoBalance: true,
                cornerRadius: 10,
                shadowStrength: 0,
                shadowAngle: 210,
                shadowDistance: 14,
                shadowDiffusion: 8
            ),
            "the off switch stays the switch: a strength with the shadow off composes no shadow "
                + "— and the geometry dials are still the style's (B4/R1)"
        )
    }

    /// A blob written before this feature has none of the new keys. It must
    /// decode to the backdrop it was saved with — no background, no inset, and
    /// the one fixed shadow — never to a lost background or a surprise one.
    func testABlobWithoutTheBackgroundKeysDecodesToTheBackdropItWasSavedWith() throws {
        var old = folderPreference()
        old.backdropPadding = 10
        old.backdropCornerRadius = 4
        old.backdropShadow = true

        let encoded = try JSONEncoder().encode(old)
        var object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: encoded) as? [String: Any],
            "the preference encodes as a JSON object"
        )
        for key in [
            "backdropBackground", "backdropInset", "backdropAutoBalance",
            "backdropShadowStrength", "backdropWallpapers", "backdropPresets",
            // B4/R1: the shadow-geometry dials append later still — an old
            // blob carries none, and the shipped look is what decodes.
            "backdropShadowAngle", "backdropShadowDistance", "backdropShadowDiffusion",
            // B5/R4: the background-blur switch appends last of this round.
            "backdropBackgroundBlur",
        ] {
            object.removeValue(forKey: key)
        }
        let oldBlob = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(CapturePreference.self, from: oldBlob)

        XCTAssertTrue(decoded.backdropStyle.background.isNone, "no background is the old backdrop")
        XCTAssertEqual(decoded.backdropStyle.padding, 10, "the dials it did have are kept")
        XCTAssertEqual(decoded.backdropStyle.cornerRadius, 4)
        XCTAssertEqual(decoded.backdropStyle.inset, 0, "and the new dials sit at their rest")
        XCTAssertFalse(decoded.backdropStyle.autoBalance)
        XCTAssertEqual(
            decoded.backdropStyle.blur, .none,
            "the blur this build appended was never an old blob's choice (background-tool S3)")
        XCTAssertEqual(
            decoded.backdropStyle.shadowStrength, 1,
            "a stored shadow reads as the full-strength shadow it was drawn with"
        )
        XCTAssertEqual(
            decoded.backdropStyle.shadowAngle, CaptureBackdrop.shippedShadowAngle,
            "an old blob's shadow keeps the shipped direction it was composed with (B4/R1)")
        XCTAssertEqual(
            decoded.backdropStyle.shadowDistance, CaptureBackdrop.shippedShadowDistance,
            "and the shipped distance")
        XCTAssertEqual(
            decoded.backdropStyle.shadowDiffusion, CaptureBackdrop.shippedShadowDiffusion,
            "and the shipped diffusion")
    }

    /// The consequence of the line above, on the pixels: an old blob with the
    /// shadow on saves exactly what the old backdrop saved. A square capture,
    /// because Auto keeps a square frame square — the one shape the uniform
    /// legacy frame and the ratio rule (backdrop-ratio S1) still agree on.
    func testAnOldBlobWithTheShadowSavesTheShadowItAlwaysDid() throws {
        let date = Date(timeIntervalSince1970: 1_763_702_733)
        var old = folderPreference()
        old.backdropPadding = 10
        old.backdropShadow = true

        let encoded = try JSONEncoder().encode(old)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for key in [
            "backdropBackground", "backdropInset", "backdropAutoBalance",
            "backdropShadowStrength", "backdropWallpapers", "backdropPresets",
            "backdropShadowAngle", "backdropShadowDistance", "backdropShadowDiffusion",
        ] {
            object.removeValue(forKey: key)
        }
        let decoded = try JSONDecoder().decode(
            CapturePreference.self,
            from: try JSONSerialization.data(withJSONObject: object)
        )

        let square = solidImage(width: 40, height: 40)
        let url = try XCTUnwrap(CaptureFile.write(square, preference: decoded, date: date))
        let written = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)))
        let today = try XCTUnwrap(
            CaptureBackdrop.composed(square, padding: 10, cornerRadius: 0, shadow: true)
        )
        XCTAssertEqual(
            written.pixelsWide, today.width,
            "the frame an old preference produces is the frame it always produced"
        )
        XCTAssertEqual(written.pixelsHigh, today.height)
    }

    // MARK: The blur (background-tool S2/S3)

    /// The blur travels as a stored default like every dial; a blob written
    /// before it, with the old switch off, reads as no blur.
    func testTheStoredBlurRoundTripsAndDecodesNoneForOldBlobs() throws {
        var preference = folderPreference()
        preference.backdropBlur = CaptureBackdropBlur(style: .smooth, amount: .medium)

        let data = try JSONEncoder().encode(preference)
        XCTAssertEqual(
            try JSONDecoder().decode(CapturePreference.self, from: data).backdropBlur,
            preference.backdropBlur, "the stored blur round-trips")
        XCTAssertEqual(
            preference.backdropStyle.blur, preference.backdropBlur,
            "the style the preference hands the renderer reads the blur from the same field")

        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "backdropBlur")
        object["backdropBackgroundBlur"] = false
        let oldBlob = try JSONSerialization.data(withJSONObject: object)
        XCTAssertEqual(
            try JSONDecoder().decode(CapturePreference.self, from: oldBlob).backdropBlur,
            .none, "a blob written before the blur, switch off, decodes no blur")
    }

    // MARK: A folder save paints the background too

    func testAFolderSavePaintsTheBackgroundAroundTheCapture() throws {
        let date = Date(timeIntervalSince1970: 1_763_702_733)
        var preference = folderPreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .plainColour, index: 2)
        preference.backdropPadding = 20

        let url = try XCTUnwrap(CaptureFile.write(sampleImage, preference: preference, date: date))
        let written = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)))
        let image = try XCTUnwrap(written.cgImage)

        // 40×10 is 4:1, past Auto's 3:1 limit (backdrop-ratio L6): the
        // short side keeps exactly the padding (10 + 2·20 = 50) and the frame
        // holds 3:1, so 150 wide — the 80 of the padding alone plus slack.
        XCTAssertEqual(written.pixelsWide, 150, "the padding grows the canvas, held at Auto's 3:1 limit")
        XCTAssertEqual(written.pixelsHigh, 50, "the short side carries exactly the padding")
        XCTAssertEqual(
            alpha(image, x: 0, y: 0), 255,
            "and the frame is the background's, so no margin is transparent"
        )
    }

    func testAFolderSaveWithAMissingWallpaperKeepsTheHonestMargin() throws {
        let date = Date(timeIntervalSince1970: 1_763_702_733)
        var preference = folderPreference()
        preference.backdropBackground = CaptureBackdropBackground(
            kind: .wallpaper,
            path: folderURL.appendingPathComponent("not-here.png").path
        )
        preference.backdropPadding = 20

        let url = try XCTUnwrap(CaptureFile.write(sampleImage, preference: preference, date: date))
        let written = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)))
        let image = try XCTUnwrap(written.cgImage)

        XCTAssertEqual(
            alpha(image, x: 0, y: 0), 0,
            "a wallpaper that cannot be read paints nothing, never a wrong picture"
        )
    }

    // MARK: Clamps, wallpapers and presets

    func testTheInsetAndTheShadowStrengthClampOnEveryPath() {
        var preference = folderPreference()
        preference.backdropInset = -3
        XCTAssertEqual(preference.backdropInset, 0, "a negative inset degrades to off")
        preference.backdropInset = 99_999
        XCTAssertEqual(preference.backdropInset, CaptureBackdrop.maxInset, "a giant one degrades to the max")
        preference.backdropShadowStrength = 7
        XCTAssertEqual(
            preference.backdropShadowStrength, 2,
            "the dial's ceiling is two (L14: the range reaches a properly dark shadow, "
                + "1 still composing exactly what it composed before)")
        preference.backdropShadowStrength = -2
        XCTAssertEqual(preference.backdropShadowStrength, 0, "and its floor is off")
    }

    func testTheWallpaperListIsKeptTrimmedAndDeduplicated() {
        var preference = folderPreference()
        preference.backdropWallpapers = [" /a.png ", "", "/a.png", "/b.png"]
        XCTAssertEqual(
            preference.backdropWallpapers, ["/a.png", "/b.png"],
            "the list is what the panel draws: no blanks, no duplicates, no stray spaces"
        )
    }

    func testPresetsKeepTheirNameAndTheirWholeStyle() throws {
        var preference = folderPreference()
        let style = CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .capture),
            padding: 48,
            inset: 4,
            autoBalance: true,
            cornerRadius: 16,
            shadowStrength: 1,
            blur: CaptureBackdropBlur(style: .smooth, amount: .strong)
        )
        preference.backdropPresets = [
            CaptureBackdropPreset(name: "Tight", style: style),
            CaptureBackdropPreset(name: "Wide", style: style),
        ]
        preference.backdropWallpapers = ["/tmp/wall.png"]

        let data = try JSONEncoder().encode(preference)
        let decoded = try JSONDecoder().decode(CapturePreference.self, from: data)

        XCTAssertEqual(decoded.backdropPresets, preference.backdropPresets, "presets survive whole")
        XCTAssertEqual(decoded.backdropWallpapers, ["/tmp/wall.png"], "and so do the wallpapers")
        XCTAssertEqual(decoded.backdropPresets.first?.style, style, "a preset is its style, not a name alone")
    }

    func testTheWallpaperLoaderReadsARealImageAndRefusesTheRest() throws {
        let image = solidImage(width: 12, height: 6)
        let url = folderURL.appendingPathComponent("wall.png")
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            .write(to: url)

        let loaded = try XCTUnwrap(
            CaptureBackdropImage.load(path: url.path),
            "a readable image loads"
        )
        XCTAssertEqual(loaded.width, 12, "at its own size")
        XCTAssertNil(
            CaptureBackdropImage.load(path: folderURL.appendingPathComponent("nope.png").path),
            "a missing file loads nothing"
        )
        let text = folderURL.appendingPathComponent("wall.txt")
        try "not an image".write(to: text, atomically: true, encoding: .utf8)
        XCTAssertNil(CaptureBackdropImage.load(path: text.path), "and neither does a file that is not one")
    }
}

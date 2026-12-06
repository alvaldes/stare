import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T4/S4: the speed of the composed ground. The measurement instrumented
/// `CaptureBackdrop.composed` and timed one full-resolution slider step on a
/// 5K capture (5120×2880) — 168–218 ms per step, against the 16 ms a frame
/// owns at 60 Hz. That decided the preview: while a slider is DRAGGED the
/// live ground composes at the canvas's pixel size, the release composes
/// once at full resolution, a single deliberate change never previews at
/// all, and Copy, Save and Save As ALWAYS compose full resolution.
/// This file pins all three, plus the always-clause: the wallpaper is read
/// once per path and reused in draw, Copy and Save.
@MainActor
final class EditorGroundSpeedTests: XCTestCase {
    private func solid(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 0.9, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func pngData(_ image: CGImage) -> Data {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    }

    private func temporaryFolder() -> URL {
        let unique = ProcessInfo.processInfo.globallyUniqueString
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("stare-editor-ground-\(unique)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A real readable wallpaper file, so the wallpaper routes go through the
    /// same disk-and-decode route production takes.
    private func wallpaperFixture(in folder: URL, named name: String, red: CGFloat) throws -> String {
        let context = CGContext(
            data: nil, width: 640, height: 480, bitsPerComponent: 8,
            bytesPerRow: 640 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: 0.4, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        let image = context.makeImage()!
        let path = folder.appendingPathComponent(name).path
        let destination = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "the wallpaper fixture must write")
        return path
    }

    /// The style the tests put on the capture: wallpaper behind, padding and
    /// shadow on — the composition the editor draws and delivers.
    private func wallpaperStyle(path: String, padding: Int = 24) -> CaptureBackdropStyle {
        CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .wallpaper, path: path),
            padding: padding, inset: 0, cornerRadius: 0, shadowStrength: 1,
            shadowAngle: CaptureBackdrop.shippedShadowAngle,
            shadowDistance: CaptureBackdrop.shippedShadowDistance,
            shadowDiffusion: CaptureBackdrop.shippedShadowDiffusion
        )
    }

    private func backedCanvas(folder: URL, wallpaperPath: String) -> (CaptureEditorContent, CaptureEditorCanvas) {
        var preference = CapturePreference(format: .png, destination: .folder(path: folder.path))
        // The literal dims below were measured at the shipped shadow geometry.
        preference.backdropShadowAngle = CaptureBackdrop.shippedShadowAngle
        preference.backdropShadowDistance = CaptureBackdrop.shippedShadowDistance
        preference.backdropShadowDiffusion = CaptureBackdrop.shippedShadowDiffusion
        let content = CaptureEditorContent(image: solid(200, 120), capture: preference, redactionStyle: .blur)
        content.canvas.state?.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: wallpaperPath)
        content.canvas.state?.backdropPadding = 24
        content.canvas.state?.backdropShadow = true
        content.canvas.state?.backdropShadowStrength = 1
        return (content, content.canvas)
    }

    // MARK: Copy, Save and Save As always compose full resolution

    /// The risky one (feature item 6): a preview ground that leaked into the
    /// delivered pixels would be a quality regression nobody sees. The
    /// reference is a fresh full-resolution composition — the same parts the
    /// editor assembles — so a delivered surface the size of the preview
    /// (284×204 scaled, here 71×51) or one pixel different fails.
    func testCopySaveAndSaveAsComposeFullResolutionEvenWhileTheGroundPreviews() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let wallpaperPath = try wallpaperFixture(in: folder, named: "first.png", red: 0.3)
        let content = backedCanvas(folder: folder, wallpaperPath: wallpaperPath).0
        // A live slider drag composes the LIVE ground small — the same seams
        // production runs: the drag flag the panel's Sliders write through
        // `onEditingChanged:`, and this seam in place of the window's own
        // backing measurement. Without the flag the cache below would hold
        // a full composition and this test would verify nothing.
        content.canvas.groundPreviewScaleMeasurement = { 0.25 }
        content.canvas.state?.isTuningBackdrop = true
        let warmed = try XCTUnwrap(content.canvas.composedGround)
        XCTAssertEqual(warmed.scale, 0.25, "the cache under this test holds a real preview at the drag's scale")
        XCTAssertTrue(CGFloat(warmed.surface.width) < warmed.layout.canvas.width, "and a preview is genuinely smaller than the full composition")

        let style = wallpaperStyle(path: wallpaperPath)
        let expected = try XCTUnwrap(
            CaptureBackdrop.composed(
                solid(200, 120), style: style,
                wallpaper: CaptureBackdropImage.load(path: wallpaperPath)))
        // The full-resolution dims in literal pixels: the capture plus the
        // padding (2 × 24) plus the shadow reserve (blur 12 + offset 6, so
        // 18 a side) on the short side, and the width that keeps the
        // capture's own 5:3 shape under Auto (backdrop-ratio S1):
        // 204 · 200 / 120 = 340 — the surface Copy and Save must hand out.
        XCTAssertEqual(expected.height, 120 + 2 * (24 + 18))
        XCTAssertEqual(expected.width, 340)

        XCTAssertEqual(
            pngData(try XCTUnwrap(content.canvas.composedImage())), pngData(expected),
            "Copy must be the full-resolution composition, byte for byte — never the preview the drag composes")
        XCTAssertEqual(
            pngData(try XCTUnwrap(content.canvas.composedImageForSave(format: .png))), pngData(expected),
            "Save must be the full-resolution composition, byte for byte")
        let flattened = try XCTUnwrap(CaptureBackdrop.flattened(expected))
        XCTAssertEqual(
            pngData(try XCTUnwrap(content.canvas.composedImageForSave(format: .jpeg))), pngData(flattened),
            "Save As to a format without alpha flattens the full-resolution composition")
    }

    // MARK: A single deliberate change composes full resolution

    /// S4 reads "mientras un slider se arrastra" — the preview runs while a
    /// slider is DRAGGED, and nothing else. A preset apply (the Presets…
    /// menu runs `EditorState.applyBackdropPreset`) and a wallpaper swatch
    /// pick are single deliberate changes: the preview flag the sliders
    /// drive is false through both, so each composes final at full
    /// resolution straight away instead of previewing and then settling.
    func testASingleDeliberateChangeComposesFullResolutionWithoutPreviewing() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try wallpaperFixture(in: folder, named: "first.png", red: 0.3)
        let second = try wallpaperFixture(in: folder, named: "second.png", red: 0.8)
        let content = backedCanvas(folder: folder, wallpaperPath: first).0
        content.canvas.groundPreviewScaleMeasurement = { 0.25 }

        // The preset apply: a set of knob writes with no slider touching them.
        content.canvas.state?.applyBackdropPreset(
            CaptureBackdropPreset(name: "Test", style: wallpaperStyle(path: first, padding: 56)))
        // And the wallpaper pick: one deliberate background change.
        content.canvas.state?.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: second)

        let full = CaptureBackdrop.layout(
            for: CGSize(width: 200, height: 120),
            style: wallpaperStyle(path: second, padding: 56))
        let ground = try XCTUnwrap(content.canvas.composedGround)
        XCTAssertEqual(
            ground.scale, 1,
            "a single deliberate change is not a drag: no preview, full resolution straight away")
        XCTAssertEqual(ground.surface.width, Int(full.canvas.width), "deliberate changes are never composed small")
        XCTAssertEqual(ground.surface.height, Int(full.canvas.height))
    }

    // MARK: The preview is the same look, fewer pixels (the halo's own look)

    private func reduced(_ image: CGImage, to scale: CGFloat) -> CGImage {
        let width = max(1, Int((CGFloat(image.width) * scale).rounded(.up)))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded(.up)))
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// Rasters the image into a plain sRGB buffer and returns per-pixel
    /// luma, memory row 0 being the raster's own first row (one consistent
    /// orientation for every raster this test reads, so a comparison made
    /// on rows is made on the same rows).
    private func lumaRaster(_ image: CGImage) -> (pixels: [Float], width: Int, height: Int) {
        let width = image.width
        let height = image.height
        let rowBytes = width * 4
        var buffer = [UInt8](repeating: 0, count: rowBytes * height)
        buffer.withUnsafeMutableBytes { raw in
            let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: rowBytes, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var luma = [Float](repeating: 0, count: width * height)
        for index in 0..<(width * height) {
            let r = Float(buffer[index * 4]) / 255.0
            let g = Float(buffer[index * 4 + 1]) / 255.0
            let b = Float(buffer[index * 4 + 2]) / 255.0
            luma[index] = 0.299 * r + 0.587 * g + 0.114 * b
        }
        return (luma, width, height)
    }

    /// Darkness measured against the raster's own brightest outside pixel: a
    /// solid, opaque background says the unshadowed canvas has ONE luma
    /// everywhere outside the capture's own rect, so whatever sits below that
    /// peak is the halo's darkening, self-calibrated per raster — no second
    /// composition needed (a shadow-off control would resize the canvas
    /// itself and with it the reserve the shadow owns). Mass is the sum of
    /// the darkening outside the capture; the centroid is where it sits.
    /// `captureRect` speaks the composition's bottom-left coordinates; the
    /// exclusion flips it into the memory rows the buffers count.
    private func haloMetrics(
        _ raster: CGImage, captureRect: CGRect
    ) -> (mass: Float, centroid: CGPoint) {
        let dark = lumaRaster(raster)
        let width = dark.width
        let height = dark.height
        let rowStart = max(0, height - Int(captureRect.maxY))
        let rowEnd = min(height, height - Int(captureRect.minY))
        let columnStart = max(0, Int(captureRect.minX))
        let columnEnd = min(width, Int(captureRect.maxX))
        var peak: Float = 0
        for row in 0..<height {
            for column in 0..<width {
                if row >= rowStart, row < rowEnd, column >= columnStart, column < columnEnd { continue }
                peak = max(peak, dark.pixels[row * width + column])
            }
        }
        var mass: Float = 0
        var wx: Float = 0
        var wy: Float = 0
        for row in 0..<height {
            for column in 0..<width {
                if row >= rowStart, row < rowEnd, column >= columnStart, column < columnEnd { continue }
                let weight = max(0, peak - dark.pixels[row * width + column])
                mass += weight
                wx += weight * Float(column)
                wy += weight * Float(row)
            }
        }
        guard mass > 0 else { return (0, .zero) }
        return (mass, CGPoint(x: CGFloat(wx / mass), y: CGFloat(wy / mass)))
    }

    /// S4 says the preview is the SAME look at fewer pixels, and the shadow
    /// halo is where that was untrue (the verifier's measurement at 0.5: the
    /// scratch layer drew the FULL-canvas halo path into PREVIEW pixels —
    /// mass 22 447 against 32 036 for an honestly reduced full composition,
    /// its centroid displaced). The preview's halo must match a high-quality
    /// reduction of the full composition's halo: its mass and centroid under
    /// an opaque, solid background — the scratch branch's territory.
    func testThePreviewShadowHaloIsTheLookTheFullCompositionReduces() throws {
        let capture = solid(200, 120)
        let style = CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .wallpaper, index: 0, path: "unused"),
            padding: 24, inset: 0, cornerRadius: 0, shadowStrength: 1)
        // The background is a solid opaque colour, so the wallpaper's own
        // resample is error-free and every darkening outside the capture is
        // the halo's.
        let fill = CaptureBackdropLibrary.fills(for: .wallpaper).first
        XCTAssertNil(fill, "the wallpaper fills come from disk — composed is the one painter this test drives")
        let layout = CaptureBackdrop.layout(for: CGSize(width: 200, height: 120), style: style)

        let full = try XCTUnwrap(
            CaptureBackdrop.composed(capture, style: style, wallpaper: solid(640, 480)))
        let honest = reduced(full, to: 0.5)
        let preview = try XCTUnwrap(
            CaptureBackdrop.composed(capture, style: style, wallpaper: solid(640, 480), scale: 0.5))
        // The honest raster and the preview have the same dims at 0.5.
        XCTAssertEqual(preview.width, honest.width)
        XCTAssertEqual(preview.height, honest.height)

        // The capture's rect in each reduced basis: the halo lives outside
        // it, where the solid background alone could darken.
        let scale = CGFloat(preview.width) / layout.canvas.width
        let captureRect = CGRect(
            x: CGFloat(layout.imageRect.minX) * scale, y: CGFloat(layout.imageRect.minY) * scale,
            width: CGFloat(layout.imageRect.width) * scale, height: CGFloat(layout.imageRect.height) * scale)

        let honestHalo = haloMetrics(honest, captureRect: captureRect)
        let previewHalo = haloMetrics(preview, captureRect: captureRect)
        XCTAssertGreaterThan(honestHalo.mass, 0, "the honest composition has a halo outside the capture")
        // Same look: the same mass within a resample's rounding, and the
        // centroid where the reduction puts it.
        XCTAssertLessThan(
            abs(previewHalo.mass - honestHalo.mass) / honestHalo.mass, 0.10,
            "the preview's halo mass must be the reduction's mass, not the scratch layer's overflow")
        XCTAssertLessThan(
            hypot(
                previewHalo.centroid.x - honestHalo.centroid.x,
                previewHalo.centroid.y - honestHalo.centroid.y), 3.0,
            "the preview's halo must sit where the reduction's sits")
    }

    // MARK: The drag flag cannot outlive the panel

    /// Finding-3 defence: the flag's ONE writer is the slider gesture, and
    /// if SwiftUI never delivers `onEditingChanged(false)` — say the panel's
    /// popover is torn down mid-drag — the preview would persist until the
    /// next drag. The field the panel lives on is known to the content on
    /// EVERY close route, so the content drops the flag with the panel: no
    /// stuck preview outlives the panel its sliders belong to.
    func testAClosedPanelCannotCarryAStuckPreviewFlag() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let wallpaperPath = try wallpaperFixture(in: folder, named: "first.png", red: 0.3)
        let content = backedCanvas(folder: folder, wallpaperPath: wallpaperPath).0
        content.canvas.groundPreviewScaleMeasurement = { 0.25 }
        content.canvas.state?.isTuningBackdrop = true
        content.canvas.state?.backdropPadding = 40
        XCTAssertEqual(
            try XCTUnwrap(content.canvas.composedGround).scale, 0.25, "the drag is live and previewing")

        // The panel goes away — the ONE field down (a G press, a dismissal
        // request, a programmatic close land through the same sink).
        content.state.showsBackgroundPanel = false

        XCTAssertFalse(
            content.state.isTuningBackdrop,
            "the panel's close cannot leave the drag flag up behind it")
        XCTAssertEqual(
            try XCTUnwrap(content.canvas.composedGround).scale, 1,
            "with the flag down the ground composes full resolution again")
    }

    // MARK: The live ground previews while the dials are tuned

    func testADragPreviewsAtTheCanvasPixelSizeWhileItRuns() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let wallpaperPath = try wallpaperFixture(in: folder, named: "first.png", red: 0.3)
        let content = backedCanvas(folder: folder, wallpaperPath: wallpaperPath).0
        content.canvas.groundPreviewScaleMeasurement = { 0.25 }

        // The drag begins: the panel's Slider writes the state's flag through
        // `onEditingChanged:` — the SAME seam every dial drags through. Then
        // one step of it (`backdropPadding = 40`, a slider step's number).
        content.canvas.state?.isTuningBackdrop = true
        content.canvas.state?.backdropPadding = 40

        let ground = try XCTUnwrap(content.canvas.composedGround)
        XCTAssertEqual(ground.scale, 0.25, "a slider drag composes the live ground at the tuned scale")
        let full = CaptureBackdrop.layout(
            for: CGSize(width: 200, height: 120),
            style: wallpaperStyle(path: wallpaperPath, padding: 40))
        XCTAssertEqual(
            ground.surface.width, Int((full.canvas.width * 0.25).rounded(.up)),
            "the preview ground is the full composition at the tuned scale — fewer pixels, same geometry")
        XCTAssertEqual(
            ground.surface.height, Int((full.canvas.height * 0.25).rounded(.up)))
        XCTAssertEqual(
            ground.layout, CaptureBackdrop.layout(for: CGSize(width: 200, height: 120), style: wallpaperStyle(path: wallpaperPath, padding: 40)),
            "the anchor layout stays the full-resolution one: the preview is drawn into the same frame")

        // The guarantee behind the untouched byte-equality test, under the
        // drag THIS seam really puts on: Copy still hands out fresh
        // full-resolution pixels, never the preview the drag composes.
        let expected = try XCTUnwrap(
            CaptureBackdrop.composed(
                solid(200, 120), style: wallpaperStyle(path: wallpaperPath, padding: 40),
                wallpaper: CaptureBackdropImage.load(path: wallpaperPath)))
        XCTAssertEqual(
            pngData(try XCTUnwrap(content.canvas.composedImage())), pngData(expected),
            "Copy composes full resolution even while a drag previews")
    }

    /// Release: the slider's `onEditingChanged:` writes the flag false, and
    /// the settle composes ONCE at full resolution — what the settle's
    /// `needsDisplay` asks draw for. The flags makes the settle
    /// deterministic, so the test reads the ground straight after the
    /// release — no timer to pump.
    func testADragSettlesToFullResolutionWhenTheEditingEnds() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let wallpaperPath = try wallpaperFixture(in: folder, named: "first.png", red: 0.3)
        let content = backedCanvas(folder: folder, wallpaperPath: wallpaperPath).0
        content.canvas.groundPreviewScaleMeasurement = { 0.25 }
        content.canvas.state?.isTuningBackdrop = true
        content.canvas.state?.backdropPadding = 40
        XCTAssertEqual(
            try XCTUnwrap(content.canvas.composedGround).scale, 0.25,
            "the drag as it runs composes the preview")

        content.canvas.state?.isTuningBackdrop = false

        let ground = try XCTUnwrap(content.canvas.composedGround)
        XCTAssertEqual(ground.scale, 1, "on release the live ground composes full resolution")
        let full = CaptureBackdrop.layout(
            for: CGSize(width: 200, height: 120),
            style: wallpaperStyle(path: wallpaperPath, padding: 40))
        XCTAssertEqual(ground.surface.width, Int(full.canvas.width))
        XCTAssertEqual(ground.surface.height, Int(full.canvas.height))
    }

    /// The pure scale rule: one compose pixel per device pixel the drawn
    /// ground covers (`backing / capturePixelsPerPoint`), never over one.
    func testThePreviewScaleIsOneDevicePixelPerComposePixel() {
        XCTAssertEqual(
            CaptureEditorCanvas.previewScale(backing: 2, capturePixelsPerPoint: 4),
            min(1, 2 / 4), "a 5K capture fitted small composes under its full size")
        XCTAssertEqual(
            CaptureEditorCanvas.previewScale(backing: 2, capturePixelsPerPoint: 0.5),
            1, "zoomed in, the preview never upsamples past full resolution")
        XCTAssertEqual(
            CaptureEditorCanvas.previewScale(backing: 0, capturePixelsPerPoint: 4),
            1, "no backing scale named, no preview: full resolution")
        XCTAssertEqual(
            CaptureEditorCanvas.previewScale(backing: 2, capturePixelsPerPoint: 0),
            1, "a dead fit answers full resolution")
    }

    // MARK: The wallpaper is read once per path

    func testTheWallpaperIsReadOncePerPathAcrossDrawCopyAndSave() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try wallpaperFixture(in: folder, named: "first.png", red: 0.3)
        let second = try wallpaperFixture(in: folder, named: "second.png", red: 0.8)
        let content = backedCanvas(folder: folder, wallpaperPath: first).0

        final class Counter {
            var paths: [String] = []
        }
        let counter = Counter()
        content.canvas.wallpaperLoader = { path in
            counter.paths.append(path)
            return CaptureBackdropImage.load(path: path)
        }

        // Copy, then Save, then the LIVE route through a cache-missing dial
        // change (what a slider step does): three consumers, one read.
        _ = content.canvas.composedImage()
        _ = content.canvas.composedImageForSave(format: .png)
        content.canvas.state?.backdropPadding = 40
        _ = content.canvas.composedGround
        XCTAssertEqual(counter.paths, [first], "the wallpaper was read exactly once, wherever the pixels came from")

        // A second wallpaper is its own path — and returning to the first
        // rides the bank that already holds it.
        content.canvas.state?.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: second)
        content.canvas.state?.backdropPadding = 44
        _ = content.canvas.composedGround
        XCTAssertEqual(counter.paths, [first, second], "a new path is one new read")
        content.canvas.state?.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: first)
        content.canvas.state?.backdropPadding = 48
        _ = content.canvas.composedGround
        XCTAssertEqual(counter.paths.count, 2, "a path the bank already holds is never read twice")
    }
}

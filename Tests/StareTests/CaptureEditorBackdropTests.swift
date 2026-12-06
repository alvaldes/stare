import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T2/S2: the capture's background belongs in the editor. The control edits a
/// PER-CAPTURE backing value seeded from the stored default, composed at the
/// one point `composedImage()` is — so copy, save and the history delivery
/// all take the same pixels — and Settings keeps only the default: nothing
/// the control does persists into any stored preference.
@MainActor
final class CaptureEditorBackdropTests: XCTestCase {
    /// In-memory store double, the same pattern the other preference tests
    /// keep privately.
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var storage: [String: Any] = [:]

        func object(forKey key: String) -> Any? { storage[key] }

        func set(_ value: Any?, forKey key: String) {
            storage[key] = value
        }
    }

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

    /// A folder in the system temp directory, gone after the test.
    private func temporaryFolder() -> URL {
        let unique = ProcessInfo.processInfo.globallyUniqueString
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("stare-editor-backdrop-\(unique)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func backedPreference(destination folder: URL, format: CaptureFormat = .png) -> CapturePreference {
        // The extension parameters are skipped only through assignment: the
        // backdrop fields sit after the naming fields in the initializer.
        var preference = CapturePreference(format: format, destination: .folder(path: folder.path))
        preference.backdropPadding = 12
        preference.backdropCornerRadius = 8
        preference.backdropShadow = true
        // The literal dims these tests check were measured at the shipped
        // shadow geometry (blur 12, offset 6).
        preference.backdropShadowAngle = CaptureBackdrop.shippedShadowAngle
        preference.backdropShadowDistance = CaptureBackdrop.shippedShadowDistance
        preference.backdropShadowDiffusion = CaptureBackdrop.shippedShadowDiffusion
        return preference
    }

    // MARK: - Per capture, seeded from the stored default, never persisted

    func testThePerCaptureValuesSeedFromTheStoredDefault() {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture.backdropPadding = 12
        model.capture.backdropCornerRadius = 8
        model.capture.backdropShadow = true

        let content = CaptureEditorContent(image: solid(100, 80), capture: model.capture, redactionStyle: .blur)

        XCTAssertEqual(content.canvas.state?.backdropPadding, 12, "the controls start on the stored default")
        XCTAssertEqual(content.canvas.state?.backdropCornerRadius, 8)
        XCTAssertEqual(content.canvas.state?.backdropShadow, true)
    }

    /// Dates: https://cleanshot.com/video/screenshots/bgtool.mp4 — S2 puts the
    /// tool in the editor and leaves the stored default in Settings.
    func testAPerCaptureChangeNeverPersistsIntoTheStoredPreference() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        model.capture.backdropPadding = 12
        model.capture.backdropCornerRadius = 8
        model.capture.backdropShadow = true

        let content = CaptureEditorContent(image: solid(100, 80), capture: model.capture, redactionStyle: .blur)
        // The user edits this capture's background through the control.
        content.canvas.state?.backdropPadding = 40
        content.canvas.state?.backdropCornerRadius = 24
        content.canvas.state?.backdropShadow = false
        // And the editor composes and delivers — the write-through a leak
        // would ride on happens here, if there were one.
        var delivered: [CGImage] = []
        content.onDeliver = { delivered.append($0) }
        content.deliverComposed()
        XCTAssertEqual(delivered.count, 1)

        let reloaded = PreferencesModel(store: store)
        XCTAssertEqual(reloaded.capture.backdropPadding, 12, "the stored default survives the per-capture edit")
        XCTAssertEqual(reloaded.capture.backdropCornerRadius, 8)
        XCTAssertEqual(reloaded.capture.backdropShadow, true)
    }

    // MARK: - One composition point: copy == save == CaptureFile.write

    /// With the per-capture background set, the pixels the copy path hands
    /// the pasteboard equal the pixels the save path encodes, and both equal
    /// `CaptureFile.write`'s own composition for the same preference. This is
    /// also where today's inconsistency used to be: an editor save silently
    /// ignored the stored backdrop.
    func testCopySaveAndFileWriteShareTheSameBackedPixels() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let preference = backedPreference(destination: folder)
        let content = CaptureEditorContent(image: solid(100, 80), capture: preference, redactionStyle: .blur)

        let copyPixels = try XCTUnwrap(content.canvas.composedImage())
        let savePixels = try XCTUnwrap(content.canvas.composedImageForSave(format: preference.format))
        XCTAssertEqual(pngData(savePixels), pngData(copyPixels), "copy and save must take the same pixels")

        var delivered: [CGImage] = []
        content.onDeliver = { delivered.append($0) }
        content.deliverComposed()
        let deliveredPixels = try XCTUnwrap(delivered.first)
        XCTAssertEqual(pngData(deliveredPixels), pngData(copyPixels), "the history delivery takes the same pixels")

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let written = try XCTUnwrap(
            CaptureFile.write(solid(100, 80), preference: preference, date: date),
            "the file write must succeed in the temp folder")
        let fileImage = try XCTUnwrap(
            NSImage(data: try Data(contentsOf: written))?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(pngData(fileImage), pngData(copyPixels), "the file's own composition matches the editor's")
        // The backdrop must really be on: bigger than the capture by the
        // padding on both axes — the shadow draws inside the padding and
        // reserves nothing (build 37). The frame keeps the 100×80 capture's
        // 5:4 shape (backdrop-ratio S1), so the width follows it.
        XCTAssertEqual(fileImage.height, 80 + 2 * 12)
        XCTAssertEqual(fileImage.width, (80 + 2 * 12) * 5 / 4)
    }

    /// A JPEG cannot carry the backdrop's transparent margin:
    /// `CaptureFile.write` flattens its own composition onto the backdrop's
    /// opaque base before encoding, and the editor's save path must do
    /// exactly the same, byte for byte. The copy path (PNG/TIFF pasteboard
    /// data) keeps the alpha margin.
    func testTheJPEGSaveFlattensExactlyAsCaptureFileWriteDoes() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let preference = backedPreference(destination: folder, format: .jpeg)
        let content = CaptureEditorContent(image: solid(100, 80), capture: preference, redactionStyle: .blur)

        let savePixels = try XCTUnwrap(content.canvas.composedImageForSave(format: .jpeg))
        let copyPixels = try XCTUnwrap(content.canvas.composedImage())
        XCTAssertNotEqual(pngData(savePixels), pngData(copyPixels), "the flatten is real: the margin loses alpha")

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let written = try XCTUnwrap(CaptureFile.write(solid(100, 80), preference: preference, date: date))
        // The save path's encodABLE bytes and the write's bytes: the same
        // encoder fed the same pixels, so they must match exactly.
        let editorSaveData = CaptureFile.data(for: savePixels, format: .jpeg)
        XCTAssertEqual(editorSaveData, try Data(contentsOf: written), "the editor's save path flattens like the write does")
    }

    /// With every per-capture parameter at the stored default (all off), the
    /// composed canvas comes back exactly as today's — the backdrop composes
    /// nothing, so the untouched editor save stays byte for byte.
    func testAnInactiveBackdropKeepsTodaysPixels() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let content = CaptureEditorContent(image: solid(100, 80), capture: model.capture, redactionStyle: .blur)

        let state = try XCTUnwrap(content.canvas.state)
        XCTAssertFalse(state.backdropIsActive)
        let original = solid(100, 80)
        let composed = try XCTUnwrap(content.canvas.composedImage())
        XCTAssertEqual(composed.width, original.width)
        XCTAssertEqual(composed.height, original.height)
    }

    /// A silly value typed into the control clamps like the stored one
    /// always did — a nonsense preference can neither blank the capture nor
    /// grow the canvas enormous.
    func testTheControlClampsLikeTheStoredPreferenceDoes() {
        let content = CaptureEditorContent(image: solid(100, 80), capture: .standard, redactionStyle: .blur)
        guard let state = content.canvas.state else { return XCTFail("canvas has its state") }

        state.backdropPadding = -5
        XCTAssertEqual(state.backdropPadding, 0, "below zero degrades to off")
        state.backdropPadding = 1_000_000
        XCTAssertEqual(state.backdropPadding, CaptureBackdrop.maxPadding, "a giant value degrades to the maximum")
        state.backdropCornerRadius = -3
        XCTAssertEqual(state.backdropCornerRadius, 0)
        state.backdropCornerRadius = 9_999
        XCTAssertEqual(state.backdropCornerRadius, CaptureBackdrop.maxCornerRadius)
        state.backdropShadowAngle = -7
        XCTAssertEqual(state.backdropShadowAngle, 0, "the angle clamps like the rest")
        state.backdropShadowAngle = 400
        XCTAssertEqual(state.backdropShadowAngle, 360)
        state.backdropShadowDistance = -2
        XCTAssertEqual(state.backdropShadowDistance, 0)
        state.backdropShadowDistance = 900
        XCTAssertEqual(state.backdropShadowDistance, CaptureBackdrop.maxShadowDistance)
        state.backdropShadowDiffusion = -1
        XCTAssertEqual(state.backdropShadowDiffusion, 0)
        state.backdropShadowDiffusion = 900
        XCTAssertEqual(state.backdropShadowDiffusion, CaptureBackdrop.maxShadowDiffusion)
    }

    /// B4/R1: the three geometry dials seed from the stored default like the
    /// strength dial already does.
    func testTheShadowGeometrySeedsFromTheStoredDefault() {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture.backdropShadowAngle = 225
        model.capture.backdropShadowDistance = 16
        model.capture.backdropShadowDiffusion = 9

        let content = CaptureEditorContent(image: solid(100, 80), capture: model.capture, redactionStyle: .blur)

        XCTAssertEqual(content.canvas.state?.backdropShadowAngle, 225, "the direction seeds")
        XCTAssertEqual(content.canvas.state?.backdropShadowDistance, 16, "so does the distance")
        XCTAssertEqual(content.canvas.state?.backdropShadowDiffusion, 9, "and the diffusion")
    }

    // MARK: - The background applies live (T5/S5)

    /// Renders the canvas the way the editor shows it, so the test reads the
    /// visible picture instead of only the composed output.
    private func renderedCanvas(_ canvas: CaptureEditorCanvas) throws -> CGImage? {
        guard canvas.bounds.width > 0, canvas.bounds.height > 0 else { return nil }
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(canvas.bounds.width), pixelsHigh: Int(canvas.bounds.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        return rep.cgImage
    }

    /// A rendered canvas in a directly readable RGBA buffer, top-down: x
    /// left-to-right, y top-to-bottom, one pixel per point.
    private func pixelScan(_ image: CGImage) -> (buffer: [UInt8], width: Int, height: Int)? {
        var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(
            data: &buffer, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (buffer, image.width, image.height)
    }

    /// S5: changing each of the three background values must change what the
    /// editor SHOWS — the dead control's defect (L4) was that the canvas
    /// never composed or invalidated the backdrop — and the composed pixels
    /// the copy, save and history paths take must still move with the knobs
    /// and stay one set of pixels.
    func testChangingEachBackgroundValueChangesWhatTheEditorShows() throws {
        let content = CaptureEditorContent(image: solid(120, 90), capture: .standard, redactionStyle: .blur)
        // A real, visible window: the dirty-flag assertion below reads the
        // same invalidation the live editor relies on, and an unhosted view
        // does not track it at all.
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 480, height: 400)),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.contentView = content
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        content.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil) }
        let canvas = content.canvas
        let state = try XCTUnwrap(canvas.state)
        let before = pngData(try XCTUnwrap(renderedCanvas(canvas), "the canvas renders"))
        let beforeComposed = pngData(try XCTUnwrap(canvas.composedImage()))

        // Padding: the capture sits inside a margin.
        state.backdropPadding = 24
        XCTAssertTrue(canvas.needsDisplay, "a knob change must invalidate the canvas")
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(renderedCanvas(canvas))), before,
            "padding must change what the editor shows")
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(canvas.composedImage())), beforeComposed,
            "padding must change the composed pixels")

        // Corner radius: the capture's corners round.
        state.backdropPadding = 0
        state.backdropCornerRadius = 16
        XCTAssertTrue(canvas.needsDisplay)
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(renderedCanvas(canvas))), before,
            "the corner radius must change what the editor shows")
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(canvas.composedImage())), beforeComposed,
            "the corner radius must change the composed pixels")

        // Shadow: it shows in the padding around the capture (it draws
        // inside the frame, so it needs the padding's room).
        state.backdropCornerRadius = 0
        state.backdropPadding = 24
        let paddedShown = pngData(try XCTUnwrap(renderedCanvas(canvas)))
        let paddedComposed = pngData(try XCTUnwrap(canvas.composedImage()))
        state.backdropShadow = true
        XCTAssertTrue(canvas.needsDisplay)
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(renderedCanvas(canvas))), paddedShown,
            "the shadow must change what the editor shows")
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(canvas.composedImage())), paddedComposed,
            "the shadow must change the composed pixels")

        // Ratio and alignment (backdrop-ratio S8): the canvas redraws only
        // for the fields its observer grid names, so each new knob must be
        // there. The flag is cleared first so a stale invalidation from the
        // shadow above cannot pass for this one.
        canvas.needsDisplay = false
        state.backdropRatio = .square
        XCTAssertTrue(canvas.needsDisplay, "a ratio pick must invalidate the canvas")
        canvas.needsDisplay = false
        state.backdropAlignment = .topLeading
        XCTAssertTrue(canvas.needsDisplay, "an alignment pick must invalidate the canvas")
        // And each pick is an edit: the unsaved-changes question hears of
        // it, so closing the editor never discards a ratio silently.
        var published = 0
        canvas.onDocumentChange = { published += 1 }
        state.backdropRatio = .sixteenNine
        canvas.flushPendingDocumentChange()
        XCTAssertEqual(published, 1, "a ratio pick is a document change")
        state.backdropAlignment = .bottom
        canvas.flushPendingDocumentChange()
        XCTAssertEqual(published, 2, "an alignment pick is a document change")
    }

    // MARK: - R21: the inset is the frame's thickness on all four sides

    /// The liveness must not fork the pixels: with the knobs live in the
    /// view, the copy, the save and the history delivery still take the same
    /// composed pixels (L3's property).
    func testTheLiveBackgroundStillLeavesCopySaveAndHistoryOnOneSetOfPixels() throws {
        let content = CaptureEditorContent(image: solid(120, 90), capture: .standard, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        state.backdropPadding = 18
        state.backdropCornerRadius = 10
        state.backdropShadow = true

        let copyPixels = try XCTUnwrap(content.canvas.composedImage())
        let savePixels = try XCTUnwrap(content.canvas.composedImageForSave(format: .png))
        XCTAssertEqual(pngData(savePixels), pngData(copyPixels), "copy and save must take the same pixels")

        var delivered: [CGImage] = []
        content.onDeliver = { delivered.append($0) }
        content.deliverComposed()
        let deliveredPixels = try XCTUnwrap(delivered.first)
        XCTAssertEqual(pngData(deliveredPixels), pngData(copyPixels), "the history delivery takes the same pixels")
    }

    /// R21 on the canvas the editor SHOWS: the Inset dial is the frame's
    /// inner thickness, so the four bands between the display rect's edges
    /// and the picture's own edges must come out equal. The owner reports
    /// against build 4: "la tecla g funciona pero el inset solo en los
    /// bordes left y bottom" — and the composed pixels are already symmetric
    /// (the core suite pins them), so the live presentation is what is under
    /// test here. The picture found by its own colour, not by arithmetic:
    /// whatever the canvas draws, this reads what it shows.
    ///
    /// A square capture (backdrop-ratio S1): under the Auto ratio a square's
    /// frame stays square, so the inset is the whole band on every side. A
    /// non-square capture's frame keeps its own shape and the long axis
    /// carries slack on top of the inset, which is not what R21 measures.
    func testTheLiveCanvasInsetsTheCaptureOnAllFourSides() throws {
        var preference = CapturePreference(destination: .clipboard)
        preference.backdropBackground = CaptureBackdropBackground(kind: .plainColour, index: 9)
        preference.backdropPadding = 0
        preference.backdropInset = 20
        preference.backdropShadow = false
        preference.backdropShadowStrength = 0

        let image = solid(40, 40)
        let content = CaptureEditorContent(image: image, capture: preference, redactionStyle: .blur)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 480, height: 400)),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.contentView = content
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        content.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil) }

        let canvas = content.canvas
        let state = try XCTUnwrap(canvas.state)
        XCTAssertEqual(state.backdropStyle.padding, 0)
        XCTAssertEqual(state.backdropStyle.inset, 20)
        XCTAssertEqual(state.backdropStyle.shadowStrength, 0, "an inset alone composes the frame: no shadow")

        let rendered = try XCTUnwrap(renderedCanvas(canvas), "the canvas renders")
        let scan = try XCTUnwrap(pixelScan(rendered), "the render is readable")
        // The capture's own colour, top-down. A one-pixel slack takes the
        // antialiasing at the two edges; the bands themselves are far wider.
        var minX = scan.width, minY = scan.height, maxX = -1, maxY = -1
        for y in 0..<scan.height {
            for x in 0..<scan.width {
                let red = Double(scan.buffer[((y * scan.width + x) * 4)]) / 255
                let green = Double(scan.buffer[((y * scan.width + x) * 4) + 1]) / 255
                let blue = Double(scan.buffer[((y * scan.width + x) * 4) + 2]) / 255
                guard abs(red - 1) < 0.04, abs(green - 0.9) < 0.04, abs(blue - 0.7) < 0.04 else { continue }
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        XCTAssertGreaterThan(maxX, 0, "the capture shows on the canvas at all")

        // The display rect the fit names (the canvas's flipped view space is
        // top-down like the raster): the ground the fit sized is what the
        // bands are measured against.
        let layout = CaptureBackdrop.layout(for: CGSize(width: image.width, height: image.height), style: state.backdropStyle)
        var coverage = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        coverage = CGRect(
            x: coverage.minX - CGFloat(layout.leftMargin),
            y: coverage.minY - CGFloat(layout.topMargin),
            width: coverage.width + CGFloat(layout.leftMargin + layout.rightMargin),
            height: coverage.height + CGFloat(layout.topMargin + layout.bottomMargin))
        let display = EditorCropSpace.fitted(coverage: coverage, inCanvas: canvas.bounds).display
        let pixelsPerPoint = coverage.width / display.width
        let inset = CGFloat(state.backdropStyle.inset)
        let expected = inset / pixelsPerPoint

        // R26: ONE band rule per axis — the distance between the display
        // rect's edge and the picture's own edge, counted at the picture's
        // start and beyond its end on the same axis. A future edit to the
        // rule cannot fix one side and forget the other: both ends of each
        // axis come from this one expression, and the four entries below
        // read as the same rule spoken four times.
        func band(
            displayStart: CGFloat, displayEnd: CGFloat,
            pictureStart: CGFloat, pictureEnd: CGFloat
        ) -> (start: Double, end: Double) {
            (start: Double(pictureStart - displayStart), end: Double(displayEnd - pictureEnd))
        }
        let horizontal = band(
            displayStart: display.minX, displayEnd: display.maxX,
            pictureStart: CGFloat(minX), pictureEnd: CGFloat(maxX + 1))
        let vertical = band(
            displayStart: display.minY, displayEnd: display.maxY,
            pictureStart: CGFloat(minY), pictureEnd: CGFloat(maxY + 1))
        let bands: [(side: String, width: Double)] = [
            ("left", horizontal.start),
            ("top", vertical.start),
            ("right", horizontal.end),
            ("bottom", vertical.end),
        ]
        // R3-1 (from the review): the tolerance is derived from the render's
        // own quantum instead of a number measured once on this machine.
        // `expected` comes from the same fit the bands are measured against,
        // so the fit's fractional edge cancels; what remains is the scan's
        // colour threshold, which can read the picture's blended boundary
        // pixel as background — one raster pixel, never more. One pixel in
        // points is therefore the bound, and a display whose scale changes
        // moves it with the render instead of leaving a stale literal.
        let onePixel = 1 / pixelsPerPoint
        let tolerance = onePixel

        // The property R21 is actually about — and the one that survives any
        // machine: all four sides get the SAME margin. Every band comes from
        // one mapping, so their differences are real, not rounding: the
        // pre-fix defect (the inset on two sides only) was a spread of 173 pt
        // against a one-pixel tolerance.
        let widths = bands.map(\.width)
        // R3-A (from the review): a `max() ?? 0` / `min() ?? 0` pair would make
        // both assertions below pass on an empty list — spread 0, nothing
        // measured at all — so the four sides are required before anything is
        // compared.
        XCTAssertEqual(
            widths.count, 4,
            "R21: the four sides must be measured — an empty list would make every band assertion below pass without measuring anything")
        guard let widest = widths.max(), let narrowest = widths.min() else {
            return XCTFail("R21: no band was measured at all")
        }
        let spread = widest - narrowest
        XCTAssertLessThanOrEqual(
            spread, onePixel,
            "R21: the four bands must equal each other (tolerated: one raster pixel, \(onePixel) pt), but they are "
                + bands.map { "\($0.side) \($0.width) pt" }.joined(separator: ", "))

        // And their magnitude is the dial's inset: the absolute check that the
        // shared margin is the right one, not four sides agreeing on a wrong
        // value. The pre-fix defect missed by 84–89 pt on every side, some
        // twenty pixels, so it cannot hide inside one.
        let wrong = bands.filter { abs($0.width - Double(expected)) > tolerance }
        XCTAssertTrue(
            wrong.isEmpty,
            "R21: the four bands between the display rect and the picture must each be the inset "
                + "\(inset) px = \(expected) pt (tolerated: one raster pixel, \(tolerance) pt, for the scan's "
                + "blended boundary), but "
                + wrong.map { "\($0.side) measured \($0.width) pt" }.joined(separator: ", "))
    }
}

// MARK: - The background tool itself (T4/S1-S6)

extension CaptureEditorBackdropTests {
    /// The alpha at a pixel counted from the top-left, so a test can say
    /// whether a margin is the background's or still transparent.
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

    /// The stored default reaches the editor's background tool, and the
    /// editor really paints it: the margin the padding makes is the
    /// background's, both in what the editor shows and in what it delivers.
    func testTheBackgroundSeedsFromTheDefaultAndPaintsInTheEditor() throws {
        var preference = CapturePreference(destination: .clipboard)
        preference.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 2)
        preference.backdropPadding = 20

        let content = CaptureEditorContent(image: solid(100, 80), capture: preference, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        XCTAssertEqual(state.backdropBackground.kind, .gradient, "the tool starts on the stored background")
        XCTAssertEqual(state.backdropBackground.index, 2, "with the stored sample")

        let composed = try XCTUnwrap(content.canvas.composedImage())
        // The short axis grows by the padding on both sides; the frame keeps
        // the 100×80 capture's 5:4 shape (backdrop-ratio S1): 150×120.
        XCTAssertEqual(composed.width, 150, "the padding grows the editor's canvas too")
        XCTAssertEqual(composed.height, 120)
        XCTAssertEqual(
            alpha(composed, x: 0, y: 0), 255,
            "the margin is the background's: the tool paints, not just stores"
        )
    }

    /// The panel's lists seed from the stored default. The look, the dials
    /// and the wallpaper list stay per capture: the editor's state writes
    /// nothing but the preset list into the stored document (T1), and no
    /// capture edit of these values can reach the store.
    func testThePanelListsSeedFromTheDefaultAndStayPerCapture() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        model.capture.backdropWallpapers = ["/stored/wall.png"]
        model.capture.backdropPresets = [CaptureBackdropPreset(name: "Stored", style: CaptureBackdropStyle(padding: 32))]

        let content = CaptureEditorContent(image: solid(100, 80), capture: model.capture, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        XCTAssertEqual(state.backdropWallpapers, ["/stored/wall.png"], "the panel lists what Settings stored")
        XCTAssertEqual(state.backdropPresets.first?.name, "Stored", "and the stored presets with their names")

        state.backdropWallpapers = ["/tmp/wall.png"]
        state.backdropBackground = CaptureBackdropBackground(kind: .plainColour, index: 5)
        state.backdropInset = 7

        let reloaded = PreferencesModel(store: store)
        XCTAssertEqual(
            reloaded.capture.backdropWallpapers, ["/stored/wall.png"],
            "what this capture added never becomes the stored list"
        )
        XCTAssertTrue(reloaded.capture.backdropBackground.isNone, "the look is this capture's alone")
        XCTAssertEqual(reloaded.capture.backdropInset, 0, "and so is its inset")
    }

    /// The reference's Shadow dial has no checkbox: dragging it to zero turns
    /// the shadow off and moving it up turns it back on, so the panel has one
    /// control where the model keeps the stored switch and the dial.
    func testTheShadowDialTurnsItsSwitchOnAndOff() throws {
        let content = CaptureEditorContent(image: solid(100, 80), capture: .standard, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)

        state.backdropShadowStrength = 0.5
        XCTAssertTrue(state.backdropShadow, "a dial off zero is a shadow on")
        XCTAssertEqual(state.backdropStyle.shadowStrength, 0.5, "at the strength the dial names")
        state.backdropShadowStrength = 0
        XCTAssertFalse(state.backdropShadow, "and a dial at zero is the shadow off")
        XCTAssertEqual(state.backdropStyle.shadowStrength, 0, "which composes none at all")
        state.backdropShadow = true
        XCTAssertEqual(
            state.backdropStyle.shadowStrength, 0,
            "flipping the switch alone cannot invent a strength the dial left at zero"
        )
        // B4/R1: the geometry dials are not the switch either — moving one
        // alone still composes no shadow while the strength dial sits at its
        // rest, exactly one dial decides the shadow is on.
        state.backdropShadow = false
        state.backdropShadowAngle = 180
        state.backdropShadowDistance = 10
        state.backdropShadowDiffusion = 20
        XCTAssertFalse(
            state.backdropShadow,
            "moving a geometry dial alone never turns the shadow on")
        XCTAssertEqual(
            state.backdropStyle.shadowStrength, 0,
            "and nothing composes: the strength's zero is the shadow's off")
    }

    /// Auto-balance is the Inset's only companion, and the editor composes the
    /// frame the layout names — so the live surface, the copy, the save and
    /// the folder write cannot disagree about where the capture sits.
    func testTheBalancedInsetComposesTheFrameTheLayoutNames() throws {
        var preference = CapturePreference(destination: .clipboard)
        preference.backdropBackground = CaptureBackdropBackground(kind: .blurred, index: 1)
        preference.backdropPadding = 16
        preference.backdropInset = 10
        preference.backdropAutoBalance = true

        let content = CaptureEditorContent(image: solid(100, 80), capture: preference, redactionStyle: .blur)
        let composed = try XCTUnwrap(content.canvas.composedImage())
        let layout = CaptureBackdrop.layout(for: CGSize(width: 100, height: 80), style: preference.backdropStyle)

        XCTAssertEqual(composed.width, Int(layout.canvas.width))
        XCTAssertEqual(composed.height, Int(layout.canvas.height), "the editor's frame is the layout's, inset included")
        XCTAssertEqual(layout.topMargin, layout.bottomMargin, "auto-balance centres the capture")
        XCTAssertEqual(layout.topMargin, 26, "at the padding plus the inset")
    }
}

// MARK: - R23: G opens and closes the background panel

extension CaptureEditorBackdropTests {
    private static func gKey(in window: NSWindow, characters: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
    }

    /// `G` toggles the background panel through the editor's own key route
    /// (R23), the same route the armed-item keys ride: open, then close.
    func testGOnTheCanvasOpensTheBackgroundPanelAndAgainClosesIt() throws {
        let content = CaptureEditorContent(image: solid(40, 20), capture: .standard, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        XCTAssertFalse(state.showsBackgroundPanel, "the panel starts closed")

        content.canvas.keyDown(with: try Self.gKey(in: NSWindow(), characters: "g"))
        XCTAssertTrue(state.showsBackgroundPanel, "R23: G opens the background panel")

        content.canvas.keyDown(with: try Self.gKey(in: NSWindow(), characters: "g"))
        XCTAssertFalse(state.showsBackgroundPanel, "R23: G again closes it — one key, one panel")
    }

    /// One truth (R23): the toolbar pill and the key move the SAME panel
    /// state, which is the popover's own binding — the pill is the same path
    /// it always opened, never a second surface.
    func testTheToolbarPillTogglesTheSamePanelStateTheKeyDoes() throws {
        let content = CaptureEditorContent(image: solid(40, 20), capture: .standard, redactionStyle: .blur)
        let pill = try XCTUnwrap(
            content.chrome.rootView.chromeToolbar.extraActions.first { $0.help == "Background" },
            "the editor's toolbar carries the Background pill")

        pill.handler()
        XCTAssertEqual(
            try XCTUnwrap(content.canvas.state).showsBackgroundPanel, true,
            "R23: the pill opens the same panel state the G key toggles")
        content.canvas.keyDown(with: try Self.gKey(in: NSWindow(), characters: "g"))
        XCTAssertEqual(
            try XCTUnwrap(content.canvas.state).showsBackgroundPanel, false,
            "R23: and the key closes what the pill opened — one state, two ways in")
    }

    /// A field editor that owns the key keeps it (R23): with a text field
    /// holding the focus, the press reaches the field and the editor's
    /// key route must not swallow its typing.
    func testGWhileATextFieldHasFocusStillReachesTheField() throws {
        let window = CaptureEditorWindow(
            image: solid(40, 20), capture: .standard, redactionStyle: .blur,
            onDeliver: nil) { _ in }
        defer { window.orderOut(nil); window.close() }
        window.confineToPrimaryScreen()
        window.makeKeyAndOrderFront(nil)
        let content = try XCTUnwrap(window.contentView as? CaptureEditorContent, "the editor window hosts the content")
        let field = NSTextView(frame: CGRect(x: 10, y: 10, width: 120, height: 22))
        field.isEditable = true
        content.addSubview(field)
        window.makeFirstResponder(field)
        XCTAssertTrue(window.firstResponder is NSTextView, "the fixture: a text field holds the focus")

        window.sendEvent(try Self.gKey(in: window, characters: "g"))

        XCTAssertEqual(field.string, "g", "R23: the field received the typed key")
        XCTAssertFalse(
            try XCTUnwrap(content.canvas.state).showsBackgroundPanel,
            "R23: the editor's key route must not swallow typing — the panel stays closed")
    }

    /// R25: the `G`/`g` branch of `resolvesArmedKey` resolves BEFORE the
    /// router, so today's correct behaviour hangs by one condition: no tool
    /// in `Tool.captureEditorTools` claims the key. If that stops being true
    /// — a future tool named G, or a rebind landing a tool on that key — the
    /// pre-router branch would silently shadow the router's resolution and
    /// the tool would become unreachable from the keyboard. This fails the
    /// day it happens. When it does, revisit the pre-router branch in
    /// `CaptureEditorCanvas.resolvesArmedKey` (Sources/Stare/CaptureEditor.swift)
    /// and the background panel's key (R23) before adding the tool.
    func testNoCaptureEditorToolResolvesThroughTheRouterForG() {
        for character in [Character("G"), Character("g")] {
            XCTAssertEqual(
                ShortcutRouter().resolve(character, allowedTools: Tool.captureEditorTools),
                ShortcutResolution.none,
                "R25: no tool in Tool.captureEditorTools may resolve for '\(character)' — the pre-router branch in resolvesArmedKey claims this key for the background panel toggle and would shadow a tool bound to it. Revisit that branch and the panel's key (R23) before letting a tool take G."
            )
        }
    }

    /// The guard above is not vacuous (R25): with a shortcut map a tool
    /// does claim G through, the same `ShortcutRouter` path resolves the
    /// tool — so the assertion really rides the route a future G tool would
    /// travel, not a path that could never say yes.
    func testARouterThatClaimsGResolvesTheToolTheFutureConflictWouldRide() throws {
        var map = ToolShortcutMap()
        XCTAssertNoThrow(
            try map.assigning("G", to: .arrow).get(),
            "the premise: a shortcut can be freely assigned to G — the silent conflict the R25 guard exists to surface is still reachable")
        XCTAssertEqual(
            ShortcutRouter(shortcuts: map).resolve("G", allowedTools: Tool.captureEditorTools),
            ShortcutResolution.tool(.arrow),
            "a tool bound to G resolves through the router — exactly what the shipped map's yes would collide with")
    }
}

// MARK: - background-tool S2: the blur

extension CaptureEditorBackdropTests {
    /// The blur seeds from the stored default like every dial, and a
    /// per-capture move stays per capture: the editor's state never reaches
    /// the stored document.
    func testTheBlurSeedsFromTheStoredDefaultAndStaysPerCapture() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let stored = CaptureBackdropBlur(style: .smooth, amount: .strong)
        model.capture.backdropBackground = CaptureBackdropBackground(kind: .capture)
        model.capture.backdropBlur = stored
        model.capture.backdropPadding = 16
        let content = CaptureEditorContent(image: solid(100, 80), capture: model.capture, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        XCTAssertEqual(state.backdropBlur, stored, "the stored default seeds the per-capture blur")
        XCTAssertEqual(state.backdropBackground, CaptureBackdropBackground(kind: .capture))
        XCTAssertEqual(state.backdropStyle.blur, stored, "and the style the renderer takes follows it")

        state.backdropBlur = .none
        XCTAssertEqual(
            model.capture.backdropBlur, stored,
            "the per-capture blur never writes back into the stored default")
    }

    /// A retired Blurred default opens as the capture at its amount (S3).
    func testAStoredBlurredDefaultOpensAsTheCaptureAtItsAmount() throws {
        var preference = CapturePreference.standard
        preference.backdropBackground = CaptureBackdropBackground(kind: .blurred, index: 2)
        let content = CaptureEditorContent(image: solid(100, 80), capture: preference, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        XCTAssertEqual(state.backdropBackground, CaptureBackdropBackground(kind: .capture))
        XCTAssertEqual(state.backdropBlur, CaptureBackdropBlur(style: .box, amount: .strong))
    }

    /// A preset carries the whole style, and the blur rides it.
    func testAPresetRestoresTheBlurToo() throws {
        let content = CaptureEditorContent(image: solid(100, 80), capture: .standard, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)
        let blur = CaptureBackdropBlur(style: .smooth, amount: .light)
        state.backdropBackground = CaptureBackdropBackground(kind: .capture)
        state.backdropBlur = blur
        state.backdropPadding = 30
        let saved = state.saveBackdropPreset()

        state.backdropBlur = .none
        state.backdropPadding = 0
        state.applyBackdropPreset(saved)

        XCTAssertEqual(state.backdropBlur, blur, "the blur comes back with the preset")
        XCTAssertEqual(state.backdropPadding, 30, "with the rest of the style it saved")
    }

    /// The live canvas follows the blur like every knob: with the capture
    /// picked as the background, moving the amount invalidates the canvas
    /// and the ground it returns changes.
    func testChangingTheBlurRepaintsTheLiveCanvas() throws {
        let content = CaptureEditorContent(image: halves(120, 90), capture: .standard, redactionStyle: .blur)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 480, height: 400)),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.contentView = content
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        content.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil) }

        let state = try XCTUnwrap(content.canvas.state)
        state.backdropPadding = 24
        state.backdropBackground = CaptureBackdropBackground(kind: .capture)
        let before = pngData(try XCTUnwrap(content.canvas.composedImage()))
        content.canvas.displayIfNeeded()

        state.backdropBlur = CaptureBackdropBlur(style: .smooth, amount: .strong)
        XCTAssertTrue(content.canvas.needsDisplay, "the blur invalidates the canvas like every knob")
        XCTAssertNotEqual(
            pngData(try XCTUnwrap(content.canvas.composedImage())), before,
            "and the ground it returns is the blurred capture")
    }

    /// Red on the left half, blue on the right, so a blur shows.
    private func halves(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }
}

// MARK: - Presets and wallpapers (T4/S2-S4)

extension CaptureEditorBackdropTests {
    /// A preset is its whole style: picking one puts every dial back where it
    /// was saved, which is the only reason to save one.
    func testAPresetRestoresEveryDialItStored() throws {
        let content = CaptureEditorContent(image: solid(100, 80), capture: .standard, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)

        state.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 6)
        state.backdropPadding = 48
        state.backdropInset = 9
        state.backdropAutoBalance = true
        state.backdropCornerRadius = 18
        state.backdropShadowStrength = 0.6
        state.backdropShadowAngle = 225
        state.backdropShadowDistance = 16
        state.backdropShadowDiffusion = 9
        let saved = state.saveBackdropPreset()

        state.backdropBackground = .none
        state.backdropPadding = 0
        state.backdropInset = 0
        state.backdropAutoBalance = false
        state.backdropCornerRadius = 0
        state.backdropShadowStrength = 0
        state.backdropShadowAngle = 0
        state.backdropShadowDistance = 0
        state.backdropShadowDiffusion = 0

        state.applyBackdropPreset(saved)

        XCTAssertEqual(state.backdropBackground, saved.style.background, "the background comes back")
        XCTAssertEqual(state.backdropPadding, 48, "so does the padding")
        XCTAssertEqual(state.backdropInset, 9, "the inset")
        XCTAssertTrue(state.backdropAutoBalance, "its companion")
        XCTAssertEqual(state.backdropCornerRadius, 18, "the corners")
        XCTAssertEqual(state.backdropShadowStrength, 0.6, "and the shadow, which is back on")
        XCTAssertTrue(state.backdropShadow, "with its switch")
        XCTAssertEqual(state.backdropShadowAngle, 225, "with its direction (B4/R1)")
        XCTAssertEqual(state.backdropShadowDistance, 16, "its distance (B4/R1)")
        XCTAssertEqual(state.backdropShadowDiffusion, 9, "its diffusion (B4/R1)")
    }

    /// Two presets saved one after the other are two entries a person can
    /// tell apart, and both reach the STORE (T1): the list the panel names
    /// them from is the stored one, so the second name reacts to what the
    /// store — not a fresh per-capture copy — actually holds.
    func testSavingPresetsNamesThemByTheirPositionAndPersistsTheList() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let writer: ([CaptureBackdropPreset]) -> Void = {
            presets in model.capture.backdropPresets = presets
        }
        let content = CaptureEditorContent(
            image: solid(100, 80), capture: model.capture, redactionStyle: .blur,
            persistBackdropPresets: writer)
        let state = try XCTUnwrap(content.canvas.state)

        let first = state.saveBackdropPreset()
        state.backdropPadding = 20
        let second = state.saveBackdropPreset()

        XCTAssertEqual(first.name, "Preset 1", "the first one is the first one")
        XCTAssertEqual(second.name, "Preset 2", "and the next one is not called the same")
        XCTAssertEqual(state.backdropPresets.count, 2)
        XCTAssertEqual(
            PreferencesModel(store: store).capture.backdropPresets.count, 2,
            "both entries are in the store, not just the editor's copy (T1/S4)")
    }

    /// Adding a wallpaper picks it right away and adds it once: the same file
    /// chosen twice is one thumbnail, not two.
    func testAddingAWallpaperPicksItAndAddsItOnce() throws {
        let content = CaptureEditorContent(image: solid(100, 80), capture: .standard, redactionStyle: .blur)
        let state = try XCTUnwrap(content.canvas.state)

        state.addBackdropWallpaper(path: "/tmp/wall.png")
        XCTAssertEqual(state.backdropWallpapers, ["/tmp/wall.png"], "the library gained the file")
        XCTAssertEqual(state.backdropBackground.kind, .wallpaper, "and the tool picked it")
        XCTAssertEqual(state.backdropBackground.path, "/tmp/wall.png")

        state.addBackdropWallpaper(path: "/tmp/wall.png")
        XCTAssertEqual(state.backdropWallpapers, ["/tmp/wall.png"], "choosing it again is not a second entry")
    }

    /// A wallpaper stays this capture's own even when the panel's store-side
    /// write is real for presets (T1/S3): the look and the library remain
    /// per-capture state, only the named presets persist.
    func testWallpapersStayPerCaptureWithPresetsPersisting() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let writer: ([CaptureBackdropPreset]) -> Void = {
            presets in model.capture.backdropPresets = presets
        }
        let content = CaptureEditorContent(
            image: solid(100, 80), capture: model.capture, redactionStyle: .blur,
            persistBackdropPresets: writer)
        let state = try XCTUnwrap(content.canvas.state)

        state.saveBackdropPreset()
        state.addBackdropWallpaper(path: "/tmp/wall.png")

        let relaunched = PreferencesModel(store: store)
        XCTAssertTrue(relaunched.capture.backdropWallpapers.isEmpty, "the user's wallpaper list stays Settings'")
    }

    /// The write travels the REAL editor chain, not only the content's own
    /// wiring (T1/S4): a preset saved inside a window the editor controller
    /// opened reaches the store through the same seam.
    func testTheEditorControllerWiresThePresetSeamToTheWindowItOpens() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no display: an editor window cannot be opened")
        let previousPolicy = NSApp.activationPolicy()
        defer { NSApp.setActivationPolicy(previousPolicy) }
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let controller = CaptureEditorController()
        defer {
            for window in controller.windowsForTesting {
                window.orderOut(nil)
                window.close()
            }
        }

        controller.open(
            image: solid(20, 10), capture: model.capture,
            persistPresets: { presets in model.capture.backdropPresets = presets })
        let content = try XCTUnwrap(
            controller.windowsForTesting
                .compactMap { $0.contentView as? CaptureEditorContent }
                .first,
            "the editor window hosts the editor content")

        content.canvas.state?.saveBackdropPreset()

        XCTAssertEqual(
            PreferencesModel(store: store).capture.backdropPresets.count, 1,
            "the chain reaches the store, not the editor's copy (T1/S4)")
    }

    /// The PRODUCTION wiring (T1/S4): an overlay controller with the model
    /// opens the editor through its own handoff, and the handoff — the one
    /// no test injects a witness over — carries the store writer, so the
    /// panel's save lands in the ONE `PreferencesModel`.
    func testTheOverlayHandsTheEditorTheStoreWritingSeam() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no display: an editor window cannot be opened")
        _ = NSApplication.shared
        let previousPolicy = NSApp.activationPolicy()
        defer { NSApp.setActivationPolicy(previousPolicy) }
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let controller = OverlayController(captureService: CaptureService(), preferences: model)
        defer {
            for window in controller.editorWindowsForTesting {
                window.orderOut(nil)
                window.close()
            }
        }

        controller.openCaptureEditor(solid(30, 20))
        let content = try XCTUnwrap(
            controller.editorWindowsForTesting
                .compactMap { $0.contentView as? CaptureEditorContent }
                .first,
            "the overlay's handoff opened the editor")

        content.canvas.state?.saveBackdropPreset()

        XCTAssertEqual(
            PreferencesModel(store: store).capture.backdropPresets.count, 1,
            "the production handoff reaches the store, not the editor's copy (T1/S4)")
    }
}

// MARK: - S2: Settings shows the stored presets and deletes them

extension CaptureEditorBackdropTests {
    /// The row Settings renders the presets through is pinned by the strings
    /// it displays (the pool card's pattern), so a silent rename cannot cut
    /// the row away from its contract.
    func testTheSettingsBackdropCardCarriesThePresetsRow() {
        XCTAssertEqual(BackdropPane.presetsRowTitle, "Presets")
        XCTAssertTrue(
            BackdropPane.presetsRowDetail.contains("one list"),
            "the detail says the two surfaces read the same list")
    }

    /// Deleting in Settings goes through the ONE capture mirror — the same
    /// store the editor's seam writes — so the next opening stops offering
    /// the removed preset (T1/S2): the store, not a second copy, decides.
    func testDeletingAPresetInSettingsDropsItFromTheEditorNextOpening() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let stored = CaptureBackdropPreset(name: "Stored", style: CaptureBackdropStyle(padding: 24))
        let other = CaptureBackdropPreset(name: "Other", style: CaptureBackdropStyle(padding: 8))
        model.capture.backdropPresets = [stored, other]

        // The exact mutation the presets row's Remove button runs.
        model.capture.backdropPresets.remove(at: 0)

        XCTAssertEqual(
            PreferencesModel(store: store).capture.backdropPresets.map(\.name), ["Other"],
            "the deletion persists through the one store")
        // The editor's next opening seeds the surviving list only.
        let reloaded = PreferencesModel(store: store)
        let reopened = CaptureEditorContent(image: solid(60, 40), capture: reloaded.capture, redactionStyle: .blur)
        XCTAssertEqual(
            try reopened.canvas.state?.backdropPresets.map(\.name), ["Other"],
            "the editor stops offering the preset Settings removed")
    }
}

// MARK: - T1: presets persist through the store (owner: "F- persistelo", L1-L3)

extension CaptureEditorBackdropTests {
    /// The owner's request (L2), observed through the STORE and not the
    /// editor's copy (T1/S4): a preset saved on the panel's `+` reaches
    /// `CapturePreference.backdropPresets` — the one store — so a fresh
    /// `PreferencesModel` over the same store (a relaunch, S1) still lists
    /// it, and the next capture's editor seeds it too.
    func testAPresetSavedInTheEditorIsStoredAndSurvivesRelaunchAndReopen() throws {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let writer: ([CaptureBackdropPreset]) -> Void = {
            presets in model.capture.backdropPresets = presets
        }

        // This capture's editor, where the user saves a preset of the look
        // they put together on the panel.
        let content = CaptureEditorContent(
            image: solid(100, 80), capture: model.capture, redactionStyle: .blur,
            persistBackdropPresets: writer)
        let state = try XCTUnwrap(content.canvas.state)
        state.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 4)
        state.backdropPadding = 40
        state.backdropCornerRadius = 12
        let saved = state.saveBackdropPreset()

        // The relaunch (S1): a fresh model over the same store — the store,
        // not the editor's in-memory copy (S4).
        let relaunched = PreferencesModel(store: store)
        XCTAssertEqual(relaunched.capture.backdropPresets.count, 1, "the store keeps the saved preset")
        XCTAssertEqual(relaunched.capture.backdropPresets.first?.name, "Preset 1")
        XCTAssertEqual(relaunched.capture.backdropPresets.first?.style, saved.style, "the whole style reaches the store")

        // Reopening the editor on another capture (S1): it seeds the same
        // stored list, not a fresh per-capture one.
        let reopened = CaptureEditorContent(
            image: solid(60, 40), capture: relaunched.capture, redactionStyle: .blur,
            persistBackdropPresets: writer)
        XCTAssertEqual(
            reopened.canvas.state?.backdropPresets.map(\.name), ["Preset 1"],
            "the next capture's panel lists the surviving preset")
    }
}

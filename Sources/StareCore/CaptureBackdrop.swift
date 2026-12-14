import CoreGraphics
import Foundation
import os

/// The save-time backdrop (T11/S18): optional padding, rounded corners and a
/// shadow around a capture, composed purely out of CGImage in and CGImage out
/// — no window, no screen, no presets, no ratios, no imported backgrounds.
/// Every parameter is optional and off by default; with all of them off the
/// composition is nothing at all and the capture is written exactly as today.
///
/// The composition never draws over the capture: the image is blitted 1:1 at
/// an offset into a larger canvas, so the pixels inside the padded region are
/// the original ones, unresampled — the downscale (`CaptureDownscale`) is the
/// only thing that may resample, and it runs after this composes.
public enum CaptureBackdrop {
    /// S4's measurement instrument: one interval per backdrop composition.
    static let composeInterval = OSSignposter(subsystem: "com.alvaldes.stare", category: "backdrop")

    /// The largest padding a preference may ask for, in pixels. Beyond this
    /// the canvas grows enormous for no look anyone chose deliberately.
    public static let maxPadding = 128

    /// The largest corner radius a preference may store, in pixels. At
    /// compose time it is clamped again by half of the capture — a radius
    /// over that would invert the rounded rectangle and blank the image.
    public static let maxCornerRadius = 64

    /// The largest Inset the reference's dial may ask for, in pixels. It is
    /// the same budget as the padding: it only moves the capture inside the
    /// frame, so it has no reason to outgrow it.
    public static let maxInset = maxPadding

    /// The canvas margin reserved to the shadow when it is on (R20): derived
    /// from the shadow it reserves for — the blur plus the larger distance
    /// the offset shifts it on either axis — so the halo can never clip
    /// against the canvas edge. B4/R1 generalises it to the shadow's THREE
    /// dials: the shadow's own angle, distance and diffusion now decide it
    /// (`shadowCanvasMargin(offset:diffusion:)`), and this stored-look read
    /// is what the legacy fixed path keeps compositing — the value a style
    /// whose dials were never moved already reserves.
    static var shadowCanvasMargin: Int {
        shadowCanvasMargin(offset: shadowOffset, diffusion: shadowBlur)
    }

    /// The reserve ONE shadow geometry needs: ceil(diffusion + the larger
    /// reach the offset shifts the halo by). Derived, never a constant — a
    /// pulled dial reserves its own room (R20's rule, B4/R1's scope).
    static func shadowCanvasMargin(offset: CGSize, diffusion: CGFloat) -> Int {
        let blur = diffusion.rounded(.up)
        let reach = max(abs(offset.width), abs(offset.height)).rounded(.up)
        return Int(ceil(blur + reach))
    }

    /// The base the backdrop paints behind the image: the shadow's fill
    /// shape colour, and the background the composition flattens a canvas
    /// onto when the written format cannot carry alpha. One colour, defined
    /// here, so both uses stay the same.
    static let baseColour = CGColor(gray: 0, alpha: 1)

    /// The fixed shadow style: a 12-point blur with a slight upward offset
    /// at 40% black. Constants, not preferences — the LEGACY composition
    /// path's own look. B4/R1 adds the three dials on the style path; the
    /// defaults the dials decode from are these numbers restated as the
    /// `shippedShadow…` constants below, so an old blob keeps composing this
    /// exact shadow.
    static let shadowBlur: CGFloat = 12
    static let shadowOffset = CGSize(width: 0, height: -6)

    /// The shipped shadow's geometry as the three B4/R1 dials decode to when
    /// a blob carries none: thrown
    /// downward, distance 6, blur 12 — exactly the fixed look above (the
    /// fixed offset's −6 height is a shadow BELOW the capture, measured in
    /// the composed pixels).
    public static let shippedShadowAngle = 180.0
    public static let shippedShadowDistance = 6.0
    public static let shippedShadowDiffusion = 12.0

    /// The geometry a FRESH style starts on: a large soft drop shadow,
    /// measured from CleanShot's backdrop (its Shadow slider at 46 fits a
    /// blur of about 170 px thrown about 80 px down, at 0.6 alpha, beside an
    /// 820 px card). These sit a little under that, so the default strength's
    /// 0.4 alpha still reads as soft. A saved look keeps its own numbers, and
    /// a blob without the dials still decodes to the shipped ones above.
    public static let defaultShadowDistance = 40.0
    public static let defaultShadowDiffusion = 100.0

    /// The largest Distance and Diffusion a dial may ask for, in pixels:
    /// far enough for a CleanShot-sized shadow on a large capture.
    public static let maxShadowDistance = 120.0
    public static let maxShadowDiffusion = 200.0

    /// The dials' slider stops (sliders step in ticks). Padding and inset
    /// move in 2 px, corners and the shadow's reach and blur in 1 px, the
    /// angle in 5°, a shadow strength in 5 % of its full range.
    public static let paddingSteps = SliderSteps(range: 0...Double(maxPadding), step: 2)
    public static let insetSteps = SliderSteps(range: 0...Double(maxInset), step: 2)
    public static let cornerRadiusSteps = SliderSteps(range: 0...Double(maxCornerRadius), step: 1)
    public static let shadowDistanceSteps = SliderSteps(range: 0...maxShadowDistance, step: 1)
    public static let shadowDiffusionSteps = SliderSteps(range: 0...maxShadowDiffusion, step: 1)
    public static let shadowAngleSteps = SliderSteps(range: 0...360, step: 5)
    /// The Settings Shadow slider: 0 is off, 1 the strength the look drew.
    public static let shadowStrengthSteps = SliderSteps(range: 0...1, step: 0.05)
    /// The editor's Shadow dial reaches twice that strength.
    public static let editorShadowStrengthSteps = SliderSteps(range: 0...2, step: 0.05)

    /// The shadow's offset derived from its angle and distance. The angle
    /// is a COMPASS BEARING for the direction the shadow is thrown: 0
    /// throws it up, 90 right, 180 DOWN — the shipped look — and 270 left.
    /// CoreGraphics's y grows upward in the composition, so the downward
    /// bearing is the negative height the fixed offset carried. Whole-degree
    /// axis angles snap to exact components: the shipped offset width IS
    /// zero, and the default style must keep composing byte for byte what
    /// the constants composed.
    public static func shadowOffset(angle: Double, distance: Double) -> CGSize {
        let radians = angle * .pi / 180
        return CGSize(
            width: CGFloat(distance * snappedAxisComponent(sin(radians))),
            height: CGFloat(distance * snappedAxisComponent(cos(radians))))
    }

    /// A near-zero trig value is exactly zero; the near-±1 ones exactly ±1.
    private static func snappedAxisComponent(_ value: Double) -> Double {
        let magnitude = abs(value)
        if magnitude < 1e-6 { return 0 }
        if abs(magnitude - 1) < 1e-6 { return value < 0 ? -1 : 1 }
        return value
    }

    /// The stored Angle dial clamped into `0...360`: a negative degrades to
    /// 0 (thrown up), a giant to 360 (up, the long way), and a non-finite
    /// one to the shipped angle the blob decoded without. A non-finite
    /// magnitude has no honest end except its rest, so like the strength it
    /// degrades to the look nobody moved.
    public static func clampedShadowAngle(_ angle: Double) -> Double {
        guard angle.isFinite else { return shippedShadowAngle }
        return max(0, min(360, angle))
    }

    /// The stored Distance dial clamped into `0...maxShadowDistance`, with
    /// the same degrade-don't-break rule as the padding: a number past the
    /// end lands on the maximum, and only a non-a-number (no honest end)
    /// degrades to off.
    public static func clampedShadowDistance(_ distance: Double) -> Double {
        guard !distance.isNaN else { return 0 }
        return max(0, min(maxShadowDistance, distance))
    }

    /// The stored Diffusion dial clamped into `0...maxShadowDiffusion`;
    /// zero is a hard shadow.
    public static func clampedShadowDiffusion(_ diffusion: Double) -> Double {
        guard !diffusion.isNaN else { return 0 }
        return max(0, min(maxShadowDiffusion, diffusion))
    }

    static let shadowAlpha: CGFloat = 0.4

    /// The stored padding clamped into `0...maxPadding` — below zero
    /// degrades to off rather than to a negative (impossible) margin, and a
    /// giant value degrades to the maximum instead of an enormous canvas.
    public static func clampedPadding(_ padding: Int) -> Int {
        max(0, min(maxPadding, padding))
    }

    /// The stored corner radius clamped into `0...maxCornerRadius`, with the
    /// same degrade-don't-break rule as the padding.
    public static func clampedCornerRadius(_ radius: Int) -> Int {
        max(0, min(maxCornerRadius, radius))
    }

    /// The stored inset clamped into `0...maxInset`, with the same
    /// degrade-don't-break rule as the padding.
    public static func clampedInset(_ inset: Int) -> Int {
        max(0, min(maxInset, inset))
    }

    /// The Shadow dial clamped into `0...1`. Zero is no shadow at all — no
    /// canvas margin either — and one is the shadow this backdrop drew
    /// before the dial existed.
    public static func clampedShadowStrength(_ strength: Double) -> Double {
        guard strength.isFinite else { return 0 }
        return max(0, min(2, strength))
    }

    /// The image flattened onto an opaque background, at its own size and
    /// colour space: a transparent margin encodes an undefined colour in a
    /// format that cannot carry alpha (JPEG), so the flatten paints the same
    /// opaque base the compose paints behind the image and draws the image
    /// over it 1:1 — no resampling. An image with nothing to flatten is
    /// returned unchanged.
    public static func flattened(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(baseColour)
        context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// The capture composed into its backdrop, or nil when every parameter is
    /// off (no redraw applies — the caller writes the original image).
    ///
    /// The canvas is the capture plus the padding, plus a fixed margin on
    /// every side when the shadow is on so the shadow never clips. The image
    /// itself is drawn at an integer offset without scaling and clipped to a
    /// rounded rectangle when a radius is set; the padding area stays
    /// transparent, because an imported background is exactly what S18 rules
    /// out.
    public static func composed(
        _ image: CGImage,
        padding: Int,
        cornerRadius: Int,
        shadow: Bool
    ) -> CGImage? {
        let pad = clampedPadding(padding)
        let radius = clampedCornerRadius(cornerRadius)
        guard pad > 0 || radius > 0 || shadow else { return nil }
        let margin = shadow ? shadowCanvasMargin : 0
        let width = image.width + 2 * pad + 2 * margin
        let height = image.height + 2 * pad + 2 * margin
        guard width > 0, height > 0 else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: pad + margin, y: pad + margin, width: image.width, height: image.height)
        // Half of the capture is the largest honest radius: beyond it the
        // rounded rectangle inverts and the image would blank.
        let honestRadius = CGFloat(max(0, min(radius, image.width / 2, image.height / 2)))
        let path = CGPath(
            roundedRect: rect,
            cornerWidth: honestRadius,
            cornerHeight: honestRadius,
            transform: nil
        )
        if shadow {
            // The shadow comes from one opaque fill behind the image: with
            // the shadow set, the fill paints the shape plus its soft halo.
            // The capture is drawn over it afterwards, so the fill itself
            // never shows through an opaque capture.
            context.saveGState()
            context.setShadow(
                offset: shadowOffset,
                blur: shadowBlur,
                color: CGColor(red: 0, green: 0, blue: 0, alpha: shadowAlpha)
            )
            context.addPath(path)
            context.setFillColor(baseColour)
            context.fillPath()
            context.restoreGState()
        }
        context.addPath(path)
        context.clip()
        // A 1:1 blit at an integer offset: no interpolation, no resampling —
        // the original pixels ride inside the padded region unchanged.
        context.draw(image, in: rect)
        return context.makeImage()
    }

    // MARK: - The background tool's frame (T4/S2-S5)

    /// Where the capture sits inside the frame a style composes. One
    /// computation, so the renderer and the editor's live surface cannot
    /// disagree about the margins — the editor used to assume a symmetric
    /// margin, which the Inset dial is exactly the thing that breaks.
    public static func layout(
        for imageSize: CGSize,
        style: CaptureBackdropStyle
    ) -> CaptureBackdropLayout {
        let style = style.clamped
        // R21: the inset is the frame's inner thickness — it applies to all
        // four sides alike, so the capture is inset from every edge of the
        // frame equally and nothing reads as "bottom space". The old
        // auto-balance had nothing left to balance under this rule; the
        // stored flag still decodes from saved blobs but is ignored here.
        // The shadow reserves nothing: it draws inside the frame the padding
        // makes and clips at its edge, so its dials never resize the frame
        // (the owner on build 37). No padding, no room for a shadow.
        let side = style.padding + style.inset
        let canvas = canvasSize(for: imageSize, side: side, ratio: style.ratio)
        // backdrop-ratio S3: the slack beyond the uniform margin is what the
        // alignment hands out. Every side keeps `side` first; the leading
        // and visual-top shares are floored so the capture lands on whole
        // pixels, and the trailing and bottom sides take the remainder.
        let slackWidth = max(0, canvas.width - imageSize.width - CGFloat(2 * side))
        let slackHeight = max(0, canvas.height - imageSize.height - CGFloat(2 * side))
        let left = side + Int((slackWidth * style.alignment.horizontal).rounded(.down))
        let top = side + Int((slackHeight * style.alignment.vertical).rounded(.down))
        let right = Int(canvas.width - imageSize.width) - left
        let bottom = Int(canvas.height - imageSize.height) - top
        return CaptureBackdropLayout(
            canvas: canvas,
            // CoreGraphics counts from the bottom-left, so the rect sits the
            // BOTTOM margin above the canvas' origin, not the top one.
            imageRect: CGRect(
                x: CGFloat(left),
                y: CGFloat(bottom),
                width: imageSize.width,
                height: imageSize.height
            ),
            leftMargin: left,
            rightMargin: right,
            topMargin: top,
            bottomMargin: bottom
        )
    }

    /// The canvas a style composes into (backdrop-ratio S1): the smallest
    /// frame in the style's ratio that still holds the capture plus the
    /// uniform margin on every side. Growing the padding grows this frame
    /// without changing its shape — the owner's "no odd jumps" — and the
    /// capture keeps its pixels 1:1 (it only looks smaller in a preview
    /// scaled to fit).
    ///
    /// With no margin under Auto the canvas IS the capture, exactly: a style
    /// that frames nothing must not gain a stray pixel from float rounding.
    static func canvasSize(for imageSize: CGSize, side: Int, ratio: CaptureBackdropRatio) -> CGSize {
        if side == 0, ratio == .auto { return imageSize }
        let innerWidth = imageSize.width + CGFloat(2 * side)
        let innerHeight = imageSize.height + CGFloat(2 * side)
        let aspect = ratio.aspect(for: imageSize)
        let height = max(innerHeight, innerWidth / aspect)
        let width = height * aspect
        // Whole pixels, rounded UP so the frame never cuts the margin; a
        // hair of tolerance keeps a float like 448.0000001 from becoming 449,
        // and the max keeps the inner box whole if rounding fell short.
        let tolerance: CGFloat = 1e-6
        return CGSize(
            width: max(innerWidth, (width - tolerance).rounded(.up)),
            height: max(innerHeight, (height - tolerance).rounded(.up))
        )
    }

    /// The capture composed into a style: the background the style paints,
    /// then the capture inside it with the style's padding, inset, corner
    /// radius and shadow. Nil when the style asks for nothing at all, which
    /// keeps a preference left alone writing today's bytes.
    ///
    /// The scale clamped into 0...1 (S4): a preview under one is the editor's
    /// live ground, one is full resolution. Values outside the range degrade
    /// to the nearest honest end — a preview never upsamples past the full
    /// composition, and nonsense comes back as full resolution rather than
    /// crashing the compose.
    static func clampedScale(_ scale: CGFloat) -> CGFloat {
        let value = scale.isFinite ? scale : 1
        return max(0, min(1, value))
    }

    /// The capture composed into a style: the background the style paints,
    /// then the capture inside it with the style's padding, inset, corner
    /// radius and shadow. Nil when the style asks for nothing at all, which
    /// keeps a preference left alone writing today's bytes.
    ///
    /// The wallpaper image is resolved by the caller — StareCore never opens
    /// a file — and a wallpaper that could not be read paints nothing, so the
    /// frame keeps the honest transparent margin instead of a wrong picture.
    public static func composed(
        _ image: CGImage,
        style: CaptureBackdropStyle,
        wallpaper: CGImage? = nil,
        scale: CGFloat = 1
    ) -> CGImage? {
        // S4: one interval around the whole backdrop composition — the
        // composition `draw` rebuilds on every slider step, because the
        // editor's cache is indexed by the exact style. Instruments reads
        // this under `os_signpost` (subsystem com.alvaldes.stare, category
        // backdrop) with the sizes the interval invested.
        let interval = composeInterval.beginInterval("compose")
        defer { composeInterval.endInterval("compose", interval) }
        composeInterval.emitEvent("composeStart")
        let style = style.clamped
        guard style.isActive, image.width > 0, image.height > 0 else { return nil }
        let layout = layout(for: CGSize(width: image.width, height: image.height), style: style)
        // S4: a `scale` under one bends the whole composition into a smaller
        // canvas — the live ground while the editor's dials are tuned. One
        // scaleBy carries the fill, the wallpaper's resample, the shadow's
        // own layer and the capture's draw together, so the preview is the
        // SAME look at fewer pixels. The default one never touches the
        // transform: the context is the full canvas and the composition is
        // exactly what it always made, byte for byte, the 1:1 blit intact.
        let factor = clampedScale(scale)
        let width = max(1, Int((layout.canvas.width * factor).rounded(.up)))
        let height = max(1, Int((layout.canvas.height * factor).rounded(.up)))
        let full = CGSize(width: Int(layout.canvas.width), height: Int(layout.canvas.height))
        guard width > 0, height > 0 else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // The composition still runs in the full canvas's coordinates; a
        // preview only bends the context to the smaller bitmap. The bend is
        // the exact bitmap dims over the full ones, so the composition fills
        // the bitmap edge to edge with no unpainted strip.
        let bent = width != Int(full.width) || height != Int(full.height)
        if bent {
            context.saveGState()
            context.scaleBy(x: CGFloat(width) / layout.canvas.width, y: CGFloat(height) / layout.canvas.height)
        }
        let canvas = CGRect(x: 0, y: 0, width: layout.canvas.width, height: layout.canvas.height)
        paint(
            style.background, blur: style.blur,
            in: canvas, capture: image, wallpaper: wallpaper, context: context)
        let honestRadius = CGFloat(max(0, min(style.cornerRadius, image.width / 2, image.height / 2)))
        let path = CGPath(
            roundedRect: layout.imageRect,
            cornerWidth: honestRadius,
            cornerHeight: honestRadius,
            transform: nil
        )
        if style.shadowStrength > 0 {
            drawShadow(
                behind: path,
                over: canvas,
                strength: style.shadowStrength,
                angle: style.shadowAngle,
                distance: style.shadowDistance,
                diffusion: style.shadowDiffusion,
                context: context,
                pixelWidth: bent ? width : nil,
                pixelHeight: bent ? height : nil)
        }
        context.addPath(path)
        context.clip()
        context.draw(image, in: layout.imageRect)
        if bent {
            context.restoreGState()
        }
        return context.makeImage()
    }

    /// Paints the style's background over the whole canvas. Answers whether
    /// it painted anything, which is what the shadow needs to know: with a
    /// background behind the capture, an opaque fill for the shadow would
    /// cover it.
    ///
    /// The blur (background-tool S2) applies to an image source — the
    /// capture itself or a wallpaper — and never to a gradient or a colour,
    /// whose blur is themselves. A retired Blurred sample still paints its
    /// own fixed blur; `clamped` turns it into the capture at the same Box
    /// amount, which paints the same bytes. With no background chosen
    /// there is nothing to paint.
    @discardableResult
    private static func paint(
        _ background: CaptureBackdropBackground,
        blur: CaptureBackdropBlur,
        in canvas: CGRect,
        capture: CGImage,
        wallpaper: CGImage?,
        context: CGContext
    ) -> Bool {
        switch background.kind {
        case .none:
            return false
        case .capture:
            return drawSource(capture, blur: blur, in: canvas, context: context)
        case .wallpaper:
            guard let wallpaper else { return false }
            return drawSource(wallpaper, blur: blur, in: canvas, context: context)
        case .gradient, .blurred, .plainColour:
            guard let sample = background.sample else { return false }
            switch sample.kind {
            case .gradient(let top, let bottom):
                guard let gradient = CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: [bottom.cgColor, top.cgColor] as CFArray,
                    locations: [0, 1]
                ) else { return false }
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: canvas.midX, y: canvas.minY),
                    end: CGPoint(x: canvas.midX, y: canvas.maxY),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
                return true
            case .colour(let rgb):
                context.setFillColor(rgb.cgColor)
                context.fill(canvas)
                return true
            case .mesh(let start, let end, let blobs):
                return drawMesh(start: start, end: end, blobs: blobs, in: canvas, context: context)
            case .blurredCapture(let factor):
                return drawSource(
                    capture, blur: CaptureBackdropBlur(style: .box, amount: .none), boxFactor: factor,
                    in: canvas, context: context)
            }
        }
    }

    /// A rich gradient (background-tool S5): the diagonal from the visual
    /// top-left to the bottom-right, then each blob as a radial fade from
    /// its colour to nothing, sized by the frame's longer side so a wide
    /// frame keeps the blobs' look.
    private static func drawMesh(
        start: CaptureBackdropLibrary.RGB,
        end: CaptureBackdropLibrary.RGB,
        blobs: [CaptureBackdropLibrary.Blob],
        in canvas: CGRect,
        context: CGContext
    ) -> Bool {
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        guard let base = CGGradient(
            colorsSpace: space, colors: [start.cgColor, end.cgColor] as CFArray, locations: [0, 1])
        else { return false }
        context.saveGState()
        context.clip(to: canvas)
        context.drawLinearGradient(
            base,
            start: CGPoint(x: canvas.minX, y: canvas.maxY),
            end: CGPoint(x: canvas.maxX, y: canvas.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let reach = max(canvas.width, canvas.height)
        for blob in blobs {
            guard let fade = CGGradient(
                colorsSpace: space,
                colors: [blob.colour.cgColor(alpha: 0.95), blob.colour.cgColor(alpha: 0)] as CFArray,
                locations: [0, 1])
            else { continue }
            let centre = CGPoint(
                x: canvas.minX + blob.x * canvas.width, y: canvas.maxY - blob.y * canvas.height)
            context.drawRadialGradient(
                fade, startCenter: centre, startRadius: 0,
                endCenter: centre, endRadius: blob.radius * reach, options: [])
        }
        context.restoreGState()
        return true
    }

    /// An image source filling the frame at its blur. Box is the reduce-and-
    /// fill-back pair every earlier build drew (the Blurred category's and
    /// the old switch's bytes); Smooth reduces less, runs a gaussian on the
    /// small image, and fills that back, so it costs about what Box does.
    @discardableResult
    private static func drawSource(
        _ image: CGImage,
        blur: CaptureBackdropBlur,
        boxFactor: Int? = nil,
        in canvas: CGRect,
        context: CGContext
    ) -> Bool {
        let factor = boxFactor ?? blur.amount.factor
        guard factor > 0 else {
            drawFilling(image, in: canvas, context: context)
            return true
        }
        let blurred: CGImage?
        switch boxFactor == nil ? blur.style : .box {
        case .box:
            blurred = downscaled(image, factor: factor)
        case .smooth:
            let reduction = max(1, factor / smoothReduction)
            blurred = downscaled(image, factor: reduction).flatMap { small in
                BlurEffect.crop(
                    small, pixelRect: CGRect(x: 0, y: 0, width: small.width, height: small.height),
                    radius: smoothRadius)
            }
        }
        guard let blurred else { return false }
        context.interpolationQuality = .high
        drawFilling(blurred, in: canvas, context: context)
        return true
    }

    /// Smooth reduces by a quarter of Box's factor and blurs the small image
    /// at this radius: the same reach in source pixels as Box's amount,
    /// gaussian instead of blocky.
    static let smoothReduction = 4
    static let smoothRadius: CGFloat = 3

    /// Draws the image over the rect the way a wallpaper fills a screen:
    /// scaled by its larger ratio and centred, so the frame is covered edge
    /// to edge whatever shape the image has.
    private static func drawFilling(_ image: CGImage, in rect: CGRect, context: CGContext) {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        context.saveGState()
        context.clip(to: rect)
        context.draw(image, in: CGRect(origin: origin, size: size))
        context.restoreGState()
    }

    /// The image reduced by an integer factor — the first half of the blur
    /// the Blurred category shows. The second half is the high-quality
    /// upscale `drawFilling` performs back onto the frame; two passes of the
    /// same idea are a box blur, and both are pure CoreGraphics with no
    /// filter and no asset.
    private static func downscaled(_ image: CGImage, factor: Int) -> CGImage? {
        let divisor = max(1, factor)
        let width = max(1, image.width / divisor)
        let height = max(1, image.height / divisor)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Paints the capture's shadow: one soft halo, whatever the dials, built
    /// on its own layer with the capture's own shape cleared back off. Over
    /// a background an opaque fill would cover the picture, and over nothing
    /// it would show through a capture's transparent pixels; the capture is
    /// drawn over its rect afterwards anyway.
    private static func drawShadow(
        behind path: CGPath,
        over canvas: CGRect,
        strength: Double,
        angle: Double,
        distance: Double,
        diffusion: Double,
        context: CGContext,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil
    ) {
        // S4: a preview composes the halo into its own layer at the same
        // scaled size the composition draws to; the defaults are the
        // composition's own canvas.
        let layerWidth = pixelWidth ?? Int(canvas.width)
        let layerHeight = pixelHeight ?? Int(canvas.height)
        guard layerWidth > 0, layerHeight > 0 else { return }
        let alpha = CGFloat(shadowAlpha) * CGFloat(strength)
        let colour = CGColor(red: 0, green: 0, blue: 0, alpha: alpha)
        return drawHaloLayer(
            behind: path, clearing: path, over: canvas,
            offset: shadowOffset(angle: angle, distance: distance), blur: CGFloat(diffusion),
            colour: colour, context: context,
            pixelWidth: layerWidth, pixelHeight: layerHeight)
    }

    /// Builds the halo on its own layer: the silhouette filled with its
    /// shadow, the interior cleared back off by `clearing` (usually the
    /// capture's own shape — the grown silhouette's interior stays filled,
    /// which would ring the capture in black), the layer drawn back over
    /// the canvas. `pixelWidth`/`pixelHeight` are the layer's own pixel
    /// size — the composition's full canvas at full resolution, the bent
    /// preview bitmap under a scale — and the layer bends to it like the
    /// composition's own context does.
    private static func drawHaloLayer(
        behind path: CGPath,
        clearing: CGPath,
        over canvas: CGRect,
        offset: CGSize,
        blur: CGFloat,
        colour: CGColor,
        context: CGContext,
        pixelWidth: Int,
        pixelHeight: Int
    ) {
        guard let scratch = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        // The scratch layer is sized in PREVIEW pixels while the halo path
        // speaks FULL-canvas coordinates — and `composed` bent its own
        // context by the exact bitmap-over-full ratios for everything else
        // (the fill, the capture, even the halo draw-back below). The scratch
        // bends by the same ratios here, so path keeps the same look in the
        // same place at the smaller size; at one the ratios are identity and
        // the layer is exactly what it always drew.
        let factorX = CGFloat(pixelWidth) / canvas.width
        let factorY = CGFloat(pixelHeight) / canvas.height
        if factorX != 1 || factorY != 1 {
            scratch.scaleBy(x: factorX, y: factorY)
        }
        // This SDK renders a shadow's blur and offset in DEVICE pixels: they
        // do NOT scale with the context's transform (measured: blur 12 units
        // under a 0.5 transform spilled a halo twice the width a reduced
        // full composition shows, and a −6-unit offset sat 6 device px out;
        // and both render at their numeric value regardless of the CTM). So
        // the bend above only carries the path — the blur and the offset
        // have to be scaled numerically by the same ratio, or the preview's
        // halo is the shape the reduction shows with double the reach. At
        // one the factor is identity and the shadow is typed at its usual
        // full-resolution constants.
        // The shadow is cast by the silhouette SWEPT from the capture to
        // where the offset throws it, so a distance larger than the capture
        // never detaches the halo, and it never grows sideways. The shape
        // itself is drawn off the layer and only its shadow lands back on
        // it: the swept shape reaches past the capture, where an opaque fill
        // would show.
        let swept = sweptSilhouette(path, by: offset)
        let away = canvas.width + canvas.height + 4 * blur
        var aside = CGAffineTransform(translationX: -away, y: 0)
        scratch.saveGState()
        scratch.setShadow(
            offset: CGSize(width: away * factorX, height: 0),
            blur: blur * ((factorX + factorY) / 2),
            color: colour)
        if let moved = swept.copy(using: &aside) {
            scratch.addPath(moved)
        }
        scratch.setFillColor(baseColour)
        scratch.fillPath()
        // The clear runs with the shadow unset: a clear under a shadow casts
        // the shadow of what it clears, and that erased a ring of the halo
        // right around the capture (the "solo el borde" look).
        scratch.restoreGState()
        scratch.setBlendMode(.clear)
        scratch.addPath(clearing)
        scratch.fillPath()
        guard let halo = scratch.makeImage() else { return }
        context.draw(halo, in: canvas)
    }

    /// The capture's silhouette swept along the shadow's offset: every place
    /// the shape passes through on its way from where it sits to where the
    /// offset throws it, filled as one shape. The shadow casts a convex
    /// shape (the capture's rounded rect), and a convex shape swept along a
    /// straight line is exactly the convex hull of its two ends — so the band
    /// between them is solid. Copies stepped along the way left notches
    /// between them that a hard shadow (Diffusion 0) showed as a staircase.
    /// With no offset it is the silhouette itself.
    static func sweptSilhouette(_ path: CGPath, by offset: CGSize) -> CGPath {
        let box = path.boundingBox
        guard hypot(offset.width, offset.height) > 0, box.width > 0, box.height > 0 else {
            var displaced = CGAffineTransform(translationX: offset.width, y: offset.height)
            return path.copy(using: &displaced) ?? path
        }
        // A tenth of a point keeps the flattened corner arcs closer to the
        // curve than a pixel can show.
        var points: [CGPoint] = []
        path.flattened(threshold: 0.1).applyWithBlock { element in
            let kind = element.pointee.type
            guard kind == .moveToPoint || kind == .addLineToPoint else { return }
            let point = element.pointee.points[0]
            points.append(point)
            points.append(CGPoint(x: point.x + offset.width, y: point.y + offset.height))
        }
        let hull = convexHull(points)
        guard hull.count >= 3 else { return path }
        let swept = CGMutablePath()
        swept.addLines(between: hull)
        swept.closeSubpath()
        return swept
    }

    /// The convex hull of a point set, counter-clockwise (Andrew's monotone
    /// chain).
    private static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count >= 3 else { return sorted }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = []
        for point in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 {
                lower.removeLast()
            }
            lower.append(point)
        }
        var upper: [CGPoint] = []
        for point in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 {
                upper.removeLast()
            }
            upper.append(point)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}

import CoreGraphics
import Foundation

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
    /// against the canvas edge, whatever the fixed style is tuned to. The
    /// shadow has no dial of its own: it is cheap and looks one way. Both
    /// the layout and the legacy path read this one value.
    static var shadowCanvasMargin: Int {
        let blur = shadowBlur.rounded(.up)
        let reach = max(abs(shadowOffset.width), abs(shadowOffset.height)).rounded(.up)
        return Int(ceil(blur + reach))
    }

    /// The base the backdrop paints behind the image: the shadow's fill
    /// shape colour, and the background the composition flattens a canvas
    /// onto when the written format cannot carry alpha. One colour, defined
    /// here, so both uses stay the same.
    static let baseColour = CGColor(gray: 0, alpha: 1)

    /// The fixed shadow style: a 12-point blur with a slight downward offset
    /// at 40% black. Constants, not preferences — S18 asks for a backdrop,
    /// not a shadow editor.
    static let shadowBlur: CGFloat = 12
    static let shadowOffset = CGSize(width: 0, height: -6)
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
        return max(0, min(1, strength))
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
        let margin = style.shadowStrength > 0 ? shadowCanvasMargin : 0
        // R21: the inset is the frame's inner thickness — it applies to all
        // four sides alike, so the capture is inset from every edge of the
        // frame equally and nothing reads as "bottom space". The old
        // auto-balance had nothing left to balance under this rule; the
        // stored flag still decodes from saved blobs but is ignored here.
        let side = style.padding + margin + style.inset
        return CaptureBackdropLayout(
            canvas: CGSize(
                width: imageSize.width + CGFloat(2 * side),
                height: imageSize.height + CGFloat(2 * side)
            ),
            imageRect: CGRect(
                x: CGFloat(side),
                y: CGFloat(side),
                width: imageSize.width,
                height: imageSize.height
            ),
            horizontalMargin: side,
            topMargin: side,
            bottomMargin: side
        )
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
        wallpaper: CGImage? = nil
    ) -> CGImage? {
        let style = style.clamped
        guard style.isActive, image.width > 0, image.height > 0 else { return nil }
        let layout = layout(for: CGSize(width: image.width, height: image.height), style: style)
        let width = Int(layout.canvas.width)
        let height = Int(layout.canvas.height)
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
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        let painted = paint(style.background, in: canvas, capture: image, wallpaper: wallpaper, context: context)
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
                overBackground: painted,
                strength: style.shadowStrength,
                context: context
            )
        }
        context.addPath(path)
        context.clip()
        context.draw(image, in: layout.imageRect)
        return context.makeImage()
    }

    /// Paints the style's background over the whole canvas. Answers whether
    /// it painted anything, which is what the shadow needs to know: with a
    /// background behind the capture, an opaque fill for the shadow would
    /// cover it.
    @discardableResult
    private static func paint(
        _ background: CaptureBackdropBackground,
        in canvas: CGRect,
        capture: CGImage,
        wallpaper: CGImage?,
        context: CGContext
    ) -> Bool {
        switch background.kind {
        case .none:
            return false
        case .wallpaper:
            guard let wallpaper else { return false }
            drawFilling(wallpaper, in: canvas, context: context)
            return true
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
            case .blurredCapture:
                guard let small = downscaled(capture, factor: 24) else { return false }
                context.interpolationQuality = .high
                drawFilling(small, in: canvas, context: context)
                return true
            }
        }
    }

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

    /// Paints the capture's shadow. Over nothing it fills the shape with the
    /// base colour, exactly as this backdrop always did. Over a background an
    /// opaque fill would cover the picture, so the halo is built on its own
    /// layer and its interior cleared: the capture covers that interior
    /// anyway, and a capture with rounded corners must not sit on a tinted
    /// plate.
    private static func drawShadow(
        behind path: CGPath,
        over canvas: CGRect,
        overBackground: Bool,
        strength: Double,
        context: CGContext
    ) {
        let alpha = CGFloat(shadowAlpha) * CGFloat(strength)
        let colour = CGColor(red: 0, green: 0, blue: 0, alpha: alpha)
        guard overBackground else {
            context.saveGState()
            context.setShadow(offset: shadowOffset, blur: shadowBlur, color: colour)
            context.addPath(path)
            context.setFillColor(baseColour)
            context.fillPath()
            context.restoreGState()
            return
        }
        let width = Int(canvas.width)
        let height = Int(canvas.height)
        guard width > 0, height > 0, let scratch = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        scratch.setShadow(offset: shadowOffset, blur: shadowBlur, color: colour)
        scratch.addPath(path)
        scratch.setFillColor(baseColour)
        scratch.fillPath()
        scratch.setBlendMode(.clear)
        scratch.addPath(path)
        scratch.fillPath()
        guard let halo = scratch.makeImage() else { return }
        context.draw(halo, in: canvas)
    }
}

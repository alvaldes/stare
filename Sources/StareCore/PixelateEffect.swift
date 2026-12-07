import CoreGraphics
import Foundation

/// The single place that actually pixelates pixels. Sibling of `BlurEffect`
/// and, like it, a pure function over images: no windows, no marks, no state.
///
/// # The look is CleanShot's, measured (redaction-spotlight-parity S1/S2)
///
/// `redact.png` shows a 528×72 px box as a 22×3 lattice of 24 px blocks that
/// starts at the box's own edge, each block the mean of its whole cell. So the
/// block does not depend on the box: it is `blockPoints` view points at the
/// picture's scale (24 px at 2×, about one text cap height, ~3 rows per text
/// line), never below `minimumBlockSize`; and the colour is the whole cell's
/// mean, which gives the soft in-between tones.
///
/// A block of 12 pt is several times the ~2–3 px stroke width of 11 pt text,
/// so no glyph survives inside one; the floor keeps any caller-requested block
/// from shrinking under it.
///
/// Everything here is CoreGraphics only, and the same input always gives the
/// same bytes, so preview and saved capture agree.
public enum PixelateEffect {
    /// Smallest allowed block, in image pixels. Below this a block covers only
    /// a few glyph stroke widths and pixelation erodes into a weak redaction;
    /// `crop` clamps requested blocks up to it.
    public static let minimumBlockSize: CGFloat = 8

    /// The block's side in view points (A1): 24 px in CleanShot's 2× reference.
    public static let blockPoints: CGFloat = 12

    /// Block size, in image pixels, for a picture of `scale` pixels per view
    /// point: `blockPoints` at that scale, floored at `minimumBlockSize`. The
    /// mark's rectangle has no say (S1).
    public static func blockSize(scale: CGFloat) -> CGFloat {
        guard scale.isFinite, scale > 0 else { return max(blockPoints, minimumBlockSize) }
        return max(ceil(blockPoints * scale), minimumBlockSize)
    }

    /// The pixels per point a picture is taken to hold when nothing records
    /// its own: the densest connected display's (a capture comes from one of
    /// them), or 2× when none is known. Never the editor window's own screen:
    /// a Retina capture edited on a 1× display would get half the block, and
    /// the save would change with the screen the window sits on.
    public static func pictureScale(displayScales: [CGFloat]) -> CGFloat {
        displayScales.filter { $0.isFinite && $0 > 0 }.max() ?? 2
    }

    /// Pixelation of `pixelRect` inside `image`, returned as an image of that
    /// same size, oriented like `image`, ready to be drawn where the rect maps
    /// in view space.
    ///
    /// `pixelRect` is in `image` pixels with a bottom-left origin, the space
    /// shared by bitmap `CGContext`s and `CIImage`. Blocks tile the rect's
    /// pixel bounding box (intersection with the image) from its top-left
    /// corner, and each block is the mean of its whole cell (S2). When the rect
    /// reaches past the image, the returned image covers the intersection;
    /// callers must draw it at that intersection. Returns nil when the rect is
    /// empty or completely outside the image instead of crashing: the callers
    /// have to fall back.
    ///
    /// A `blockSize` below `minimumBlockSize` is clamped up to the floor; nil
    /// means `blockSize(scale: 1)`.
    public static func crop(
        _ image: CGImage,
        pixelRect: CGRect,
        blockSize requestedBlockSize: CGFloat? = nil
    ) -> CGImage? {
        let fullRect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = pixelRect.intersection(fullRect)
        guard !rect.isNull, !rect.isEmpty, rect.width >= 1, rect.height >= 1 else { return nil }

        let x0 = Int(floor(rect.minX)), y0 = Int(floor(rect.minY))
        let outWidth = Int(ceil(rect.maxX)) - x0
        let outHeight = Int(ceil(rect.maxY)) - y0
        let block: CGFloat
        if let requested = requestedBlockSize, requested.isFinite, requested >= 1 {
            block = max(ceil(requested), minimumBlockSize)
        } else {
            block = blockSize(scale: 1)
        }
        let blockStep = max(Int(block), 1)

        // Render the source once and work on raw RGBA bytes in both
        // directions: sampling means and writing constant blocks without any
        // second image pass.
        var source = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let sourceContext = CGContext(
            data: &source,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        sourceContext.draw(
            image,
            in: CGRect(x: 0, y: 0, width: image.width, height: image.height)
        )

        var output = [UInt8](repeating: 0, count: outWidth * outHeight * 4)

        // CGContext buffers run top-down, but `pixelRect` is in CG
        // bottom-left coordinates: the rect's top edge sits this many rows
        // below the image's top. Indexing source rows from here keeps the
        // returned image oriented like the input, as `BlurEffect.crop` does.
        let sourceRowBase = image.height - Int(ceil(rect.maxY))

        var cellY = 0
        while cellY < outHeight {
            let cellHeight = min(blockStep, outHeight - cellY)
            var cellX = 0
            while cellX < outWidth {
                let cellWidth = min(blockStep, outWidth - cellX)

                // The whole cell's mean (S2): every pixel of the cell counts.
                var sum = [Double](repeating: 0, count: 4)
                for dy in 0..<cellHeight {
                    let rowStart = ((sourceRowBase + cellY + dy) * image.width + (x0 + cellX)) * 4
                    for dx in 0..<cellWidth {
                        let sourceIndex = rowStart + dx * 4
                        for channel in 0..<4 {
                            sum[channel] += Double(source[sourceIndex + channel])
                        }
                    }
                }
                let sampleCount = Double(cellWidth * cellHeight)
                let colour = sum.map { UInt8(max(0, min(255, ($0 / sampleCount).rounded()))) }

                for dy in 0..<cellHeight {
                    for dx in 0..<cellWidth {
                        let outputIndex = ((cellY + dy) * outWidth + (cellX + dx)) * 4
                        for channel in 0..<4 {
                            output[outputIndex + channel] = colour[channel]
                        }
                    }
                }

                cellX += blockStep
            }
            cellY += blockStep
        }

        let outputContext = CGContext(
            data: &output,
            width: outWidth,
            height: outHeight,
            bitsPerComponent: 8,
            bytesPerRow: outWidth * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return outputContext.makeImage()
    }
}

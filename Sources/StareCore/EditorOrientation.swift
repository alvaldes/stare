import CoreGraphics
import Foundation

/// crop-redesign S4, A2: the picture's orientation in the editor — how many
/// quarter turns to the LEFT (counter-clockwise, as the screen shows them) and
/// whether it is mirrored horizontally. The mirror is applied first, then the
/// turns, so every value of the eight is one `(quarterTurns, isMirrored)` pair.
///
/// All geometry is in pixel space with a top-left origin (the space
/// `CGImage.cropping(to:)`, the crop region and the canvas layers use), and
/// points are pixel EDGES: the 40×10 picture's top-right corner is (40, 0).
/// The maps are exact for whole pixels, so remapping a crop region or a
/// layer's placement never drifts.
public struct EditorOrientation: Equatable, Hashable, Sendable, CustomStringConvertible {
    /// Quarter turns to the left, 0...3.
    public let quarterTurns: Int
    /// Mirrored across the vertical axis before turning.
    public let isMirrored: Bool

    public static let identity = EditorOrientation()

    public init(quarterTurns: Int = 0, isMirrored: Bool = false) {
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.isMirrored = isMirrored
    }

    public var isIdentity: Bool { quarterTurns == 0 && !isMirrored }

    /// Whether the picture's width and height trade places.
    public var swapsSides: Bool { quarterTurns % 2 == 1 }

    public var description: String {
        "EditorOrientation(turns: \(quarterTurns), mirrored: \(isMirrored))"
    }

    // MARK: - The group

    /// This orientation followed by one more quarter turn to the left.
    public func rotatedLeft() -> EditorOrientation {
        then(EditorOrientation(quarterTurns: 1))
    }

    /// This orientation followed by a horizontal mirror of the picture as it
    /// stands (mirroring a turned picture mirrors what the screen shows).
    public func flippedHorizontally() -> EditorOrientation {
        then(EditorOrientation(isMirrored: true))
    }

    /// This orientation, then `next`: `next` acts on the picture this one
    /// produced. A mirror reverses the sense of the turns before it
    /// (M·R = R⁻¹·M), which is the one rule the composition needs.
    public func then(_ next: EditorOrientation) -> EditorOrientation {
        let turns = next.isMirrored ? next.quarterTurns - quarterTurns : next.quarterTurns + quarterTurns
        return EditorOrientation(quarterTurns: turns, isMirrored: next.isMirrored != isMirrored)
    }

    /// The orientation that undoes this one: `then(inverse)` is the identity.
    public var inverse: EditorOrientation {
        // A mirror is its own inverse, and with a mirror first the turns
        // already run backwards: R^k·M inverted is M·R^-k = R^k·M.
        EditorOrientation(quarterTurns: isMirrored ? quarterTurns : -quarterTurns, isMirrored: isMirrored)
    }

    // MARK: - Geometry

    /// The picture's size once oriented.
    public func orientedSize(_ size: CGSize) -> CGSize {
        swapsSides ? CGSize(width: size.height, height: size.width) : size
    }

    /// The map from the pixel space of a `size` picture to the pixel space of
    /// the oriented one (both top-left origin).
    public func transform(for size: CGSize) -> CGAffineTransform {
        var transform = CGAffineTransform.identity
        var current = size
        if isMirrored {
            // (x, y) → (W − x, y)
            transform = transform.concatenating(
                CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: current.width, ty: 0))
        }
        for _ in 0..<quarterTurns {
            // One turn left: (x, y) → (y, W − x); the top-right corner goes
            // to the top-left and the picture becomes H × W.
            transform = transform.concatenating(
                CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: current.width))
            current = CGSize(width: current.height, height: current.width)
        }
        return transform
    }

    public func map(_ point: CGPoint, in size: CGSize) -> CGPoint {
        point.applying(transform(for: size))
    }

    /// A rect stays a rect: the oriented one covers exactly the same pixels.
    public func map(_ rect: CGRect, in size: CGSize) -> CGRect {
        rect.standardized.applying(transform(for: size)).standardized
    }

    // MARK: - Pixels

    /// The image oriented, pixel for pixel: a quarter turn or a mirror moves
    /// whole pixels, nothing is resampled. The identity hands back the image
    /// itself — no context, no redraw — so an unturned picture keeps today's
    /// bytes exactly.
    public func applied(to image: CGImage) -> CGImage? {
        guard !isIdentity else { return image }
        let source = CGSize(width: image.width, height: image.height)
        let target = orientedSize(source)
        let width = Int(target.width)
        let height = Int(target.height)
        let context =
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: image.bitsPerComponent,
                bytesPerRow: 0, space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: image.bitmapInfo.rawValue)
            ?? CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context else { return nil }
        context.interpolationQuality = .none
        // CoreGraphics draws bottom-up: re-express the top-left map in the
        // context's space — flip into top-left, orient, flip back out.
        let intoTopLeft = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: source.height)
        let outOfTopLeft = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: target.height)
        context.concatenate(intoTopLeft.concatenating(transform(for: source)).concatenating(outOfTopLeft))
        context.draw(image, in: CGRect(origin: .zero, size: source))
        return context.makeImage()
    }
}

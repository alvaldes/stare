import CoreGraphics
import Foundation

/// "Snap to edges" (crop-redesign S4, A4): while the crop toolbar's checkbox
/// is on, or ⌘ is held, the crop frame's dragged edges snap to the picture's
/// edges and to the thirds of the picture. A pure rule over rects in the
/// original capture's pixel space; the editor's canvas decides when it
/// applies and turns its reach in view points into pixels.
public enum EditorCropSnap {
    /// The edges of a region a gesture moved.
    public struct Edges: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let minX = Edges(rawValue: 1 << 0)
        public static let maxX = Edges(rawValue: 1 << 1)
        public static let minY = Edges(rawValue: 1 << 2)
        public static let maxY = Edges(rawValue: 1 << 3)
    }

    /// The snap lines of one axis of the picture: its two edges and its two
    /// thirds, in order.
    public static func lines(from start: CGFloat, length: CGFloat) -> [CGFloat] {
        [start, start + length / 3, start + length * 2 / 3, start + length]
    }

    /// `value` moved onto the nearest line within `threshold`, or unchanged.
    public static func snapped(_ value: CGFloat, to lines: [CGFloat], threshold: CGFloat) -> CGFloat {
        guard let nearest = lines.min(by: { abs($0 - value) < abs($1 - value) }),
            abs(nearest - value) <= threshold
        else { return value }
        return nearest
    }

    /// A resize's snap: each edge in `edges` moves onto its nearest picture
    /// line within `threshold`; the other edges stay put. A snap that would
    /// leave a side shorter than `minimumSide` is refused for that axis.
    public static func snapped(
        _ region: CGRect, edges: Edges, in bounds: CGRect, threshold: CGFloat, minimumSide: CGFloat
    ) -> CGRect {
        let xs = lines(from: bounds.minX, length: bounds.width)
        let ys = lines(from: bounds.minY, length: bounds.height)
        var minX = region.minX, maxX = region.maxX, minY = region.minY, maxY = region.maxY
        if edges.contains(.minX) {
            let value = snapped(minX, to: xs, threshold: threshold)
            if maxX - value >= minimumSide { minX = value }
        }
        if edges.contains(.maxX) {
            let value = snapped(maxX, to: xs, threshold: threshold)
            if value - minX >= minimumSide { maxX = value }
        }
        if edges.contains(.minY) {
            let value = snapped(minY, to: ys, threshold: threshold)
            if maxY - value >= minimumSide { minY = value }
        }
        if edges.contains(.maxY) {
            let value = snapped(maxY, to: ys, threshold: threshold)
            if value - minY >= minimumSide { maxY = value }
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// A move's snap: on each axis whichever edge is nearer a picture line
    /// within `threshold` lands on it — the leading edge on a tie — and the
    /// region keeps its size.
    public static func snappedMove(_ region: CGRect, in bounds: CGRect, threshold: CGFloat) -> CGRect {
        func shift(_ low: CGFloat, _ high: CGFloat, _ lines: [CGFloat]) -> CGFloat {
            let lowShift = snapped(low, to: lines, threshold: threshold) - low
            let highShift = snapped(high, to: lines, threshold: threshold) - high
            let lowSnaps = snapped(low, to: lines, threshold: threshold) != low
            let highSnaps = snapped(high, to: lines, threshold: threshold) != high
            switch (lowSnaps, highSnaps) {
            case (true, true): return abs(highShift) < abs(lowShift) ? highShift : lowShift
            case (true, false): return lowShift
            case (false, true): return highShift
            case (false, false): return 0
            }
        }
        let dx = shift(region.minX, region.maxX, lines(from: bounds.minX, length: bounds.width))
        let dy = shift(region.minY, region.maxY, lines(from: bounds.minY, length: bounds.height))
        return region.offsetBy(dx: dx, dy: dy)
    }
}

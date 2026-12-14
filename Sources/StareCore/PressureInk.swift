import CoreGraphics
import Foundation

/// The pressure pen's ink (odd/tasks/pressure-pen.md S1/S2): how a stylus
/// pressure becomes a width, and the filled outline a stroke of varying width
/// draws. Pure geometry, so every rule here is unit-testable.
public enum PressureInk {
    /// The width at full pressure, which is also what a mouse or a trackpad
    /// draws (their events report a constant pressure of 1).
    public static let maxWidth: CGFloat = 6
    /// The share of `maxWidth` a feather touch still draws, so the lightest
    /// press leaves visible ink.
    public static let minimumWidthFraction: CGFloat = 0.15
    /// Spacing of the samples taken along the smoothed curve, in points: close
    /// enough that the width changes smoothly between them.
    static let sampleSpacing: CGFloat = 1.5

    /// A pressure as the mark stores it: 0...1, and full pressure for one that
    /// is not a number — a NaN would make the whole archive's JSON encode throw.
    public static func clamped(_ pressure: CGFloat) -> CGFloat {
        pressure.isFinite ? min(max(pressure, 0), 1) : 1
    }

    /// The ink width at a pressure, clamped to 0...1. A pressure that is not a
    /// number reads as full pressure.
    public static func width(forPressure pressure: CGFloat) -> CGFloat {
        let clamped = clamped(pressure)
        return maxWidth * (minimumWidthFraction + (1 - minimumWidthFraction) * clamped)
    }
}

extension PathBuilder {
    /// The filled outline of a pressure-pen stroke: the same Catmull-Rom curve
    /// the pen draws, sampled densely with the pressure interpolated between
    /// points, and inked as a union of capsules (two circles and their outer
    /// tangents) between consecutive samples. Every piece winds the same way,
    /// so the nonzero fill unions them. A missing or mismatched pressure list
    /// draws at full pressure.
    /// `weight` is the mark's size: it scales every width.
    public static func pressurePath(
        points rawPoints: [CGPoint], pressures rawPressures: [CGFloat]?, weight: CGFloat = 1
    ) -> CGPath {
        let pressures = rawPressures?.count == rawPoints.count ? rawPressures! : Array(repeating: 1, count: rawPoints.count)
        let kept = simplifiedSamples(Array(zip(rawPoints, pressures)))
        let path = CGMutablePath()
        guard let first = kept.first else { return path }

        let radius = { (pressure: CGFloat) in PressureInk.width(forPressure: pressure) * weight / 2 }
        var samples: [(point: CGPoint, radius: CGFloat)] = [(first.0, radius(first.1))]
        for index in 0..<max(kept.count - 1, 0) {
            let p0 = kept[max(index - 1, 0)].0
            let (p1, start) = kept[index]
            let (p2, end) = kept[index + 1]
            let p3 = kept[min(index + 2, kept.count - 1)].0
            // The pen's own spline: these are `freehandPath`'s control points.
            let control1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let control2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            let length = hypot(p2.x - p1.x, p2.y - p1.y)
            let steps = max(1, Int((length / PressureInk.sampleSpacing).rounded(.up)))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let point = cubicPoint(p1, control1, control2, p2, at: t)
                let pressure = start + (end - start) * t
                samples.append((point, radius(pressure)))
            }
        }

        if samples.count == 1 {
            addCircle(to: path, center: samples[0].point, radius: samples[0].radius)
            return path
        }
        for index in 0..<(samples.count - 1) {
            addCapsule(to: path, from: samples[index], to: samples[index + 1])
        }
        return path
    }

    /// `simplified` for samples that carry a pressure: a dropped point drops
    /// its pressure with it, so the two stay aligned.
    static func simplifiedSamples(_ samples: [(CGPoint, CGFloat)]) -> [(CGPoint, CGFloat)] {
        var result: [(CGPoint, CGFloat)] = []
        for sample in samples {
            if let last = result.last,
               hypot(sample.0.x - last.0.x, sample.0.y - last.0.y) < minimumSampleDistance {
                continue
            }
            result.append(sample)
        }
        return result
    }

    private static func cubicPoint(
        _ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint, at t: CGFloat
    ) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(
            x: a * p0.x + b * c1.x + c * c2.x + d * p1.x,
            y: a * p0.y + b * c1.y + c * c2.y + d * p1.y)
    }

    /// A full circle, wound counterclockwise like every capsule.
    private static func addCircle(to path: CGMutablePath, center: CGPoint, radius: CGFloat) {
        path.move(to: CGPoint(x: center.x + radius, y: center.y))
        path.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        path.closeSubpath()
    }

    /// The convex hull of two circles, wound counterclockwise: the back arc of
    /// the first circle, the front arc of the second, joined by the outer
    /// tangents. When one circle holds the other, the hull is that circle.
    private static func addCapsule(
        to path: CGMutablePath,
        from a: (point: CGPoint, radius: CGFloat),
        to b: (point: CGPoint, radius: CGFloat)
    ) {
        let dx = b.point.x - a.point.x, dy = b.point.y - a.point.y
        let distance = hypot(dx, dy)
        guard distance > abs(a.radius - b.radius) + 0.0001 else {
            let larger = a.radius >= b.radius ? a : b
            addCircle(to: path, center: larger.point, radius: larger.radius)
            return
        }
        let heading = atan2(dy, dx)
        let spread = acos((a.radius - b.radius) / distance)
        let start = heading + spread
        path.move(to: CGPoint(x: a.point.x + a.radius * cos(start), y: a.point.y + a.radius * sin(start)))
        path.addArc(
            center: a.point, radius: a.radius,
            startAngle: start, endAngle: heading - spread + 2 * .pi, clockwise: false)
        path.addArc(
            center: b.point, radius: b.radius,
            startAngle: heading - spread, endAngle: start, clockwise: false)
        path.closeSubpath()
    }
}

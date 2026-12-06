import Foundation

/// Sliders step in ticks: a slider snaps to a step that fits its range, and a
/// row of dots under the track tells the hand where the stops are.
///
/// The step and the dots are two separate things on purpose. A fine step
/// keeps precision (padding in 2 px steps still reaches 6 px), but a dot per
/// stop does not fit every range — 65 stops on a ~150 pt track draw a grey
/// line, not dots. So every stop gets a dot when they fit with air, and
/// otherwise a dot marks every few stops, never more than `maxDots`, both
/// ends always marked. Every dot sits on a stop.
///
/// Stops count from the range's lower bound, not from zero, and the upper
/// bound is always reachable even when the step does not divide the range.
public struct SliderSteps: Equatable, Sendable {
    /// The most dots a track carries: past this they stop reading as dots.
    public static let maxDots = 20

    public let range: ClosedRange<Double>
    public let step: Double

    public init(range: ClosedRange<Double>, step: Double) {
        precondition(step > 0, "a slider step must be positive")
        self.range = range
        self.step = step
    }

    /// Whole steps from the lower bound to the last stop at or under the
    /// upper bound. The epsilon absorbs fractional steps (0.42 / 0.02 is
    /// 20.999…, which is 21 steps).
    private var intervals: Int {
        Int(((range.upperBound - range.lowerBound) / step + 1e-9).rounded(.down))
    }

    /// The last whole stop sits short of the upper bound: the bound is one
    /// more stop of its own.
    private var hasPartialEnd: Bool {
        range.upperBound - stop(intervals) > 1e-9 * max(1, step)
    }

    private func stop(_ index: Int) -> Double {
        range.lowerBound + Double(index) * step
    }

    /// The stop nearest to `value`, clamped into the range. The bounds come
    /// back exactly, so a label comparing against them ("Off", "Full") holds.
    public func snapped(_ value: Double) -> Double {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let lastStop = stop(intervals)
        if hasPartialEnd, clamped > lastStop {
            return clamped - lastStop < range.upperBound - clamped ? lastStop : range.upperBound
        }
        let index = min(Int(((clamped - range.lowerBound) / step).rounded()), intervals)
        if index == intervals, !hasPartialEnd { return range.upperBound }
        return stop(index)
    }

    /// Where the dots sit along the track, as fractions from 0 (lower bound)
    /// to 1 (upper bound). Every stop when they fit; otherwise the smallest
    /// stride that keeps them under `maxDots`, preferring one that divides
    /// the stops so the last gap is not short.
    public var dotFractions: [Double] {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return [0] }
        let n = intervals
        let stopCount = n + 1 + (hasPartialEnd ? 1 : 0)
        if stopCount <= Self.maxDots {
            return dots(stride: 1, span: span)
        }
        // An even stride: one that divides the whole steps, so the dots land
        // on the end with equal gaps. Look up to twice the smallest stride
        // that fits before giving up on evenness.
        let smallest = Int((Double(n) / Double(Self.maxDots - 1)).rounded(.up))
        if !hasPartialEnd {
            for stride in smallest...max(smallest, 2 * smallest) where n % stride == 0 {
                return dots(stride: stride, span: span)
            }
        }
        // No even stride: one dot fewer leaves room for the end's own dot.
        let stride = Int((Double(n) / Double(Self.maxDots - 2)).rounded(.up))
        return dots(stride: stride, span: span)
    }

    /// A dot every `stride` stops from the lower bound, then the upper bound.
    /// A dot closer to the end than half a stride gives its place to the end.
    private func dots(stride: Int, span: Double) -> [Double] {
        var indices = Array(Swift.stride(from: 0, through: intervals, by: stride))
        if stride > 1, let last = indices.last, last != intervals || hasPartialEnd {
            let gapToEnd = (range.upperBound - stop(last)) / step
            if indices.count > 1, gapToEnd < Double(stride) / 2 { indices.removeLast() }
        }
        var fractions = indices.map { (stop($0) - range.lowerBound) / span }
        if indices.last == intervals, !hasPartialEnd {
            fractions[fractions.count - 1] = 1
        } else {
            fractions.append(1)
        }
        return fractions
    }
}

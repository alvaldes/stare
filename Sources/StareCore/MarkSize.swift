import CoreGraphics
import Foundation

/// The size steps `[` and `]` walk (odd/tasks/tool-size-keys.md S1), and the
/// rule that resizes an existing mark one step (S4). Pure, so every rule is
/// unit-testable.
public enum MarkSize {
    /// The multipliers of a tool's own size, smallest first. ×1 is today's look.
    public static let weights: [CGFloat] = [0.5, 0.75, 1, 1.5, 2, 3]
    /// The step every tool starts at: today's look.
    public static let defaultStep = 2

    /// Whether `tool` has a size: the tools that draw a line, a badge or text.
    /// Blur and spotlight are areas, the eraser and the edit cursor draw nothing.
    public static func isSized(_ tool: Tool) -> Bool {
        switch tool {
        case .pen, .highlighter, .line, .arrow, .rectangle, .ellipse, .laser, .number, .text: true
        case .select, .eraser, .blur, .spotlight: false
        }
    }

    /// Whether the size rides `Stroke.weight`. A badge and a text carry it in
    /// their own geometry instead.
    public static func carriesWeight(_ tool: Tool) -> Bool {
        isSized(tool) && tool != .number && tool != .text
    }

    /// `step` moved by `delta`, clamped to the steps.
    public static func step(_ step: Int, by delta: Int) -> Int {
        min(max(step + delta, 0), weights.count - 1)
    }

    /// The step whose multiplier is closest to `weight`.
    public static func nearestStep(to weight: CGFloat) -> Int {
        weights.indices.min { abs(weights[$0] - weight) < abs(weights[$1] - weight) } ?? defaultStep
    }

    /// The multiplier `stroke` is drawn at: its weight, or for a badge and a
    /// text the scale of their own geometry against today's size.
    public static func currentWeight(of stroke: Stroke) -> CGFloat {
        switch stroke.tool {
        case .number: stroke.badgeScale
        case .text: MarkCompositor.textFontSize(for: stroke) / OverlayStyle.textSize
        default: stroke.weight
        }
    }

    /// `stroke` one step larger (`delta` 1) or smaller (-1). A line takes the
    /// next weight in place; a badge or a text is scaled about its centre to
    /// the next step's size. Nil when the mark has no size or is already at
    /// that end, so a caller never journals a step that changes nothing.
    public static func resized(_ stroke: Stroke, by delta: Int) -> Stroke? {
        guard isSized(stroke.tool) else { return nil }
        let current = currentWeight(of: stroke)
        let from = nearestStep(to: current)
        let to = step(from, by: delta)
        guard to != from, current > 0 else { return nil }
        guard !carriesWeight(stroke.tool) else {
            var result = stroke
            result.weight = weights[to]
            return result
        }
        return MarkTransform.scaled(stroke, from: stroke.anchor, by: weights[to] / current)
    }
}

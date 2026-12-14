import Foundation

/// `9` and `0` over a selection: the fill and the arrow head are properties
/// of the mark (S15), so with marks selected the keys restyle those marks
/// instead of arming the next one's style.
public enum SelectionStyle {
    /// The selected rectangles and ellipses with the fill toggled: filled
    /// when any of them is an outline, outlines when every one is filled.
    /// Only the marks that change are returned; nil when the selection holds
    /// no fillable shape.
    public static func toggledFill(_ marks: [Stroke]) -> [Stroke]? {
        let shapes = marks.filter { $0.tool == .rectangle || $0.tool == .ellipse }
        guard !shapes.isEmpty else { return nil }
        let fill = !shapes.allSatisfy(\.isFilled)
        return shapes.filter { $0.isFilled != fill }.map { var mark = $0; mark.isFilled = fill; return mark }
    }

    /// The selected arrows with the head cycled: filled heads when any of
    /// them is open, open heads when every one is filled. Only the marks
    /// that change are returned; nil when the selection holds no arrow.
    public static func cycledArrowHead(_ marks: [Stroke]) -> [Stroke]? {
        let arrows = marks.filter { $0.tool == .arrow }
        guard !arrows.isEmpty else { return nil }
        let head: ArrowHeadStyle = arrows.allSatisfy { $0.arrowHead == .filled } ? .open : .filled
        return arrows.filter { $0.arrowHead != head }.map { var mark = $0; mark.arrowHead = head; return mark }
    }
}

import StareCore
import SwiftUI

/// The one slider every setting draws (sliders step in ticks): SwiftUI's
/// slider, snapping to its `SliderSteps` while dragging, over a row of small
/// dots that mark the stops.
///
/// The snap lives in the binding the slider writes through, not in a
/// `step:` argument: SwiftUI's stepped slider on macOS draws AppKit's own
/// tick lines, which are not the dots the owner's reference shows, and it
/// would draw one per stop where the stops are too many to read. The model
/// behind the binding never changes: a stored value that falls between two
/// stops stays as it is until the hand moves it.
struct SteppedSlider: View {
    @Binding var value: Double
    let steps: SliderSteps
    var onEditingChanged: (Bool) -> Void = { _ in }

    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 1) {
            Slider(value: snapped, in: steps.range, onEditingChanged: onEditingChanged)
            SliderDots(
                fractions: steps.dotFractions,
                inset: Self.trackInset(for: controlSize),
                diameter: controlSize == .mini || controlSize == .small ? 2 : 2.5
            )
            .opacity(isEnabled ? 1 : 0.5)
            .accessibilityHidden(true)
        }
    }

    /// The binding the slider writes through: every value it reports lands
    /// on the nearest stop, and a write that does not change the stop is
    /// dropped, so a drag between two stops publishes nothing.
    private var snapped: Binding<Double> {
        Binding(
            get: { value },
            set: { newValue in
                let stop = steps.snapped(newValue)
                if stop != value { value = stop }
            }
        )
    }

    /// How far the knob's centre sits inside the slider's frame at either
    /// end: the knob starts at the frame's edge, so its centre — where the
    /// dot for a bound belongs — is half a knob in. Measured on SwiftUI's own
    /// slider as macOS draws it (the knob is 16, 18, 20 and 24 pt wide from
    /// mini to large), not read from `NSSliderCell`: the cell's
    /// `knobThickness` and tick rects describe the classic knob (8 pt at
    /// mini), not the one on screen.
    static func trackInset(for size: ControlSize) -> CGFloat {
        switch size {
        case .mini: 8
        case .small: 9
        case .large, .extraLarge: 12
        default: 10
        }
    }
}

/// The dots under a stepped slider's track, at the fractions `SliderSteps`
/// gives, drawn between the track's two ends.
private struct SliderDots: View {
    let fractions: [Double]
    let inset: CGFloat
    let diameter: CGFloat

    var body: some View {
        Canvas { context, size in
            let usable = max(0, size.width - 2 * inset)
            for fraction in fractions {
                let x = inset + usable * fraction
                let dot = CGRect(x: x - diameter / 2, y: (size.height - diameter) / 2, width: diameter, height: diameter)
                context.fill(Path(ellipseIn: dot), with: .color(.secondary.opacity(0.7)))
            }
        }
        .frame(height: diameter + 1)
    }
}

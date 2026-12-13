import AppKit

extension NSEvent {
    /// The stylus pressure of a graphics-tablet event, 0...1 (pressure-pen
    /// S1). A mouse or a trackpad answers 1 (pressure-pen S2): a Force Touch
    /// trackpad's pressure is click force, not a pen's press, and must not
    /// thin the line.
    var stylusPressure: CGFloat {
        subtype == .tabletPoint ? CGFloat(pressure) : 1
    }
}

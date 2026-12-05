import Foundation

/// What a scroll does on the whiteboard (scrolling pans the board): a plain
/// scroll — a wheel notch or a two-finger swipe — pans the page, and ⌘ keeps
/// belonging to the zoom.
///
/// The deltas are used RAW, exactly as the ⌘ + scroll zoom uses them: AppKit's
/// `scrollingDelta` is content-directed and already carries the system's
/// natural-scrolling setting, so the page moves the way the system moves every
/// other page. Nothing here normalises the two settings into one — the reason
/// is `ScrollZoom.Gesture`'s own: the owner's machine is on the default
/// setting, and a direction that reverses overnight is worse than one that
/// differs between devices.
///
/// This is the one place the board and the editor's viewport gate disagree by
/// design, so the two are not shared: `ScrollPan` in `EditorViewport` negates
/// for inverted devices because the editor's pan moves the viewport over the
/// content, while the board's `pan(byPointerDelta:)` moves the content itself,
/// which is the direction the raw delta already names.
///
/// Two rules keep the neighbourhood of a zoom gesture safe:
///
/// - **The wind-down pans nothing.** When ⌘ is let go mid-gesture the zoom
///   gesture is over; that event must not start panning instead.
/// - **The zoom's momentum tail pans nothing.** After the fingers lift AppKit
///   keeps delivering deltas with `momentumPhase != .none`. The tail of a zoom
///   flick belongs to the zoom — which refuses it — so it must not coast the
///   pan either. A plain scroll's own tail DOES coast, the way a canvas is
///   expected to follow a flick.
public enum BoardScrollPan: Sendable {
    /// One scroll event reduced to what the gate decides on. Pure values keep
    /// StareCore free of AppKit, exactly as `ScrollZoom.Event` does for the
    /// zoom.
    public struct Event: Equatable, Sendable {
        /// `NSEvent.scrollingDeltaX`: content-directed, already normalised
        /// against the device by AppKit. A trackpad's sideways swipe and a
        /// ⇧ + wheel notch both arrive here.
        public var deltaX: CGFloat
        /// `NSEvent.scrollingDeltaY`, same numbering as `deltaX`.
        public var deltaY: CGFloat
        /// `NSEvent.momentumPhase`. Anything but `.none` is the tail that
        /// follows a gesture's `.ended`.
        public var momentumPhase: ScrollZoom.MomentumPhase
        /// Whether the zoom modifier (⌘) was down for this event.
        public var commandHeld: Bool
        /// The board still holds a ⌘ + scroll zoom gesture when the event
        /// arrives (⌘ released mid-gesture, or its closing phases).
        public var zoomGestureLive: Bool
        /// The gesture this event belongs to started as a zoom, so its
        /// momentum tail is the zoom's and never the pan's.
        public var coastedFromZoom: Bool

        public init(
            deltaX: CGFloat = 0,
            deltaY: CGFloat = 0,
            momentumPhase: ScrollZoom.MomentumPhase = .none,
            commandHeld: Bool = false,
            zoomGestureLive: Bool = false,
            coastedFromZoom: Bool = false
        ) {
            self.deltaX = deltaX
            self.deltaY = deltaY
            self.momentumPhase = momentumPhase
            self.commandHeld = commandHeld
            self.zoomGestureLive = zoomGestureLive
            self.coastedFromZoom = coastedFromZoom
        }
    }

    /// What the event does to the page: pan by its delta, feed the zoom
    /// gesture, or move nothing.
    public enum Decision: Equatable, Sendable {
        case pan(delta: CGSize)
        case zoom
        case ignore
    }

    /// Decides what `event` does to the page.
    public static func decide(for event: Event) -> Decision {
        // ⌘ owns the event whole — momentum included, because the zoom
        // gesture is the one that refuses momentum, not this gate.
        if event.commandHeld { return .zoom }
        // A live zoom gesture with no ⌘ is its wind-down: nothing pans.
        if event.zoomGestureLive { return .ignore }
        // The tail of a zoom flick is the zoom's, never the pan's.
        if event.momentumPhase != .none, event.coastedFromZoom { return .ignore }
        return .pan(delta: CGSize(width: event.deltaX, height: event.deltaY))
    }
}

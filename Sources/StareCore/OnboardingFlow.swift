import Combine
import Foundation

/// The steps of the first-run guide: a welcome that says what Stare is and
/// how to start it, then the Screen Recording permission.
///
/// Only a first run opens on the welcome. Reopening the guide later (the menu
/// bar's Setup Guide, Settings) is a trip back to the permission, so it skips
/// the introduction.
@MainActor
public final class OnboardingFlow: ObservableObject {
    public enum Step: Equatable, Sendable {
        case welcome
        case permission
    }

    @Published public private(set) var step: Step = .permission

    public init() {}

    /// Where the guide opens.
    public static func initialStep(isFirstRun: Bool) -> Step {
        isFirstRun ? .welcome : .permission
    }

    /// Opens the flow at `step`, discarding wherever an earlier showing left it.
    public func start(at step: Step) {
        self.step = step
    }

    /// The welcome's Continue. The permission is the last step, so advancing
    /// from it changes nothing.
    public func advance() {
        if step == .welcome { step = .permission }
    }
}

import SwiftUI
import StareCore

/// The guide's permission step: the single Screen Recording permission as one
/// status card, and the per-state actions in the window's footer with "Not
/// now" on the leading side (the layout both steps share, `GuideLayout`).
///
/// The window drives the model (`OnboardingWindowController` refreshes it on
/// appear, on activation and on a short timer); the view only renders the
/// state and calls back. The per-state action hierarchy — exactly one primary
/// action, at most one secondary — is not decided here at all: it comes from
/// `OnboardingActionPlan` in StareCore via `model.actionPlan`, so the three
/// states map to their actions exactly as the tests pin them.
///
/// No control takes keyboard focus when the step appears: the focus ring
/// shows only after the first Tab. Return still triggers the primary, a key
/// equivalent of the window, so it needs no focus.
///
/// Native, honest macOS look: system fonts, SF Symbols and `NSColor` semantic
/// colors — never the artboards' web tokens, which describe the landing page.
struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel
    let onContinue: () -> Void
    let onRestart: () -> Void
    let onNotNow: () -> Void

    /// The guide's supporting copy: the header's one-liner, the card's status
    /// detail and the demoted "Not now". Kept as one named colour so the
    /// contrast test measures exactly what renders.
    ///
    /// Built as a dynamic colour on purpose: `labelColor.withAlphaComponent(_:)`
    /// settles on the appearance that happens to be current when it is created,
    /// which is how a "dimmer label" can end up white-on-white in light mode.
    static let supportingLabel = NSColor(name: nil) { appearance in
        var label = NSColor.black
        appearance.performAsCurrentDrawingAppearance {
            label = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
        }
        return label.withAlphaComponent(0.6)
    }

    var body: some View {
        GuideLayout(title: "Set up Stare", subtitle: "One permission, once: Screen Recording.") {
            VStack(alignment: .leading, spacing: 12) {
                card
                privacyNote
            }
        } footer: {
            footer
        }
    }

    // MARK: The permission card

    /// The status of the one permission: mark, title and detail from the
    /// model. Information only; the actions live in the footer.
    private var card: some View {
        GuideCard(accessibilityLabel: "Screen Recording permission: \(model.access.title)") {
            HStack(alignment: .top, spacing: 12) {
                statusMark

                VStack(alignment: .leading, spacing: 3) {
                    // Status copy comes from the model — the view never
                    // invents status strings.
                    Text(model.access.title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(model.access.detail)
                        .font(.subheadline)
                        .foregroundStyle(Color(nsColor: Self.supportingLabel))
                        .fixedSize(horizontal: false, vertical: true)

                    // A grant TCC has recorded but this process has not proven
                    // yet cannot settle by itself: proving it costs a real
                    // capture, and that is the user's call (screen-permission
                    // S1/S4). The poll that runs every second never captures,
                    // so this is the button that asks.
                    if model.access == .grantedPendingRestart {
                        Button("Check again") { model.probe() }
                            .buttonStyle(.link)
                            .font(.subheadline)
                            .padding(.top, 4)
                            .accessibilityLabel("Check again whether Stare can capture the screen")
                    }
                }

                Spacer(minLength: 0)
            }
        }
    }

    /// What granting the permission does not mean, beneath the card: the
    /// two promises the app already makes on its README and landing page.
    private var privacyNote: some View {
        Label("Captures stay on your Mac. No account to create.", systemImage: "lock")
            .font(.subheadline)
            .foregroundStyle(Color(nsColor: Self.supportingLabel))
            .padding(.leading, GuideMetrics.cardPadding)
    }

    private var statusMark: some View {
        ZStack {
            Circle()
                .fill(markColor)
            Image(systemName: markSymbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.white)
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }

    // MARK: Footer

    /// "Not now" on the leading side, then the plan's actions with the
    /// primary rightmost. With the permission granted the plan contains no
    /// System Settings action at all, so none renders.
    @ViewBuilder
    private var footer: some View {
        let plan = model.actionPlan

        Button("Not now", action: onNotNow)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(nsColor: Self.supportingLabel))
            .padding(.leading, 8)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Not now — close the setup guide")

        Spacer(minLength: 0)

        if let secondary = plan.secondary {
            Button(secondary.label) { perform(secondary.kind) }
                .buttonStyle(.bordered)
                .accessibilityLabel(secondaryAccessibilityLabel(secondary))
        }

        Button(plan.primary.label) { perform(plan.primary.kind) }
            .buttonStyle(.borderedProminent)
            .tint(primaryTint)
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel(primaryAccessibilityLabel(plan.primary))
    }

    /// Maps each plan kind to its one existing path — the view owns no
    /// hierarchy rule, only this callback wiring.
    private func perform(_ kind: OnboardingAction.Kind) {
        switch kind {
        case .openSystemSettings:
            model.requestAccess()
            model.openSettings()
        case .restartStare:
            onRestart()
        case .continueOnboarding:
            onContinue()
        }
    }

    private func primaryAccessibilityLabel(_ action: OnboardingAction) -> String {
        switch action.kind {
        case .openSystemSettings: "Open System Settings to allow Screen Recording and come back here"
        case .restartStare: "Restart Stare to finish granting Screen Recording"
        case .continueOnboarding: "Continue — Stare is ready to use"
        }
    }

    private func secondaryAccessibilityLabel(_ action: OnboardingAction) -> String {
        switch action.kind {
        case .openSystemSettings: "Re-authorize Stare in System Settings"
        case .restartStare: "Restart Stare"
        case .continueOnboarding: "Continue"
        }
    }

    // MARK: Per-state presentation

    private var markSymbol: String {
        switch model.access {
        case .denied: "minus"
        case .grantedPendingRestart: "arrow.triangle.2.circlepath"
        case .granted: "checkmark"
        }
    }

    private var markColor: Color {
        switch model.access {
        case .denied: Color(nsColor: .systemOrange)
        case .grantedPendingRestart: Color(nsColor: .systemOrange)
        case .granted: Color(nsColor: .systemGreen)
        }
    }

    /// The primary tint follows the state: accent for the two forward paths,
    /// the warning color while the only primary is the restart.
    private var primaryTint: Color {
        switch model.access {
        case .grantedPendingRestart: Color(nsColor: .systemOrange)
        case .denied, .granted: Color(nsColor: .controlAccentColor)
        }
    }
}

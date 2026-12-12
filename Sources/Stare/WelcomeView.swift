import SwiftUI
import StareCore

/// The guide's window content: the welcome on a first run, then the Screen
/// Recording permission. `OnboardingFlow` decides the step; this view only
/// shows it.
struct OnboardingStepsView: View {
    @ObservedObject var flow: OnboardingFlow
    @ObservedObject var model: OnboardingModel
    /// Read on every render, so the welcome shows the binding the owner has
    /// now, not the one the window was built with.
    let drawHotkey: () -> HotkeyBinding
    let onContinue: () -> Void
    let onRestart: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        switch flow.step {
        case .welcome:
            WelcomeView(drawHotkey: drawHotkey(), onContinue: { flow.advance() })
        case .permission:
            OnboardingView(model: model, onContinue: onContinue, onRestart: onRestart, onNotNow: onNotNow)
        }
    }
}

/// The first screen a new user sees: what Stare is, the three keys that take
/// a mark from the screen to a chat, and where the app lives. It asks for
/// nothing; its one action moves on to the permission.
///
/// Built from the same pieces as the permission step it leads to
/// (`GuideLayout`): the card holds the three keys, the footer holds the one
/// action. No control takes focus when it appears; Return still continues.
struct WelcomeView: View {
    let drawHotkey: HotkeyBinding
    let onContinue: () -> Void

    /// One row of the card: the key to press and what it does.
    struct Step: Identifiable {
        let id: Int
        let keys: String
        let title: String
        let detail: String
    }

    /// The three keys, from pressing the hotkey to pasting the image. The
    /// capture key (S) and paste (⌘V) are fixed; the hotkey is the owner's.
    static func steps(drawHotkey: HotkeyBinding) -> [Step] {
        [
            Step(id: 1, keys: drawHotkey.displayTitle, title: "Draw over any app",
                 detail: "A clear sheet covers the screen. Your app keeps focus."),
            Step(id: 2, keys: "S", title: "Capture it",
                 detail: "Screen and marks land on a card in the corner."),
            Step(id: 3, keys: "⌘V", title: "Paste it anywhere",
                 detail: "Into a chat, an issue or a doc."),
        ]
    }

    /// Wide enough for the longest default binding (⌥⇧A) so the three
    /// keycaps line up and the titles start on one edge.
    private static let keycapWidth: CGFloat = 56

    var body: some View {
        GuideLayout(title: "Welcome to Stare", subtitle: "Draw on your screen, then paste it anywhere.") {
            card
        } footer: {
            footer
        }
    }

    // MARK: The three keys

    private var card: some View {
        let steps = Self.steps(drawHotkey: drawHotkey)
        return GuideCard(accessibilityLabel: "How Stare works") {
            ForEach(steps) { step in
                row(step)
                if step.id != steps.last?.id {
                    Divider()
                        .padding(.leading, Self.keycapWidth + 12)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    private func row(_ step: Step) -> some View {
        HStack(alignment: .center, spacing: 12) {
            keycap(step.keys)

            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.system(size: 13, weight: .semibold))
                Text(step.detail)
                    .font(.subheadline)
                    .foregroundStyle(Color(nsColor: OnboardingView.supportingLabel))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(step.title): press \(step.keys). \(step.detail)")
    }

    private func keycap(_ keys: String) -> some View {
        Text(keys)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: Self.keycapWidth, minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: Color.black.opacity(0.12), radius: 0, x: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: .separatorColor))
            )
            .accessibilityHidden(true)
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        Label("Stare lives in the menu bar.", systemImage: "menubar.rectangle")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(nsColor: OnboardingView.supportingLabel))
            .padding(.leading, 8)

        Spacer(minLength: 0)

        Button("Continue", action: onContinue)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel("Continue to the Screen Recording permission")
    }
}

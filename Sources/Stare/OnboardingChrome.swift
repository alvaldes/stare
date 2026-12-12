import SwiftUI

/// The pieces both steps of the guide are built from, so the welcome and the
/// permission read as one window: the same header, the same card, the same
/// footer, at the same insets.
///
/// The layout rule both steps follow: the card holds information only, and
/// every button that moves the guide on sits in the footer, primary
/// rightmost — the macOS convention for a window's actions. Keeping buttons
/// out of the card gives its copy the card's full width.
enum GuideMetrics {
    /// Horizontal inset of the header, the card and the footer.
    static let inset: CGFloat = 28
    static let cardPadding: CGFloat = 16
    static let cardCornerRadius: CGFloat = 12
    static let iconSize: CGFloat = 56
}

/// The step's layout: header anchored at the same height on every step, so
/// the icon and title do not move when the guide changes step; the card
/// below it, then free space, then the footer pinned to the bottom.
struct GuideLayout<Card: View, Footer: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var card: Card
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            GuideHeader(title: title, subtitle: subtitle)
                .padding(.top, 28)
                .padding(.horizontal, GuideMetrics.inset)

            card
                .padding(.top, 20)
                .padding(.horizontal, GuideMetrics.inset)

            Spacer(minLength: 16)

            Divider()

            HStack(spacing: 10) { footer }
                .padding(.horizontal, GuideMetrics.inset - 8)
                .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The app's icon, the step's title and its one-line summary.
struct GuideHeader: View {
    let title: String
    let subtitle: String

    /// The bundle icon in full colour from the one shared source: see
    /// `AppIconArtwork` for why `NSApp.applicationIconImage` is not used.
    private static let appIcon: NSImage = AppIconArtwork.main

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: Self.appIcon)
                .resizable()
                .frame(width: GuideMetrics.iconSize, height: GuideMetrics.iconSize)
                .accessibilityHidden(true)
                .padding(.bottom, 4)

            Text(title)
                .font(.system(size: 22, weight: .bold))

            Text(subtitle)
                .font(.callout)
                .foregroundStyle(Color(nsColor: OnboardingView.supportingLabel))
                .multilineTextAlignment(.center)
        }
    }
}

/// The card a step centres on: control background, hairline border.
struct GuideCard<Content: View>: View {
    let accessibilityLabel: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(GuideMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: GuideMetrics.cardCornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: GuideMetrics.cardCornerRadius)
                    .strokeBorder(Color(nsColor: .separatorColor))
            )
            // `contain`, never `combine`: a combined subtree would collapse
            // a card's rows into one element.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilityLabel)
    }
}

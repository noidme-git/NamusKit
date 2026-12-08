import SwiftUI

/// A message about the state of things, on a tone's quiet surface: an optional title, the message, actions, and a
/// button that closes it.
///
/// ```swift
/// Banner(
///     title: Text("You're offline"),
///     message: Text("Messages will send when you're back online."),
///     systemImage: "wifi.slash",
///     tone: .warning,
///     onDismiss: { isOffline = false }
/// ) {
///     Button("Settings") { openSettings() }
/// }
/// ```
///
/// The symbol is in the tone's text colour and the words in the theme's text colours, all of which read on the
/// tone's surface. VoiceOver reads the banner's words, then its actions and the close button, which is named
/// "Close" in the kit's own strings and takes taps over at least ``HitArea/minimumSize``.
public struct Banner<Actions: View>: View {
    private let title: Text?
    private let message: Text
    private let systemImage: String?
    private let tone: Tone
    private let onDismiss: (() -> Void)?
    private let actions: Actions

    /// Creates a banner with actions.
    ///
    /// - Parameters:
    ///   - title: A short title above the message.
    ///   - message: What happened, or what to do.
    ///   - systemImage: An SF Symbol before the words.
    ///   - tone: The banner's tone: its surface and its symbol's colour.
    ///   - onDismiss: What closing the banner does. Without it, the banner has no close button.
    ///   - actions: Buttons under the message.
    public init(
        title: Text? = nil,
        message: Text,
        systemImage: String? = nil,
        tone: Tone = .accent,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.tone = tone
        self.onDismiss = onDismiss
        self.actions = actions()
    }

    @Environment(\.theme) private var theme

    /// The banner.
    public var body: some View {
        let colors = theme.palette[tone]
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(colors.text)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                BannerWords(title: title, message: message)
                actions
                    .buttonStyle(.borderless)
                    .font(theme.typography.font(.subheadline).weight(.semibold))
                    .tint(colors.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                BannerCloseButton(color: theme.palette.secondaryText, action: onDismiss)
            }
        }
        .padding(Spacing.medium)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: CornerRadius.medium, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

extension Banner where Actions == EmptyView {
    /// Creates a banner without actions.
    public init(
        title: Text? = nil,
        message: Text,
        systemImage: String? = nil,
        tone: Tone = .accent,
        onDismiss: (() -> Void)? = nil
    ) {
        self.init(title: title, message: message, systemImage: systemImage, tone: tone, onDismiss: onDismiss) {
            EmptyView()
        }
    }
}

/// A banner's title and message: their own view, so a parent that hands the banner a new closure doesn't redraw them.
private struct BannerWords: View {
    let title: Text?
    let message: Text

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            if let title {
                title
                    .textAppearance(.subheadline, weight: .semibold, color: theme.palette.primaryText)
            }
            message
                .textAppearance(.subheadline, color: theme.palette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct BannerCloseButton: View {
    let color: Color
    let action: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var symbolSize: CGFloat = 13

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(color)
                .minimumHitArea()
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Close", bundle: #bundle, comment: "The spoken name of the X button that closes or hides a banner."))
    }
}

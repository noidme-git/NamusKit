import SwiftUI

/// A message about the state of things, on a tone's quiet surface: an optional title, the message, and actions.
///
/// ```swift
/// Banner(
///     title: Text("You're offline"),
///     message: Text("Messages will send when you're back online."),
///     systemImage: "wifi.slash",
///     tone: .warning,
///     isPresented: $showsOfflineBanner
/// ) {
///     Button("Settings") { openSettings() }
/// }
/// ```
///
/// Given `isPresented`, the banner has a close button that sets it to `false`, and draws nothing while it's `false`;
/// watch the binding to act when people close it. The close button is named "Close" in the kit's own strings and
/// takes taps over at least ``HitArea/minimumSize``.
///
/// The symbol is in the tone's text colour and the words in the theme's text colour, all of which read on the tone's
/// surface. VoiceOver reads the banner's words, then its actions and the close button.
public struct Banner<Actions: View>: View {
    private let title: Text?
    private let message: Text
    private let systemImage: String?
    private let tone: Tone
    private let isPresented: Binding<Bool>?
    private let actions: Actions

    /// Creates a banner with actions.
    ///
    /// - Parameters:
    ///   - title: A short title above the message.
    ///   - message: What happened, or what to do.
    ///   - systemImage: An SF Symbol before the words.
    ///   - tone: The banner's tone: its surface and its symbol's colour.
    ///   - isPresented: Whether the banner shows. Without it, the banner always shows and has no close button.
    ///   - actions: Buttons under the message.
    public init(
        title: Text? = nil,
        message: Text,
        systemImage: String? = nil,
        tone: Tone = .accent,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.tone = tone
        self.isPresented = isPresented
        self.actions = actions()
    }

    @Environment(\.theme) private var theme

    /// The banner, or nothing while it isn't presented.
    public var body: some View {
        if isPresented?.wrappedValue ?? true {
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
                if let isPresented {
                    BannerCloseButton(isPresented: isPresented, color: theme.palette.secondaryText)
                }
            }
            .padding(Spacing.medium)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: CornerRadius.medium, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }
}

extension Banner where Actions == EmptyView {
    /// Creates a banner without actions.
    public init(
        title: Text? = nil,
        message: Text,
        systemImage: String? = nil,
        tone: Tone = .accent,
        isPresented: Binding<Bool>? = nil
    ) {
        self.init(title: title, message: message, systemImage: systemImage, tone: tone, isPresented: isPresented) {
            EmptyView()
        }
    }
}

/// A banner's title and message, in their own view, so they're drawn again only when they change.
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

/// The X that closes a banner, with the standard motion (a short fade with Reduce Motion).
private struct BannerCloseButton: View {
    let isPresented: Binding<Bool>
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var symbolSize: CGFloat = 13

    var body: some View {
        Button {
            withAnimation(Motion.standard.animation(reduceMotion: reduceMotion)) {
                isPresented.wrappedValue = false
            }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(color)
                .minimumHitArea()
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(
            Text("Close", bundle: #bundle, comment: "The spoken name of the X button that closes a banner.")
        )
    }
}

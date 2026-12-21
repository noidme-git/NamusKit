import SwiftUI

extension EmptyState {
    /// Creates an empty state with the app's illustration in place of a symbol, titled by a localized string from the
    /// app's main bundle.
    ///
    /// ```swift
    /// EmptyState("No orders yet", image: ImageReference(id: "empty-orders"), description: Text("Shop to start.")) {
    ///     Button("Start shopping") { browse() }
    ///         .buttonStyle(.primary)
    /// }
    /// ```
    public init(
        _ titleKey: LocalizedStringKey,
        image: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleKey), image: image, description: description, actions: actions)
    }

    /// Creates an empty state with the app's illustration in place of a symbol, titled by a localized string
    /// resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        image: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleResource), image: image, description: description, actions: actions)
    }

    /// Creates an empty state with the app's illustration in place of a symbol, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        image: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(title), image: image, description: description, actions: actions)
    }

    /// Creates an empty state with the app's illustration in place of a symbol, titled by a `Text` you have formatted
    /// or styled.
    ///
    /// - Parameters:
    ///   - title: What's missing, in a few words.
    ///   - image: The app's illustration for it, loaded through the app's ``ImageLoader``; decoration, which
    ///     VoiceOver skips, so its reference needs no label.
    ///   - description: Why it's empty, or how to fill it.
    ///   - actions: Buttons that fill it. None by default.
    public init(
        _ title: Text,
        image: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(
            title: title,
            systemImage: nil,
            illustration: image,
            description: description,
            actions: actions(),
            retry: nil
        )
    }
}

/// The app's illustration in an empty state, fitted to a square the tokens size, at the side the text size leaves it,
/// or not at all at the largest: decoration, hidden from VoiceOver as a whole. A load that fails shows the failed
/// placeholder alone, with no button to try again inside something VoiceOver skips.
struct EmptyStateIllustration: View {
    /// The illustration.
    let reference: ImageReference

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if let side = EmptyStateLook.illustrationSide(theme.components.emptyState, in: theme) {
            LoadedImage(reference, contentMode: .fit, failure: .placeholder)
                .frame(width: side, height: side)
                .viewAccessibility(.hidden)
        }
    }
}

extension EmptyStateLook {
    /// The side of the square an illustration fits in, in `theme`: the tokens', or the standard, at the density there;
    /// half that at the accessibility text sizes, and nil at the largest, where the illustration goes so the words
    /// keep the room.
    static func illustrationSide(_ tokens: EmptyStateTokens, in theme: ResolvedTheme) -> CGFloat? {
        let textSize = theme.settings.dynamicTypeSize
        guard textSize < .accessibility5 else { return nil }
        let standard = tokens.illustrationSide ?? EmptyStateTokens.standardIllustrationSide
        let side = TokenSafety.length((standard * theme.density.scale).rounded())
        return textSize.isAccessibilitySize ? (side / 2).rounded() : side
    }
}

#Preview("Empty state with an illustration") {
    ThemesPreview {
        EmptyState(
            String("No orders yet"),
            image: ImageReference(id: "empty-orders"),
            description: Text(verbatim: "What you buy shows here.")
        )
        .frame(width: 320, height: 420)
    }
}

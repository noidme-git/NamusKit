import SwiftUI

extension EmptyState {
    /// Creates an empty state with a picture from the app's asset catalog in place of a symbol, titled by a localized
    /// string from the app's main bundle: called as the system's own empty state is.
    ///
    /// ```swift
    /// EmptyState("No orders yet", image: "EmptyOrders", description: Text("Shop to start.")) {
    ///     Button("Start shopping") { browse() }
    ///         .buttonStyle(.primary)
    /// }
    /// ```
    public init(
        _ titleKey: LocalizedStringKey,
        image name: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleKey), image: name, description: description, actions: actions)
    }

    /// Creates an empty state with a picture from the app's asset catalog in place of a symbol, titled by a localized
    /// string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        image name: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleResource), image: name, description: description, actions: actions)
    }

    /// Creates an empty state with a picture from the app's asset catalog in place of a symbol, titled by a string
    /// shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        image name: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(title), image: name, description: description, actions: actions)
    }

    /// Creates an empty state with a picture from the app's asset catalog in place of a symbol, titled by a `Text` you
    /// have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What's missing, in a few words.
    ///   - name: The name of the picture in the app's main bundle, drawn at once; decoration, which VoiceOver skips.
    ///   - description: Why it's empty, or how to fill it.
    ///   - actions: Buttons that fill it. None by default.
    public init(
        _ title: Text,
        image name: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(title: title, art: .picture(Image(name)), description: description, actions: actions(), retry: nil)
    }

    /// Creates an empty state with the app's illustration, loaded through its ``ImageLoader``, in place of a symbol,
    /// titled by a localized string from the app's main bundle.
    ///
    /// ```swift
    /// EmptyState("No orders yet", illustration: ImageReference(id: "empty-orders")) {
    ///     Button("Start shopping") { browse() }
    ///         .buttonStyle(.primary)
    /// }
    /// ```
    public init(
        _ titleKey: LocalizedStringKey,
        illustration: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleKey), illustration: illustration, description: description, actions: actions)
    }

    /// Creates an empty state with the app's illustration, loaded through its ``ImageLoader``, in place of a symbol,
    /// titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        illustration: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleResource), illustration: illustration, description: description, actions: actions)
    }

    /// Creates an empty state with the app's illustration, loaded through its ``ImageLoader``, in place of a symbol,
    /// titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        illustration: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(title), illustration: illustration, description: description, actions: actions)
    }

    /// Creates an empty state with the app's illustration, loaded through its ``ImageLoader``, in place of a symbol,
    /// titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What's missing, in a few words.
    ///   - illustration: The app's illustration for it, whose square stays empty until it shows; decoration, which
    ///     VoiceOver skips, so its reference needs no label.
    ///   - description: Why it's empty, or how to fill it.
    ///   - actions: Buttons that fill it. None by default.
    public init(
        _ title: Text,
        illustration: ImageReference,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(title: title, art: .loaded(illustration), description: description, actions: actions(), retry: nil)
    }
}

/// What an empty state shows over its title.
enum EmptyStateArt {
    /// An SF Symbol; nil for the theme's symbol for a failure.
    case symbol(String?)
    /// The app's own picture, drawn at once, such as one from its asset catalog.
    case picture(Image)
    /// The app's illustration, loaded through its ``ImageLoader``.
    case loaded(ImageReference)
}

/// The square an empty state's picture fits in: the side the tokens give at the text size, or no square at all at the
/// largest. Its picture is decoration, hidden from VoiceOver as a whole.
struct EmptyStateIllustration<Picture: View>: View {
    /// The picture, fitted to the square.
    @ViewBuilder let picture: Picture

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if let side = EmptyStateLook.illustrationSide(theme.components.emptyState, in: theme) {
            picture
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
            illustration: ImageReference(id: "empty-orders"),
            description: Text(verbatim: "What you buy shows here.")
        )
        .frame(width: 320, height: 420)
    }
}

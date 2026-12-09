import SwiftUI

/// What a screen shows when it has nothing to show: a symbol, a title, a description and actions.
///
/// Built on the system's `ContentUnavailableView`, and called as it is, so it is laid out, sized and read by
/// VoiceOver as the system's own empty states are; the description takes the theme's secondary text colour, which
/// reads on every surface.
///
/// ```swift
/// EmptyState("No Messages", systemImage: "tray", description: Text("New messages appear here.")) {
///     Button("Start a Conversation") { compose() }
///         .buttonStyle(.primary)
/// }
/// ```
public struct EmptyState<Actions: View>: View {
    private let title: Text
    private let systemImage: String
    private let description: Text?
    private let actions: Actions

    /// Creates an empty state titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleKey), systemImage: systemImage, description: description, actions: actions)
    }

    /// Creates an empty state titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(titleResource), systemImage: systemImage, description: description, actions: actions)
    }

    /// Creates an empty state titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(Text(title), systemImage: systemImage, description: description, actions: actions)
    }

    /// Creates an empty state titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What's missing, in a few words.
    ///   - systemImage: An SF Symbol for it.
    ///   - description: Why it's empty, or how to fill it.
    ///   - actions: Buttons that fill it. None by default.
    public init(
        _ title: Text,
        systemImage: String,
        description: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.actions = actions()
    }

    @Environment(\.resolvedTheme) private var theme

    /// The empty state.
    public var body: some View {
        ContentUnavailableView {
            Label {
                title
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(theme.palette.secondaryText)
            }
        } description: {
            if let description {
                description
                    .textAppearance(.body, color: theme.palette.secondaryText)
            }
        } actions: {
            actions
        }
    }
}

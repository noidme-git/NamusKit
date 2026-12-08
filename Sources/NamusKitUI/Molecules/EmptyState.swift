import SwiftUI

/// What a screen shows when it has nothing to show: a symbol, a title, a message and actions.
///
/// Built on the system's `ContentUnavailableView`, so it is laid out, sized and read by VoiceOver as the system's own
/// empty states are; the message takes the theme's secondary text colour, which reads on every surface.
///
/// ```swift
/// EmptyState(Text("No Messages"), systemImage: "tray", message: Text("New messages appear here.")) {
///     Button("Start a Conversation") { compose() }
///         .buttonStyle(.primary)
/// }
/// ```
public struct EmptyState<Actions: View>: View {
    private let title: Text
    private let systemImage: String
    private let message: Text?
    private let actions: Actions

    /// Creates an empty state with actions.
    ///
    /// - Parameters:
    ///   - title: What's missing, in a few words.
    ///   - systemImage: An SF Symbol for it.
    ///   - message: Why it's empty, or how to fill it.
    ///   - actions: Buttons that fill it.
    public init(_ title: Text, systemImage: String, message: Text? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actions = actions()
    }

    @Environment(\.theme) private var theme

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
            if let message {
                message
                    .textAppearance(.body, color: theme.palette.secondaryText)
            }
        } actions: {
            actions
        }
    }
}

extension EmptyState where Actions == EmptyView {
    /// Creates an empty state without actions.
    public init(_ title: Text, systemImage: String, message: Text? = nil) {
        self.init(title, systemImage: systemImage, message: message) {
            EmptyView()
        }
    }
}

import NamusKitCore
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
///
/// The empty state writes to the log at notice under "ui.empty-state" when it appears, when the parts it has change
/// and when it goes: which parts it has, never its words or symbol.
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
    @EnvironmentLog private var log

    /// What the log may say about the empty state: which parts it has.
    var summary: EmptyStateSummary {
        EmptyStateSummary(hasDescription: description != nil, hasActions: Actions.self != EmptyView.self)
    }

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
        .onAppear {
            EmptyStateEvents(log: log).appeared(summary)
        }
        .onChange(of: summary) { _, summary in
            EmptyStateEvents(log: log).changed(summary)
        }
        .onDisappear {
            EmptyStateEvents(log: log).disappeared()
        }
    }
}

/// What the log may say about an empty state: which parts it has, never its words.
struct EmptyStateSummary: Equatable {
    /// Whether it has a description under its title.
    let hasDescription: Bool
    /// Whether it has actions.
    let hasActions: Bool
}

/// What an empty state writes to the log, under "ui.empty-state". The view calls it, and so do the tests, without a
/// view.
struct EmptyStateEvents {
    private let log: Log

    /// Events written to `log`, under the empty state's category.
    init(log: Log) {
        self.log = log.component(.emptyState)
    }

    /// The empty state appeared.
    func appeared(_ summary: EmptyStateSummary) {
        log.notice("appeared description=\(summary.hasDescription) actions=\(summary.hasActions)")
    }

    /// The parts the empty state has changed while it showed.
    func changed(_ summary: EmptyStateSummary) {
        log.notice("changed description=\(summary.hasDescription) actions=\(summary.hasActions)")
    }

    /// The empty state went, such as when content arrived.
    func disappeared() {
        log.notice("disappeared")
    }
}

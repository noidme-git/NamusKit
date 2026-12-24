import NamusKitCore
import SwiftUI

/// What a screen shows when it has nothing to show: a symbol or the app's illustration, a title, a description and
/// actions.
///
/// Built on the system's `ContentUnavailableView`, and called as it is, so it is laid out, sized and read by
/// VoiceOver as the system's own empty states are. The symbol is an ``Icon`` in the palette's colour for marks, as
/// the kit's other marks are, rather than the secondary text colour, and the description takes the theme's secondary
/// text colour, which reads on every surface.
///
/// ```swift
/// EmptyState("No Messages", systemImage: "tray", description: Text("New messages appear here.")) {
///     Button("Start a Conversation") { compose() }
///         .buttonStyle(.primary)
/// }
/// ```
///
/// When something failed to load, `init(failure:description:systemImage:retry:)` makes one with a "Try Again" button
/// that runs the app's retry, a spinner while it runs, and an announcement if it fails again.
///
/// In place of a symbol it takes the app's own picture, fitted to a square whose side comes from ``EmptyStateTokens``:
/// half that at the accessibility text sizes, and none at the largest, so the words keep the room. Given `image`, the
/// name of a picture in the app's asset catalog, as the system's own empty state takes one, it draws it at once, with
/// no loader. Given `illustration`, a reference, it loads it as a ``LoadedImage`` through the app's ``ImageLoader``,
/// and the square stays empty until the picture shows: no placeholder while it loads, and no mark and no Try Again if
/// it fails, since a picture that only decorates has nothing to report. Either way it's decoration: VoiceOver skips
/// it, and reads the words as it does any empty state's.
///
/// The empty state writes to the log at notice under "ui.empty-state" when it appears, when the parts it has change
/// and when it goes: whether it shows a failure and which parts it has, never its words, symbol or picture. An
/// illustration it loads writes its own loads, its reference redacted.
///
/// Don't use it while content is still loading: show placeholders with `skeleton(_:)` until it's there or isn't.
///
/// - Made of: an ``Icon``, the app's `Image` or a ``LoadedImage``, the title and description, and the actions or a
///   retry button in the ``PrimaryButtonStyle``, in a `ContentUnavailableView`.
/// - Used by: ``OptionSearchList`` and ``PeoplePicker``, where a search finds nothing, and an app's lists and screens
///   with nothing to show, or that failed to load.
public struct EmptyState<Actions: View>: View {
    private let title: Text
    private let art: EmptyStateArt
    private let description: Text?
    private let actions: Actions
    private let retry: EmptyStateRetry?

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
        self.init(title: title, art: .symbol(systemImage), description: description, actions: actions(), retry: nil)
    }

    /// Creates an empty state, or a failure with a retry, showing `art` over its title.
    init(
        title: Text,
        art: EmptyStateArt,
        description: Text?,
        actions: Actions,
        retry: EmptyStateRetry?
    ) {
        self.title = title
        self.art = art
        self.description = description
        self.actions = actions
        self.retry = retry
    }

    @Environment(\.resolvedTheme) private var theme

    /// What the log may say about the empty state, where the app's actions hold something (`holdsActions`): which
    /// parts it has.
    func summary(holdsActions: Bool) -> EmptyStateSummary {
        EmptyStateSummary(
            isFailure: retry != nil,
            hasDescription: description != nil,
            hasActions: holdsActions || retry != nil
        )
    }

    /// The empty state.
    public var body: some View {
        // The app's actions told by what they hold, so actions filled with an `if` that's false are logged as none.
        SlotReader(actions) { actionParts in
            content
                .logsShowing(summary(holdsActions: !actionParts.isEmpty), as: EmptyStateEvents.self)
        }
    }

    /// The system's view for content that isn't there, with the empty state's art, words and actions.
    private var content: some View {
        ContentUnavailableView {
            Label {
                title
            } icon: {
                switch art {
                case .symbol(let systemImage):
                    Icon(systemImage: systemImage ?? EmptyStateLook.failureSymbol(theme.components.emptyState))
                case .picture(let image):
                    EmptyStateIllustration {
                        image
                            .resizable()
                            .scaledToFit()
                    }
                case .loaded(let reference):
                    EmptyStateIllustration {
                        LoadedImage(reference, contentMode: .fit, failure: .blank)
                    }
                }
            }
        } description: {
            if let description {
                description
                    .textLook(TextLook(.body, coloring: .secondary))
            }
        } actions: {
            actions
            if let retry {
                EmptyStateRetryButton(retry: retry)
            }
        }
    }
}

/// What the log may say about an empty state: which parts it has, never its words.
struct EmptyStateSummary: Equatable {
    /// Whether it shows that something failed, with a retry.
    let isFailure: Bool
    /// Whether it has a description under its title.
    let hasDescription: Bool
    /// Whether it has actions.
    let hasActions: Bool

    /// What it shows, as the log writes it: "failure" or "empty".
    var kind: String {
        isFailure ? "failure" : "empty"
    }
}

/// What an empty state writes to the log, under "ui.empty-state": when it shows, changes and goes, and, for a failure,
/// a person trying again, the retry starting and ending, and its failure.
struct EmptyStateEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.empty-state"

    /// Events written to `log`, under the empty state's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The empty state appeared.
    func appeared(_ summary: EmptyStateSummary) {
        log.notice("""
            appeared kind=\(public: summary.kind) description=\(summary.hasDescription) \
            actions=\(summary.hasActions)
            """)
    }

    /// The parts the empty state has changed while it showed.
    func changed(_ summary: EmptyStateSummary) {
        log.notice("""
            changed kind=\(public: summary.kind) description=\(summary.hasDescription) \
            actions=\(summary.hasActions)
            """)
    }

    /// The empty state went, such as when content arrived.
    func disappeared() {
        log.notice("disappeared")
    }

    /// A person asked to try again.
    func retryTapped() {
        log.info("retryTapped")
    }

    /// The retry started, or ended.
    func retrying(_ isRetrying: Bool) {
        log.debug("retrying isOn=\(isRetrying)")
    }

    /// The retry failed with `error`.
    func retryFailed(_ error: any Error) {
        log.error("retryFailed error=\(error)")
    }
}

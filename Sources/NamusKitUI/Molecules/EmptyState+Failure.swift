import NamusKitCore
import SwiftUI

extension EmptyState where Actions == EmptyView {
    /// Creates an empty state for something that failed to load, titled by a localized string from the app's main
    /// bundle, with a "Try Again" button that runs `retry`.
    ///
    /// ```swift
    /// EmptyState(failure: "Couldn't load your orders", description: Text("Check your connection.")) {
    ///     try await orders.reload()
    /// }
    /// ```
    ///
    /// While `retry` runs, the button shows a spinner and waits, and VoiceOver reads "In progress" as its value. If it
    /// throws, the button is ready again and VoiceOver announces "Still couldn't load"; once it succeeds, the app shows
    /// what loaded in its place. The symbol is the theme's for a failure unless you give one (``EmptyStateTokens``).
    ///
    /// It writes to the log under "ui.empty-state", besides what every empty state writes: at info a person asking to
    /// try again, at debug when the retry starts and ends, and at error a retry that failed, with the error's
    /// summary: the app's action failed, and the failure stays on screen.
    ///
    /// Don't use it for content that's still loading the first time: show placeholders with `skeleton(_:)`.
    ///
    /// - Made of: the empty state's ``Icon``, title and description, and a "Try Again" button in the
    ///   ``PrimaryButtonStyle`` with a `ProgressView`.
    /// - Used by: an app's lists and screens that failed to load.
    ///
    /// - Parameters:
    ///   - titleKey: What failed, in a few words.
    ///   - description: Why, or what to do.
    ///   - systemImage: An SF Symbol for it; nil, the default, for the theme's symbol for a failure.
    ///   - retry: What trying again does, such as loading again; throw to say it failed again.
    public init(
        failure titleKey: LocalizedStringKey,
        description: Text? = nil,
        systemImage: String? = nil,
        retry: @escaping @MainActor () async throws -> Void
    ) {
        self.init(failure: Text(titleKey), description: description, systemImage: systemImage, retry: retry)
    }

    /// Creates an empty state for something that failed to load, titled by a localized string resource, such as one
    /// from a package's own bundle, with a "Try Again" button that runs `retry`.
    @_disfavoredOverload
    public init(
        failure titleResource: LocalizedStringResource,
        description: Text? = nil,
        systemImage: String? = nil,
        retry: @escaping @MainActor () async throws -> Void
    ) {
        self.init(failure: Text(titleResource), description: description, systemImage: systemImage, retry: retry)
    }

    /// Creates an empty state for something that failed to load, titled by a string shown as it is, with a "Try
    /// Again" button that runs `retry`.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        failure title: Title,
        description: Text? = nil,
        systemImage: String? = nil,
        retry: @escaping @MainActor () async throws -> Void
    ) {
        self.init(failure: Text(title), description: description, systemImage: systemImage, retry: retry)
    }

    /// Creates an empty state for something that failed to load, titled by a `Text` you have formatted or styled,
    /// with a "Try Again" button that runs `retry`.
    ///
    /// - Parameters:
    ///   - title: What failed, in a few words.
    ///   - description: Why, or what to do.
    ///   - systemImage: An SF Symbol for it; nil, the default, for the theme's symbol for a failure.
    ///   - retry: What trying again does, such as loading again; throw to say it failed again.
    public init(
        failure title: Text,
        description: Text? = nil,
        systemImage: String? = nil,
        retry: @escaping @MainActor () async throws -> Void
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            description: description,
            actions: EmptyView(),
            retry: EmptyStateRetry(run: retry)
        )
    }
}

/// What an empty state's "Try Again" button runs: the app's retry.
struct EmptyStateRetry {
    /// Tries again; throws when it fails again.
    let run: @MainActor () async throws -> Void
}

/// An empty state's "Try Again" button: a spinner while the retry runs, and an announcement if it fails again.
///
/// A tap starts the retry at once, so a second tap finds it running and does nothing; the retry runs in the button's
/// own task, which SwiftUI cancels if the button goes away.
struct EmptyStateRetryButton: View {
    let retry: EmptyStateRetry

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var isRetrying = false

    var body: some View {
        Button {
            if EmptyStateLook.tap(isRetrying: isRetrying, events: EmptyStateEvents(log: log)) {
                isRetrying = true
            }
        } label: {
            ZStack {
                Text(EmptyStateLook.tryAgainWords)
                    .opacity(isRetrying ? 0 : 1)
                if isRetrying {
                    ProgressView()
                }
            }
        }
        .buttonStyle(.primary)
        .controlSize(theme.components.emptyState.retryControlSize ?? .regular)
        .disabled(isRetrying)
        .viewAccessibility(EmptyStateLook.retryAccessibility(isRetrying: isRetrying))
        .task(id: isRetrying) {
            guard isRetrying else { return }
            await EmptyStateLook.run(retry, events: EmptyStateEvents(log: log), locale: locale, announcer: announcer)
            isRetrying = false
        }
    }
}

/// What a failed empty state shows, says and does.
enum EmptyStateLook {
    /// The symbol of a failure that doesn't name its own: the tokens', or a warning triangle.
    static func failureSymbol(_ tokens: EmptyStateTokens) -> String {
        tokens.failureSymbol ?? "exclamationmark.triangle"
    }

    /// What a tap on "Try Again" does: where a retry is already running, nothing; else writes the tap, and that the
    /// retry starts, to `events`, and says it starts, so the button turns to its spinner before any work runs.
    static func tap(isRetrying: Bool, events: EmptyStateEvents) -> Bool {
        guard !isRetrying else { return false }
        events.retryTapped()
        events.retrying(true)
        return true
    }

    /// Runs `retry`, then writes to `events` that it ended. A failure is written, and VoiceOver announces it in
    /// `locale` through `announcer`; a retry cancelled because the button went away is neither.
    @MainActor
    static func run(
        _ retry: EmptyStateRetry,
        events: EmptyStateEvents,
        locale: Locale,
        announcer: Announcer
    ) async {
        do {
            try await retry.run()
        } catch is CancellationError {
            // The button went away; there's no one to tell.
        } catch {
            events.retryFailed(error)
            var words = stillFailedWords
            words.locale = locale
            announcer.announce(String(localized: words))
        }
        events.retrying(false)
    }

    /// What VoiceOver hears of the retry button: its title, as the system reads a button, with "In progress" as its
    /// value while the retry runs.
    static func retryAccessibility(isRetrying: Bool) -> ViewAccessibility {
        ViewAccessibility(value: isRetrying ? InProgressAnnouncement.value : nil)
    }

    /// "Try Again".
    static var tryAgainWords: LocalizedStringResource {
        LocalizedStringResource(
            "Try Again",
            bundle: #bundle,
            comment: "The button under a message that something failed to load, which loads it again."
        )
    }

    /// "Still couldn't load": what VoiceOver announces when trying again fails.
    static var stillFailedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Still couldn't load",
            bundle: #bundle,
            comment: "Announced by VoiceOver when trying again to load something fails again."
        )
    }
}

#Preview("Empty state failure") {
    ThemesPreview {
        EmptyState(
            failure: String("Couldn't load your orders"),
            description: Text(verbatim: "Check your connection.")
        ) {}
            .frame(width: 240, height: 240)
        // Tap Try Again: this retry takes an hour, so the button shows its spinner.
        EmptyState(
            failure: String("Couldn't load your orders"),
            description: Text(verbatim: "Check your connection.")
        ) {
            try await Task.sleep(for: .seconds(3_600))
        }
        .frame(width: 240, height: 240)
    }
}

import NamusKitCore
import SwiftUI

/// A bar across the screen for something that goes on while the person is elsewhere in the app, such as a call, a
/// shared live location or an upload: what it is, how long it has run, a tap to go back to it, and a button to stop
/// it.
///
/// The app says what runs and gives its symbol, when it began, and what a tap and the stop button do; the bar draws
/// them on the theme's bar surface, the symbol in the bar's tone, and counts the time up from `since` on its own.
///
/// ```swift
/// OngoingBar("Return to call", systemImage: "phone.fill", since: call.connectedAt) {
///     router.showCall()
/// }
/// OngoingBar(
///     "Sharing your location",
///     systemImage: "location.fill",
///     stop: BarAction("Stop sharing", systemImage: "stop.fill", role: .destructive) { sharing.stop() }
/// ) {
///     router.showMap()
/// }
/// ```
///
/// - States: with or without a running time; with or without a stop button, enabled or not.
/// - Interactions: a tap anywhere but the stop button, or VoiceOver's activation, runs `onReturn`; the stop button
///   runs its action.
///
/// VoiceOver reads the bar's words and the running time as one button, "Return to call, 4 minutes, 12 seconds"; the
/// symbol is decoration and stays silent; the stop button follows, named by its action's title. The time keeps its
/// digits steady as it counts. The padding comes from ``OngoingBarTokens``; the stop button sits at the trailing edge,
/// mirrored in right-to-left languages, and the words wrap at the largest text sizes.
///
/// It writes to the log under "ui.ongoing-bar": at notice when it appears, what it shows changes and it goes, with
/// whether a time runs and whether it can stop; at info a tap that returns and the stop. Never its words.
///
/// Don't use it for a message about the whole screen, such as "You're offline": that's a ``Banner`` in the bar style.
/// Don't use it for progress the person waits on: that's a progress view.
///
/// - Made of: a `Button` in the kit's mark style around an ``Icon``, the title in a text look and a ``DurationText``,
///   and an ``IconButton`` for the stop, on the bar's surface.
/// - Used by: an app's screens while a call, a share or an upload goes on.
public struct OngoingBar: View {
    private let title: Text
    private let systemImage: String
    private let since: Date?
    private let tone: Tone
    private let stop: BarAction?
    private let onReturn: () -> Void

    /// Creates a bar named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What goes on, or what a tap does, such as "Return to call".
    ///   - systemImage: The SF Symbol for what goes on.
    ///   - since: When it began, so the bar counts the time up; nil for no time.
    ///   - tone: The tone of the symbol; success by default.
    ///   - stop: The button that stops it, such as "End call"; nil, the default, for none.
    ///   - onReturn: What a tap does, such as showing the call again.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        since: Date? = nil,
        tone: Tone = .success,
        stop: BarAction? = nil,
        onReturn: @escaping () -> Void
    ) {
        self.init(Text(titleKey), systemImage: systemImage, since: since, tone: tone, stop: stop, onReturn: onReturn)
    }

    /// Creates a bar named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        since: Date? = nil,
        tone: Tone = .success,
        stop: BarAction? = nil,
        onReturn: @escaping () -> Void
    ) {
        let title = Text(titleResource)
        self.init(title, systemImage: systemImage, since: since, tone: tone, stop: stop, onReturn: onReturn)
    }

    /// Creates a bar named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        since: Date? = nil,
        tone: Tone = .success,
        stop: BarAction? = nil,
        onReturn: @escaping () -> Void
    ) {
        self.init(Text(title), systemImage: systemImage, since: since, tone: tone, stop: stop, onReturn: onReturn)
    }

    /// Creates a bar named by a `Text`.
    ///
    /// - Parameters:
    ///   - title: What goes on, or what a tap does.
    ///   - systemImage: The SF Symbol for what goes on.
    ///   - since: When it began, so the bar counts the time up; nil for no time.
    ///   - tone: The tone of the symbol; success by default.
    ///   - stop: The button that stops it; nil, the default, for none.
    ///   - onReturn: What a tap does.
    public init(
        _ title: Text,
        systemImage: String,
        since: Date? = nil,
        tone: Tone = .success,
        stop: BarAction? = nil,
        onReturn: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.since = since
        self.tone = tone
        self.stop = stop
        self.onReturn = onReturn
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let metrics = OngoingBarMetrics(theme.components.ongoingBar, in: theme)
        let events = OngoingBarEvents(log: log)
        // At the accessibility sizes the time goes under the words, so they keep the bar's width.
        let words = OngoingBarLook.wordsLayout(
            isStacked: dynamicTypeSize.isAccessibilitySize,
            spacing: metrics.padding,
            lineSpacing: theme.spacing.xxSmall
        )
        HStack(spacing: metrics.padding) {
            Button {
                OngoingBarLook.returnTo(events: events, onReturn: onReturn)
            } label: {
                HStack(spacing: metrics.padding) {
                    Icon(systemImage: systemImage, coloring: .tone(tone))
                        .viewAccessibility(OngoingBarLook.symbolAccessibility)
                    words {
                        title
                            .textLook(TextLook(.emphasis, textStyle: .subheadline))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let since {
                            DurationText(since: since)
                                .textLook(TextLook(.body, textStyle: .subheadline))
                                .monospacedDigit()
                        }
                    }
                    .textMarkRoom(.vertical)
                }
                .padding(.vertical, metrics.padding)
                .contentShape(.rect)
            }
            .buttonStyle(MarkButtonStyle(focusShape: .rectangle))
            if let stop {
                IconButton(stop.title, systemImage: stop.systemImage ?? OngoingBarLook.stopSymbol, role: stop.role) {
                    OngoingBarLook.stop(stop, events: events)
                }
                .disabled(!stop.isEnabled)
            }
        }
        .padding(.horizontal, metrics.padding)
        .frame(maxWidth: .infinity)
        .surface(SurfaceRequest(role: .bar))
        .logsShowing(OngoingBarSummary(isRunning: since != nil, canStop: stop != nil), as: OngoingBarEvents.self)
    }
}

/// What the bar does and how its parts read.
enum OngoingBarLook {
    /// What VoiceOver hears of the symbol: nothing, as the title says what goes on.
    static let symbolAccessibility = ViewAccessibility.hidden

    /// The symbol of a stop button the app gave none.
    static let stopSymbol = "stop.fill"

    /// How the words and the time sit: side by side, `spacing` apart, or, where `isStacked`, the time under the words,
    /// `lineSpacing` below them.
    @MainActor
    static func wordsLayout(isStacked: Bool, spacing: CGFloat, lineSpacing: CGFloat) -> AnyLayout {
        isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: lineSpacing))
            : AnyLayout(HStackLayout(spacing: spacing))
    }

    /// What a tap on the bar does: writes it, then runs `onReturn`.
    static func returnTo(events: OngoingBarEvents, onReturn: () -> Void) {
        events.returnTapped()
        onReturn()
    }

    /// What the stop button does: writes it, then runs the app's action.
    static func stop(_ action: BarAction, events: OngoingBarEvents) {
        events.stopTapped()
        action.perform()
    }
}

/// The lengths the bar is drawn with, from its tokens over the theme.
struct OngoingBarMetrics: Hashable {
    /// The space around the bar's parts and between them.
    let padding: CGFloat

    /// The metrics of an ongoing bar with `tokens` in `theme`.
    init(_ tokens: OngoingBarTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
    }
}

/// What the log may say about what the bar shows: whether a time runs, and whether it can stop.
struct OngoingBarSummary: Equatable {
    /// Whether the bar counts a time up.
    let isRunning: Bool
    /// Whether the bar has a stop button.
    let canStop: Bool
}

/// What the bar writes to the log, under "ui.ongoing-bar": its showing, a tap that returns and the stop. Never its
/// words.
struct OngoingBarEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.ongoing-bar"

    /// Events written to `log`, under the bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The bar appeared, showing `summary`.
    func appeared(_ summary: OngoingBarSummary) {
        log.notice("appeared running=\(summary.isRunning) stop=\(summary.canStop)")
    }

    /// What the bar shows changed to `summary`.
    func changed(_ summary: OngoingBarSummary) {
        log.notice("changed running=\(summary.isRunning) stop=\(summary.canStop)")
    }

    /// The bar went.
    func disappeared() {
        log.notice("disappeared")
    }

    /// A tap returned to what goes on.
    func returnTapped() {
        log.info("returnTapped")
    }

    /// The stop button was tapped.
    func stopTapped() {
        log.info("stopTapped")
    }
}

#Preview("Ongoing bar") {
    ThemesPreview {
        VStack(spacing: 0) {
            OngoingBar(
                String("Return to call"),
                systemImage: "phone.fill",
                since: .now.addingTimeInterval(-252),
                stop: BarAction(String("End call"), systemImage: "phone.down.fill", role: .destructive) {}
            ) {}
            OngoingBar(String("Sharing your location"), systemImage: "location.fill", tone: .accent) {}
        }
    }
}

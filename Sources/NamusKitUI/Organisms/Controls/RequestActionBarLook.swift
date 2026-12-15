import NamusKitCore
import SwiftUI

/// Which actions a request's bar shows, what VoiceOver hears of it, and what its taps do.
enum RequestActionBarLook {
    /// The bar's buttons: its main action, and another before it; none where no action the app supports applies.
    struct Buttons: Hashable {
        var primary: RequestAction?
        var secondary: RequestAction?

        init(primary: RequestAction? = nil, secondary: RequestAction? = nil) {
            self.primary = primary
            self.secondary = secondary
        }
    }

    /// The actions a person is led to: sending, accepting and reminding. Declining and withdrawing come second.
    private static let leading: [RequestAction] = [.send, .accept, .remind]

    /// The buttons for a request at `status`, of the `offered` actions that apply to it: the leading one as the
    /// primary and a declining or withdrawing one as the secondary, or that one alone as the primary. While the app
    /// works on an action, that action alone, as the primary, which waits.
    static func buttons(status: RequestStatus, offered: Set<RequestAction>, working: RequestAction?) -> Buttons {
        if let working {
            return Buttons(primary: working)
        }
        let applying = RequestAction.allCases.filter { offered.contains($0) && $0.applies(to: status) }
        let ahead = applying.first { leading.contains($0) }
        let second = applying.first { !leading.contains($0) }
        guard let ahead else {
            return Buttons(primary: second)
        }
        return Buttons(primary: ahead, secondary: second)
    }

    /// What `action`'s button says: the app's `sendTitle` for sending, where it gives one; else the kit's words.
    static func title(of action: RequestAction, sendTitle: Text?) -> Text {
        if action == .send, let sendTitle {
            return sendTitle
        }
        return Text(action.title)
    }

    /// Whether the time left until a request runs out shows at `status`: only while it waits for an answer.
    static func showsTimeLeft(_ status: RequestStatus) -> Bool {
        status == .sent || status == .received
    }

    /// Whether the bar has a summary at the buttons' side: where the request stands in words, its time left, a
    /// failure, or the save toggle. Without one, its buttons share the bar's width.
    static func hasSummary(status: RequestStatus, expiresAt: Date?, savesProfile: Bool, hasFailed: Bool) -> Bool {
        status.words != nil || (expiresAt != nil && showsTimeLeft(status)) || savesProfile || hasFailed
    }

    /// What VoiceOver hears of the summary: read before the actions, each of its parts an element of its own, so the
    /// save toggle stays a toggle.
    static let summaryAccessibility = ViewAccessibility(element: .container, sortPriority: 1)

    /// What a tap on `action` leads to.
    enum Tap: Hashable {
        /// Ask the person first: declining.
        case confirm
        /// Perform it at once.
        case run
    }

    /// What a tap on `action` does: writes it to `events`, then asks first for declining and runs the rest.
    static func tap(_ action: RequestAction, events: RequestActionBarEvents) -> Tap {
        events.tapped(action)
        return action == .decline ? .confirm : .run
    }

    /// Performs `action` through the app's `perform`, and whether it went through: a failure is written to `events`.
    @MainActor
    static func run(
        _ action: RequestAction,
        events: RequestActionBarEvents,
        perform: @MainActor (RequestAction) async throws -> Void
    ) async -> Bool {
        do {
            try await perform(action)
            return true
        } catch {
            events.failed(action, error: error)
            return false
        }
    }

    /// Where the request stands changed to `status`: written to `events`, and announced in `locale` through
    /// `announcer` where it has words.
    @MainActor
    static func statusChanged(
        _ status: RequestStatus,
        events: RequestActionBarEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        events.status(status)
        guard var words = status.words else { return }
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// Announces, in `locale` through `announcer`, that an action failed.
    @MainActor
    static func announceFailure(in locale: Locale, through announcer: Announcer) {
        var words = failedWords
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// "Decline this request?": the question the bar asks before declining.
    static var declineQuestion: LocalizedStringResource {
        LocalizedStringResource(
            "Decline this request?",
            bundle: #bundle,
            comment: """
                The title of the dialog that asks before declining a request another person sent, such as one to \
                connect, with the buttons Decline and Cancel. Neutral: never blames or shames either person.
                """
        )
    }

    /// "Couldn't do that. Try again.": what the bar says, and VoiceOver hears, when the app couldn't perform an
    /// action.
    static var failedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't do that. Try again.",
            bundle: #bundle,
            comment: """
                Shown above a request's buttons, such as Accept or Send request, and announced by VoiceOver, when the \
                app couldn't do what the person tapped; the buttons stay to try again.
                """
        )
    }
}

/// What a request's bar writes to the log, under "ui.request-action-bar": taps on its actions, a decline confirmed
/// or cancelled, where the request stands, and actions that failed. Never who the request is with.
struct RequestActionBarEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.request-action-bar"

    /// Events written to `log`, under the request bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped `action`.
    func tapped(_ action: RequestAction) {
        log.info("tapped action=\(name: action)")
    }

    /// A person confirmed declining.
    func declineConfirmed() {
        log.info("declineConfirmed")
    }

    /// A person cancelled declining.
    func declineCancelled() {
        log.info("declineCancelled")
    }

    /// The request stands at `status`, as the bar appeared or as it changed.
    func status(_ status: RequestStatus) {
        log.debug("status status=\(name: status)")
    }

    /// The app couldn't perform `action`.
    func failed(_ action: RequestAction, error: any Error) {
        log.error("failed action=\(name: action) error=\(error)")
    }
}

/// A request bar's spacing where it's drawn: its tokens over the theme's, at the density there.
struct RequestActionBarMetrics: Hashable {
    /// The space between its summary's parts.
    let spacing: CGFloat

    /// The metrics of a request bar with `tokens` in `theme`.
    init(_ tokens: RequestActionBarTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
    }
}

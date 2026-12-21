import NamusKitCore
import SwiftUI

/// Which actions a request's row offers, and where; what VoiceOver hears of it; and what its taps do.
enum RequestRowLook {
    /// The actions shown as buttons at the row's side: Accept and Decline, where the app supports them and the
    /// request was received.
    static func buttons(status: RequestStatus, offered: Set<RequestAction>) -> [RequestAction] {
        [RequestAction.accept, .decline].filter { offered.contains($0) && $0.applies(to: status) }
    }

    /// The actions VoiceOver offers on the row itself, by name: those that apply and have no button of their own.
    static func namedActions(status: RequestStatus, offered: Set<RequestAction>) -> [RequestAction] {
        let buttons = buttons(status: status, offered: offered)
        return swipeActions(status: status, offered: offered).filter { !buttons.contains($0) }
    }

    /// The actions a swipe on the row shows in a list: every one the app supports that applies, in their order.
    static func swipeActions(status: RequestStatus, offered: Set<RequestAction>) -> [RequestAction] {
        RequestAction.allCases.filter { offered.contains($0) && $0.applies(to: status) }
    }

    /// What VoiceOver hears of the row: a group whose open button and action buttons keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the row's open button, beyond what it reads of its parts: the `named` actions, each by
    /// its name, sending by the app's `sendTitle` where it gives one.
    static func openAccessibility(named: [RequestAction], sendTitle: Text? = nil) -> ViewAccessibility {
        ViewAccessibility(actions: named.map { action in
            if action == .send, let sendTitle {
                return ViewAccessibility.NamedAction(.given(sendTitle), runs: action)
            }
            return ViewAccessibility.NamedAction(.kit(action.title), runs: action)
        })
    }

    /// What VoiceOver hears of the dot on a new request: "Unread", read first, before the name.
    static let newAccessibility = ViewAccessibility(
        element: .ignoringParts,
        label: .words(.kit(KitWords.unread)),
        sortPriority: 1
    )

    /// Whether Accept and Decline sit in a row under the words, with the picture above them, rather than at the
    /// row's side: where the theme stacks content, at accessibility text sizes, so the words keep the row's width.
    static func stacksControls(in theme: ResolvedTheme) -> Bool {
        theme.stacksContent
    }

    /// The symbol beside the app's warning about the person.
    static let warningSymbol = "exclamationmark.triangle"

    /// The tone the app's warning about the person is drawn in, a caption with its symbol: the theme's warning.
    static let warningTone = Tone.warning

    /// What a tap on the row does: writes it, with the person's `id` redacted, then runs `onOpen`.
    static func open(_ id: String, events: RequestRowEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// What choosing `action` on the row `id` leads to, as the app's `work` stands: nothing while the app performs
    /// an action, so a repeated tap is ignored; else it's written, then declining asks first and the rest run.
    static func choose(
        _ action: RequestAction,
        id: String,
        work: RequestActionWork,
        events: RequestRowEvents
    ) -> RequestAction.Tap? {
        guard !work.isWorking else { return nil }
        events.tapped(action, id: id)
        return action.tap
    }

    /// Performs `action` on the row `id` through the app's `perform`, and whether it went through: a failure is
    /// written to `events`.
    @MainActor
    static func run(
        _ action: RequestAction,
        id: String,
        events: RequestRowEvents,
        perform: @MainActor (RequestAction) async throws -> Void
    ) async -> Bool {
        do {
            try await perform(action)
            return true
        } catch {
            events.failed(action, id: id, error: error)
            return false
        }
    }
}

/// What a request's row writes to the log, under "ui.request-row": the row opened, actions tapped by name, a decline
/// confirmed or cancelled, and actions that failed, each with the person's identifier, redacted. Never the name, the
/// words, the warning or when.
struct RequestRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.request-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the row `id`.
    func opened(id: String) {
        log.info("opened id=\(redacted: id)")
    }

    /// A person chose `action` on the row `id`.
    func tapped(_ action: RequestAction, id: String) {
        log.info("tapped action=\(name: action) id=\(redacted: id)")
    }

    /// A person confirmed declining the row `id`.
    func declineConfirmed(id: String) {
        log.info("declineConfirmed id=\(redacted: id)")
    }

    /// A person cancelled declining the row `id`.
    func declineCancelled(id: String) {
        log.info("declineCancelled id=\(redacted: id)")
    }

    /// The app couldn't perform `action` on the row `id`.
    func failed(_ action: RequestAction, id: String, error: any Error) {
        log.error("failed action=\(name: action) id=\(redacted: id) error=\(error)")
    }
}

/// A request row's sizes where it's drawn: its tokens over the theme's.
struct RequestRowMetrics: Hashable {
    /// The space between the picture and the words, and between the parts of each line.
    let spacing: CGFloat
    /// The picture's size.
    let avatarSize: Avatar.Size

    /// The metrics of a row with `tokens` in `theme`.
    init(_ tokens: RequestRowTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        avatarSize = tokens.avatarSize ?? .large
    }
}

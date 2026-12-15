import NamusKitCore
import SwiftUI

/// Who wrote an item in a conversation, as a group shows it over their first bubble of a run: their name, in their
/// colour.
public struct BubbleSender: Sendable {
    /// The name shown, such as "Asha Rao".
    public var name: Text
    /// What picks the name's colour: a stable identifier of the person, the same one their avatar uses.
    public var colorSeed: String

    /// Creates a sender.
    ///
    /// - Parameters:
    ///   - name: The name shown.
    ///   - colorSeed: A stable identifier of the person, which picks the name's colour.
    public init(_ name: Text, colorSeed: String) {
        self.name = name
        self.colorSeed = colorSeed
    }
}

/// How often an item was forwarded before it reached this conversation, which its bubble says in words.
public enum BubbleForwarding: Sendable, Hashable, CaseIterable {
    /// Forwarded a few times: "Forwarded".
    case once
    /// Forwarded many times, as a chain message is: "Forwarded many times".
    case many
}

/// What a bubble says, where its parts go, and what its taps do: pure value code, and the seams its views go through.
enum BubbleLook {
    /// What VoiceOver does on a named action.
    enum Action: Hashable, Sendable {
        /// Try sending the failed item again.
        case retry
    }

    /// The symbol beside the words of a forwarded item.
    static let forwardedSymbol = "arrowshape.turn.up.right"
    /// The symbol of the button beside a failed item.
    static let failedSymbol = "exclamationmark.circle"

    /// "Forwarded" or "Forwarded many times": what a forwarded item says over its content.
    static func forwardedWords(_ forwarding: BubbleForwarding) -> LocalizedStringResource {
        switch forwarding {
        case .once:
            LocalizedStringResource(
                "Forwarded",
                bundle: #bundle,
                comment: """
                    Small words over a message that someone forwarded into this conversation from another one.
                    """
            )
        case .many:
            LocalizedStringResource(
                "Forwarded many times",
                bundle: #bundle,
                comment: """
                    Small words over a message that was forwarded from one conversation to the next many times, as a \
                    chain message is.
                    """
            )
        }
    }

    /// The surface of a bubble on `side`: the person's own, on the trailing side, on the outgoing bubble; everyone
    /// else's on the incoming one.
    static func surface(for side: HorizontalEdge) -> SurfaceRole {
        side == .trailing ? .outgoingBubble : .incomingBubble
    }

    /// Whether the sender's name shows: over the first bubble of someone else's run, never over the person's own.
    static func showsSender(side: HorizontalEdge, run: RunPosition) -> Bool {
        side == .leading && (run == .alone || run == .first)
    }

    /// Whether Try Again is offered: where sending failed and the app can try again.
    static func offersRetry(status: DeliveryStatus?, canRetry: Bool) -> Bool {
        status == .failed && canRetry
    }

    /// What VoiceOver hears of a bubble: one element that reads its parts in order, the sender, what it was
    /// forwarded, the quote, the content, the time and how far it got; with Try Again among its actions where
    /// `offersRetry`.
    static func accessibility(offersRetry: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            actions: offersRetry
                ? [ViewAccessibility.NamedAction(.kit(KitWords.tryAgain), runs: Action.retry)]
                : []
        )
    }

    /// What Try Again does: writes the tap, then runs the app's `retry`.
    static func retry(events: BubbleEvents, retry: () -> Void) {
        events.retryTapped()
        retry()
    }

    /// What a tap on the quote does: writes it, then runs the app's `open`, such as scrolling to the quoted item.
    static func quoteTapped(events: BubbleEvents, open: () -> Void) {
        events.quoteTapped()
        open()
    }
}

/// What a bubble writes to the log, under "ui.bubble": its side and place in its run as it appears, each Try Again,
/// and each tap on its quote. Never who wrote it, what it says, or what it quotes.
struct BubbleEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.bubble"

    /// Events written to `log`, under the bubble's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A bubble appeared on `side`, at `run` in its run.
    func appeared(side: HorizontalEdge, run: RunPosition) {
        log.debug("appeared side=\(name: side) run=\(name: run)")
    }

    /// A person tapped Try Again on a failed item.
    func retryTapped() {
        log.info("retryTapped")
    }

    /// A person tapped the quote.
    func quoteTapped() {
        log.info("quoteTapped")
    }
}

/// A bubble's padding and spacing where it's drawn: the bubble tokens over the theme's, at the density there. Its
/// tail's size is the ``BubbleShape``'s.
struct BubbleSpacing: Hashable {
    /// The space between the bubble's edge and what it holds.
    let padding: CGFloat
    /// The space between its parts.
    let spacing: CGFloat

    /// The metrics of a bubble with `tokens` in `theme`.
    init(_ tokens: BubbleTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xxSmall)
    }
}

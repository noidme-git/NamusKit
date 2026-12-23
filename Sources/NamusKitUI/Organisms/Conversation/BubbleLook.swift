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

/// How a ``Bubble`` holds its content.
public enum BubbleStyle: Sendable, Hashable, CaseIterable {
    /// On the bubble's surface, with its padding, and the time under the content: words, a voice message, a link, a
    /// file, a poll. The default.
    case standard
    /// A photo or a video alone: edge to edge in the bubble's corners, with the time on a shade over its trailing
    /// corner. Where words sit around it, such as the sender's name, Forwarded, a quote or a footer, it sits in a thin
    /// frame of the bubble's surface with them.
    case media
    /// A few emoji alone: drawn large with no bubble round them, and the time under them on a small piece of the
    /// bubble's surface. Where words sit around them, they sit on the bubble as words do.
    case emoji
}

/// How a bubble is drawn round its content, from its style and what's around the content.
enum BubbleFraming: Hashable, Sendable {
    /// On the bubble's surface, with its padding, the time under the content.
    case padded
    /// On the bubble's surface in a thin frame, a photo edge to edge within it, with words around it.
    case thin
    /// No surface: a photo or a video alone in the bubble's corners, the time over it.
    case bare
    /// No surface and no corners: a few emoji alone, large, the time under them on a small piece of the surface.
    case unframed
}

/// What a bubble says, where its parts go, and what its taps do: pure value code, and the seams its views go through.
enum BubbleLook {
    /// What VoiceOver does on a named action.
    enum Action: Hashable, Sendable {
        /// Try sending the failed item again.
        case retry
        /// Answer the item, as the swipe does.
        case reply
    }

    /// The symbol beside the words of a forwarded item.
    static let forwardedSymbol = "arrowshape.turn.up.forward"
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

    /// The Try Again button beside a failed item: its symbol in danger's colour, with no role, since trying again
    /// destroys nothing.
    static let retryStyle = IconButton.Style.borderless(.danger)

    /// What VoiceOver hears of a bubble. Where its content has no controls of its own, as words or a photo have none,
    /// one element that reads its parts in order, the sender, what it was forwarded, the quote, the content, the time
    /// and how far it got; with Try Again among its actions where `offersRetry`, and Reply where `offersReply`. Where
    /// its content `holdsControls`, such as a poll or a voice message, a group whose parts are read one at a time, so
    /// VoiceOver reaches each option, or the player's seek, on its own; the group offers no actions, which go to the
    /// time, as ``timeAccessibility(offersRetry:offersReply:holdsControls:)`` says. Either way it's read first in its
    /// row, before the Try Again button drawn ahead of it. The swipe to reply offers no name of its own, so Reply is
    /// offered here or on the time, never on both.
    static func accessibility(
        offersRetry: Bool,
        offersReply: Bool = false,
        holdsControls: Bool = false
    ) -> ViewAccessibility {
        guard !holdsControls else {
            return ViewAccessibility(element: .container, sortPriority: 1)
        }
        return ViewAccessibility(
            element: .combined,
            actions: actions(retry: offersRetry, reply: offersReply),
            sortPriority: 1
        )
    }

    /// What VoiceOver hears of a bubble's time, beyond what the ``TimestampLine`` reads: where the content
    /// `holdsControls`, so the bubble is a group, the bubble's actions, since VoiceOver offers actions on an element
    /// and not on a group: Try Again where `offersRetry`, and Reply where `offersReply`. Where the bubble is one
    /// element it offers them itself, and the time adds nothing.
    static func timeAccessibility(offersRetry: Bool, offersReply: Bool, holdsControls: Bool) -> ViewAccessibility {
        guard holdsControls else { return ViewAccessibility() }
        return ViewAccessibility(actions: actions(retry: offersRetry, reply: offersReply))
    }

    /// The bubble's actions by name, Try Again then Reply, as it offers them.
    private static func actions(retry: Bool, reply: Bool) -> [ViewAccessibility.NamedAction] {
        (retry ? [retryAction] : []) + (reply ? [replyAction] : [])
    }

    /// Try Again, offered by name.
    private static let retryAction = ViewAccessibility.NamedAction(.kit(KitWords.tryAgain), runs: Action.retry)

    /// Reply, offered by name.
    private static let replyAction = ViewAccessibility.NamedAction(.kit(replyWords), runs: Action.reply)

    /// What VoiceOver hears of the bubble with what's around it, its Try Again button and its reactions: one group,
    /// so the bubble's priority puts it first among them, never before the items around it.
    static let rowAccessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of a deleted item's words, as a part the bubble reads: the kit's words for deleted
    /// content, "This message was deleted", with the symbol beside them skipped, since it says the same.
    static let deletedAccessibility = ViewAccessibility.reading(.kit(ContentKind.deletedWords))

    /// What Try Again does: writes the tap, then runs the app's `retry`.
    static func retry(events: BubbleEvents, retry: () -> Void) {
        events.retryTapped()
        retry()
    }

    /// What a named action does: Try Again runs the app's `onRetry`, and Reply its `onReply`, each written first;
    /// nothing where the app gave none.
    static func perform(_ action: Action, events: BubbleEvents, onRetry: (() -> Void)?, onReply: (() -> Void)?) {
        switch action {
        case .retry:
            if let onRetry {
                retry(events: events, retry: onRetry)
            }
        case .reply:
            if let onReply {
                reply(source: .accessibilityAction, events: events, reply: onReply)
            }
        }
    }

    /// What a tap on the quote does: writes it, then runs the app's `open`, such as scrolling to the quoted item.
    static func quoteTapped(events: BubbleEvents, open: () -> Void) {
        events.quoteTapped()
        open()
    }

    /// The symbol a swipe to reply uncovers: an arrow that turns back, which mirrors in right-to-left languages.
    static let replySymbol = "arrowshape.turn.up.backward"

    /// "Reply": what the swipe on a bubble does, by the name VoiceOver, Voice Control and Full Keyboard Access offer.
    static let replyWords = LocalizedStringResource(
        "Reply",
        bundle: #bundle,
        comment: """
            The action on an item in a conversation, such as a message, that starts an answer quoting it: offered by \
            a swipe on the item, and by this name to VoiceOver and Voice Control.
            """
    )

    /// What a reply does: writes it, with whether the swipe or the named action asked for it, then runs the app's
    /// `reply`.
    static func reply(source: ActionSource, events: BubbleEvents, reply: () -> Void) {
        events.replied(source: source)
        reply()
    }

    /// How a bubble in `style` is drawn round its content: a deleted item, and words, on the surface with the padding;
    /// a photo or a video bare, or in a thin frame where `hasPartsAround`; a few emoji unframed, or on the surface
    /// where `hasPartsAround`.
    static func framing(_ style: BubbleStyle, isDeleted: Bool, hasPartsAround: Bool) -> BubbleFraming {
        guard !isDeleted else { return .padded }
        switch style {
        case .standard: return .padded
        case .media: return hasPartsAround ? .thin : .bare
        case .emoji: return hasPartsAround ? .padded : .unframed
        }
    }

    /// Whether anything sits round the content: the sender's name where it shows, Forwarded, a quote or a footer.
    static func hasPartsAround(showsSender: Bool, isForwarded: Bool, hasQuote: Bool, hasFooter: Bool) -> Bool {
        showsSender || isForwarded || hasQuote || hasFooter
    }

    /// Whether the time sits over the content, on a shade: over a photo or a video, unless a footer's words follow
    /// it, when the time goes under them.
    static func timeIsOverContent(_ framing: BubbleFraming, hasFooter: Bool) -> Bool {
        switch framing {
        case .bare: true
        case .thin: !hasFooter
        case .padded, .unframed: false
        }
    }
}

/// What a bubble writes to the log, under "ui.bubble": its side and place in its run as it appears, each Try Again,
/// each tap on its quote, and each reply with how it was asked for. Never who wrote it, what it says, or what it
/// quotes.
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

    /// A person replied, by the swipe or by the named action, as `source` says.
    func replied(source: ActionSource) {
        log.info("replied source=\(name: source)")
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

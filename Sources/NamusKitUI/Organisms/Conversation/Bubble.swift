import NamusKitCore
import SwiftUI

/// One item in a conversation, in its author's bubble: the person's own on the trailing side, on the outgoing
/// surface, and everyone else's on the leading side, on the incoming one; with the time and how far it got, and its
/// reactions under it.
///
/// The app passes the item's content, such as its words, a photo, a voice message or a link's preview, and what's
/// known about it; the bubble lays it out. Over the content, as they apply: the sender's name in their colour, over
/// the first bubble of someone else's run in a group; "Forwarded" or "Forwarded many times"; and the quote of the item
/// it answers, which the app may open. Under the content, the ``TimestampLine``: the time, its marks and, on the
/// person's own items, how far it got. Where sending failed and the app can try again, a button beside the bubble
/// does, and VoiceOver offers it as an action.
///
/// ```swift
/// Bubble(side: message.isMine ? .trailing : .leading, run: run, date: message.date, status: message.status,
///        sender: group ? BubbleSender(Text(message.author), colorSeed: message.authorID) : nil,
///        quote: message.quote, reactions: message.reactions, onReactionTap: toggle, onRetry: { resend(message) }) {
///     Text(message.text)
///         .confirmsOpeningLinks()
/// }
/// ```
///
/// - States: the person's own or someone else's; its ``RunPosition``, which decides the tail and the name; pending,
///   sent, delivered, read or failed; forwarded; with a quote; with reactions. The tail and the corners are the
///   ``BubbleShape``'s, as the theme's ``BubbleTokens`` say.
/// - Interactions: a tap on the quote, where the app opens it; a tap on a reaction; Try Again on a failed item. The app
///   adds its own, such as a swipe to reply with `edgeSwipeAction(_:systemImage:perform:)` or a context menu.
///
/// VoiceOver reads the bubble as one element, its parts in order: the sender, "Forwarded", the quote, the content, the
/// time and how far it got; Try Again is among its actions where sending failed, and the app may add its own, such as
/// Reply. The reactions and the Try Again button follow as elements of their own. Every part mirrors in right-to-left
/// languages, with the content's own text aligned by its own script, and grows with Dynamic Type; the bubble takes the
/// width its content needs, up to the width it's given. Its padding and spacing come from ``BubbleTokens``.
///
/// It writes to the log under "ui.bubble": at debug its side and its place in its run as it appears; at info each Try
/// Again and each tap on its quote. Never who wrote it, what it says, or what it quotes. Its parts write their own.
///
/// Don't use it for a notice between items, such as a date or "Messages are end-to-end encrypted": that's an
/// ``InlineNotice``.
///
/// - Made of: a ``BubbleShape`` on the outgoing or incoming bubble `surface(_:in:)`, around a column of the sender's
///   name in a text role and their person colour, a `Label` in the ``CaptionLabelStyle``, a ``QuoteBlock``, the app's
///   content and a ``TimestampLine``; a ``ReactionStrip``; and an ``IconButton`` for Try Again.
/// - Used by: an app's conversation screens, and an answer to an update or a profile's prompt.
public struct Bubble<Content: View>: View {
    private let side: HorizontalEdge
    private let run: RunPosition
    private let date: Date
    private let status: DeliveryStatus?
    private let flags: TimestampLine.Flags
    private let sender: BubbleSender?
    private let forwarding: BubbleForwarding?
    private let quote: QuoteSummary?
    private let reactions: [ReactionSummary]
    private let onQuoteTap: (() -> Void)?
    private let onReactionTap: (ReactionSummary.ID) -> Void
    private let onRetry: (() -> Void)?
    private let content: Content

    /// Creates a bubble.
    ///
    /// - Parameters:
    ///   - side: The author's side: trailing for the person using the app, leading for everyone else.
    ///   - run: Where the item sits in its run of items from one author; alone by default.
    ///   - date: When the item was sent.
    ///   - status: How far it got, for what the person sent; nil, the default, for anyone else's.
    ///   - flags: The marks it carries beside its time; none by default.
    ///   - sender: Who wrote it, shown over the first bubble of someone else's run; nil, the default, outside groups.
    ///   - forwarding: How often it was forwarded; nil, the default, for an item written here.
    ///   - quote: The item it answers; nil, the default, for none.
    ///   - reactions: The reactions to it, shown under it; none by default.
    ///   - onQuoteTap: What a tap on the quote does, such as scrolling to the quoted item; nil, the default, for none.
    ///   - onReactionTap: What a tap on a reaction does, such as adding or taking back the person's own.
    ///   - onRetry: What Try Again does where sending failed; nil, the default, for no Try Again.
    ///   - content: The item's content.
    public init(
        side: HorizontalEdge,
        run: RunPosition = .alone,
        date: Date,
        status: DeliveryStatus? = nil,
        flags: TimestampLine.Flags = [],
        sender: BubbleSender? = nil,
        forwarding: BubbleForwarding? = nil,
        quote: QuoteSummary? = nil,
        reactions: [ReactionSummary] = [],
        onQuoteTap: (() -> Void)? = nil,
        onReactionTap: @escaping (ReactionSummary.ID) -> Void = { _ in },
        onRetry: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.side = side
        self.run = run
        self.date = date
        self.status = status
        self.flags = flags
        self.sender = sender
        self.forwarding = forwarding
        self.quote = quote
        self.reactions = reactions
        self.onQuoteTap = onQuoteTap
        self.onReactionTap = onReactionTap
        self.onRetry = onRetry
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The bubble, with its reactions under it.
    public var body: some View {
        let events = BubbleEvents(log: log)
        let shape = BubbleShape(side: side, run: run, in: theme)
        let offersRetry = BubbleLook.offersRetry(status: status, canRetry: onRetry != nil)
        VStack(alignment: side == .trailing ? .trailing : .leading, spacing: theme.spacing.xxSmall) {
            HStack(alignment: .center, spacing: theme.spacing.xSmall) {
                if offersRetry, let onRetry {
                    IconButton(Text(KitWords.tryAgain), systemImage: BubbleLook.failedSymbol, role: .destructive) {
                        BubbleLook.retry(events: events, retry: onRetry)
                    }
                }
                bubble(shape: shape, events: events)
                    .viewAccessibility(BubbleLook.accessibility(offersRetry: offersRetry)) { (_: BubbleLook.Action) in
                        if let onRetry {
                            BubbleLook.retry(events: events, retry: onRetry)
                        }
                    }
            }
            if !reactions.isEmpty {
                ReactionStrip(reactions, onTap: onReactionTap)
                    .padding(side == .trailing ? .trailing : .leading, shape.tailWidth)
            }
        }
        .frame(maxWidth: .infinity, alignment: side == .trailing ? .trailing : .leading)
        .onAppear {
            events.appeared(side: side, run: run)
        }
    }

    /// The bubble itself: what's over the content, the content, and the time at its trailing edge, in a column as wide
    /// as the widest of them, up to the width there is.
    private func bubble(shape: BubbleShape, events: BubbleEvents) -> some View {
        let metrics = BubbleSpacing(theme.components.bubble, in: theme)
        let surface = BubbleLook.surface(for: side)
        return SnugColumnLayout(spacing: metrics.spacing) {
            if let sender, BubbleLook.showsSender(side: side, run: run) {
                sender.name
                    .textRole(.tag)
                    .foregroundStyle(theme.personColor(seed: sender.colorSeed, on: surface))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let forwarding {
                Label {
                    Text(BubbleLook.forwardedWords(forwarding))
                } icon: {
                    Image(systemName: BubbleLook.forwardedSymbol)
                }
                .labelStyle(.caption)
            }
            if let quote {
                QuoteBlock(quote, on: surface, onTap: onQuoteTap.map { open in
                    { BubbleLook.quoteTapped(events: events, open: open) }
                })
            }
            content
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
            TimestampLine(date, status: status, flags: flags)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(metrics.padding)
        .padding(side == .trailing ? .trailing : .leading, shape.tailWidth)
        .surface(surface, in: shape)
    }
}

#Preview("Bubble") {
    let moment = Date(timeIntervalSince1970: 1_796_000_000)
    let retry = {}
    ThemesPreview {
        VStack(spacing: 8) {
            Bubble(
                side: .leading,
                run: .first,
                date: moment,
                sender: BubbleSender(Text(verbatim: "Asha Rao"), colorSeed: "asha"),
                forwarding: .once
            ) {
                Text(verbatim: "The train is late by twenty minutes")
            }
            Bubble(side: .trailing, run: .alone, date: moment, status: .read) {
                Text(verbatim: "No problem, I'll wait at the café")
            }
            Bubble(side: .trailing, date: moment, status: .failed, onRetry: retry) {
                Text(verbatim: "Sent from the tunnel")
            }
        }
        .frame(width: 360)
    }
}

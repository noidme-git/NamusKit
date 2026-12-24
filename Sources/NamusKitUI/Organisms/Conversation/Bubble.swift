import NamusKitCore
import SwiftUI

/// One item in a conversation, in its author's bubble: the person's own on the trailing side, on the outgoing
/// surface, and everyone else's on the leading side, on the incoming one; with the time and how far it got, and its
/// reactions under it.
///
/// The app passes the item's content, such as its words, a photo, a voice message or a link's preview, and what's
/// known about it; the bubble lays it out. Over the content, as they apply: the sender's name in their colour, over
/// the first bubble of someone else's run in a group; "Forwarded" or "Forwarded many times"; and the quote of the item
/// it answers, which the app may open. Under the content, the app's footer where it gives one, such as a translation
/// or a voice message's transcript, then the ``TimestampLine``: the time, its marks and, on the person's own items,
/// how far it got. Where sending failed and the app can try again, a button beside the bubble does, and VoiceOver
/// offers it as an action. Where the app replies, people swipe the bubble away from its leading edge to reply, and
/// VoiceOver, Voice Control and Full Keyboard Access offer Reply by name. A menu the app puts on it with
/// `previewMenu(isPresented:actions:)` is placed by the message, not the row it fills: its bubble, Try Again beside it
/// where sending failed, and its reactions; and it lines up with the message's edge.
///
/// Its ``BubbleStyle`` says how it holds the content: words and most content on its surface; a photo or a video alone
/// edge to edge in the bubble's corners, with the time over it, or in a thin frame of the bubble's surface where words
/// sit around it; a few emoji alone large, with no bubble round them. Whether there's a footer is whether the app gives
/// one as it runs, so an item with no translation draws as one with none to give. An item its author deleted is made
/// by ``deleted(side:run:date:sender:)``, and says so in place of its content.
///
/// ```swift
/// Bubble(side: message.isMine ? .trailing : .leading, run: run, date: message.date, status: message.status,
///        sender: group ? BubbleSender(Text(message.author), colorSeed: message.authorID) : nil,
///        quote: message.quote, footer: message.translation.map { Text($0) },
///        reactions: message.reactions, onReactionTap: toggle,
///        onRetry: { resend(message) }, onReply: { replyTo(message) }) {
///     Text(message.text)
///         .confirmsOpeningLinks()
/// }
///
/// Bubble.deleted(side: .leading, run: run, date: message.date, sender: sender)
/// ```
///
/// - States: the person's own or someone else's; its ``RunPosition``, which decides the tail and the name; pending,
///   sent, delivered, read or failed; forwarded; with a quote; with reactions; with a footer; a photo or a video
///   alone, or a few emoji alone; deleted. The tail and the corners are the ``BubbleShape``'s, as the theme's
///   ``BubbleTokens`` say. While a list selects items, the app marks the bubble with
///   `selectableRow(isSelecting:isSelected:)`, which owns being ticked.
/// - Interactions: a tap on the quote, where the app opens it; a tap on a reaction; Try Again on a failed item; a swipe
///   to reply, where the app replies.
///
/// VoiceOver reads the bubble as one element, its parts in order: the sender, "Forwarded", the quote, the content, the
/// footer, the time and how far it got; Try Again is among its actions where sending failed, and Reply where the app
/// replies. Content with controls of its own, such as a poll, a voice message, an album or a file still to download,
/// keeps them apart: the bubble is then a group whose parts are read one at a time, and the time offers Try Again and
/// Reply. The Try Again button and the reactions follow as elements of their own, in one group with the bubble, so
/// the bubble is read first though the button is drawn before it; the button is in danger's colour, and its role is
/// none, since trying again destroys nothing. Every part mirrors in right-to-left languages, the swipe too, and grows
/// with Dynamic Type; the bubble takes the width its content needs, up to the width it's given. Its padding and spacing
/// come from ``BubbleTokens``; the thin frame round a photo with words is as wide as the space between its parts.
///
/// It writes to the log under "ui.bubble": at debug its side and its place in its run as it appears; at info each Try
/// Again, each tap on its quote, and each reply, with whether the swipe or the named action asked for it. Never who
/// wrote it, what it says, or what it quotes. Its parts write their own.
///
/// Don't use it for a notice between items, such as a date or "Messages are end-to-end encrypted": that's an
/// ``InlineNotice``.
///
/// - Made of: a ``BubbleShape`` on the outgoing or incoming bubble `surface(_:in:)`, around a column of the sender's
///   name in a text role and their person colour, a `Label` in the ``CaptionLabelStyle``, a ``QuoteBlock``, the app's
///   content and footer and a ``TimestampLine``; a ``ReactionStrip``; an ``IconButton`` for Try Again; and the swipe
///   of `edgeSwipeAction(edge:systemImage:label:threshold:perform:)` for Reply, which it offers by name itself.
/// - Used by: an app's conversation screens, and an answer to an update or a profile's prompt.
public struct Bubble<Content: View>: View {
    private let side: HorizontalEdge
    private let run: RunPosition
    private let date: Date
    private let status: DeliveryStatus?
    private let flags: TimestampLine.Flags
    private let style: BubbleStyle
    private let sender: BubbleSender?
    private let forwarding: BubbleForwarding?
    private let quote: QuoteSummary?
    private let footer: Text?
    private let reactions: [ReactionSummary]
    private let onQuoteTap: (() -> Void)?
    private let onReactionTap: (ReactionSummary.ID) -> Void
    private let onRetry: (() -> Void)?
    private let onReply: (() -> Void)?
    private let content: Content
    /// Whether the item's author deleted it: set by ``deleted(side:run:date:sender:)`` alone.
    private var isDeleted = false

    /// Creates a bubble.
    ///
    /// - Parameters:
    ///   - side: The author's side: trailing for the person using the app, leading for everyone else.
    ///   - run: Where the item sits in its run of items from one author; alone by default.
    ///   - date: When the item was sent.
    ///   - status: How far it got, for what the person sent; nil, the default, for anyone else's.
    ///   - flags: The marks it carries beside its time; none by default.
    ///   - style: How the bubble holds its content: on its surface, the default; a photo or a video alone; or a few
    ///     emoji alone.
    ///   - sender: Who wrote it, shown over the first bubble of someone else's run; nil, the default, outside groups.
    ///   - forwarding: How often it was forwarded; nil, the default, for an item written here.
    ///   - quote: The item it answers; nil, the default, for none.
    ///   - footer: What the app shows under the content, such as a translation or a voice message's transcript, in
    ///     the quieter text role; nil, the default, for none.
    ///   - reactions: The reactions to it, shown under it; none by default.
    ///   - onQuoteTap: What a tap on the quote does, such as scrolling to the quoted item; nil, the default, for none.
    ///   - onReactionTap: What a tap on a reaction does, such as adding or taking back the person's own.
    ///   - onRetry: What Try Again does where sending failed; nil, the default, for no Try Again.
    ///   - onReply: What a reply does, asked for by a swipe or by name, such as quoting the item in the composer; nil,
    ///     the default, for no reply.
    ///   - content: The item's content.
    public init(
        side: HorizontalEdge,
        run: RunPosition = .alone,
        date: Date,
        status: DeliveryStatus? = nil,
        flags: TimestampLine.Flags = [],
        style: BubbleStyle = .standard,
        sender: BubbleSender? = nil,
        forwarding: BubbleForwarding? = nil,
        quote: QuoteSummary? = nil,
        footer: Text? = nil,
        reactions: [ReactionSummary] = [],
        onQuoteTap: (() -> Void)? = nil,
        onReactionTap: @escaping (ReactionSummary.ID) -> Void = { _ in },
        onRetry: (() -> Void)? = nil,
        onReply: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.side = side
        self.run = run
        self.date = date
        self.status = status
        self.flags = flags
        self.style = style
        self.sender = sender
        self.forwarding = forwarding
        self.quote = quote
        self.footer = footer
        self.reactions = reactions
        self.onQuoteTap = onQuoteTap
        self.onReactionTap = onReactionTap
        self.onRetry = onRetry
        self.onReply = onReply
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    /// Whether the content holds controls VoiceOver reaches one at a time, as its parts say, such as a poll's options.
    @State private var contentHoldsControls = false

    /// The bubble, with its reactions under it.
    public var body: some View {
        let events = BubbleEvents(log: log)
        let shape = BubbleShape(side: side, run: run, in: theme)
        VStack(alignment: side == .trailing ? .trailing : .leading, spacing: theme.spacing.xxSmall) {
            HStack(alignment: .center, spacing: theme.spacing.xSmall) {
                if offersRetry, let onRetry {
                    IconButton(
                        Text(KitWords.tryAgain),
                        systemImage: BubbleLook.failedSymbol,
                        style: BubbleLook.retryStyle
                    ) {
                        BubbleLook.retry(events: events, retry: onRetry)
                    }
                }
                bubble(shape: shape, events: events)
                    .hearsHeldControls($contentHoldsControls)
                    .viewAccessibility(
                        BubbleLook.accessibility(
                            offersRetry: offersRetry,
                            offersReply: offersReply,
                            holdsControls: contentHoldsControls
                        )
                    ) { (action: BubbleLook.Action) in
                        BubbleLook.perform(action, events: events, onRetry: onRetry, onReply: onReply)
                    }
                    .modifier(BubbleReply(reply: onReply, events: events))
            }
            if !reactions.isEmpty {
                ReactionStrip(reactions, onTap: onReactionTap)
                    .padding(side == .trailing ? .trailing : .leading, shape.tailWidth)
            }
        }
        // A menu held on the row is placed by the message, not by the row it fills: its bubble, Try Again beside it
        // where sending failed, and its reactions. The column keeps to the bubble's side, so the menu lines up with the
        // message's edge, and its actions go under the reactions, not over them.
        .previewMenuItem()
        .frame(maxWidth: .infinity, alignment: side == .trailing ? .trailing : .leading)
        .viewAccessibility(BubbleLook.rowAccessibility)
        .onAppear {
            events.appeared(side: side, run: run)
        }
    }

    /// Whether Try Again is offered: where sending failed and the app can try again.
    private var offersRetry: Bool {
        BubbleLook.offersRetry(status: status, canRetry: onRetry != nil)
    }

    /// Whether Reply is offered by name: where the app replies and the bubble is enabled, as the swipe is.
    private var offersReply: Bool {
        onReply != nil && isEnabled
    }

    /// Whether the app gave a footer: as it runs, so one it hasn't got leaves the content framed as without one.
    private var hasFooter: Bool {
        footer != nil
    }

    /// How the bubble is drawn round its content, from its style and what's around the content.
    private var framing: BubbleFraming {
        let showsSender = sender != nil && BubbleLook.showsSender(side: side, run: run)
        return BubbleLook.framing(
            style,
            isDeleted: isDeleted,
            hasPartsAround: BubbleLook.hasPartsAround(
                showsSender: showsSender,
                isForwarded: forwarding != nil,
                hasQuote: quote != nil,
                hasFooter: hasFooter
            )
        )
    }

    /// The bubble itself, drawn as its framing says.
    @ViewBuilder
    private func bubble(shape: BubbleShape, events: BubbleEvents) -> some View {
        let metrics = BubbleSpacing(theme.components.bubble, in: theme)
        let surface = BubbleLook.surface(for: side)
        switch framing {
        case .padded, .thin:
            column(metrics: metrics, surface: surface, events: events)
                .padding(framing == .thin ? metrics.spacing : metrics.padding)
                .padding(side == .trailing ? .trailing : .leading, shape.tailWidth)
                .surface(surface, in: shape)
        case .bare:
            mediaContent(metrics: metrics)
        case .unframed:
            VStack(alignment: side == .trailing ? .trailing : .leading, spacing: metrics.spacing) {
                content
                    .textRole(.display)
                    .fixedSize(horizontal: false, vertical: true)
                timestamp(onMedia: false)
                    .padding(.horizontal, theme.spacing.xSmall)
                    .padding(.vertical, theme.spacing.xxSmall)
                    .surface(surface, in: theme.corners.shape(for: .chip))
            }
        }
    }

    /// What's over the content, the content, the footer and the time at its trailing edge, in a column as wide as the
    /// widest of them, up to the width there is. In a thin frame, the parts besides a photo keep the regular padding's
    /// inset, so their words line up with other bubbles'.
    private func column(metrics: BubbleSpacing, surface: SurfaceRole, events: BubbleEvents) -> some View {
        let inset = framing == .thin ? max(metrics.padding - metrics.spacing, 0) : 0
        return SnugColumnLayout(spacing: metrics.spacing) {
            if let sender, BubbleLook.showsSender(side: side, run: run) {
                sender.name
                    .textRole(.tag)
                    .foregroundStyle(theme.personColor(seed: sender.colorSeed, on: surface))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding([.horizontal, .top], inset)
            }
            if let forwarding {
                Label {
                    Text(BubbleLook.forwardedWords(forwarding))
                } icon: {
                    Image(systemName: BubbleLook.forwardedSymbol)
                }
                .labelStyle(.caption)
                .padding(.horizontal, inset)
            }
            if let quote {
                QuoteBlock(quote, on: surface, onTap: onQuoteTap.map { open in
                    { BubbleLook.quoteTapped(events: events, open: open) }
                })
            }
            if isDeleted {
                deletedNotice
            } else if framing == .thin {
                mediaContent(metrics: metrics)
            } else {
                content
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let footer, !isDeleted {
                footer
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, inset)
            }
            if !BubbleLook.timeIsOverContent(framing, hasFooter: hasFooter) {
                timestamp(onMedia: false)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding([.horizontal, .bottom], inset)
            }
        }
    }

    /// What a deleted item says in place of what it held, which VoiceOver reads as one element.
    private var deletedNotice: some View {
        Label {
            ContentKind.deleted.shownWords
        } icon: {
            Image(systemName: ContentKind.deleted.systemImage ?? "")
        }
        .textRole(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .viewAccessibility(BubbleLook.deletedAccessibility)
    }

    /// A photo or a video edge to edge in the bubble's corners, with the time over its trailing corner unless words
    /// follow it.
    private func mediaContent(metrics: BubbleSpacing) -> some View {
        content
            .overlay(alignment: .bottomTrailing) {
                if BubbleLook.timeIsOverContent(framing, hasFooter: hasFooter) {
                    timestamp(onMedia: true)
                        .padding(metrics.padding)
                }
            }
            .clipShape(theme.corners.shape(for: BubbleLook.surface(for: side)))
    }

    /// The time, its marks and how far it got; with the bubble's actions where the content keeps its controls apart.
    private func timestamp(onMedia: Bool) -> some View {
        TimestampLine(date, status: status, flags: flags, onMedia: onMedia)
            .viewAccessibility(
                BubbleLook.timeAccessibility(
                    offersRetry: offersRetry,
                    offersReply: offersReply,
                    holdsControls: contentHoldsControls
                )
            ) { (action: BubbleLook.Action) in
                BubbleLook.perform(action, events: BubbleEvents(log: log), onRetry: onRetry, onReply: onReply)
            }
    }
}

extension Bubble where Content == EmptyView {
    /// The bubble of an item its author deleted, which says "This message was deleted" in place of what it held, with
    /// the time it was sent; in a group, the sender's name over it as over any other.
    ///
    /// A deleted item has no quote, footer, reactions, Try Again or reply, and the person's own shows no ticks.
    ///
    /// ```swift
    /// Bubble.deleted(side: .leading, run: .first, date: message.date, sender: sender)
    /// ```
    ///
    /// - Parameters:
    ///   - side: The author's side: trailing for the person using the app, leading for everyone else.
    ///   - run: Where the item sits in its run of items from one author; alone by default.
    ///   - date: When the item was sent.
    ///   - sender: Who wrote it, shown over the first bubble of someone else's run; nil, the default, outside groups.
    public static func deleted(
        side: HorizontalEdge,
        run: RunPosition = .alone,
        date: Date,
        sender: BubbleSender? = nil
    ) -> Bubble {
        var bubble = Bubble(side: side, run: run, date: date, sender: sender) {
            EmptyView()
        }
        bubble.isDeleted = true
        return bubble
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
                forwarding: .once,
                footer: Text(verbatim: "Le train a vingt minutes de retard"),
                onReply: retry
            ) {
                Text(verbatim: "The train is late by twenty minutes")
            }
            Bubble(side: .trailing, run: .alone, date: moment, status: .read, style: .emoji) {
                Text(verbatim: "🎉🎉")
            }
            Bubble.deleted(side: .leading, date: moment)
            Bubble(side: .trailing, date: moment, status: .failed, onRetry: retry) {
                Text(verbatim: "Sent from the tunnel")
            }
        }
        .frame(width: 360)
    }
}
